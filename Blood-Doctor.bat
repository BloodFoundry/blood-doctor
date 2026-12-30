@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Blood Doctor 0.2.0 - BloodFoundry
set "BD_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%~dp0Setup.ps1" goto incomplete
if not exist "%BD_PS%" goto incomplete
:menu
cls
echo(
echo   BLOODFOUNDRY    /    BLOOD DOCTOR  0.2.0
echo   -------------------------------------------------
echo   Windows x64                         Blood 0.0.28
echo(
echo    [1]  Install or repair Blood and build Doctor
echo    [2]  Check the toolchain
echo    [3]  Compile and run a test program
echo    [4]  Run unit tests and rebuild Blood Doctor
echo    [5]  Save a diagnostic report as JSON
echo    [6]  Show versions and paths
echo    [7]  Open the project folder
echo    [0]  Exit
echo(
"%SystemRoot%\System32\choice.exe" /C 12345670 /N /M "  Select a number [0-7]  "
set "key=%errorlevel%"
set "mode="
if "%key%"=="8" exit /b 0
if "%key%"=="7" goto folder
if "%key%"=="1" set "mode=Install"
if "%key%"=="2" set "mode=Check"
if "%key%"=="3" set "mode=Smoke"
if "%key%"=="4" set "mode=Build"
if "%key%"=="5" set "mode=Report"
if "%key%"=="6" set "mode=Versions"
if not defined mode exit /b 1
echo(
"%BD_PS%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0Setup.ps1" -Action %mode%
echo(
echo   Press a key to return to the menu.
pause >nul
goto menu
:folder
start "" "%SystemRoot%\explorer.exe" "%~dp0."
goto menu
:incomplete
echo Extract the full Windows ZIP first. Windows PowerShell 5.1 and Setup.ps1 are required.
pause
exit /b 1
