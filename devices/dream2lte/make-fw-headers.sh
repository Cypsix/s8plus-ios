#!/bin/bash
# Writes the sensor hub's firmware from YOUR phone into the header the kernel is built with. The result is the vendor's
# firmware: do not commit or share it.
#   adb pull /vendor/firmware/bcm_sensorhub_a1.bin   (from Android or TWRP; the name can differ: bcm_sensorhub*.bin)
#   devices/dream2lte/make-fw-headers.sh bcm_sensorhub_a1.bin
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - "${1:?usage: make-fw-headers.sh FILE}" > /tmp/shub.h <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
print('#define SHUB_FW_8895_BYTES %d' % len(b))
print('static const uint8_t shub_fw_8895[SHUB_FW_8895_BYTES] = {')
for i in range(0, len(b), 24):
    print('\t' + ','.join('0x%02x' % x for x in b[i:i + 24]) + ',')
print('};')
PY
mv /tmp/shub.h drivers/input/ssp/hakios.shub_fw_8895.h
echo "written: drivers/input/ssp/hakios.shub_fw_8895.h"
