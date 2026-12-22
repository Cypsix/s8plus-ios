#!/bin/bash
# SPDX-License-Identifier: MIT-0
# Fetches the Galaxy S8+'s Samsung/Broadcom firmware for the build. It is not kept in this repository because it is
# Samsung's; other public projects already host it, and this takes it from them, at fixed versions, checking every file.
# Run it once, in this folder's repository:   devices/dream2lte/get-firmware.sh
#
#   Wi-Fi (BCM4361)      exynos8895/android_vendor_samsung_universal8895-common (LineageOS's files for the S8, S8+ and Note8)
#   rotation sensors     olivia-hye/scion-greatlte (the Note8 port; the same file works on the S8+)
# Bluetooth's (bcm4361B0_*.hcd) is in neither: take it from your own phone, /vendor/firmware, into ../fw-bt.
set -euo pipefail
cd "$(dirname "$0")/../.."
LOS=https://raw.githubusercontent.com/exynos8895/android_vendor_samsung_universal8895-common/783db1e4b827e69ea861f12c87d60a130126b828/proprietary/vendor/etc/wifi
NOTE8=https://raw.githubusercontent.com/olivia-hye/scion-greatlte/63860f49efae000634a5694fd4a28b4d385b9991/devices/greatlte/firmware/sensorhub
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
get() { # address, file name, sha256
	curl -fsSL --retry 3 -o "$W/$2" "$1/$2" || { echo "could not download $2" >&2; exit 1; }
	echo "$3  $W/$2" | sha256sum -c --quiet - || { echo "$2 is not the expected file: not used" >&2; exit 1; }
	echo "ok: $2"
}
get $LOS bcmdhd_sta.bin_b0 171e66d61ac3e838fdb3fa62fd5dd6c8e590db192247dac1a8c60a364e30ac69
get $LOS bcmdhd_clm.blob 3946c543c28161ac82a74d292ac1f30e4c32ddf250555d5eee964178777bb6e6
get $LOS nvram.txt_murata_r013_b0 eddc1b9f8eee1604ebea1f6b6b7312ded1a1360e1acf2a45841c7127213f488b
get $LOS nvram.txt_murata_r014_b0 eddc1b9f8eee1604ebea1f6b6b7312ded1a1360e1acf2a45841c7127213f488b
get $LOS nvram.txt_murata_r020_b0 eddc1b9f8eee1604ebea1f6b6b7312ded1a1360e1acf2a45841c7127213f488b
get $LOS nvram.txt_murata_r033_b0 8fd1a6bfb1f10426af2cd436a1c30c09d41b39e7a3b49073f57d2ad50496d07b
get $LOS nvram.txt_r01d_b0 6c4b170db352b816997148350935af5c76265a946caf84920bea85d8595c7fc3
get $LOS nvram.txt_r01f_b0 6c4b170db352b816997148350935af5c76265a946caf84920bea85d8595c7fc3
get $LOS nvram.txt_r01i_b0 fd4d873525de5dcf9c2550877145917c1ae6b4e776bceff5889339e646f6a92a
get $LOS nvram.txt_r02g_b0 c16b0507e73891ad36c7f1724b018050f05fcf3cb134b4b7e94a315fcd32c927
get $LOS nvram.txt_r02j_b0 3e143e6639ae8ac7b08bf607086c37053097466ab6522be4093dc9ff03210aeb
get $NOTE8 bcm_sensorhub_a1.bin edb082dbd121ec72b92a18bef83e8a43abf9a8baa9f3c79035f46f4f95b46744
mkdir -p ../fw-wifi
cp "$W/bcmdhd_sta.bin_b0" ../fw-wifi/brcmfmac4361b0-pcie.bin
cp "$W/bcmdhd_clm.blob" ../fw-wifi/brcmfmac4361b0-pcie.clm_blob
cp "$W"/nvram.txt_*_b0 ../fw-wifi/
devices/dream2lte/make-fw-headers.sh "$W/bcm_sensorhub_a1.bin"
echo "Done: Wi-Fi in ../fw-wifi, the sensors' in drivers/input/ssp/. Build as usual. Do not commit them."
