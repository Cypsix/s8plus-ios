@echo off
rem Flash C:\S8plus\out\xnu-dream2lte.img to the phone's BOOT partition (the phone in TWRP, USB connected),
rem check that what is on the phone is the same as the file on the PC, and only then restart the phone.
setlocal enabledelayedexpansion
set IMG=%~dp0..\out\xnu-dream2lte.img
set BOOT=/dev/block/platform/11120000.ufs/by-name/BOOT
if not exist "%IMG%" ( echo %IMG% is missing. Tell Claude. & exit /b 1 )
for %%A in ("%IMG%") do set SIZE=%%~zA
echo Image: %IMG%  (%SIZE% bytes)
if %SIZE% GTR 41943040 ( echo TOO BIG FOR THE BOOT PARTITION - NOT FLASHED & exit /b 1 )
set PCHASH=
for /f "skip=1 tokens=*" %%H in ('certutil -hashfile "%IMG%" SHA256') do if not defined PCHASH set PCHASH=%%H
set PCHASH=%PCHASH: =%
echo PC file:       %PCHASH%
adb push "%IMG%" /tmp/boot.img || ( echo PUSH FAILED - is the phone in TWRP? & exit /b 1 )
adb shell "dd if=/tmp/boot.img of=%BOOT% bs=1048576 conv=fsync && sync" || ( echo DD FAILED & exit /b 1 )
set FLASHED=
for /f "tokens=1" %%H in ('adb shell "head -c %SIZE% %BOOT% | sha256sum"') do set FLASHED=%%H
echo On the phone:  %FLASHED%
if /i "%PCHASH%"=="%FLASHED%" (
	echo OK - the phone has the new image. Restarting it.
	adb reboot
) else (
	echo MISMATCH - the phone does NOT have the new image. Not restarting. Tell Claude.
	exit /b 1
)
