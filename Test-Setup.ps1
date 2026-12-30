# Run in a fresh PowerShell process. No installer, elevation or registry changes.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Setup.ps1')
function Assert-True($Condition,[string]$Message) { if (!$Condition) { throw $Message } }
function New-TestFile([string]$Path) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, 'fixture')
}
$temp = Join-Path ([IO.Path]::GetTempPath()) ('Blood Doctor test ' + [guid]::NewGuid().ToString('N'))
try {
    $env:VCToolsInstallDir = ''
    $vs = Join-Path $temp 'Visual Studio/2022/Community'
    $sdk = Join-Path $temp 'Windows Kits/10'
    $vcDir = Join-Path $vs 'VC/Tools/MSVC/14.44.35207/lib/x64'
    $sdkDir = Join-Path $sdk 'Lib/10.0.26100.0'
    New-TestFile (Join-Path $vcDir 'msvcrt.lib')
    New-TestFile (Join-Path $vcDir 'vcruntime.lib')
    New-TestFile (Join-Path $sdkDir 'um/x64/kernel32.lib')
    New-TestFile (Join-Path $sdk 'Lib/10.0.22000.0/ucrt/x64/ucrt.lib')
    $libs = Find-Libraries @($vs) @($sdk)
    Assert-True (!$libs.VC -and !$libs.SDK) 'Mixed SDK versions or incomplete CRT accepted'
    New-TestFile (Join-Path $vcDir 'legacy_stdio_definitions.lib')
    New-TestFile (Join-Path $sdkDir 'ucrt/x64/ucrt.lib')
    $libs = Find-Libraries @($vs) @($sdk)
    Assert-True ($libs.VC -and $libs.SDK) 'Complete libraries missed'
    $base = $libs + @{Blood='';Clang='';Linker='';Conflict='';VS=@($vs)}
    $env:LIB = 'retain_this'
    Use-Tools $base
    $expected = @($vcDir, (Join-Path $sdkDir 'um/x64'), (Join-Path $sdkDir 'ucrt/x64'), 'retain_this') -join ';'
    Assert-True ($env:LIB -eq $expected) "Incorrect link paths: $env:LIB"
    Use-Tools $base
    Assert-True ($env:LIB -eq $expected) 'Repeat discovery duplicated x64 libraries'
    Assert-True ((Get-LinkAdvice 'fatal error: KERNEL32.LIB') -match 'BD-1005') 'SDK fix missing'
    Assert-True ((Get-LinkAdvice 'lld-link: could not open msvcrt.lib') -match 'BD-1004') 'MSVC fix missing'
    Assert-True (@(Get-Missing $base).Count -eq 3) 'Incomplete dependency list'
    $script:bad = $base.Clone()
    $script:good = $base + @{}
    $good.Blood = Join-Path $temp 'blood.exe'
    $good.Clang = Join-Path $temp 'clang.exe'
    $good.Linker = Join-Path $temp 'lld-link.exe'
    $script:installs = 0
    $script:builds = 0
    $script:prompts = 0
    $script:answer = 'N'
    $script:state = $bad
    $script:success = $true
    $env:OS = 'Windows_NT'
    $env:PROCESSOR_ARCHITECTURE = 'AMD64'
    function Get-Tools { return $script:state }
    function Read-Host($Prompt) { $script:prompts++; return $script:answer }
    function Install-Required($Tools) { $script:installs++; if ($script:success) { $script:state = $script:good } }
    function Test-NativeLink($Compiler) { return '' }
    function Build-Doctor($Compiler) { $script:builds++ }
    Start-Doctor
    Assert-True ($installs -eq 0 -and $builds -eq 0 -and $prompts -eq 1) 'Declined install did work'
    $script:answer = 'Y'
    Start-Doctor
    Assert-True ($installs -eq 1 -and $builds -eq 1 -and $prompts -eq 2) 'Consent did not retry'
    Start-Doctor
    Assert-True ($installs -eq 1 -and $builds -eq 2 -and $prompts -eq 2) 'Repeated install'
    $script:state = $bad
    $script:success = $false
    try { Start-Doctor; throw 'A failed install looked healthy' } catch {
        if ($_.Exception.Message -notmatch 'Still missing') { throw }
    }
    Assert-True ($installs -eq 2 -and $builds -eq 2 -and $prompts -eq 3) 'Unexpected retry loop'
    $script:state = $good.Clone()
    $script:state.Conflict = 'BD-1007 test'
    try { Start-Doctor; throw 'Conflict not caught' } catch {
        if ($_.Exception.Message -notmatch 'BD-1007') { throw }
    }
    $script:state = $good
    $script:shells = 0
    $script:linkError = 'lld-link: msvcrt.lib'
    function Test-NativeLink($Compiler) { return $script:linkError }
    function Open-DeveloperShell {
        Assert-True ($env:BLOOD_CC -eq $good.Clang -and $env:LIB -eq $expected) 'Developer shell has wrong paths'
        $script:shells++
    }
    try { Start-Doctor 'Shell'; throw 'Shell opened with a link failure' } catch {
        if ($_.Exception.Message -notmatch 'BD-1004') { throw }
    }
    Assert-True ($shells -eq 0) 'Shell opened after native failure'
    $script:linkError = ''
    # Keep menu tests deterministic even if run in an interactive terminal.
    function Get-MenuLayout { return @{ Columns=80; Rows=25; Style='Plain'; Interactive=$false } }
    foreach ($size in @(40,60,65,76,77,80,89,120)) {
        $layout = Get-MenuLayout
        $layout.Columns = $size
        $rendered = @(Show-DoctorPanel $layout $bad 6>&1 | ForEach-Object { "$_" }) -join ''
        foreach ($key in 0..8) {
            Assert-True ($rendered.Contains("[$key]")) "Option $key missing at $size columns"
        }
        Assert-True ($rendered.Contains('BLOODFOUNDRY') -and $rendered.Contains('2/5 detected')) 'Brand or health count missing'
        Assert-True ($rendered.Contains('! Clang') -and $rendered.Contains('! Blood')) 'Missing tools not marked'
    }
    $script:keys = [Collections.Generic.Queue[string]]::new()
    $keys.Enqueue('9')
    $keys.Enqueue('8')
    $keys.Enqueue('0')
    function Read-Host($Prompt) { return $script:keys.Dequeue() }
    Start-Doctor 'Menu'
    Assert-True ($shells -eq 1 -and $keys.Count -eq 0) 'Menu failed to open shell and return'
    Assert-True ($installs -eq 2 -and $prompts -eq 3) 'Unexpected reinstall or prompt'
    Write-Host 'PASS: x64 paths, consent, retry limit, version conflict, library errors, menu and developer shell.'
} finally { if (Test-Path -LiteralPath $temp) { Remove-Item -Recurse -Force -LiteralPath $temp } }
