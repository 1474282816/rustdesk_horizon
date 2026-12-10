@echo off
setlocal EnableExtensions
title RustDesk SuperScreen Installer

rem ============================================================
rem  RustDesk SuperScreen one-click installer (Windows x64)
rem   - self elevates to administrator
rem   - installs to C:\Program Files\RustDesk
rem   - writes the uninstall registry keys (REQUIRED: the peer
rem     only shows the "Super screen" menu when it thinks it is
rem     installed, and the service path comes from that key)
rem   - installs driver + service
rem ============================================================

rem SILENT: pass /S for unattended mode (auto-update), skip all pauses.
rem Elevation spawns a new process and loses argv, so parse it again there.
set "SILENT="
if /i "%~1"=="/S" set "SILENT=1"
if /i "%~2"=="/S" set "SILENT=1"

if /i "%~1"=="elevated" goto main
net session >nul 2>&1
if "%errorlevel%"=="0" goto main

echo Requesting administrator rights...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList @('elevated', '%SILENT%') -Verb RunAs" 2>nul
if errorlevel 1 goto elev_failed
exit /b 0

:elev_failed
echo.
echo [ERROR] Could not get administrator rights automatically.
echo Right-click install.bat and choose "Run as administrator".
echo.
if not defined SILENT pause
exit /b 1

:main
cd /d "%~dp0"
set "SRC=%~dp0"
if "%SRC:~-1%"=="\" set "SRC=%SRC:~0,-1%"

set "TARGET=%ProgramFiles%\RustDesk"
set "GUIDKEY={54E86BC2-6C85-41F3-A9EB-1A94AC9B1F93}_is1"
set "REGKEY=HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\%GUIDKEY%"
set "REGKEY32=HKLM\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\%GUIDKEY%"
set "REGKEY2=HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\RustDesk"
set "REGKEY2W=HKLM\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\RustDesk"

echo ============================================================
echo   RustDesk SuperScreen installer
echo   Source : %SRC%
echo   Target : %TARGET%
echo ============================================================
echo.

echo [1/9] Check the package...
if not exist "%SRC%\rustdesk.exe" goto bad_package
if not exist "%SRC%\librustdesk.dll" goto bad_package
if not exist "%SRC%\dylib_virtual_display.dll" goto bad_package
if not exist "%SRC%\RustDeskIddDriver\RustDeskIddDriver.inf" goto bad_package
echo       package OK.

echo [2/9] Stop RustDesk and delete the old service...
taskkill /F /IM rustdesk.exe >nul 2>&1
sc stop RustDesk >nul 2>&1
sc delete RustDesk >nul 2>&1
set "N=0"
:wait_svc
sc query RustDesk >nul 2>&1
if not "%errorlevel%"=="0" goto svc_gone
set /a N+=1
if %N% GEQ 20 goto svc_gone
ping -n 2 127.0.0.1 >nul
goto wait_svc
:svc_gone
taskkill /F /IM rustdesk.exe >nul 2>&1
ping -n 2 127.0.0.1 >nul
echo       old service removed.

echo [3/9] Copy files to "%TARGET%" ...
if /I "%SRC%"=="%TARGET%" goto copy_done
if not exist "%TARGET%" md "%TARGET%" >nul 2>&1
robocopy "%SRC%" "%TARGET%" /E /NFL /NDL /NJH /NJS /NP /R:2 /W:2 >nul
set "RC=%errorlevel%"
echo       robocopy exit code = %RC%  (0-7 OK / 8+ FAILED)
if %RC% GEQ 8 goto copy_failed
:copy_done
if not exist "%TARGET%\rustdesk.exe" goto copy_failed
if not exist "%TARGET%\librustdesk.dll" goto copy_failed
if not exist "%TARGET%\dylib_virtual_display.dll" goto copy_failed
if not exist "%TARGET%\RustDeskIddDriver\RustDeskIddDriver.inf" goto copy_failed
cd /d "%TARGET%"

echo [4/9] Trust the driver certificate...
certutil -addstore -f TrustedPublisher "%TARGET%\RustDeskIddDriver.cer" >nul 2>&1
certutil -addstore -f Root "%TARGET%\RustDeskIddDriver.cer" >nul 2>&1

echo [5/9] Install the virtual display driver...
"%TARGET%\rustdesk.exe" --install-idd
if not "%errorlevel%"=="0" echo       [WARN] install-idd returned %errorlevel%
pnputil /add-driver "%TARGET%\RustDeskIddDriver\RustDeskIddDriver.inf" /install >nul 2>&1
ping -n 3 127.0.0.1 >nul

echo [6/9] Write install registry (MUST be before the service)...
reg delete "%REGKEY32%" /f >nul 2>&1
reg delete "%REGKEY2W%" /f >nul 2>&1
reg add "%REGKEY%" /f /reg:64 >nul 2>&1
rem Read version from rustdesk.exe instead of hardcoding it.
rem A hardcoded value stays stale after upgrading, which makes the
rem update check see "new version" forever and loop.
rem Note: wmic is removed from Windows 11 24H2+, use PowerShell instead.
set "APPVER="
for /f "delims=" %%v in ('powershell -NoProfile -Command "(Get-Item -LiteralPath '%TARGET%\rustdesk.exe').VersionInfo.FileVersion" 2^>nul') do set "APPVER=%%v"
if not defined APPVER set "APPVER=1.0.0"
set "APPVER=%APPVER: =%"
rem Strip any "+n" suffix (1.0.0+1 -> 1.0.0), keep ARP display clean.
for /f "tokens=1 delims=+" %%v in ("%APPVER%") do set "APPVER=%%v"

reg add "%REGKEY%" /f /reg:64 /v DisplayName     /t REG_SZ /d "RustDesk" >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v DisplayVersion  /t REG_SZ /d "%APPVER%" >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v Version         /t REG_SZ /d "%APPVER%" >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v WindowsInstaller /t REG_DWORD /d 0 >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v DisplayIcon     /t REG_SZ /d "%TARGET%\rustdesk.exe" >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v InstallLocation /t REG_SZ /d "%TARGET%" >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v Publisher       /t REG_SZ /d "RustDesk" >nul 2>&1
reg add "%REGKEY%" /f /reg:64 /v UninstallString /t REG_SZ /d "\"%TARGET%\rustdesk.exe\" --uninstall" >nul 2>&1
rem also fix the plain "RustDesk" key that older installs left behind
reg add "%REGKEY2%" /f /reg:64 /v DisplayName     /t REG_SZ /d "RustDesk" >nul 2>&1
reg add "%REGKEY2%" /f /reg:64 /v DisplayVersion  /t REG_SZ /d "%APPVER%" >nul 2>&1
reg add "%REGKEY2%" /f /reg:64 /v WindowsInstaller /t REG_DWORD /d 0 >nul 2>&1
reg add "%REGKEY2%" /f /reg:64 /v DisplayIcon     /t REG_SZ /d "%TARGET%\rustdesk.exe" >nul 2>&1
reg add "%REGKEY2%" /f /reg:64 /v InstallLocation /t REG_SZ /d "%TARGET%" >nul 2>&1
reg add "%REGKEY2%" /f /reg:64 /v Publisher       /t REG_SZ /d "RustDesk" >nul 2>&1
reg add "%REGKEY2%" /f /reg:64 /v UninstallString /t REG_SZ /d "\"%TARGET%\rustdesk.exe\" --uninstall" >nul 2>&1
reg query "%REGKEY%" /reg:64 /v InstallLocation >nul 2>&1
if not "%errorlevel%"=="0" goto reg_failed

echo [7/9] Install the RustDesk service...
"%TARGET%\rustdesk.exe" --install-service
ping -n 5 127.0.0.1 >nul
sc query RustDesk >nul 2>&1
if "%errorlevel%"=="0" goto svc_ok
echo       [WARN] service missing, creating it manually...
sc create RustDesk binpath= "\"%TARGET%\rustdesk.exe\" --service" start= auto DisplayName= "RustDesk Service" >nul
sc description RustDesk "RustDesk remote desktop service" >nul 2>&1
sc start RustDesk >nul
ping -n 5 127.0.0.1 >nul
:svc_ok

echo [8/9] Add firewall rules...
netsh advfirewall firewall delete rule name="RustDesk Service" >nul 2>&1
netsh advfirewall firewall add rule name="RustDesk Service" dir=in  action=allow program="%TARGET%\rustdesk.exe" enable=yes >nul
netsh advfirewall firewall add rule name="RustDesk Service" dir=out action=allow program="%TARGET%\rustdesk.exe" enable=yes >nul

echo [9/9] Start the RustDesk UI...
start "" "%TARGET%\rustdesk.exe"
ping -n 3 127.0.0.1 >nul

echo.
echo ==================== VERIFY ====================
echo [A] registry InstallLocation
reg query "%REGKEY%" /reg:64 /v InstallLocation
echo.
echo [B] service binary path
sc qc RustDesk | findstr /I BINARY_PATH_NAME
echo.
echo [C] service state
sc query RustDesk | findstr /I STATE
echo.
echo [D] virtual display device
powershell -NoProfile -Command "Get-PnpDevice -Class Display -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -like '*RustDesk*' } | Format-Table Status,FriendlyName,InstanceId -AutoSize; Get-PnpDevice -Class Display -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'SWD\RUSTDESKIDDDRIVER*' } | Format-List Status,Problem"
echo   (Unknown/PHANTOM is normal: the virtual display device is created
echo    on demand when Super screen is turned on.)
echo ================================================
echo  PASS means [A] and [B] both point to:
echo    %TARGET%
echo.
echo  Then: fully exit RustDesk (tray icon - Exit), open it
echo  again, reconnect from the other PC, open
echo  Display menu - Super screen.
echo.
if not defined SILENT pause
exit /b 0

:bad_package
echo.
echo [ERROR] This folder is missing part of the package.
echo         Expected next to this bat:
echo           rustdesk.exe
echo           librustdesk.dll
echo           dylib_virtual_display.dll
echo           RustDeskIddDriver\RustDeskIddDriver.inf
echo.
echo         Extract the WHOLE zip first, then run install.bat
echo         from inside the extracted folder.
echo.
if not defined SILENT pause
exit /b 1

:copy_failed
echo.
echo [ERROR] Copy to "%TARGET%" failed.
echo   1) Close RustDesk completely (tray icon - Exit), retry.
echo   2) Check free space on C:.
echo   3) Last resort: delete "%TARGET%" manually and retry.
echo.
if not defined SILENT pause
exit /b 1

:reg_failed
echo.
echo [ERROR] Could not write the registry key.
echo         Administrator rights are required. Retry as admin.
echo.
if not defined SILENT pause
exit /b 1
