# iOS 27 on the Galaxy S8+ (SM-G955F, `dream2lte`) - work in progress

iOS 27 (24B156, the iPhone 11's `N104AP` system) on a real Galaxy S8+ (Exynos 8895, Mali-G71). It starts, shows the home screen and
is used on one phone, but it is **an experiment in daily change, not a release**: there is no ready-made image and no installer here.
The finished port in this repository is the iOS 16.5 one ([main page](../README.md)).

Nothing of Apple's is in here, and no Samsung or Broadcom firmware.

## State, 24 December 2026 (build s25)

| Area | State |
|---|---|
| Home screen, gestures, Settings, Safari | work |
| CPU | all 8 cores; the newer CPU instructions iOS 27 uses are done in software |
| GPU | Mali-G71 through [mali-metal](https://github.com/Scion-Project/scion-kernel) with metal2vulkan and Mesa PanVK behind it |
| Touch, keys, vibration, flashlight | work |
| Wi-Fi, Bluetooth | work |
| Rotation and motion sensors | work; the turned screen's picture was corrected in s23 and not looked at since |
| Brightness | works |
| Sound | works through the speaker |
| Front camera | works |
| Video | the phone's own H.264 decoder runs; playback in Safari was still uneven in s22, the fixes since (s23, s25) are not judged yet |
| App icons | those with overlapping layers come out wrong when the GPU draws them; s25 draws icons without it (not judged yet) |
| Silent mode pill | its text is too large; s25 holds it to 13 points and logs the cause (not judged yet) |
| Microphone, Voice Memos | poor |
| Rear camera | does not work |
| Auto-brightness, proximity, compass | not started |

"Not judged yet" means built and started in QEMU, not yet seen on the phone.

## What is where

- `kernel/s8plus-ios27.patch` - everything changed in Scion's XNU 12377, against commit `2a41aed742c45c82178c116e86ff37c5712c1c37` of
  [Scion-Project/xnu](https://github.com/Scion-Project/xnu).
- `kernel/drivers/` - driver files as built where they are not the same as in
  [scion-kernel](https://github.com/Scion-Project/scion-kernel) `7b94c047` (our changes, or another version of the same file).
  Copy the rest with that repository's `profiles/ios-27.copy`, then these over them.
- `userland/` - the libraries put into iOS's programs: SpringBoard (`sbwall.m`, `pill1.m`, `quick1.m`, `torch27.m`, `sbfps.m`,
  `idle1.m`, `settings1.m`), the window server (`sbca.c`, `eagl.c`), video (`video/mfc27.c`), brightness, sound, Bluetooth;
  `extra/` has the settings.
- `metal/` - changes to the Metal driver and its build. `driver27.py` is untested and not in any build.
- `tools/` - what writes a build to the phone, reads its log, and looks things up in the system's code.

The build scripts are the ones used, with that machine's folders in them; they need adapting. Two files are missing on purpose, both
Samsung's: `hakios.exynos8895_acpm_dvfs_fw.h` (made from `exynos8895_acpm_dvfs.fw.ihex` in Samsung's 8895 kernel source) and the rear
camera companion's firmware (a placeholder is in its place). The Wi-Fi, Bluetooth and sensor hub files are read from the phone's
own storage. A handful of small changes to the system's own files are not published yet.

## Found out on the way

- The S8+'s cores (Cortex-A53, Exynos M2) lack instructions that iOS 27 uses everywhere (ARMv8.1 atomics, half-precision, RDM). The
  atomics are rewritten in the system's code beforehand; the others are done by the kernel (`osfmk/arm64/sweet_fp16.h`).
- Parts of the kernel started for the Galaxy S9 only are silently skipped on the S8+. The camera, sensors and Bluetooth all "did
  nothing" at first for this reason.
- Video stuttered partly because a surface's use count was shared by everybody: a picture still on the screen was
  given back to the decoder. Scion's kernel got the same fix on 24 December 2026.

## Licences and credits

Kernel changes: APSL 2.0 as XNU itself, new drivers MIT-0 where the file says so; userland as in `userland/LICENSE.hakios` and each
file's header. Built on [HakiOS](https://github.com/oosexgang/hakios-xnu-kernel) and
[Scion](https://github.com/Scion-Project/scion-kernel) (the Galaxy S9 port of iOS 27, its Metal driver and most drivers),
[olivia-hye/scion-greatlte](https://github.com/olivia-hye/scion-greatlte) (Exynos 8895), [Mesa](https://www.mesa3d.org/) and the
projects on the [main page](../README.md#credits). Not affiliated with Apple or Samsung.
