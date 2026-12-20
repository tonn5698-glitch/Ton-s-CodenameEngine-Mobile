@echo off
setlocal
cd /d "%~dp0.."
if not exist ".haxelib" mkdir ".haxelib"
set "HAXELIB_PATH=%CD%\.haxelib"
if not "%GITHUB_ENV%"=="" echo HAXELIB_PATH=%CD%\.haxelib>>"%GITHUB_ENV%"
if "%ANDROID_HOME%"=="" if not "%ANDROID_SDK_ROOT%"=="" set "ANDROID_HOME=%ANDROID_SDK_ROOT%"
if "%ANDROID_HOME%"=="" (
  echo ANDROID_HOME or ANDROID_SDK_ROOT must point to the Android SDK.
  exit /b 1
)
if "%ANDROID_NDK_ROOT%"=="" if not "%ANDROID_NDK_HOME%"=="" set "ANDROID_NDK_ROOT=%ANDROID_NDK_HOME%"
if "%JAVA_HOME%"=="" (
  echo JAVA_HOME must point to JDK 17.
  exit /b 1
)
haxe -cp commandline -D analyzer-optimize --run Main setup -si --no-vscheck --lib=building/libs-mobile.xml
if errorlevel 1 exit /b %errorlevel%
haxelib run lime config ANDROID_SDK "%ANDROID_HOME%"
if errorlevel 1 exit /b %errorlevel%
haxelib run lime config ANDROID_NDK_ROOT "%ANDROID_NDK_ROOT%"
if errorlevel 1 exit /b %errorlevel%
haxelib run lime config JAVA_HOME "%JAVA_HOME%"
if errorlevel 1 exit /b %errorlevel%
haxelib run lime config ANDROID_SETUP true
if errorlevel 1 exit /b %errorlevel%
echo Android dependencies installed.
