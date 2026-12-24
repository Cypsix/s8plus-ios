# iOS 16.5 on the Galaxy S8+ (`dream2lte` / SM-G955F)

An iOS 16.5 (20F66) port for the **Samsung Galaxy S8+ (`SM-G955F`, Exynos 8895, Mali-G71)**. It runs on a real phone:
home screen, touch, GPU, Wi-Fi, Bluetooth, sound and the front camera.

**Only for the Galaxy S8+ (SM-G955F).** Do not flash it on any other phone.

- **Full S8+ page (what works, limits, how it is built):** [devices/dream2lte/README.md](devices/dream2lte/README.md)
- **Not a ready-made download.** You need your own iPhone X iOS 16.5 IPSW. Samsung's Wi-Fi and sensor firmware is
  downloaded for you by `devices/dream2lte/get-firmware.sh`; neither it nor anything of Apple's is stored in here. This published tree has not been built and flashed in exactly this form yet.
- **iOS 27 on the S8+ is being worked on:** sources and state in [ios27/README.md](ios27/README.md). Not a release.
- **It replaces Android** and erases USERDATA. Back up BOOT, SYSTEM and EFS in TWRP first.

## Galaxy S8+ status (one SM-G955F, December 2026)

| Area | State | Details |
|---|---|---|
| **Home screen, gestures** | **Works** | settings and files survive a reboot (USERDATA) |
| **CPU** | **Works** | 8 cores |
| **Touch, keys** | **Works** | a new driver for the S8+'s STM FTS8CD56 (`hakios.stm_fts.c`) |
| **GPU (Mali-G71)** | **Works** | Mesa Panfrost |
| **Wi-Fi, Bluetooth** | **Works** | Bluetooth audio too |
| **Speaker** | **Works** | the earpiece plays media along with it, quietly |
| **Vibration, flashlight** | **Works** | 4 flashlight levels |
| **Rotation sensors** | **Works** | run `devices/dream2lte/get-firmware.sh` once before building |
| **Front camera** | **Works** | opens instantly and runs smoothly (1632x1224) |
| **Video recording** | **Partial** | records, but a recorded video takes a very long time to save |
| **Microphone** | **Broken** | records a loud hiss that keeps growing; a voice cannot be heard over it |
| **Power off** | **Broken** | the slider does not turn the phone off: it hangs on the frozen SpringBoard loading screen. Hold Power + Volume Down to restart it |
| **Rear camera** | **Broken** | no picture. The sensor and its companion chip answer and the firmware loads, but it starts only some of the time and no frame has come through: [what was tried](devices/dream2lte/README.md#the-rear-camera-what-was-done-and-tried) |

## Made for the S8+

- the touch driver for its STM FTS8CD56 controller, which also switches on the touch chip's power;
- the loader platform, device files and kernel configuration (`dream2lte`);
- sound through the bottom speaker and the earpiece together;
- vibration, the flashlight's four levels and the battery's values;
- the sensor hub's power-up on this phone, and the screen's frame timing;
- the lighter front camera mode, and the unfinished rear camera driver.

Details and build notes: [devices/dream2lte/README.md](devices/dream2lte/README.md).

## Documentation and licences

The shared kernel's documentation is in [docs/](docs/index.md). It is general, not about the S8+: for
this phone use the S8+ page above.

Licences: [LICENSE](LICENSE), [LICENSING.md](LICENSING.md), [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md),
[NOTICE](NOTICE), [LEGAL.md](LEGAL.md). This is an experiment and is not affiliated with Apple or Samsung.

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
