@echo off
REM ----------------------------------------------------------------------
REM UralCash - single unified release build (Phase E)
REM
REM After the runtime business-profile migration (Phases A-D), the project
REM no longer needs per-flavor binaries. The active profile + feature
REM overrides are chosen by the developer in the setup wizard / developer
REM tools and stored in the database. One build serves every customer.
REM
REM --dart-define=APP_FLAVOR=unified stays as a compile-time fallback for
REM the very first boot before the settings table has a business_profile
REM row -- giving the wizard a sane "all features visible" starting point.
REM ----------------------------------------------------------------------

REM ----------------------------------------------------------------------
REM UralCash brand identity - set explicitly on purpose.
REM
REM The CMake / Runner.rc defaults are PicPos (owner decision 2026-10-23), so
REM these values are REQUIRED here, not redundant. The icon is copied below
REM over app_icon.ico, and put back to the PicPos icon right after the build so
REM the committed default stays PicPos. Every brand script must set its
REM identity in full and never assume a clean previous state.
REM
REM NOTE: keep this file ASCII-only - cmd.exe reads .bat in the OEM codepage
REM and UTF-8 comments corrupt the parser, silently dropping `set` lines.
REM ----------------------------------------------------------------------
set BRAND_ID=uralcash
set BRAND_BINARY_NAME=UralCash
set BRAND_PRODUCT_NAME=UralCash ERP
set BRAND_COMPANY_NAME=Monexia

if "%BRAND_BINARY_NAME%"=="" (
    echo FAILED: BRAND_BINARY_NAME is empty - this script was parsed incorrectly.
    exit /b 1
)

echo Building UralCash (single unified release)...
echo =============================================

echo Applying %BRAND_ID% icon...
copy /Y "windows\runner\resources\app_icon_%BRAND_ID%.ico" "windows\runner\resources\app_icon.ico" >nul

REM Same reason as build_picpos.bat: the CMake cache remembers the executable
REM name, so switching brands without clearing produces a mixed artifact.
echo Clearing build\windows (prevents mixed CMake cache)...
if exist "build\windows" rmdir /S /Q "build\windows"

REM `call` is REQUIRED: `flutter` on Windows is flutter.bat, and invoking a
REM batch file from a batch file WITHOUT `call` transfers control permanently
REM and never returns. This script used to omit it, so everything below --
REM including the copy to FlavorBuilds\Unified -- never ran, while the script
REM still exited 0 (it inherited flutter.bat's exit code). The build output
REM was correct; the published folder silently kept an older copy.
REM Owner decision 2026-11-15: delivery builds are TRIAL by default
REM (50 journal entries / 50 invoices / 50 items). Opt-in: set PICPOS_FULL_BUILD=1
set TRIAL_DEFINE=
if "%PICPOS_FULL_BUILD%"=="1" (
    set TRIAL_DEFINE=--dart-define=FULL_BUILD=true
    echo [TRIAL] mode=FULL BUILD ^(explicit opt-in, NOT for delivery^)
) else (
    echo [TRIAL] mode=trial limits=50/50/50 ^(default delivery build^)
)
call flutter build windows --dart-define=APP_FLAVOR=unified --dart-define=APP_BRAND=%BRAND_ID% %TRIAL_DEFINE% --release
set BUILD_RC=%ERRORLEVEL%
REM Put the default (PicPos) icon back so the working tree stays PicPos.
copy /Y "windows\runner\resources\app_icon_picpos.ico" "windows\runner\resources\app_icon.ico" >nul
if %BUILD_RC% NEQ 0 (
    echo.
    echo BUILD FAILED!
    exit /b 1
)

set EXE_PATH=build\windows\x64\runner\Release\%BRAND_BINARY_NAME%.exe
if not exist "%EXE_PATH%" (
    echo.
    echo FAILED: %BRAND_BINARY_NAME%.exe was not produced.
    exit /b 1
)

REM Guard against the other brand's executable being left in the output.
if exist "build\windows\x64\runner\Release\PicPos.exe" (
    echo.
    echo FAILED: PicPos.exe found in the UralCash output - mixed build.
    exit /b 1
)

REM Optional Authenticode signing (finding B-02): only when PICPOS_SIGN_PFX or
REM PICPOS_SIGN_THUMBPRINT is set; otherwise prints "unsigned build" and goes on.
call tool\sign_file.cmd "%EXE_PATH%"
if %ERRORLEVEL% NEQ 0 exit /b 1
call tool\sign_file.cmd "build\windows\x64\runner\Release\sqlite3.dll"
if %ERRORLEVEL% NEQ 0 exit /b 1

echo.
echo SUCCESS! Build complete.
echo Output: build\windows\x64\runner\Release\

REM Replace the published folder wholesale. Copying into an existing folder
REM leaves orphaned files from previous builds (e.g. a renamed executable).
if exist "FlavorBuilds\Unified" rmdir /S /Q "FlavorBuilds\Unified"
mkdir "FlavorBuilds\Unified"
xcopy /E /Y /I /Q "build\windows\x64\runner\Release\*" "FlavorBuilds\Unified\" >nul
if not exist "FlavorBuilds\Unified\%BRAND_BINARY_NAME%.exe" (
    echo FAILED: copy to FlavorBuilds\Unified did not produce the executable.
    exit /b 1
)
echo Copied to FlavorBuilds\Unified\
