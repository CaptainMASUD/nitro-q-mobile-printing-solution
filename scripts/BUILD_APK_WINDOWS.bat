@echo off
setlocal
cd /d "%~dp0.."
echo Checking Flutter toolchain...
where flutter >nul 2>nul
if errorlevel 1 (
  echo ERROR: Flutter is not installed or not on PATH.
  echo Install Flutter and Android Studio first.
  exit /b 1
)
flutter doctor
if errorlevel 1 exit /b 1

echo.
echo Completing Flutter Android scaffolding if needed...
flutter create --platforms=android --project-name universal_print .
if errorlevel 1 exit /b 1

echo.
echo Fetching dependencies...
flutter pub get
if errorlevel 1 exit /b 1

echo.
echo Running checks...
flutter analyze
if errorlevel 1 exit /b 1
flutter test
if errorlevel 1 exit /b 1

echo.
echo Building APK...
flutter build apk --release
if errorlevel 1 exit /b 1

echo.
echo SUCCESS: build\app\outputs\flutter-apk\app-release.apk
echo NOTE: this build is development-signed. Configure a release keystore for production.
pause
