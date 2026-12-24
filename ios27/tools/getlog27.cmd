@echo off
rem Copies the iOS 27 kernel's saved log (the end of its space on USERDATA), the system volume's header and the graphics
rem files' notes (which shaders iOS asked for, and the ones the phone made) off the phone.
rem The phone in TWRP, USB connected. Only reads; writes nothing to the phone's storage.
setlocal
set UD=/dev/block/platform/11120000.ufs/by-name/USERDATA
adb shell "dd if=%UD% of=/tmp/herolog.bin bs=1048576 skip=32768 count=8 2>/dev/null; dd if=%UD% of=/tmp/vh.bin bs=4096 count=1 2>/dev/null; dd if=%UD% of=/tmp/note.bin bs=1048576 skip=32799 count=1 2>/dev/null" || ( echo Reading FAILED - is the phone in TWRP? & exit /b 1 )
adb pull /tmp/herolog.bin "%~dp0herolog.bin" || ( echo Copying FAILED & exit /b 1 )
adb pull /tmp/vh.bin "%~dp0vh.bin" || ( echo Copying FAILED & exit /b 1 )
adb pull /tmp/note.bin "%~dp0note.bin" >nul
adb shell "rm -f /tmp/herolog.bin /tmp/vh.bin /tmp/note.bin"
echo Now the graphics notes (up to a minute) ...
adb push "%~dp0hfsget" /tmp/hfsget >nul
adb shell "chmod 755 /tmp/hfsget; /tmp/hfsget %UD% /private/var/local/ /private/var/log/com.apple.xpc.launchd/launchd.log /private/var/mobile/Library/Preferences/com.apple.dasd /private/var/root/Library/Preferences/com.apple.dasd /private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/ /private/var/preferences/com.apple.wifi /private/var/preferences/SystemConfiguration/com.apple.wifi > /tmp/phone.tar"
adb pull /tmp/phone.tar "%~dp0phone.tar" || echo The graphics notes could not be copied. The log is fine.
adb shell "rm -f /tmp/phone.tar /tmp/hfsget"
echo.
echo DONE - the log is in %~dp0herolog.bin. Tell Claude.
