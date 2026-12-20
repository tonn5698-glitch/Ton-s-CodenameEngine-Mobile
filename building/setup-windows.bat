@echo off
setlocal
cd /d "%~dp0.."
if not exist ".haxelib" mkdir ".haxelib"
set "HAXELIB_PATH=%CD%\.haxelib"
if not "%GITHUB_ENV%"=="" echo HAXELIB_PATH=%CD%\.haxelib>>"%GITHUB_ENV%"
haxe -cp commandline -D analyzer-optimize --run Main setup %*
if errorlevel 1 exit /b %errorlevel%
exit /b 0
