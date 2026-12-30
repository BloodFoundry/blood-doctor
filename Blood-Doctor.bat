@echo off
setlocal EnableExtensions DisableDelayedExpansion
title BloodFoundry - Blood Doctor 0.3.1
set "BD_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%~dp0Setup.ps1" goto incomplete
if not exist "%BD_PS%" goto incomplete
set "BD_ROOT=%~dp0."
set "BD_ACTION=Menu"
rem Check only the scripts needed for this session.
"%BD_PS%" -NoLogo -NoProfile -Command ^
  "$ErrorActionPreference = 'Stop';" ^
  "try {" ^
  "    $policy = Get-ExecutionPolicy;" ^
  "    $configured = @(Get-ExecutionPolicy -List | Where-Object { $_.ExecutionPolicy -ne 'Undefined' });" ^
  "    if (($policy -eq 'Restricted' -and $configured.Count) -or $policy -eq 'AllSigned') {" ^
  "        Write-Host ('[STOP] Your PowerShell policy is ' + $policy + '. This release contains unsigned scripts.');" ^
  "        Write-Host 'Please use an approved signed copy or contact the administrator. No settings have been changed.';" ^
  "        exit 1;" ^
  "    };" ^
  "    $root = $env:BD_ROOT;" ^
  "    $files = @('Setup.ps1');" ^
  "    $installer = Join-Path $root 'offline/install.ps1';" ^
  "    if ($env:BD_ACTION -notin 'Versions','Report' -and (Test-Path -LiteralPath $installer -PathType Leaf) -and !(Get-Command blood.exe -CommandType Application -ErrorAction SilentlyContinue) -and !(Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Programs/Blood/bin/blood.exe') -PathType Leaf)) {" ^
  "        $files += 'offline/install.ps1';" ^
  "    };" ^
  "    $known = @{'Setup.ps1' = @('3562de933da07618c945d54844aa44a122d7dc71b8f0ced351233fd927c3af52','e08004bd1e7ed43dea36a089f434b57105117e9eabc1d0ab14bed70e5fd1a512'); 'offline/install.ps1' = @('f61a2ef0cac6a53b01fede3aec66e14a67085d99371b6b1c7f7e8d3a12a784af')};" ^
  "    $marked = @();" ^
  "    foreach ($name in $files) {" ^
  "        $path = Join-Path $root $name;" ^
  "        $item = Get-Item -LiteralPath $path -Force;" ^
  "        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw ('Expected a regular file: ' + $path) };" ^
  "        $zone = Get-Content -LiteralPath $path -Stream Zone.Identifier -ErrorAction SilentlyContinue;" ^
  "        if ($zone -match '\A\s*ZoneId\s*=\s*[34]\s*$') {" ^
  "            $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash;" ^
  "            if ($hash -notin $known[$name]) { throw ('Downloaded script differs from the 0.3.1 release: ' + $path + '. Extract a fresh verified copy.') };" ^
  "            $marked += $name;" ^
  "        };" ^
  "    };" ^
  "    if ($marked.Count) {" ^
  "        Write-Host '  BLOODFOUNDRY' -ForegroundColor Red -NoNewline;" ^
  "        Write-Host '   /   BLOOD DOCTOR  0.3.1' -ForegroundColor White;" ^
  "        Write-Host '';" ^
  "        Write-Host 'Windows marked these scripts as downloaded. Their SHA-256 checksums match Blood Doctor 0.3.1.' -ForegroundColor Yellow;" ^
  "        foreach ($name in $marked) { Write-Host ('  ' + (Join-Path $root $name)) };" ^
  "        Write-Host 'These scripts are unsigned. Review the listed files and their source before approving.';" ^
  "        $answer = Read-Host 'Do you trust and want to unblock only the listed scripts? [Y/N]';" ^
  "        if ($answer -notin @('Y','Yes')) { Write-Host 'Cancelled. No files were unblocked.'; exit 2 };" ^
  "        foreach ($name in $marked) {" ^
  "            $path = Join-Path $root $name;" ^
  "            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -notin $known[$name]) { throw 'Script changed during review. Stopping.' };" ^
  "            Unblock-File -LiteralPath $path -ErrorAction Stop;" ^
  "        };" ^
  "    };" ^
  "    exit 0;" ^
  "} catch { Write-Host ('[STOP] ' + $_.Exception.Message) -ForegroundColor Red; exit 1 };"
if errorlevel 1 goto done
"%BD_PS%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0Setup.ps1" -Action Menu
:done
set "BD_RC=%errorlevel%"
if not "%BD_RC%"=="0" pause
exit /b %BD_RC%
:incomplete
echo Extract the full Windows ZIP first. Windows PowerShell 5.1 and Setup.ps1 are required.
pause
exit /b 1
