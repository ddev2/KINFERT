@echo off
rem >>> Claude 2026-11-30 start  new file
rem
rem build-windows.cmd: builds the release binaries of KinFert on Windows (64 bits) and packs
rem them in one zip for the GitHub release.
rem
rem Double-click it in the Explorer, or run it from a command window:
rem   buildreleases\build-windows.cmd          the version is kinfertVersion of Defines.pas
rem   buildreleases\build-windows.cmd 0.9.1    the version is given
rem
rem What it does:
rem   1. builds kinfert.lpi and kinfertcli.lpi in the Release build mode (optimised, without
rem      debugging information, symbols stripped);
rem   2. writes release\KinFert-v<version>-Windows-x64.zip with KinFert.exe, kinfertcli.exe,
rem      LICENSE and build-info.txt.
rem
rem lazbuild is looked for in the variable LAZBUILD, then on the PATH, then in the usual places.
rem The Release build writes over KinFert.exe and kinfertcli.exe of the project folder: rebuild
rem in the Default mode before going back to debugging.

setlocal EnableExtensions
cd /d "%~dp0.."
set "ROOT=%CD%"
echo KinFert folder: %ROOT%

rem --- lazbuild ---
if defined LAZBUILD goto haveLazbuild
for %%L in (lazbuild.exe) do if not "%%~$PATH:L"=="" set "LAZBUILD=%%~$PATH:L"
if defined LAZBUILD goto haveLazbuild
for %%C in ("C:\fpcupdeluxe\lazarus\lazbuild.exe" "%USERPROFILE%\fpcupdeluxe\lazarus\lazbuild.exe" "C:\lazarus\lazbuild.exe" "C:\Program Files\Lazarus\lazbuild.exe") do if not defined LAZBUILD if exist %%C set "LAZBUILD=%%~C"
if defined LAZBUILD goto haveLazbuild
echo lazbuild was not found. Set its path first, for instance:
echo   set LAZBUILD=C:\fpcupdeluxe\lazarus\lazbuild.exe
echo and run this file again from the same window.
goto failed
:haveLazbuild
set "LAZVERSION=unknown"
for /f "delims=" %%v in ('"%LAZBUILD%" --version 2^>nul') do set "LAZVERSION=%%v"
echo lazbuild: %LAZBUILD% (%LAZVERSION%)

rem --- version and source ---
rem the version of the program: {$define kinfertVersion:='0.9'} in Defines.pas, unless one is given
set "VERSION=%~1"
if not "%VERSION%"=="" goto haveVersion
for /f "tokens=2 delims='" %%v in ('findstr /c:"kinfertVersion:=" Defines.pas') do set "VERSION=%%v"
:haveVersion
if /i "%VERSION:~0,1%"=="v" set "VERSION=%VERSION:~1%"
if "%VERSION%"=="" (
	echo No version: kinfertVersion was not found in Defines.pas.
	goto failed
)
echo Version: %VERSION%
set "COMMIT=unknown"
for /f "delims=" %%v in ('git rev-parse HEAD 2^>nul') do set "COMMIT=%%v"
set "DIRTY=no"
for /f "delims=" %%v in ('git status --porcelain --untracked-files=no 2^>nul') do set "DIRTY=yes"
if "%DIRTY%"=="yes" echo Note: the folder has changes not committed; the binaries will not match a commit exactly.
if /i not "%PROCESSOR_ARCHITECTURE%"=="AMD64" echo Note: this computer is %PROCESSOR_ARCHITECTURE%, not AMD64; the zip is still named Windows-x64.

rem --- build ---
echo.
echo === Building kinfert.lpi (Release) ===
"%LAZBUILD%" -B --build-mode=Release kinfert.lpi
if errorlevel 1 goto failed
echo.
echo === Building kinfertcli.lpi (Release) ===
"%LAZBUILD%" -B --build-mode=Release kinfertcli.lpi
if errorlevel 1 goto failed
if not exist "KinFert.exe" (
	echo The build did not produce %ROOT%\KinFert.exe.
	goto failed
)
if not exist "kinfertcli.exe" (
	echo The build did not produce %ROOT%\kinfertcli.exe.
	goto failed
)

rem --- the folder of the release ---
set "NAME=KinFert-v%VERSION%-Windows-x64"
set "STAGE=%ROOT%\release\%NAME%"
if exist "%STAGE%" rmdir /s /q "%STAGE%"
if exist "%ROOT%\release\%NAME%.zip" del /q "%ROOT%\release\%NAME%.zip"
mkdir "%STAGE%"
if errorlevel 1 goto failed
copy /y "KinFert.exe" "%STAGE%\" >nul
copy /y "kinfertcli.exe" "%STAGE%\" >nul
copy /y "LICENSE" "%STAGE%\LICENSE.txt" >nul

set "FPCVERSION=not on the PATH"
for /f "delims=" %%v in ('fpc -iV 2^>nul') do set "FPCVERSION=%%v"
set "BUILT=unknown"
for /f "delims=" %%v in ('powershell -NoProfile -Command "Get-Date -Format 'yyyy-MM-dd HH:mm zzz'"') do set "BUILT=%%v"
> "%STAGE%\build-info.txt" (
	echo KinFert %VERSION%, Windows 64 bits ^(x64^)
	echo commit:         %COMMIT%
	echo uncommitted:    %DIRTY%
	echo built:          %BUILT%
	echo lazbuild:       %LAZVERSION%
	echo fpc:            %FPCVERSION%
	echo build mode:     Release ^(optimisation 2, no debugging information, symbols stripped^)
	echo.
	echo The program is not signed. The first time, Windows SmartScreen may stop it: choose
	echo More info, then Run anyway.
)

rem --- the zip (tar is part of Windows 10 and 11) ---
pushd "%ROOT%\release"
tar -a -c -f "%NAME%.zip" "%NAME%"
set "TARSTATUS=%ERRORLEVEL%"
popd
if not "%TARSTATUS%"=="0" goto failed

echo.
echo === Done ===
dir "%ROOT%\release\%NAME%.zip" | findstr /i ".zip"
echo.
echo Before attaching the zip to the GitHub release, run the regression test with these binaries:
echo   python tools\regression.py check --release
echo.
pause
exit /b 0

:failed
echo.
echo *** The release build stopped with an error. Nothing was published.
echo.
pause
exit /b 1
rem <<< Claude 2026-11-30 end
