set -e
R=/home/claude/src/s8-ios-main; H=$R/xnu-deps/host/bin; export XNU_CLANG_SUFFIX=-20 XNU_CLANG_TAVI_FLAG=0 PATH=$H:/usr/lib/llvm-20/bin:$PATH
cd /home/claude/src/gl27; U=/home/claude/src/up/scion-kernel
CC="xnu-clang -arch arm64 -isysroot /root/theos/sdks/iPhoneOS16.5.sdk -miphoneos-version-min=16.0 -O2 -Wall -Wextra -D_DARWIN_C_SOURCE"
$CC -I$U/drivers/media/mfc -dynamiclib -install_name /usr/lib/mfc27.dylib -framework CoreFoundation -framework CoreMedia -framework CoreVideo -framework IOSurface video/mfc27.c -o out/mfc27.dylib
[ -f video/bright27.m ] && $CC -dynamiclib -install_name /usr/lib/b.dylib -fobjc-arc -framework Foundation -framework CoreFoundation -lobjc video/bright27.m -o out/b.dylib
for f in mfc27 b; do [ -f out/$f.dylib ] || continue; /root/theos/toolchain/linux/iphone/bin/ldid -Cadhoc -S out/$f.dylib; python3 check.py out/$f.dylib; done; ls -la out/mfc27.dylib out/b.dylib
