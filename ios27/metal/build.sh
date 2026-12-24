# the bundle of 23 December 2026: the frontend + the bridge (fallback) + PanVK + mali-metal (native), for the S8+
set -e
R=/home/claude/src/s8-ios-main; S=/home/claude/src/up/scion-kernel; M=/home/claude/src/metal27; W=$M/fenew; cd $S
export XNU_CLANG_SUFFIX=-20 XNU_CLANG_TAVI_FLAG=0 PATH=$R/xnu-deps/host/bin:/usr/lib/llvm-20/bin:$PATH
T="-arch arm64 -isysroot /root/theos/sdks/iPhoneOS16.5.sdk -miphoneos-version-min=16.0"
CC="xnu-clang $T"; CXX="xnu-clang++ $T -stdlib=libc++ -DMTLBindingAccess=MTLArgumentAccess -DMTLBindingAccessReadOnly=MTLArgumentAccessReadOnly -DMTLBindingAccessReadWrite=MTLArgumentAccessReadWrite -DMTLBindingAccessWriteOnly=MTLArgumentAccessWriteOnly"
if [ "${1:-all}" != mm ]; then
rm -rf $W/src27; mkdir -p $W/src27 $W/stage/StarbiteMetal.bundle; cp -R tools/ios27/metal2 $W/src27/; M2=$W/src27/metal2
for n in TurnShaders:sweet_turn_metallib YCbCrProbe:sweet_ycc_probe_metallib FetchProbe:sweet_fetch_probe_metallib; do echo "static const unsigned char ${n#*:}[] = { 0 };" > $M2/${n%:*}.inc; done
cp $M/turn/TurnShaders.inc $M2/TurnShaders.inc   # the real one (turn/mk.py)
python3 $W/patch27.py $M2
python3 tools/ios27/metal/gen-native-dispatch.py $M2/bridge/NativeMetalObjects.h $M2
$CC -std=c11 -O2 -Wall -DNMD_LIBRARY_NAME='"libmali_metal.dylib"' -I$M2 -c $M2/NativeMetalDispatch.c -o $W/nmd.o
for f in HotMetal2 NativeBridgeMetalFrontend; do $CXX -x objective-c++ -std=c++17 -fuse-cxa-atexit -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations -c $M2/$f.mm -o $W/$f.o; done
fi
# mali-metal
O=$W/mm; rm -rf $O; mkdir -p $O/gen; MB=$M/new/b-vk; MM=$S/mali-metal; NM=$S/native-metal; DRM=$S/tools/ios27/mesa-ios/starbite-drm; AIR=$S/tools/mesa/air
python3 $NM/tools/gen-stubs.py tools/ios27/metal2/bridge/NativeMetalObjects.h $O/gen $NM/src/*/*.c
python3 tools/ios27/metal2/mesa-cflags.py $MB $O/mesa.cflags; MC=$(cat $O/mesa.cflags)
FL="-std=c11 -O2 -Wall -Wno-unused-function -DPAN_ARCH=6 -I$MM/include -I$MM/src -I$NM/include -I$NM/src -I$MM/tables/include -I$DRM -Itools/ios27/metal2/bridge -I$O/gen -I$AIR"
sed -n '/^for s in mm_tri_vs/,/^	mm_ahole/p' tools/ios27/metal2/mk-mmtest.sh | sed 's/"$LLVM_AS"/llvm-as-20/' > $O/as.sh; . $O/as.sh
(
for f in $MM/src/encoder.c $MM/src/frame.c $MM/src/shaders.c $MM/src/air.c $NM/src/*/*.c $MM/src/states.c $MM/src/gpu.c $MM/src/pass_report.c $MM/src/fake_gpu.c $MM/src/drm_gpu.c $MM/tables/src/mmt_{raster,blend,format,sampler,depth,pass}.c; do echo "$f|$FL"; done
for f in air_atomics air_groups air_bitcode air_fc air_layout air_metallib air_module air_print air_stitch air_lower_nir air_to_nir air_intrinsics; do echo "$AIR/$f.c|-std=c11 -O2 -Wno-override-init -Wno-unknown-warning-option -I$AIR"; done
echo "$O/gen/stubs.c|-std=c11 -O2 -I$MM/include -I$NM/include -Itools/ios27/metal2/bridge -I$O/gen"
for f in starbite_drm starbite_diag; do echo "$DRM/$f.c|-O2 -I$DRM"; done ) > $O/list
export CC MC O; xargs -a $O/list -d '\n' -P2 -I{} bash -c 'l="{}"; f=${l%%|*}; $CC ${l#*|} $MC -c $f -o $O/$(basename $f .c).o || echo "FAILED $f"' 2>&1 | grep -E "error|FAILED" | head -40
libs=$(cd $MB; for l in src/panfrost/lib/libpan-arch-v6.a src/panfrost/lib/libpan-format-v6.a src/panfrost/lib/libpanfrost_lib.a src/panfrost/compiler/bifrost/libpanfrost_bifrost.a src/panfrost/compiler/midgard/libpanfrost_midgard.a src/panfrost/compiler/libpanfrost_compiler.a src/panfrost/compiler/bifrost/libpanfrost_bifrost_disasm.a src/panfrost/compiler/bifrost/valhall/libpanfrost_valhall_disasm.a src/panfrost/compiler/midgard/libpanfrost_midgard_disasm.a src/panfrost/genxml/libpanfrost_decode.a src/panfrost/genxml/libpandecode-arch-v6.a src/panfrost/model/libpanfrost_model_lib.a src/panfrost/shared/libpanfrost_shared.a src/compiler/nir/libnir.a src/compiler/libcompiler.a src/util/libmesa_util.a src/util/blake3/libblake3.a src/c11/impl/libmesa_util_c11.a; do [ -f $l ] && echo $MB/$l || echo "no $l" >&2; done)
B=$W/stage/StarbiteMetal.bundle
$CC -dynamiclib -install_name @loader_path/libmali_metal.dylib -o $B/libmali_metal.dylib $O/*.o $libs -Wl,-exported_symbol,_mmd_abi,-exported_symbol,_mmd_abi_count,-exported_symbol,_mm_set_refusal_hook,-exported_symbol,_mm_set_log_hook,-exported_symbol,_mm_texture_swizzle -framework IOKit -framework CoreFoundation -lc++ -lz -Wl,-dead_strip
ls -la $B
if [ "${1:-all}" != mm ]; then
$CXX -bundle -fobjc-arc -o $B/StarbiteMetal $W/HotMetal2.o $W/NativeBridgeMetalFrontend.o $W/nmd.o $M/bridgenew/target/aarch64-apple-ios/release/libnative_metal_bridge.a -Wl,-dead_strip -framework Foundation -framework Metal -framework IOSurface -framework IOKit -framework CoreFoundation
cp tools/ios27/metal2/Info.plist $B/
fi
cp $MB/src/panfrost/vulkan/libvulkan_panfrost.dylib $B/
llvm-nm -m $B/libvulkan_panfrost.dylib | grep "dynamically looked up" | grep -v weak | head
xnu-install_name_tool -id @loader_path/libvulkan_panfrost.dylib $B/libvulkan_panfrost.dylib 2>/dev/null || $R/xnu-deps/host/bin/install_name_tool -id @loader_path/libvulkan_panfrost.dylib $B/libvulkan_panfrost.dylib
python3 /home/claude/src/gl27/unflat.py $B/libvulkan_panfrost.dylib | tail -2
for f in $B/StarbiteMetal $B/*.dylib; do /root/theos/toolchain/linux/iphone/bin/ldid -Cadhoc -S $f; done
ls -la $B
python3 /home/claude/src/gl27/check.py $B/StarbiteMetal $B/*.dylib
