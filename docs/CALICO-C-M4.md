# The loader up to ExitBootServices, and its test

[M4](CALICO-C-UEFI.md#m4-port-everything-visible-before-exit) is the C loader's work
before the kernel is read, in Calico C. It then returns to the firmware. Images still
start with `tools/uefi/loader.c`.

| File in `src/System/Boot/UEFI` | Contents |
|---|---|
| Loader.HC | The project: `efi_main` and the temporary M4 ending |
| LdrState.HC | `CLdr`, the loader's variables, in zero-filled .data |
| LdrText.HC | Text, log, start menu, Apple's console mode |
| LdrFiles.HC | TOSLOAD.TXT, TRYNEW, finding the kernel, failures |
| LdrVideo.HC | VIDEO.TXT, VIDEONEW.TXT, GOP mode |
| LdrSplash.HC, SplashArt.HC | Start-up picture and its timer; the data, made by `tools/branding/splash.py` |
| LdrVars.HC | Boot0080, BootOrder, Apple's variables: decisions first, then reading and writing |

## Left for M5 and M6

- Reading the kernel. M4 opens it and checks its size, so "no kernel file" and "kernel too
  big" are there. "Low memory in use", "kernel read" and "kernel layout" are not.
- The memory map, page tables, handoff and every log line after "Loading kernel...".
- Leaving boot services, the white and green markers, the watchdog and the jump. After
  TRYNEW the log says "watchdog armed", as the C loader's does at that point, but M4 arms
  nothing and starts no kernel. It does delete TRYNEW.

`LdrSplashEnd` belongs to M4: it closes the timer, looks at the keyboard once more and sets
the "picture is up" bit. M6 must call it just before the last memory map. `LdrM4End` in
Loader.HC goes away then. It leaves the picture for 3 s, prints what M5 would get and
waits 3 s more.

## Test

```sh
python3 tools/tests/efi_m4.py build/calicos-$(git rev-parse --short HEAD).raw
```

About seven minutes. `--only menu-1,apple` runs some cases, `--again` skips the compile. It
works in `build/vm/efi-m4` on new disks and copies of OVMF_VARS.

The image's own C loader and the new one start under OVMF with equal disks, variables and
keys. The C loader is not modified. It gets the image's kernel with the 32-bit entry
replaced by "write a letter to port E9 and stop", so its handoff can be read from memory.
For each start these must be equal:

- TOSLOAD.TXT and the text on the console, up to "Loading kernel..." or to "Halted."
  (only the addresses of the loader and its stack may differ)
- all other files on the disk
- BootOrder and every Boot#### in OVMF's variable store, byte for byte
- menu choice, old or new kernel, and the 40 bytes about the screen
- the picture, pixel for pixel, where there is one

Cases that need other firmware use [MockFw.HC](../tools/tests/uefi/MockFw.HC). It puts its
own variables, vendor name, Apple console protocol or GOP in the firmware's tables and then
starts either loader. It writes down each SetVariable with its data, the console mode, the
screen clearing, the GOP mode and the watchdog call, in order. These must be equal too.

The cases also check their main result by themselves, in case both loaders are wrong.
Three have no C counterpart: a key while the picture is up, the picture's time-out
(shortened from 30 to 2 s), and the return to the firmware.

30 Dec 2026, image 120688d (full build): all 49 cases passed. With deliberate mistakes in the
colours, the variable attributes and the choice of mode, the five affected cases of six failed.

## Not tested

- Real firmware. The Apple cases are OVMF with Apple's name and a mock protocol.
- A held Shift key, a full log (16 KiB), and firmware without a timer.
- Write errors in the middle of a file.
