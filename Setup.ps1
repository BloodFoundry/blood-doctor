#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Install','Check','Smoke','Build','Report','Versions','Shell','Menu')]
    [string]$Action = 'Install',
    [switch]$VerifyOnly,
    [switch]$CI
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$offline = Join-Path $root 'offline'
$version = '0.0.28'
$doctorVersion = '0.3.1'
$originalOffline = $env:BLOOD_OFFLINE
$originalToolchain = $env:BLOOD_TOOLCHAIN
$archiveName = "blood-$version-windows-x86_64.zip"
$archiveHash = '096ab95093b94792736121437f43f5eed7a240d14030196c126db79dd1f6aa0b'
$installerHash = 'f61a2ef0cac6a53b01fede3aec66e14a67085d99371b6b1c7f7e8d3a12a784af'
$manifestHash = '4aeba791cf32f29ca111e3b9774d04d0cbb91a7f79244fd4e271384c8a890150'
$doctorHash = 'cc5ac1b1c06d3147e34fa6a90afd80899028d63c9e3a773b4296e1795efaef04'
$installer = Join-Path $offline 'install.ps1'
$archive = Join-Path $offline $archiveName
$manifest = Join-Path $offline 'SHA256SUMS.txt'
$portable = Join-Path $offline 'blood-doctor.exe'

function Assert-FileDigest([string]$Path, [string]$Expected) {
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Expected) {
        throw "Unexpected SHA-256 for $Path. Stopping before installation."
    }
}

function Get-CompilerVersion([string]$Compiler) {
    $line = & $Compiler --version
    if ($LASTEXITCODE -ne 0 -or "$line" -notmatch '^blood ([0-9]+\.[0-9]+\.[0-9]+)(?:\s|$)') {
        throw "Could not verify $Compiler. Check the Visual C++ x64 runtime."
    }
    return $Matches[1]
}

function Get-DoctorPath {
    $built = Join-Path $root 'out/blood-doctor.exe'
    if (Test-Path -LiteralPath $built -PathType Leaf) { return $built }
    if (Test-Path -LiteralPath $portable -PathType Leaf) {
        Assert-FileDigest $portable $doctorHash
        return $portable
    }
    throw 'Blood Doctor has not been built yet. Select 1 to install or 4 to rebuild.'
}

function Invoke-DoctorAction([string]$Mode) {
    if ($Mode -eq 'Versions') {
        Write-Host "Project  $root"
        foreach ($name in 'blood.exe','clang.exe','lld-link.exe','wasm-ld.exe') {
            $tool = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($tool) {
                Write-Host "$name  $($tool.Source)"
                & $tool.Source --version
            } else {
                Write-Host "$name  Missing from current PATH"
            }
        }
        if ((Test-Path -LiteralPath (Join-Path $root 'out/blood-doctor.exe')) -or (Test-Path -LiteralPath $portable)) {
            $doctor = Get-DoctorPath
            Write-Host "Doctor  $doctor"
            & $doctor --version
        }
        return
    }
    $doctor = Get-DoctorPath
    if ($Mode -eq 'Report') {
        $raw = & $doctor check --smoke --json
        $code = $LASTEXITCODE
        $report = $raw | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $report -or !$report.checks -or !$report.native_status -or $code -notin @(0,1)) { throw 'Could not produce valid diagnostic JSON.' }
        $dir = Join-Path $root 'reports'
        [void][IO.Directory]::CreateDirectory($dir)
        $path = Join-Path $dir ("doctor-{0}.report.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
        [IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
        Write-Host "Saved $path"
        Write-Host "Native build and run   $($report.native_status)"
        Write-Host "$($report.failed) failed, $($report.warnings) warnings. Review paths before sharing."
        foreach ($item in $report.checks) {
            if ($item.status -eq 'FAIL') { Write-Host "$($item.code)  $($item.detail)  $($item.fix)" -ForegroundColor Yellow }
        }
        if ($code -ne 0 -or $report.native_status -ne 'PASS') { throw 'Saved a report with failed or skipped checks.' }
        return
    }
    if ($Mode -eq 'Smoke') { & $doctor check --smoke } else { & $doctor check }
    if ($LASTEXITCODE -ne 0) { throw "Doctor reported a failed check." }
}

# Discovery is read-only. Only this PowerShell process and its children receive
# the selected compiler and library paths. Never store versioned VC paths globally.
function Get-AppPath([string]$Name) {
    $app = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($app) { return $app.Source }
}

function Get-VSRoots {
    if ($env:VSINSTALLDIR) { $env:VSINSTALLDIR }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (Test-Path -LiteralPath $vswhere -PathType Leaf) {
        & $vswhere -products '*' -version '[17.0,)' -property installationPath -utf8
    }
    foreach ($parent in $env:ProgramFiles, ${env:ProgramFiles(x86)}) {
        Get-Item -Path (Join-Path $parent 'Microsoft Visual Studio/*/*') -ErrorAction SilentlyContinue |
            Where-Object { $_.PSIsContainer -and (Test-Path -LiteralPath (Join-Path $_.FullName 'Common7/Tools')) } |
            ForEach-Object { $_.FullName }
    }
}

function Find-LLVM([string[]]$VSRoots) {
    $dirs = @()
    if ($env:BLOOD_CC -and [IO.Path]::IsPathRooted($env:BLOOD_CC)) { $dirs += [IO.Path]::GetDirectoryName($env:BLOOD_CC) }
    foreach ($tool in @(Get-Command clang.exe,lld-link.exe -All -CommandType Application -ErrorAction SilentlyContinue)) {
        $dirs += [IO.Path]::GetDirectoryName($tool.Source)
    }
    $dirs += (Join-Path $env:ProgramFiles 'LLVM/bin')
    $dirs += (Join-Path $env:LOCALAPPDATA 'Programs/LLVM/bin')
    $dirs += (Join-Path $env:USERPROFILE 'scoop/apps/llvm/current/bin')
    foreach ($vs in $VSRoots) { $dirs += (Join-Path $vs 'VC/Tools/Llvm/x64/bin') }
    $cc = $null
    $ld = $null
    foreach ($dir in ($dirs | Where-Object { $_ } | Select-Object -Unique)) {
        $c = Join-Path $dir 'clang.exe'
        $l = Join-Path $dir 'lld-link.exe'
        if (!$cc -and (Test-Path -LiteralPath $c -PathType Leaf)) {
            try {
                $banner = (& $c --version 2>&1 | Out-String)
                if ($LASTEXITCODE -eq 0 -and $banner -match 'clang version (\d+)\.' -and [int]$Matches[1] -ge 16) { $cc = $c }
            } catch { Write-Warning "Could not start $c" }
        }
        if (!$ld -and (Test-Path -LiteralPath $l -PathType Leaf)) {
            try {
                $banner = (& $l --version 2>&1 | Out-String)
                if ($LASTEXITCODE -eq 0 -and $banner -match 'LLD\s+\d+') { $ld = $l }
            } catch { Write-Warning "Could not start $l" }
        }
        if ($cc -and $ld) { break }
    }
    return @{ Clang=$cc; Linker=$ld }
}

function Test-Set([string]$Dir, [string[]]$Files) {
    if (!$Dir) { return $false }
    foreach ($file in $Files) {
        if (!(Test-Path -LiteralPath (Join-Path $Dir $file) -PathType Leaf)) { return $false }
    }
    return $true
}
function Get-Versions([string]$Parent) {
    Get-ChildItem -LiteralPath $Parent -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+(\.\d+){1,3}$' } |
        Sort-Object { [version]$_.Name } -Descending | ForEach-Object { $_.FullName }
}
function Find-Libraries([string[]]$VSRoots, [string[]]$SdkRoots) {
    $vc = $null
    $sdk = $null
    $candidates = @()
    if ($env:VCToolsInstallDir) { $candidates += $env:VCToolsInstallDir }
    foreach ($vs in $VSRoots) { $candidates += @(Get-Versions (Join-Path $vs 'VC/Tools/MSVC')) }
    foreach ($dir in $candidates) {
        if (Test-Set (Join-Path $dir 'lib/x64') @('msvcrt.lib','vcruntime.lib','legacy_stdio_definitions.lib')) {
            $vc = $dir
            break
        }
    }
    foreach ($base in $SdkRoots) {
        if (!$base) { continue }
        foreach ($dir in @(Get-Versions (Join-Path $base 'Lib'))) {
            if (Test-Set $dir @('um/x64/kernel32.lib','ucrt/x64/ucrt.lib')) { $sdk = $dir; break }
        }
        if ($sdk) { break }
    }
    return @{ VC=$vc; SDK=$sdk }
}
function Get-Tools {
    $vs = @(Get-VSRoots | Where-Object { $_ } | Select-Object -Unique)
    $sdkRoots = @($env:WindowsSdkDir, (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10'))
    $kits = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -Name KitsRoot10 -ErrorAction SilentlyContinue
    if ($kits) { $sdkRoots += $kits.KitsRoot10 }
    $tools = (Find-LLVM $vs) + (Find-Libraries $vs $sdkRoots)
    $tools.VS = $vs
    $tools.Blood = Get-AppPath 'blood.exe'
    if (!$tools.Blood) {
        $exe = Join-Path $env:LOCALAPPDATA 'Programs/Blood/bin/blood.exe'
        if (Test-Path -LiteralPath $exe -PathType Leaf) { $tools.Blood = $exe }
    }
    $tools.Conflict = ''
    if ($tools.Blood) {
        try {
            $installed = Get-CompilerVersion $tools.Blood
            if ($installed -ne $version) {
                $tools.Conflict = "BD-1007  Found Blood $installed at $($tools.Blood). Select $version on PATH. Existing version left intact."
            }
        } catch { $tools.Conflict = "BD-1001  $($_.Exception.Message)" }
    }
    return $tools
}

function Merge-Paths([string[]]$First, [string]$Existing, [char]$Separator) {
    $items = @($First) + @($Existing.Split($Separator))
    return ($items | Where-Object { $_ } | Select-Object -Unique) -join $Separator
}

function Use-Tools($Tools) {
    $bins = @()
    $libs = @()
    foreach ($exe in $Tools.Blood,$Tools.Linker,$Tools.Clang) {
        if ($exe) { $bins += [IO.Path]::GetDirectoryName($exe) }
    }
    if ($Tools.Clang) { $env:BLOOD_CC = $Tools.Clang }
    if ($Tools.VC) {
        $env:VCToolsInstallDir = $Tools.VC.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
        $libs += (Join-Path $Tools.VC 'lib/x64')
        $bins += (Join-Path $Tools.VC 'bin/Hostx64/x64')
    }
    if ($Tools.SDK) {
        $base = Split-Path -Parent (Split-Path -Parent $Tools.SDK)
        $ver = Split-Path -Leaf $Tools.SDK
        $env:WindowsSdkDir = $base + [IO.Path]::DirectorySeparatorChar
        $env:WindowsSDKVersion = $ver + [IO.Path]::DirectorySeparatorChar
        $env:UniversalCRTSdkDir = $env:WindowsSdkDir
        $env:UCRTVersion = $ver
        $bins += (Join-Path $base "bin/$ver/x64")
        $libs += (Join-Path $Tools.SDK 'um/x64'),(Join-Path $Tools.SDK 'ucrt/x64')
    }
    if ($libs.Count) {
        $env:LIB = Merge-Paths $libs $env:LIB ';'
        $env:LIBPATH = Merge-Paths $libs $env:LIBPATH ';'
    }
    $env:Path = Merge-Paths $bins $env:Path ([IO.Path]::PathSeparator)
    $env:BLOOD_OFFLINE = '1'
    $env:BLOOD_TOOLCHAIN = 'local'
}

function Get-Missing($Tools) {
    if (!$Tools.Clang) { 'BD-1002  Clang 16 or newer (LLVM)' }
    if (!$Tools.Linker) { 'BD-1003  lld-link.exe (LLVM)' }
    if (!$Tools.VC) { 'BD-1004  MSVC x64 C++ tools and runtime libraries (including legacy_stdio_definitions.lib)' }
    if (!$Tools.SDK) { 'BD-1005  Windows 10 or 11 SDK with x64 UCRT and Windows import libraries' }
    if (!$Tools.Blood) { "BD-1001  Blood $version (per-user install and user PATH)" }
}

function Install-Blood {
    if ((Test-Path -LiteralPath $archive) -or (Test-Path -LiteralPath $installer)) {
        Assert-FileDigest $installer $installerHash
        Assert-FileDigest $manifest $manifestHash
        Assert-FileDigest $archive $archiveHash
        & $installer -Version $version -ArchivePath $archive -ChecksumsPath $manifest -ExpectedSha256 $archiveHash
    } else {
        $stage = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')))
        try {
            $path = Join-Path $stage.FullName 'install.ps1'
            Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/anomalyco/blood/v$version/tools/install/install.ps1" -OutFile $path
            Assert-FileDigest $path $installerHash
            & $path -Version $version -ExpectedSha256 $archiveHash
        } finally { Remove-Item -LiteralPath $stage.FullName -Recurse -Force }
    }
}
function Assert-Installed([int]$Code,[string]$Label) {
    if ($Code -in @(3010,1641)) { throw "$Label requires a restart. Restart Windows and select option 1 again." }
    if ($Code -ne 0) { throw "$Label installer stopped (exit $Code). Check the message above and retry option 1." }
}
function Install-Required($Tools) {
    $llvm = !$Tools.Clang -or !$Tools.Linker
    $cpp = !$Tools.VC -or !$Tools.SDK
    $vsSetup = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/setup.exe'
    $modify = $cpp -and $Tools.VS.Count -gt 0 -and (Test-Path -LiteralPath $vsSetup -PathType Leaf)
    if ($llvm -or ($cpp -and !$modify)) {
        $winget = Get-AppPath 'winget.exe'
        if (!$winget) { throw 'Windows App Installer (WinGet) is missing. Install or update App Installer in Microsoft Store, then select 1 again.' }
    }
    if ($llvm) {
        Write-Host 'Installing LLVM.LLVM for x64...'
        & $winget install --id LLVM.LLVM --exact --source winget --architecture x64
        Assert-Installed $LASTEXITCODE 'LLVM'
    }
    if ($cpp) {
        $components = @()
        if (!$Tools.VC) { $components += '--add Microsoft.VisualStudio.Component.VC.Tools.x86.x64' }
        if (!$Tools.SDK) { $components += '--add Microsoft.VisualStudio.Component.Windows11SDK.26100' }
        $flags = '--passive --norestart ' + ($components -join ' ')
        if ($modify) {
            $vsPath = $Tools.VS[0].TrimEnd('\')
            if ($vsPath.Contains('"') -or !(Test-Path -LiteralPath $vsPath -PathType Container)) { throw 'Invalid Visual Studio installation path.' }
            Write-Host "Adding missing components to $vsPath"
            $arguments = 'modify --installPath "' + $vsPath + '" ' + $flags
            $job = Start-Process -FilePath $vsSetup -WorkingDirectory $root -ArgumentList $arguments -Verb RunAs -Wait -PassThru
            Assert-Installed $job.ExitCode 'Visual Studio'
        } else {
            Write-Host 'Installing Microsoft Visual Studio 2022 Build Tools...'
            & $winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --source winget --override "--wait $flags"
            Assert-Installed $LASTEXITCODE 'Build Tools'
        }
    }
    if (!$Tools.Blood) { Install-Blood }
}

function Confirm-Repair($Tools) {
    $missing = @(Get-Missing $Tools)
    Write-Host 'Blood Doctor needs the following items to finish setup:' -ForegroundColor Yellow
    foreach ($item in $missing) { Write-Host "  - $item" }
    if (!$Tools.VC -or !$Tools.SDK) {
        if ($Tools.VS.Count) { Write-Host "Visual Studio target: $($Tools.VS[0])" }
        else { Write-Host 'This includes Visual Studio 2022 Build Tools.' }
    }
    if (!$Tools.Clang -or !$Tools.Linker) { Write-Host 'LLVM will be requested once through WinGet.' }
    if (!$Tools.Blood) {
        if (Test-Path -LiteralPath $archive) { Write-Host 'Blood source: bundled archive. Per-user install.' }
        else { Write-Host 'Blood source: pinned upstream download. Per-user install.' }
    }
    if (!$Tools.Clang -or !$Tools.Linker -or !$Tools.VC -or !$Tools.SDK) {
        Write-Host 'System components require internet and may ask for administrator approval.'
    } else { Write-Host 'No system packages or administrator rights required.' }
    if ($CI) {
        if ($missing.Count -eq 1 -and !$Tools.Blood) { return $true }
        throw 'CI will not install system packages. Supply the listed prerequisites in the runner image.'
    }
    $answer = Read-Host 'Would you like to install them now? [Y/N]'
    return $answer -in @('Y','yes')
}

# Test an isolated package before running every unit test. This exercises the
# compiler and linker even when the diagnostic binary has not been built yet.
function Test-NativeLink([string]$Compiler) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('blood-doctor-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)
    try {
        $utf8 = [Text.UTF8Encoding]::new($false)
        [IO.File]::WriteAllText((Join-Path $dir 'package.blood'), 'Package { name: "doctor_probe", version: "0.1.0", entry: "doctor_probe.main" }' + [Environment]::NewLine, $utf8)
        [IO.File]::WriteAllText((Join-Path $dir 'main.blood'), "namespace doctor_probe`npub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } { std.sys.Stdio.write_out(`"doctor-ok`")? }`n", $utf8)
        Push-Location -LiteralPath $dir
        try {
            $exe = Join-Path $dir 'probe.exe'
            $previous = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $log = (& $Compiler build --offline -o $exe 2>&1 | Out-String)
                $rc = $LASTEXITCODE
            } finally { $ErrorActionPreference = $previous }
            if ($rc -ne 0 -or !(Test-Path -LiteralPath $exe -PathType Leaf)) {
                return "Native link failed. $log"
            }
            $actual = & $exe
            if ($LASTEXITCODE -ne 0 -or "$actual" -ne 'doctor-ok') { return 'The native program did not return doctor-ok.' }
            return ''
        } finally { Pop-Location }
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force }
}
function Build-Doctor([string]$Compiler) {
    Write-Host 'Running the Blood checks and unit tests...'
    & $Compiler check
    if ($LASTEXITCODE -ne 0) { throw 'Blood check failed. Review the compiler output above.' }
    & $Compiler test
    if ($LASTEXITCODE -ne 0) { throw 'A Blood test did not pass. See the test result above.' }
    $out = Join-Path $root 'out'
    [void][IO.Directory]::CreateDirectory($out)
    $exe = Join-Path $out 'blood-doctor.exe'
    & $Compiler build --offline -o $exe
    if ($LASTEXITCODE -ne 0) { throw 'The Doctor build failed. See the compiler output above.' }
    & $exe check --smoke
    if ($LASTEXITCODE -ne 0) { throw 'Doctor built successfully but its diagnostic check failed.' }
    Write-Host "Ready. Blood $version and Blood Doctor are working." -ForegroundColor Green
    Write-Host "Doctor: $exe"
}

# Store artwork as ASCII so Windows PowerShell 5.1 can read the same source
# regardless of the system code page. Render blocks only on an interactive host.
function Get-MenuLayout {
    $cols = 80
    $rows = 25
    $style = 'Plain'
    $interactive = $false
    try {
        $size = $Host.UI.RawUI.WindowSize
        if ($size.Width -gt 0) { $cols = $size.Width }
        if ($size.Height -gt 0) { $rows = $size.Height }
        $interactive = $Host.Name -eq 'ConsoleHost' -and ![Console]::IsOutputRedirected -and ![Console]::IsInputRedirected
        if ($interactive -and !$env:NO_COLOR -and $env:TERM -ne 'dumb') {
            $style = 'Console'
            if ($Host.UI.PSObject.Properties['SupportsVirtualTerminal'] -and $Host.UI.SupportsVirtualTerminal) {
                $style = 'Color'
            }
        }
    } catch { $style = 'Plain' }
    return @{ Columns=$cols; Rows=$rows; Style=$style; Interactive=$interactive }
}

# The first value is an RGB foreground, the second its classic console equivalent.
$menuPalette = @{
    Label  = @('239;241;248','White')
    Text   = @('214;219;230','Gray')
    Muted  = @('156;166;187','Gray')
    Rule   = @('65;70;84','DarkGray')
    Accent = @('255;83;99','Red')
    Key    = @('255;134;142','Red')
    Good   = @('75;222;166','Green')
    Warn   = @('255;199;105','Yellow')
    Red1   = @('255;115;124','Red')
    Red2   = @('255;88;102','Red')
    Red3   = @('251;61;82','Red')
    Red4   = @('232;42;70','Red')
    Red5   = @('211;31;60','DarkRed')
}

# Each row contains alternating color names and text. Paint only our own
# characters. Reset attributes after every line and leave the user's theme alone.
function Write-MenuRow($Layout, [object[]]$Parts = @()) {
    $margin = $Layout.Margin
    $width = $Layout.Width
    $used = 0
    $esc = [char]27
    $bg = "$esc[48;2;17;19;26m"
    if ($Layout.Style -eq 'Color') {
        $line = $margin + $bg + '  '
    } else { Write-Host ($margin + '  ') -NoNewline }
    for ($i = 0; $i -lt $Parts.Count; $i += 2) {
        $tone = $Parts[$i]
        $value = [string]$Parts[$i + 1]
        $used += $value.Length
        $ink = $menuPalette[$tone]
        switch ($Layout.Style) {
            'Color' {
                if ($tone -eq 'Key') { $line += "$esc[48;2;71;31;43m" }
                $line += "$esc[38;2;$($ink[0])m$value"
                if ($tone -eq 'Key') { $line += $bg }
            }
            'Console' { Write-Host $value -ForegroundColor $ink[1] -NoNewline }
            default { Write-Host $value -NoNewline }
        }
    }
    if ($Layout.Style -eq 'Color') {
        Write-Host ($line + (' ' * [Math]::Max(0, $width - $used + 2)) + "$esc[0m")
    } else { Write-Host '' }
}

function Write-FoundryLogo($Layout) {
    if ($Layout.Style -eq 'Plain' -or $Layout.Width -lt 72 -or $Layout.Rows -lt 23) {
        Write-MenuRow $Layout @('Accent','BLOOD','Label','FOUNDRY')
        return
    }
    # Five rows of full, upper and lower cells. Omit the drop in 80-column windows.
    $art = @(
        '   _#_   |####_ #     _###_ _###_ ####_|##### _###_ #   # #_  # ####_ ####_ #   #'
        ' _##^##_ |#  _^ #     #   # #   # #   #|#     #   # #   # #^_ # #   # #   # ^_ _^'
        '##^^ ^^##|#^^^_ #     #   # #   # #   #|####  #   # #   # # # # #   # ####^  ^#^ '
        '#### ####|#___# #____ #___# #___# #___#|#     #___# #___# #  ## #___# # ^_    #  '
        ' ^#####^ |^^^^  ^^^^^  ^^^   ^^^  ^^^^ |^      ^^^   ^^^  ^   ^ ^^^^  ^   ^   ^  '
    )
    for ($i = 0; $i -lt $art.Count; $i++) {
        $parts = $art[$i].Replace([char]'#',[char]0x2588).Replace([char]'^',[char]0x2580).Replace([char]'_',[char]0x2584).Split('|')
        $mark = if ($Layout.Width -ge 84) { $parts[0] + '   ' } else { '' }
        $pad = ' ' * [Math]::Floor(($Layout.Width - $mark.Length - 72) / 2)
        Write-MenuRow $Layout @(('Red' + ($i + 1)), ($pad + $mark + $parts[1]), 'Label', ('  ' + $parts[2]))
    }
}

function Show-DoctorPanel($Layout, $Tools, [string]$ScanError = '') {
    # Leave a free column at the right edge to avoid auto-wrap in conhost.
    $width = [Math]::Min(84, [Math]::Max(1, $Layout.Columns - 5))
    $Layout.Width = $width
    $Layout.Margin = ' ' * [Math]::Max(0, [Math]::Floor(($Layout.Columns - $width - 5) / 2))
    $roomy = $Layout.Rows -ge 29 -and $width -ge 62
    $plain = $Layout.Style -eq 'Plain'
    $bar = if ($plain) { '-' } else { [string][char]0x2500 }
    $rule = @('Accent', ($bar * [Math]::Min(5,$width)), 'Rule', ($bar * [Math]::Max(0, $width - 5)))
    $title = 'BLOOD DOCTOR'
    $tag = "  v$doctorVersion"
    $platform = "Windows x64  /  Blood $version"
    $gap = $width - $title.Length - $tag.Length - $platform.Length
    if ($roomy) { Write-MenuRow $Layout }
    Write-FoundryLogo $Layout
    if ($Layout.Rows -ge 23) { Write-MenuRow $Layout }
    if ($gap -ge 2) {
        Write-MenuRow $Layout @('Label',$title,'Accent',$tag,'Muted',((' ' * $gap) + $platform))
    } else {
        Write-MenuRow $Layout @('Label',$title,'Accent',$tag)
        Write-MenuRow $Layout @('Muted',$platform)
    }
    Write-MenuRow $Layout $rule
    if ($roomy) { Write-MenuRow $Layout }
    if ($ScanError) {
        Write-MenuRow $Layout @('Warn','Scan failed. Choose 2 for details.')
    } else {
        $labels = @('Blood','Clang','lld-link','MSVC','Windows SDK')
        $found = @(($Tools.Blood -and !$Tools.Conflict), $Tools.Clang, $Tools.Linker, $Tools.VC, $Tools.SDK)
        $count = @($found | Where-Object { $_ }).Count
        $state = if ($count -eq 5) { 'Good' } else { 'Warn' }
        $summary = "$count/5 detected"
        Write-MenuRow $Layout @('Muted', 'TOOLCHAIN'.PadRight([Math]::Max(9,$width - $summary.Length)), $state, $summary)
        if ($width -lt 56) { $labels = @('Blood','Clang','LLD','MSVC','SDK') }
        $min = ($labels -join '').Length + 10
        $space = [Math]::Max(1,[Math]::Floor(($width - $min) / 4))
        $line = @()
        for ($i = 0; $i -lt 5; $i++) {
            if ($i -gt 0) { $line += @('Text',(' ' * $space)) }
            if ($found[$i]) {
                $icon = if ($plain) { '+' } else { [string][char]0x25CF }
                $line += @('Good', "$icon ", 'Text', $labels[$i])
            } else { $line += @('Warn', ('! ' + $labels[$i])) }
        }
        if ($width -ge 34) { Write-MenuRow $Layout $line }
        if ($Tools.Conflict) {
            Write-MenuRow $Layout @('Warn','Check the Blood version with 6.')
        } elseif ($count -lt 5) {
            Write-MenuRow $Layout @('Warn','Choose 1 to review missing tools.')
        }
    }
    Write-MenuRow $Layout
    $items = @('Install or repair Blood','Check tools and paths','Compile and run a test','Test and rebuild Doctor',
               'Save full JSON report','Show versions and paths','Open project folder','Open developer shell')
    if ($width -ge 60) {
        $col = [int][Math]::Floor(($width + 2) / 2)
        Write-MenuRow $Layout @('Accent','SETUP & TESTS'.PadRight($col),'Accent','WORKSPACE')
        if ($roomy) { Write-MenuRow $Layout }
        for ($i = 0; $i -lt 4; $i++) {
            if ($roomy -and $i -gt 0) { Write-MenuRow $Layout }
            Write-MenuRow $Layout @('Key',('[' + ($i+1) + ']'),'Label',('  ' + $items[$i]).PadRight($col - 3),
                                    'Key',('[' + ($i+5) + ']'),'Label',('  ' + $items[$i+4]))
        }
    } else {
        for ($i = 0; $i -lt 8; $i++) {
            Write-MenuRow $Layout @('Key',('[' + ($i+1) + ']'),'Text',('  ' + $items[$i]))
        }
    }
    Write-MenuRow $Layout
    Write-MenuRow $Layout $rule
    $hint = if ($width -ge 48) { 'Pick a number and press Enter' } else { '0-8 + Enter' }
    Write-MenuRow $Layout @('Key','[0]','Text','  Exit','Muted',$hint.PadLeft([Math]::Max(0,$width - 9)))
    if ($roomy) { Write-MenuRow $Layout }
}

function Open-DeveloperShell {
    # Keep the caller's network and version preferences while using the selected paths.
    $env:BLOOD_OFFLINE = $originalOffline
    $env:BLOOD_TOOLCHAIN = $originalToolchain
    Write-Host "Blood $version developer shell. Type exit to return." -ForegroundColor Cyan
    Write-Host 'Try blood --version, blood check or blood test.'
    & (Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe') -NoLogo -NoProfile
}

function Get-LinkAdvice([string]$Log) {
    if ($Log -match 'legacy_stdio_definitions\.lib|msvcrt\.lib|vcruntime\.lib') {
        return 'BD-1004  MSVC x64 runtime link failed. Check the selected VC toolset and LIB paths.'
    }
    if ($Log -match 'kernel32\.lib|ucrt\.lib') {
        return 'BD-1005  Windows SDK link failed. Check the matching x64 UM and UCRT libraries.'
    }
    if ($Log -match 'lld-link') { return 'BD-1003  Check lld-link.exe with option 6.' }
    if ($Log -match 'clang') { return 'BD-1002  Check Clang 16+ and BLOOD_CC with option 6.' }
    return 'BD-1010  The native test failed. Check the compiler output below.'
}

function Start-Doctor([string]$Mode = $Action) {
    if ($VerifyOnly) {
        Assert-FileDigest $installer $installerHash
        Assert-FileDigest $manifest $manifestHash
        Assert-FileDigest $archive $archiveHash
        Assert-FileDigest $portable $doctorHash
        Write-Host 'All four file checks passed.'
        return
    }
    if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw 'Run in 64-bit PowerShell on x64 Windows 10 or 11.' }
    if ($Mode -eq 'Menu') { Show-Menu; return }
    $tools = Get-Tools
    if ($Mode -in @('Report','Versions')) {
        Use-Tools $tools
        Invoke-DoctorAction $Mode
        return
    }
    $repaired = $false
    while ($true) {
        if ($tools.Conflict) { throw $tools.Conflict }
        $missing = @(Get-Missing $tools)
        if ($missing.Count) {
            if ($repaired) { throw ('Still missing after installation: ' + ($missing -join ', ') + '. Check the installer output and any pending restart. No further installs attempted.') }
            if (!(Confirm-Repair $tools)) { Write-Host 'Cancelled. No packages were installed.'; return }
            Install-Required $tools
            $repaired = $true
            Write-Host 'Checking the installed tools again...'
            $tools = Get-Tools
            continue
        }
        Use-Tools $tools
        if ($Mode -eq 'Check' -and !$repaired -and ((Test-Path -LiteralPath $portable) -or (Test-Path -LiteralPath (Join-Path $root 'out/blood-doctor.exe')))) {
            Invoke-DoctorAction 'Check'
            return
        }
        Write-Host "Blood $version  $($tools.Blood)"
        Write-Host "MSVC x64       $($tools.VC)"
        Write-Host "Windows SDK    $($tools.SDK)"
        Write-Host 'Checking native compilation and linking...'
        $failure = Test-NativeLink $tools.Blood
        if (!$failure) { break }
        $tools = Get-Tools
        if (!$repaired -and @(Get-Missing $tools).Count) { Write-Warning $failure; continue }
        $advice = Get-LinkAdvice $failure
        if ($advice -match 'BD-100[45]') {
            Write-Warning "The x64 library files exist. Selected LIB: $env:LIB"
        }
        throw ($advice + [Environment]::NewLine + $failure)
    }
    Write-Host '[PASS] Native build and execution' -ForegroundColor Green
    if ($Mode -in @('Install','Build') -or $repaired -or
        (!(Test-Path -LiteralPath $portable) -and !(Test-Path -LiteralPath (Join-Path $root 'out/blood-doctor.exe')))) {
        Build-Doctor $tools.Blood
    }
    if ($Mode -eq 'Shell') { Open-DeveloperShell }
}

function Show-Menu {
    $actions = @('Exit','Install','Check','Smoke','Build','Report','Versions','Folder','Shell')
    while ($true) {
        $layout = Get-MenuLayout
        if ($layout.Interactive) { try { Clear-Host } catch { Write-Host '' } }
        $tools = $null
        $scanError = ''
        try { $tools = Get-Tools } catch { $scanError = $_.Exception.Message }
        Show-DoctorPanel $layout $tools $scanError
        if ($scanError) { Write-Warning $scanError }
        if ($tools -and $tools.Conflict) { Write-Warning $tools.Conflict }
        do {
            $key = Read-Host ($layout.Margin + '  > Select [0-8]')
            if ($null -eq $key -or $key -eq '0') { return }
            if ($key -notmatch '^[1-8]$') { Write-Host 'Choose 0 through 8.' -ForegroundColor Yellow }
        } until ($key -match '^[1-8]$')
        Write-Host ''
        Write-Host ('  BLOODFOUNDRY  /  ' + $actions[[int]$key].ToUpperInvariant()) -ForegroundColor Red
        try {
            if ($key -eq '7') { & (Join-Path $env:SystemRoot 'explorer.exe') $root }
            else { Start-Doctor $actions[[int]$key] }
        } catch { Write-Host ("[STOP] " + $_.Exception.Message) -ForegroundColor Red }
        if ($layout.Interactive) { [void](Read-Host '  Press Enter to return to Blood Doctor') }
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }
Push-Location -LiteralPath $root
try { Start-Doctor }
catch { Write-Host ("[STOP] " + $_.Exception.Message) -ForegroundColor Red; exit 1 }
finally { Pop-Location }
