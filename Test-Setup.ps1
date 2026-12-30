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
    $base = $libs + @{Blood='';Clang='';Linker='';VS=@($vs)}
    $env:LIB = 'retain_this'
    Use-Tools $base
    $expected = @($vcDir, (Join-Path $sdkDir 'um/x64'), (Join-Path $sdkDir 'ucrt/x64'), 'retain_this') -join ';'
    Assert-True ($env:LIB -eq $expected) "Incorrect link paths: $env:LIB"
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
    Write-Host 'PASS: x64 paths, dependency list, decline, accept, retry, reuse, stop.'
} finally { if (Test-Path -LiteralPath $temp) { Remove-Item -Recurse -Force -LiteralPath $temp } }
