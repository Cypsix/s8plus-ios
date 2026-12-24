set -e
R=/home/claude/src/s8-ios-main; H=$R/xnu-deps/host/bin; export XNU_CLANG_SUFFIX=-20 XNU_CLANG_TAVI_FLAG=0 PATH=$H:/usr/lib/llvm-20/bin:$PATH
cd /home/claude/src/gl27; M=../mesa27/mesa-25.0.7
CC="xnu-clang -arch arm64 -isysroot /root/theos/sdks/iPhoneOS16.5.sdk -miphoneos-version-min=16.0 -O2 -D_DARWIN_C_SOURCE"
$CC -dynamiclib -install_name /usr/lib/m.dylib -fobjc-arc -fobjc-exceptions -framework CoreFoundation -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -framework IOSurface -lobjc -I/home/claude/src/up/scion-kernel/userland/src sbwall.m torch27.m quick1.m sbfps.m settings1.m idle1.m pill1.m motion1.m -o out/m.dylib
/root/theos/toolchain/linux/iphone/bin/ldid -Cadhoc -S out/m.dylib
ls -la out/m.dylib
python3 check.py out/m.dylib
