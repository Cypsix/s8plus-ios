# Galaxy S8+ (`dream2lte`, SM-G955F, Exynos 8895)

**Discontinued:** the iOS 16.5 port gets no more updates or fixes; work goes on with [iOS 27](../../README.md).

iOS 16.5 (20F66) on the Galaxy S8+. **It runs**: tested on one phone, an SM-G955F, in December 2026. Android's BOOT and SYSTEM partitions are replaced and USERDATA is erased for iOS's data; keep a backup.

What it is built from, and for what: [Credits](../../README.md#credits).

## What works (December 2026)

| | State |
|---|---|
| Home screen, touch, keys, gestures | works |
| GPU (Mali-G71, Mesa Panfrost) | works |
| Wi-Fi, Bluetooth (audio too) | works |
| Speaker | works; the earpiece plays along, quietly |
| Vibration, flashlight (4 levels) | works |
| Rotation sensors | works, after `get-firmware.sh` (below) |
| Settings and files survive a reboot | works (USERDATA) |
| Microphone | does not work: records a loud hiss that keeps growing, a voice cannot be heard over it |
| Front camera | works: opens instantly and runs smoothly (1632x1224) |
| Video recording | records, but a recorded video takes a very long time to save |
| Rear camera | does not work: no picture yet ([what was done and tried](#the-rear-camera-what-was-done-and-tried)) |
| Power off | does not work: the slider leaves the phone hanging on the frozen SpringBoard loading screen. Hold Power + Volume Down to restart it |
| Calls, mobile data | not set up by this port |

## The rear camera: what was done and tried

**Where it stands: no picture.** Work on it was paused on 20 December 2026. It is off by default, so the Camera app uses the
front camera; `cam_s8p_rear=1` turns it on for testing.

The S8+'s rear sensor (Samsung S5K2L2) does not talk to the processor directly. Its picture goes through a second chip, the
73C3 "companion", which needs its own firmware loaded each time the camera starts. The wiring and start-up order follow the
mainline Linux work for the Exynos 8895 (proshiv85-byte/exynos8895-mainline), where this camera does stream.

What gets as far as working:

- power, clocks and resets for the sensor, the companion and the image stabiliser, in the order they need;
- both chips answer on the bus and give the right IDs;
- the companion's firmware (228,944 bytes) uploads over SPI, with its checksum read back from the chip;
- the companion starts and reports its version, **but only some of the time**.

What is still wrong:

- on some starts the firmware never comes up;
- when it does come up, **no frame reaches the processor**.

What was tried:

| Tried | Result |
|---|---|
| Resetting the companion and sending the firmware again | did not help when it failed to start |
| Turning everything off for half a second, then starting once more | in the driver; no picture |
| Raising the companion's core voltage from 0.8 V to 0.825 V | no better |
| Speeding up the control bus (each write took about 12.6 ms, so the sensor's settings took 12 s) | the driver now measures the bus and sets its speed; no picture |
| Configuring the companion straight before the sensor starts, in the Linux driver's exact order | no picture |
| Telling the companion there is no calibration data, and turning its HDR and autofocus statistics off | no picture |
| Reading the companion's error and frame counters, and its bypass mode, to find where the picture stops | built in for the next attempt; the cause has not been found |

The code is `rear73_*` and `r73_*` in `drivers/camera/exynos/hakios.exynos_camera_8895.c`. To work on it you also need the
73C3 firmware and the S5K2L2 register tables, which are placeholders here (below). A good place to start is why the
firmware comes up only some of the time.

## Not in this repository

- **Apple's files.** You supply your own iPhone X iOS 16.5 IPSW; `build-on-pc.sh` takes what it needs from it.
- **Vendor firmware and register tables.** `hakios.shub_fw_8895.h`, `hakios.c73c3_fw_s8p.h` and `hakios.s5k2l2_setb.h` are placeholders.
  Run `devices/dream2lte/get-firmware.sh` once: it downloads the Wi-Fi and
  rotation sensor firmware from public projects that host it and checks each file. Bluetooth's comes from your own phone
  (`/vendor/firmware/bcm4361B0_*.hcd`, into `../fw-bt`). The rear camera's is only for people working on that driver.
- **Your Bluetooth address.** `bt_addr=` in `builtin-args.txt` is a made-up one; put your phone's own there.
- **The built kernel and UEFI.** Build them yourself: `xnu/xnu-8796-dream2lte.patch` holds the changes this port makes to
  the XNU 8796 tree itself (apply it on the Scion fork at `745c2ea`, after `xnu/sync-drivers.sh`).

This repository has been put together from the tree the phone runs, with the above taken out. That exact cleaned-up tree has
not itself been built and flashed yet, so expect to fix small things.

## The command line it runs with

`loader_return_after=0 epoch=<now> loader_platform=dream2lte ufs_native=4 ufs_write=1 var_hfs=ufs_USERDATA_data cpus=8
system_apfs=ufs_SYSTEM ca_vbl=1 max77705_haptic=1 torch=3 bt=7 wdt=0 cam=5`, plus what `builtin-args.txt` builds into the
kernel. **Do not use `sweetreboot=` or `sweetwdog=` on this phone**: their buffer at 0xFED14000 is the S9's, and is the
modem's memory here.

## The S8+'s hardware, and what drives it

The facts come from Samsung's own S8+ kernel source (`acroreiser/android_kernel_samsung_universal8895`,
`exynos8895-dream2lte_*.dts*`).

| Part | In the S8+ | What this port does |
|---|---|---|
| Touch controller | STM FTS8CD56 at 0x49 on hsi2c_23 | its own driver, `drivers/input/touch/hakios.stm_fts.c` (`stm_fts=1`) |
| Touch supplies | S2MPS17 LDO34 and LDO35 (3.3 V), not left on by the boot loader | the touch driver switches them on |
| Battery | 3500 mAh | its values in `hakios.max77705.c` |
| Panel | S6E3HA6 "dream2", 1440x2960 | the boot loader's gamma is kept |
| Vibration motor | PWM-driven, with the S8+'s own duty | works (`max77705_haptic=1`) |
| Rear camera | S5K2L2 behind the 73C3 companion | unfinished (above) |

## Files

- `xnuloader/platforms/dream2lte.c`: the loader's platform (`loader_platform=dream2lte`).
- `devices/dream2lte/`: `device.conf`, `configs/dream2lte_defconfig` + `dream2lte.config`, `mkimage.sh`. The UEFI is the one in `devices/dreamlte/prebuilt`, the Exynos 8895 target Mu-Silicium has.
- `drivers/input/touch/hakios.stm_fts.c`: the touch driver, registered in `drivers/map`, `drivers/input/conf`,
  `hakios.input.c` and `hakios.stubs.c`.
- The Exynos 8895 drivers that check the phone's name (Wi-Fi, PCIe, Bluetooth, ABOX, MAX98506, CS47L93, cpufreq, TMU,
  MAX77705) accept `dream2lte`, whichever way the name reaches them: `/arm-io`'s `device_type` (`dream2lte` from
  the loader, `dream2lte-io` from the shim's ADT) or `loader_platform=`.
- For the other boot route, a shim (Floppikrob/ios-galaxy-s8): `floppi-dream2lte.patch` adds `BOARD=dream2lte` to `shim/dreamlte/build.sh`,
  `tools/dreamlte/make-boot.sh` and `tools/mkadt_dreamlte.py --board`.

## First run


1. Use your **own** S8+'s stock `BOOT.img`: the image takes its header and device tree from it.
2. Build the boot image with `devices/dream2lte/mkimage.sh` (`build-on-pc.sh` does it for you).
3. On the kernel's command line: `stm_fts=1`. Leave Wi-Fi, Bluetooth and audio arguments out
   of the first run; add them once the home screen and touch work.

What to look for in the log (`/proc/last_kmsg` or the sweetlog from TWRP):

- `stm_fts: LDO35 (tsp_avdd) ... on` and `LDO34 (tsp_io) ... on`: the touch has power.
- `stm_fts: chip id 36 70 ... (an FTS)`: the chip answers.
- `stm_fts: step 6: watching`: touch is running. `stm_fts_trace=20` logs the first 20 touches with their position.

If the chip does not answer: try `stm_fts_rs=0` (a STOP between write and read), then `stm_fts_cal=0`.
`stm_fts_steps=N` stops after step N (1 to 6) to narrow down where it fails.

Also check the RAM banks once: in TWRP, `adb pull /sys/firmware/fdt` and compare its `memory@` nodes with
`xnuloader/platforms/dream2lte.c`.
