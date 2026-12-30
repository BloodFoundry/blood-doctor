@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Blood Doctor - BloodFoundry
set "BD_LAUNCHER=%~f0"
set "BD_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "BD_PROJECT=%LOCALAPPDATA%\BloodFoundry\blood-doctor-0.1.0"
if exist "%~dp0blood-doctor\Setup.ps1" set "BD_PROJECT=%~dp0blood-doctor"
if exist "%~dp0Setup.ps1" set "BD_PROJECT=%~dp0."
if not exist "%BD_PS%" goto noPowerShell
:menu
set "BD_ACTION="
cls
echo(
echo(   BLOODFOUNDRY    /    BLOOD DOCTOR  0.1.0
echo(   -----------------------------------------------
echo(   Windows x64                       Blood 0.0.28
echo(
echo(    [1]  Install Blood and build Blood Doctor
echo(    [2]  Check the toolchain
echo(    [3]  Compile and run a test program
echo(    [4]  Run unit tests and rebuild Blood Doctor
echo(    [5]  Save a diagnostic report as JSON
echo(    [6]  Show versions and paths
echo(    [7]  Open the project folder
echo(
echo(    [0]  Exit
echo(
"%SystemRoot%\System32\choice.exe" /C 12345670 /N /M "   Select a number [0-7]  "
set "BD_KEY=%errorlevel%"
echo(
if "%BD_KEY%"=="8" exit /b 0
if "%BD_KEY%"=="1" goto install
if "%BD_KEY%"=="2" set "BD_ACTION=Check"
if "%BD_KEY%"=="3" set "BD_ACTION=Smoke"
if "%BD_KEY%"=="4" set "BD_ACTION=Build"
if "%BD_KEY%"=="5" set "BD_ACTION=Report"
if "%BD_KEY%"=="6" set "BD_ACTION=Versions"
if "%BD_KEY%"=="7" goto folder
if not defined BD_ACTION exit /b 1
goto run

:install
echo(   Installs Blood for this user, updates the user PATH if needed,
echo(   and builds the CLI. A source-only copy needs internet access.
echo(
"%SystemRoot%\System32\choice.exe" /C YN /N /M "   Continue? [Y/N]  "
if not "%errorlevel%"=="1" goto menu
set "BD_ACTION=Install"
if exist "%BD_PROJECT%\Setup.ps1" goto run
rem STANDALONE-EXTRACT
goto missing

:folder
if not exist "%BD_PROJECT%\Setup.ps1" goto missing
start "" "%SystemRoot%\explorer.exe" "%BD_PROJECT%"
goto menu

:run
if not exist "%BD_PROJECT%\Setup.ps1" goto missing
"%BD_PS%" -NoProfile -NoLogo -ExecutionPolicy RemoteSigned -File "%BD_PROJECT%\Setup.ps1" -Action %BD_ACTION%
if errorlevel 1 echo(   Review the messages above before continuing.
goto done

:missing
echo(   Project files not found. Extract the full kit or use option 1
echo(   in the standalone Blood Doctor launcher.
goto done

:done
set "BD_ACTION="
echo(
echo(   Press a key to return to the menu.
pause >nul
goto menu

:noPowerShell
echo(   Windows PowerShell 5.1 is required.
pause
exit /b 1
