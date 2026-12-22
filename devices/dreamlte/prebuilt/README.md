# Galaxy S8 / S8+: prebuilt UEFI

What `mkxnuimg.py` (`UEFI_TARGET=dreamlte` or `dream2lte`) takes when there is no `Mu-Silicium/` built here.

| File | What |
|---|---|
| `SILICIUM_UEFI.fd` | Mu-Silicium's `dreamlte` platform with HakiOS's XNU loader hook, RELEASE |
| `BootShim.bin` | Silicium's boot shim with HakiOS's payload copy: `FD_BASE=0xC9000000 FD_SIZE=0x200000 PAYLOAD_BASE=0xF0000000` |
| `mkbootimg.py`, `ramdisk` | Silicium's (`Resources/Scripts`, `Resources/ramdisk`) |

Built from [Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium) at `0842714` (2026-12-11, the first with
`dreamltePkg` and `S5E8895Pkg`), with hakios-uefi `1c6522893266`'s changes: `hakios.patch`'s BootShim.S and Sec.c hunks as
they are, its BootManager.c, BootManagerLib.inf and SiliciumPkg.dsc.inc hunks made again by hand on the newer files (the
same lines: `XnuLoaderMain ()` in `PlatformBootManagerUnableToBoot`, `XnuLoader.c` and its libraries and protocols, the
vendor "HakiOS"), `files/` and `branding/banner.py`. `python3 build_uefi.py -d dreamlte -r RELEASE`, then
`make -C BootShim REQUIRES_KERNEL_HEADER=1 FD_BASE=0xC9000000 FD_SIZE=0x200000 'CFLAGS=--target=aarch64-linux-gnu -DPAYLOAD_BASE=0xF0000000'`.
The S8+ boots the same image: the same memory map and panel size. Run on the S8+ (December 2026). `SILICIUM_UEFI.fd` itself is not in the repository: build it as above.
1dcaa2cb0f104d0a40fd3fd8a7dab85664a4e83d980b3c3206d58491dba14398  devices/dreamlte/prebuilt/SILICIUM_UEFI.fd
14fd4249d611364da82093a0fcfd3129c009ddc06c8945f5bcf76bae941b812a  devices/dreamlte/prebuilt/BootShim.bin
