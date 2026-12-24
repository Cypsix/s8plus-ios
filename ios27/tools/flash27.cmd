@echo off
rem iOS 27: puts the small fixes of ..\ios27\blocks on the iOS 27 system on the phone, then flashes ..\out\xnu-dream2lte.img
rem with flash.cmd. The phone in TWRP, USB connected. Each fix is one block of 4096 bytes on USERDATA, and is written only if
rem that block is exactly the one expected. Running it again is fine.
setlocal enabledelayedexpansion
set UD=/dev/block/platform/11120000.ufs/by-name/USERDATA
set BAD=
echo Small system fixes: copying and checking (about a minute) ...
adb shell "rm -rf /tmp/blocks" >nul 2>&1
adb push "%~dp0..\ios27\blocks" /tmp/ >nul || ( echo PUSH FAILED - is the phone in TWRP? & exit /b 1 )
set FIX=
for /f "delims=" %%H in ('adb shell "sh /tmp/blocks/apply.sh"') do ( echo %%H& set FIX=%%H)
adb shell "rm -rf /tmp/blocks" >nul 2>&1
if not "!FIX:~0,8!"=="FIXES OK" ( echo Not flashing. Tell Claude. & exit /b 1 )
echo OK - all fixes are on the phone.
call :gpu
if defined BAD exit /b 1
call "%~dp0flash.cmd"
exit /b

rem the graphics files: 58 MB on USERDATA at 33 GiB, after the system (32 GiB) and its log; the kernel copies them into
rem the system at the next start. Written only if they are not there yet, and only if USERDATA is big enough.
:gpu
for /f "usebackq tokens=1,2" %%A in ("%~dp0..\ios27\gpufiles.txt") do ( set GN=%%A& set GS=%%B)
call :gsum
if /i "%NOW%"=="%GS%" ( echo Graphics files: on the phone already. & exit /b )
set SZ=
for /f "tokens=1" %%H in ('adb shell "dd if=%UD% bs=1048576 skip=33999 count=1 2>/dev/null | wc -c"') do set SZ=%%H
if not "%SZ%"=="1048576" ( echo USERDATA is smaller than expected. Graphics files NOT written. Tell Claude. & set BAD=1 & exit /b )
echo Graphics files: copying 123 MB ...
adb push "%~dp0..\ios27\gpufiles.bin" /tmp/gpufiles.bin >nul || ( echo PUSH FAILED & set BAD=1 & exit /b )
adb shell "dd if=/tmp/gpufiles.bin of=%UD% bs=1048576 seek=33792 conv=notrunc,fsync 2>/dev/null; sync; echo 3 > /proc/sys/vm/drop_caches; rm -f /tmp/gpufiles.bin"
call :gsum
if /i not "%NOW%"=="%GS%" ( echo Graphics files DID NOT GO IN. Not flashing. Tell Claude. & set BAD=1 & exit /b )
echo Graphics files: OK.
exit /b

:gsum
set NOW=
for /f "tokens=1" %%H in ('adb shell "dd if=%UD% bs=4096 skip=8650752 count=%GN% 2>/dev/null | sha256sum"') do set NOW=%%H
exit /b

:sum
set NOW=
for /f "tokens=1" %%H in ('adb shell "dd if=%UD% bs=4096 skip=%1 count=1 2>/dev/null | sha256sum"') do set NOW=%%H
exit /b

:one
call :sum %1
if "%NOW%"=="" ( echo The phone did not answer - is it in TWRP? & set BAD=1 & exit /b )
if /i "%NOW%"=="%3" ( echo Fix %1: on the phone already. & exit /b )
if /i not "%NOW%"=="%2" ( echo Fix %1: this spot is not what was expected. NOTHING WRITTEN there. Tell Claude. & set BAD=1 & exit /b )
adb push "%~dp0..\ios27\blocks\%1.bin" /tmp/block.bin >nul || ( echo PUSH FAILED & set BAD=1 & exit /b )
adb shell "dd if=/tmp/block.bin of=%UD% bs=4096 seek=%1 count=1 conv=notrunc,fsync 2>/dev/null; sync; echo 3 > /proc/sys/vm/drop_caches"
call :sum %1
if /i not "%NOW%"=="%3" ( echo Fix %1 DID NOT GO IN. Not flashing. Tell Claude. & set BAD=1 & exit /b )
echo Fix %1: OK.
exit /b
