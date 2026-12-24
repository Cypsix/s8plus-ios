set -e
R=/home/claude/src/s8-ios-main; H=$R/xnu-deps/host/bin; export XNU_CLANG_SUFFIX=-20 XNU_CLANG_TAVI_FLAG=0 PATH=$H:/usr/lib/llvm-20/bin:$PATH
cd /home/claude/src/gl27; M=../mesa27/mesa-25.0.7
cp ../mesa27/build-pan/src/gallium/targets/osmesa/libOSMesa.8.dylib out/
$H/install_name_tool -id /usr/lib/libOSMesa.8.dylib out/libOSMesa.8.dylib
llvm-nm -gU out/libOSMesa.8.dylib | awk '$3 ~ /^_gl/ { print substr($3, 2) }' > G/gl.txt; wc -l G/gl.txt
python3 mkeagl.py eagl_slots.txt $M/src/mapi/glapi/registry/gl.xml G/gl.txt eagl.c > G/eagl_gen.h
CC="xnu-clang -arch arm64 -isysroot /root/theos/sdks/iPhoneOS16.5.sdk -miphoneos-version-min=16.0 -O2 -D_DARWIN_C_SOURCE"
$CC -dynamiclib -install_name /usr/lib/libsbgl.dylib -IG -I. -I$M/include -framework CoreFoundation -framework IOKit -framework IOSurface -lobjc out/libOSMesa.8.dylib eagl.c gl_osmesa.c -o out/libsbgl.dylib
$CC -I. -dynamiclib -install_name /usr/lib/sbca.dylib -lobjc -framework IOSurface -framework CoreFoundation -framework IOKit -DSBCA_QC_TABLE='"sbca-qc/24B156.h"' sbca.c -o out/libsbca.dylib
$CC -dynamiclib -install_name /usr/lib/m.dylib -fobjc-arc -fobjc-exceptions -framework CoreFoundation -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -framework IOSurface -lobjc -I/home/claude/src/up/scion-kernel/userland/src sbwall.m torch27.m quick1.m sbfps.m settings1.m -o out/m.dylib
$CC -dynamiclib -install_name /usr/lib/n.dylib ndylib.c -o out/n.dylib
mkdir -p out/HakiosAudio.driver; cp audio/audio_plugin.plist out/HakiosAudio.driver/Info.plist
$CC -bundle -framework CoreFoundation -Iaudio audio/audio_plugin.c -o out/HakiosAudio.driver/HakiosAudio
$CC -dynamiclib -install_name /usr/lib/a.dylib -framework CoreFoundation adiag.c -o out/a.dylib
$CC -dynamiclib -install_name /usr/lib/s.dylib -fobjc-arc -framework Foundation spy.m -o out/s.dylib
for f in out/*.dylib; do /root/theos/toolchain/linux/iphone/bin/ldid -Cadhoc -S $f; done; ls -la out
python3 fat.py out/HakiosAudio.driver/HakiosAudio
python3 check.py out/*.dylib out/HakiosAudio.driver/HakiosAudio
