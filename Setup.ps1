#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Install','Check','Smoke','Build','Report','Versions')]
    [string]$Action = 'Install',
    [switch]$VerifyOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$offline = Join-Path $root 'offline'
$version = '0.0.28'
$archiveName = "blood-$version-windows-x86_64.zip"
$archiveHash = '096ab95093b94792736121437f43f5eed7a240d14030196c126db79dd1f6aa0b'
$installerHash = 'f61a2ef0cac6a53b01fede3aec66e14a67085d99371b6b1c7f7e8d3a12a784af'
$manifestHash = '4aeba791cf32f29ca111e3b9774d04d0cbb91a7f79244fd4e271384c8a890150'
$doctorHash = 'd1b817aab02a3c2b6ea4b373e11f9dae75ee198f6bfa1cf88fbdfa388646e51b'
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
        $raw = & $doctor check --json
        $code = $LASTEXITCODE
        $report = $raw | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $report -or !$report.checks -or $code -notin @(0,1)) { throw 'Could not produce valid diagnostic JSON.' }
        $dir = Join-Path $root 'reports'
        [void][IO.Directory]::CreateDirectory($dir)
        $path = Join-Path $dir ("doctor-{0}.report.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
        [IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
        Write-Host "Saved $path"
        Write-Host "$($report.failed) failed, $($report.warnings) warnings. Review paths before sharing."
        return
    }
    if ($Mode -eq 'Smoke') { & $doctor check --smoke } else { & $doctor check }
    if ($LASTEXITCODE -ne 0) { exit 1 }
}

if ($VerifyOnly -or ($Action -eq 'Install' -and (Test-Path -LiteralPath $offline))) {
    Write-Host 'Checking the Blood release, installer and Blood Doctor preview...'
    Assert-FileDigest $installer $installerHash
    Assert-FileDigest $manifest $manifestHash
    Assert-FileDigest $archive $archiveHash
    Assert-FileDigest $portable $doctorHash
    if ($VerifyOnly) { Write-Host 'All four file checks passed.'; return }
}
if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'Run Setup from 64-bit PowerShell on x64 Windows 10 or 11.'
}
$bin = Join-Path $env:LOCALAPPDATA 'Programs\Blood\bin'
$compiler = Join-Path $bin 'blood.exe'
$prior = Get-Command blood.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($Action -in @('Check','Smoke','Report','Versions')) {
    if (!$prior -and (Test-Path -LiteralPath $compiler -PathType Leaf)) { $env:Path = "$bin;$env:Path" }
    $env:BLOOD_OFFLINE = '1'
    $env:BLOOD_TOOLCHAIN = 'local'
    Push-Location -LiteralPath $root
    try { Invoke-DoctorAction $Action } finally { Pop-Location }
    return
}
if ($prior -and $prior.Source -ne $compiler) {
    if ((Get-CompilerVersion $prior.Source) -ne $version) {
        throw "Another Blood version is active at $($prior.Source). Leaving it unchanged. Select Blood $version before rebuilding."
    }
    $compiler = $prior.Source
    $bin = Split-Path -Parent $compiler
}
if (Test-Path -LiteralPath $compiler -PathType Leaf) {
    if ((Get-CompilerVersion $compiler) -ne $version) {
        throw "Existing Blood version at $compiler left unchanged. This project pins $version."
    }
    Write-Host "Reusing $compiler"
} else {
    if ($Action -eq 'Build') { throw 'No Blood compiler found. Select option 1 to install it.' }
    Write-Host "Installing Blood $version for this Windows account and adding its bin folder to the user PATH."
    if (Test-Path -LiteralPath $offline) {
        & $installer -Version $version -ArchivePath $archive -ChecksumsPath $manifest -ExpectedSha256 $archiveHash
    } else {
        # Source-only checkout. Use the same pinned upstream installer and archive.
        $scratch = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')))
        try {
            $installer = Join-Path $scratch.FullName 'install.ps1'
            Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/anomalyco/blood/v$version/tools/install/install.ps1" -OutFile $installer
            Assert-FileDigest $installer $installerHash
            & $installer -Version $version -ExpectedSha256 $archiveHash
        } finally {
            Remove-Item -LiteralPath $scratch.FullName -Recurse -Force
        }
    }
}
if ((Get-CompilerVersion $compiler) -ne $version) { throw "Expected Blood $version." }
Write-Host "Verified Blood $version at $compiler"
$env:Path = "$bin;$env:Path"
$env:BLOOD_OFFLINE = '1'
$env:BLOOD_TOOLCHAIN = 'local'
Push-Location -LiteralPath $root
try {
    if ($Action -eq 'Install' -and (Test-Path -LiteralPath $portable)) {
        Write-Host 'Initial toolchain check'
        & $portable check
        if ($LASTEXITCODE -ne 0) { Write-Warning 'The preview reported a problem. Attempting a native build for confirmation.' }
    }
    Write-Host 'Checking and building Blood Doctor from source...'
    & $compiler check
    if ($LASTEXITCODE -ne 0) { throw 'Blood check failed.' }
    & $compiler test
    if ($LASTEXITCODE -ne 0) { throw 'Blood tests failed. Check LLVM, MSVC x64 and the Windows SDK.' }
    $out = Join-Path $root 'out'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $doctor = Join-Path $out 'blood-doctor.exe'
    & $compiler build --offline -o $doctor
    if ($LASTEXITCODE -ne 0) { throw 'Build failed. Check LLVM, MSVC x64 and the Windows SDK.' }
    & $doctor check --smoke
    if ($LASTEXITCODE -ne 0) { throw 'The local build succeeded but diagnostics failed.' }
    Write-Host "Ready. Run $doctor check --json"
    Write-Host 'Open a new terminal for user PATH changes to take effect.'
} finally {
    Pop-Location
}
