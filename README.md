# iOS on the Galaxy S8+ (`dream2lte` / SM-G955F)

A port of iOS to the **Samsung Galaxy S8+ (`SM-G955F`, Exynos 8895, Mali-G71)**, running on a real phone. Two versions:

- **iOS 27.2.1** (24B156): in active development
- **iOS 16.5** (20F66): **discontinued**. It stays here as it is and gets no more updates or fixes.

**Only for the Galaxy S8+ (SM-G955F).** Do not flash it on any other phone.

- **Not a ready-made download.** You need your own IPSW from Apple: iPhone X for iOS 16.5, iPhone 11 for iOS 27. Nothing of
  Apple's and no Samsung or Broadcom firmware is stored in here. For iOS 16.5, `devices/dream2lte/get-firmware.sh` downloads the
  Wi-Fi and sensor firmware for you.
- **It replaces Android** and erases USERDATA. Back up BOOT, SYSTEM and EFS in TWRP first.
- **The published sources have not been built and flashed in exactly this form.** iOS 27 has no installer yet.

## What works (one SM-G955F, December 2026)

| Area | iOS 16.5 (discontinued) | iOS 27.2.1 |
|---|---|---|
| **Home screen, gestures** | **Works** | **Works** |
| **CPU** | **Works**, 8 cores | **Works**, 8 cores |
| **Stability** | – | **Mostly stable**: crashes very rarely, for example when the front camera stays open for too long |
| **Touch, keys** | **Works** | **Works** |
| **GPU (Mali-G71)** | **Works** (Mesa Panfrost) | **Works** (Metal) |
| **iOS keyboard** | – | **Works** |
| **Battery** | – | **Works**: percentage, state and USB connection are shown |
| **Heat** | – | **Fine** |
| **Wi-Fi, Bluetooth** | **Works**, Bluetooth audio too | **Works** |
| **Speaker** | **Works**; the earpiece plays along, quietly | **Works** |
| **Vibration, flashlight** | **Works** | **Works** |
| **Sensors** | **Works**: rotation | **Works**: rotation, compass, light and proximity sensor |
| **Screen brightness** | – | **Works**, automatic brightness too |
| **Video playback** | – | **Works**, smooth, with the phone's own video decoder |
| **Front camera** | **Works** | **Works** |
| **Video recording** | **Partial**: saving takes very long | not tested |
| **Microphone** | **Broken**: loud hiss | **Works** |
| **Power off** | **Broken**: hold Power + Volume Down to restart | **Works** |
| **Calls, SMS, mobile data, hotspot** | – | **Do not work** |
| **Apple Account, App Store, other Apple services** | – | **Do not work** |
| **Passcode, Face ID, Wallet** | – | **Do not work** |
| **Rear camera** | **Broken**: no picture, [what was tried](devices/dream2lte/README.md#the-rear-camera-what-was-done-and-tried) | **Broken** |

## Made for the S8+

- the touch driver for its STM FTS8CD56 controller, which also switches on the touch chip's power;
- the loader platform, device files and kernel configuration (`dream2lte`);
- sound through the bottom speaker and the earpiece together;
- vibration, the flashlight's four levels and the battery's values;
- the sensor hub's power-up on this phone, and the screen's frame timing;
- the lighter front camera mode, and the unfinished rear camera driver.

For iOS 27 also:

- the instructions iOS 27 needs and these processor cores lack (ARMv8.1 atomics, half precision, RDM), done in software;
- the Metal driver's changes for the Mali-G71, and the phone's own video decoder;
- the microphone, and automatic brightness from the phone's light sensor;
- the proximity sensor, for apps that ask for it (a small test app is in `ios27/userland/proxtest`);
- apps get motion and compass data without Apple's motion chip, from the phone's own sensors;
- libraries for SpringBoard, the window server, sound, brightness and Bluetooth.

## Where things are

**iOS 16.5** (discontinued) is the repository itself: [devices/dream2lte/README.md](devices/dream2lte/README.md) has the details and build notes.

**iOS 27** is in [ios27/](ios27):

- `kernel/s8plus-ios27.patch`: the kernel changes, against commit `2a41aed742c45c82178c116e86ff37c5712c1c37` of
  [Scion-Project/xnu](https://github.com/Scion-Project/xnu).
- `kernel/drivers/`: driver files that differ from [scion-kernel](https://github.com/Scion-Project/scion-kernel) `7b94c047`. Copy
  the rest with that repository's `profiles/ios-27.copy`, then these over them.
- `userland/`: the libraries put into iOS's programs, and their settings in `extra/`.
- `metal/`: the Metal driver's changes and build. `driver27.py` is untested and not used.
- `tools/`: writing a build to the phone, reading its log, looking things up in the system's code.

The iOS 27 build scripts have one machine's folders in them and need adapting. You have to supply
`hakios.exynos8895_acpm_dvfs_fw.h` (from `exynos8895_acpm_dvfs.fw.ihex` in Samsung's 8895 kernel source) and the phone's own Wi-Fi,
Bluetooth and sensor hub files. A few small changes to the system's own files are not published yet.

## Documentation and licences

The shared kernel's documentation is in [docs/](docs/index.md). It is general, not about the S8+: for
this phone use the S8+ page above.

Licences: [LICENSE](LICENSE), [LICENSING.md](LICENSING.md), [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md),
[NOTICE](NOTICE), [LEGAL.md](LEGAL.md). For `ios27/userland/`: its own
[LICENSE.hakios](ios27/userland/LICENSE.hakios) and each file's header. This is an experiment and is not affiliated with Apple or Samsung.

## Credits

The projects this S8+ port uses, and for what:

| Project | Used here for |
|---|---|
| [HakiOS](https://github.com/oosexgang/hakios-xnu-kernel) | the original port of Apple's open-source XNU kernel to Android phones, and its drivers |
| [Scion](https://github.com/Scion-Project/scion-kernel) | the kernel, loader, tools and Exynos drivers, built on HakiOS |
| [Wiktor Wdowiak's Galaxy S8 port](https://github.com/WiktorWdowiak/s8-ios) | the starting code for the Exynos 8895 processor |
| [olivia-hye/scion-greatlte](https://github.com/olivia-hye/scion-greatlte) (Galaxy Note8) | the Mali-G71 drawing fix, the sensor hub and the front camera driver |
| [Floppikrob/ios-galaxy-s8](https://github.com/Floppikrob/ios-galaxy-s8) | how the boot image is packed on the phone's own BOOT image, and the charger's bus setup |
| [proshiv85-byte/exynos8895-mainline](https://github.com/proshiv85-byte/exynos8895-mainline) | the rear camera's wiring and start-up order (not working yet) |
| [acroreiser/android_kernel_samsung_universal8895](https://github.com/acroreiser/android_kernel_samsung_universal8895) | Samsung's S8+ kernel source, read for hardware facts only |
| [Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium) and [hakios-uefi](https://github.com/oosexgang/hakios-uefi) | the UEFI that starts the loader |
| [Mesa](https://www.mesa3d.org/) (Panfrost) | drawing on the Mali-G71 |

These projects have their own credits and sources; see their pages.
