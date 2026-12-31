# The CalicOS source tree (`src/`)

`src/` is the whole operating system as source: every file of an installed CalicOS disk, laid
out exactly as on a machine's C: drive (`System/`, `Programs/`, `Games/`, `Home/`, `etc/`,
`Downloads/`, and the start-up files at the top). Edit the system here. The offline build
(ROADMAP priority one) makes a bootable disk from it and nothing else.

## How it is stored

- Files are stored unpacked. On a CalicOS disk most of them are packed (TempleOS's `.Z`
  format); `src/PACKED.TXT` lists those, and the build packs them with `tools/calicos_compress.py`,
  which writes exactly what TempleOS writes.
- Not stored, because the build makes them: `Kernel.BIN.C`, `0000Boot/`, the compiler binary
  and the symbol maps (`System/Compiler/Compiler.BIN`, `*.MAP`), `EFI/` and the Mac's
  `boot.efi` (the loader, compiled from `src/System/Boot/UEFI`).
- Not stored, because each machine has its own: `Logs/`, `Temp/`, `Home/Registry.HC`,
  `etc/Settings.TXT`, `etc/Network.TXT`, `etc/Firewall.TXT` (made at first start).
- Never stored: `etc/ssh/Keys.HC`, the SSH keys. Only a KEYS=1 build includes it
  (`tools/ssh-keys.py` creates the ignored file).
- `System/Kernel/BlkDev/DskNVMe.HC` says `KREV-dev`; the build puts the git revision there.

## Where it came from (29 December 2026)

Until this date the repo held only CalicOS's own parts, and the build patched a separate copy
of TempleOS 5.03 (cia-foundation/TempleOS, commit c26482b) with them, using
`legacy/kernel/kernel_overlay.py`, `legacy/tools/remove_features.py`, `legacy/tools/relayout.py` and
`legacy/tools/fix_pictures.py` (pictures repaired from the original 5.03 disc). `src/` is the result
of that build at repo commit 835cae7 (image templeos-598fa56), taken from the image's second
partition (D:, the clean installed copy), unpacked.

It was then checked against both machines, file by file (SHA-256 of the unpacked contents,
`docs/SOURCE-TREE.md` history): 737 files identical on the HP, the MacBook and `src/`. The
differences were older versions of files `src/` has newer, generated files, per-machine settings,
`.old` backups, and the leftovers of earlier layouts. Nothing that existed only on a machine was
lost: the MacBook's start-up files (`mach_kernel`, `System/Library/CoreServices/
SystemVersion.plist`) are now in `src/`, and the development scripts found in the machines'
`C:/Home` are in `tools/hp/` and `tools/mac/`.

TempleOS was written by Terry A. Davis and placed in the public domain. It is the historical
origin of this tree, not a build input.
