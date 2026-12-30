@echo off
setlocal
pushd "%~dp0" || exit /b 1
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File ".\Setup.ps1"
set "result=%ERRORLEVEL%"
popd
if not "%result%"=="0" echo Setup or diagnostics need attention. See messages above.
pause
exit /b %result%
