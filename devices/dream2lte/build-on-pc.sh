#!/bin/bash
# SPDX-License-Identifier: MIT-0
# Galaxy S8+ (SM-G955F): make the iOS parts and the boot image on YOUR computer, from YOUR iOS file.
# Run it in WSL (Ubuntu) or Linux:
#
#   bash /mnt/c/S8plus/s8-ios-main/devices/dream2lte/build-on-pc.sh /mnt/c/S8plus
#
# The folder (here C:\S8plus) must hold:
#   iPhone10,3,iPhone10,6_16.5_20F66_Restore.ipsw   your iOS 16.5 file (6 165 698 198 bytes)
#   BOOT.img                                       your S8+'s own BOOT partition (the image keeps its header and device tree)
#   s8-ios-main/                                   this project, with the S8+ port, the S8+ kernel and the S8 UEFI in it
#
# It writes to <folder>/out/:
#   xnu-dream2lte.img   the boot image, for the BOOT partition
#   system.apfs         the iOS system image (about 2.5 GB), for the SYSTEM partition
#   boot-args.txt       what the kernel is started with
# Nothing is written to the phone: flashing is a separate step (devices/dream2lte/README.md).
# The work happens in ~/s8plus-work inside Linux (faster and safer than on C:), about 15 GB.
set -euo pipefail
DIR=${1:?give the folder with the iOS file, BOOT.img and s8-ios-main, e.g. /mnt/c/S8plus}
DIR=$(cd "$DIR" && pwd)
IPSW="$DIR/iPhone10,3,iPhone10,6_16.5_20F66_Restore.ipsw"
STOCK="$DIR/BOOT.img"
SRC="$DIR/s8-ios-main"
WORK=${WORK:-$HOME/s8plus-work}
OUT="$DIR/out"
say() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31mSTOPPED: %s\033[0m\n' "$*" >&2; exit 1; }

say "1/7 checking the files"
[ -f "$IPSW" ] || die "no $IPSW"
[ "$(stat -c %s "$IPSW")" = 6165698198 ] || die "the iOS file is not 6165698198 bytes: download it again"
[ -f "$STOCK" ] || die "no $STOCK (the backup of your BOOT partition)"
head -c 8 "$STOCK" | grep -q 'ANDROID!' || die "$STOCK is not a boot image"
[ -d "$SRC/devices/dream2lte" ] || die "no $SRC/devices/dream2lte"
for f in hakios-kernel devices/dreamlte/prebuilt/SILICIUM_UEFI.fd devices/dreamlte/prebuilt/BootShim.bin; do
	[ -f "$SRC/$f" ] || die "the kit is missing $f"
done
avail=$(df -Pk "$HOME" | awk 'NR==2{print $4}')
[ "$avail" -gt 15000000 ] || die "less than 15 GB free in Linux ($HOME)"

say "2/7 installing the tools (asks for your Ubuntu password once)"
sudo apt-get update -qq
sudo apt-get install -y -qq python3 7zip clang lld make gcc git lzfse rsync >/dev/null
command -v 7z >/dev/null || sudo ln -sf "$(command -v 7zz)" /usr/local/bin/7z
v7=$( (7z || true) 2>/dev/null | grep -o -m1 '7-Zip[^0-9]*[0-9]*' | grep -o '[0-9]*$' || true)
[ "${v7:-0}" -ge 23 ] || die "7-Zip ${v7:-?} is too old to read APFS (23 or newer: Ubuntu 24.04's 7zip package)"

say "3/7 copying the project into Linux ($WORK)"
mkdir -p "$WORK"
rsync -a --delete --exclude 'sysimage/rootfs' --exclude 'sysimage/cryptex*' --exclude 'sysimage/20F66*' \
	--exclude 'sysimage/system.files' --exclude 'userland/*.apfs' "$SRC/" "$WORK/src/"
cd "$WORK/src"
chmod +x devices/*/mkimage.sh sysimage/unpack.sh xnuloader/*.sh userland/build.sh 2>/dev/null || true

say "4/7 unpacking iOS 16.5 out of your file (10-30 minutes)"
sysimage/unpack.sh "$IPSW"

say "5/7 building the loader with the iPhone X identity from your file"
xnuloader/mkidentity.sh sysimage/DeviceTree.d22ap.im4p
SCION_SPLASH_DIR="$PWD/devices/dream2lte/splash" bash xnuloader/build.sh

say "6/7 making the iOS images (system.apfs is about 2.5 GB; 10-20 minutes)"
( cd userland && PREBUILT=1 ALONE=1 RC=rc.launchd REST=1 ./build.sh )
[ -f userland/root.apfs ] && [ -f userland/system.apfs ] || die "the images were not made"

say "7/7 packing the boot image on your BOOT.img"
# The first run: touch, screen, keys and battery; one CPU core (raise cpus= once it boots);
# /private/var in RAM (nothing written to USERDATA); no time limit (-s 0). stm_fts_trace=20 logs the first touches.
ARGS="ufs=2 exynos_keys=1 stm_fts=1 stm_fts_trace=20 panel=1 max77705=1 cpus=1 system_apfs=ufs_SYSTEM fb_flip=1 fb_rt=1 fb_filter=0 ca_vbl=1 fb_ca_hz=120"
ARGS=${BOOT_ARGS:-$ARGS}
STOCK_BOOT="$STOCK" bash devices/dream2lte/mkimage.sh -n -s 0 -k hakios-kernel -r userland/root.apfs \
	-l xnuloader/loader.efi -o "$WORK/xnu-dream2lte.img" $ARGS

mkdir -p "$OUT"
cp "$WORK/xnu-dream2lte.img" "$OUT/"
cp userland/system.apfs "$OUT/"
echo "$ARGS" > "$OUT/boot-args.txt"
( cd "$OUT" && sha256sum xnu-dream2lte.img system.apfs > SHA256SUMS )
say "done: $OUT"
ls -la "$OUT"
echo
echo "Next: flash it, with the phone in TWRP (README.md)."
