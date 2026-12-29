# The folder layout: what is on the disk, and where it would go

Roadmap item 8, [File system review](../ROADMAP.md#file-system-review). **This is a proposal. Nothing has been moved.** The roadmap says nothing moves until Steve agrees, so the open questions are listed at the end.

Made on 28 December 2026 from the CalicOS build 8de3577 (the C: drive of the image, 2 GB).

## What is on the disk today

"Ours" is what CalicOS added. "TempleOS" came with TempleOS 5.03. Sizes are rounded.

### The top of C:

| Item | Ours or TempleOS | What it is | Size |
|---|---|---|---|
| `Kernel.BIN.C` | TempleOS, rebuilt by us | The kernel the loader starts | 230 KB |
| `0000Boot/` | TempleOS | Old BIOS start-up: `0000Kernel.BIN.C`, `BootMHD2.BIN.C`, `OldMBR.BIN.C` | 190 KB |
| `EFI/BOOT/BOOTX64.EFI` | Ours | The UEFI loader with the boot menu | 34 KB |
| `StartOS.HC.Z` | TempleOS | The first file the kernel compiles | 1 KB |
| `MakeHome.HC.Z`, `HomeSys.HC.Z`, `HomeKeyPlugIns.HC.Z`, `HomeLocalize.HC.Z`, `HomeWrappers.HC.Z` | TempleOS, `HomeSys` changed by us | Start-up files for the user. `HomeSys` opens the start-up screen | 4 KB |
| `Once.HC.Z` | TempleOS | Runs once at start-up; ours is `Home/Once.HC` | 1 KB |
| `PersonalMenu.DD.Z`, `PersonalNotes.DD.Z` | TempleOS | The personal menu and notes | 15 KB |
| `BootLog.TXT` | Ours | The start-up log | 2 KB |
| `Tmp/ScrnShots/` | TempleOS | Screenshots. Empty | |

### TempleOS's folders

| Folder | Files | Size | What it is |
|---|---|---|---|
| `Kernel/` | 79 | 500 KB | Kernel source, with our changes (NVMe, SATA, USB, display) |
| `Compiler/` | 37 | 410 KB | The compiler |
| `Adam/` | 119 | 26.8 MB | The rest of the system: windows, documents, graphics, controls. 26 MB of it is the AutoComplete word list (`Adam/AutoComplete/ACDefs.DATA`) |
| `Apps/` | 73 | 310 KB | Programs and games: Budget, KeepAway, Logic, Psalmody, Span, Strut, TimeClock, Titanium, ToTheFront, Vocabulary, X-Caliber, GrModels |
| `Demo/` | 211 | 1.3 MB | Examples, games and lectures |
| `Doc/` | 95 | 280 KB | The manual |
| `Misc/` | 17 | 220 KB | The tour, the test suite, the installer (`OSInstall`), `DoDistro`, `PCIDevices.DD` |
| `Downloads/` | 6 | 80 KB | `Linux/` (CALICOSZ, a Linux tool for TempleOS's compressed files), `TemplarLetters/TSheikhs`, empty `Songs/` |

### Ours, all in `C:/Home` today

| Folder or file | Files | What it is |
|---|---|---|
| `Home/Drivers/` | 21 | The hardware layer and every driver, `MakeDrivers.HC` loads them |
| `Home/Net/` | 19 | The network, the firewall and the clock |
| `Home/Ssh/` | 5 | The SSH server, its encryption, and `Keys.HC` (the allowed key: secret) |
| `Home/Settings/` | 5 | The Settings window and its pages, the logo |
| `Home/Help/` | 6 | Help pages for Settings, network, sound, drivers |
| `Home/Desktop/` | 2 | Copies of `Classic.HC` and `Once.HC` (see below) |
| `Home/Classic.HC` | | The desktop |
| `Home/Once.HC.Z` | | Our start-up: boot log, drivers, network, desktop |
| `Home/NetBoot.HC`, `Home/BootLog.HC` | | Network start-up and the boot log writer |
| `Home/FwRules.TXT` | | Firewall rules: a system setting |
| `Home/Registry.HC.Z` | | TempleOS's registry |
| `Home/MakeHome.HC.Z`, `Home/DoDistro.HC.Z` | | TempleOS's |
| `Home/Settings.TXT` (made at first use) | | Saved settings: system-wide ones and personal ones together |

### Found on the way

- **`Home/Desktop/` holds a second copy** of `Classic.HC` and `Once.HC`. Only the ones in `Home/` are used. One copy should go.
- **The AutoComplete word list is 26 MB**, nearly all of the disk that is used. It is a dictionary for the editor's word completion. Worth asking whether it stays.
- **`Downloads/TemplarLetters/`** is a TempleOS text left over from what [REBRAND.md](../REBRAND.md) removes. **`Downloads/Songs/`** is empty.
- **System settings and personal ones are mixed:** `FwRules.TXT` and the time zone are system-wide but sit in the user's own `Home`.

## Where each one would go

Following the layout in the roadmap. "Stays" means the firmware or the start-up code needs it where it is.

| Today | Proposed | Why |
|---|---|---|
| `Kernel.BIN.C`, `0000Boot/`, `EFI/` | Stay | The firmware and loaders look for them there |
| `StartOS.HC.Z` | Stays | The kernel compiles it by name |
| `Kernel/` | `C:/System/Kernel` | Source of the system |
| `Compiler/` | `C:/System/Compiler` | |
| `Adam/` | `C:/System/Adam` for now | Renamed together with the other internal names in REBRAND.md, so it moves once |
| `Home/Drivers/` | `C:/System/Drivers` | |
| `Home/Net/`, `Home/Ssh/` | `C:/System/Network`, with `Ssh` inside it | |
| `Home/Ssh/Keys.HC` | `C:/etc/ssh/AllowedKeys.TXT` | A system setting, and secret. Text, not code |
| `Home/Settings/` | `C:/System/Settings` | The program. The settings themselves go to `C:/etc` |
| `Home/Help/`, `Doc/` | `C:/System/Help` | One place for help |
| `Home/Classic.HC`, `Home/Once.HC`, `Home/NetBoot.HC`, `Home/BootLog.HC` | `C:/System/Desktop` and `C:/System/StartUp` | System code, not the person's |
| `Home/FwRules.TXT` | `C:/etc/Firewall.TXT` | System-wide setting |
| Time zone, summer time, mouse, screen (in `Home/Settings.TXT`) | `C:/etc/` system-wide, or the person's `Config` | See CONTROL-PANEL.md for which is which |
| `Home/Registry.HC.Z` | Goes, once nothing reads it | Roadmap item 9 |
| `Apps/` | `C:/Programs` (Budget, TimeClock, Psalmody...) and `C:/Games` (KeepAway, Titanium, ToTheFront, X-Caliber...) | One folder each |
| `Demo/` | `C:/Programs/Examples`, its games to `C:/Games` | |
| `Misc/Tour`, `Misc/OSTestSuite` | `C:/System/Tests`, the tour with Help | |
| `Misc/OSInstall`, `Misc/DoDistro` | `C:/System/Install` | |
| `Downloads/Linux/` | Out of the image, into the repository's `tools/` | A Linux program, no use inside CalicOS |
| `Downloads/TemplarLetters/`, `Downloads/Songs/` | Go | Leftover and empty |
| `Home/Desktop/` (the copies) | Goes | Duplicates |
| `BootLog.TXT` | `C:/Logs/BootLog.TXT` | |
| `Tmp/` | `C:/Temp` | Emptied at every start |
| `Home/` itself | `C:/Users/Steve` (Desktop, Data, Config, ProgramData) and `C:/Users/Default` | The person's own folder, with nothing of the system left in it |
| The start-up files at the top (`MakeHome`, `HomeSys` and the rest) | `C:/System/StartUp`, except what the kernel opens by name | Checked one by one when moving |

## What has to change with it

All paths that are written in files change in the same step:

- `desktop/Once.HC` loads `C:/Home/Drivers/MakeDrivers` and `C:/Home/Net/MakeNetAll`
- `tools/build_reader.py` decides the folders on the disc (`dirs = {"drivers": "Drivers", ...}`)
- `tools/remove_features.py` and `kernel/kernel_overlay.py` (start-up files)
- The firewall (`C:/Home/FwRules.TXT`), the clock and Settings (`C:/Home/Settings.TXT`), the boot log
- The installer, and the update scripts used for the HP and the MacBook
- The HP and the MacBook: their files move once, in the same way, with the old ones kept until each has started

Then the move is tried in a VM first, then on the HP and the MacBook, as the roadmap says.

## Decided

Steve, 28 December 2026:

1. **The mapping above is right.** `Adam` moves to `C:/System/Adam` and keeps its name until the REBRAND.md renames. TempleOS's `Doc` joins our help in `C:/System/Help`.
2. **The 26 MB AutoComplete word list is left out** of the image. Word completion still knows code names.
3. **`Apps` is split** into `C:/Programs` and `C:/Games`, and `Demo`'s games go to `C:/Games` too.
4. **Drives:** `C:` holds everything, `D:` a rescue copy of the system that can be started if `C:` breaks, `E:` extra room if the disk has it.

## Progress

**Step 1, done 28 Dec 2026, tested in QEMU** (start-up, drivers, network, firewall, SSH, desktop):
our own files left `C:/Home`.

| Was | Now |
|---|---|
| `Home/Drivers`, `Home/Settings`, `Home/Help` | `::/System/Drivers`, `::/System/Settings`, `::/System/Help` |
| `Home/Net`, `Home/Ssh` | `::/System/Network`, `::/System/Network/Ssh` |
| `Home/Classic.HC` | `::/System/Desktop/Classic.HC` |
| `Home/Once.HC`, `Home/BootLog.HC`, `Home/NetBoot.HC` | `::/System/StartUp/`. `Home/Once.HC.Z` stays as two lines that include it, because TempleOS runs it by that name |
| `Home/FwRules.TXT`, `Home/NetCfg.TXT`, `Home/Settings.TXT` | `::/etc/Firewall.TXT`, `::/etc/Network.TXT`, `::/etc/Settings.TXT` |
| `Home/Ssh/Keys.HC` | `::/etc/ssh/Keys.HC` (still code; plain text is roadmap item 12) |
| `C:/BootLog.TXT` | `::/Logs/BootLog.TXT` |
| `Adam/AutoComplete/ACDefs.DATA`, `Downloads/TemplarLetters`, `Downloads/Songs` | Gone |

`::` is the drive the system started from, so a rescue start from D: uses D:'s own files.
A machine updated from an older system has its settings copied to `::/etc` once at start-up
(`System/StartUp/Once.HC`); the old files stay as a spare.

**Step 2, done 28 Dec 2026 in the build (image d70b244), tested in VirtualBox and QEMU:** TempleOS's own folders. Their paths are written about 3,300 times in some 400
TempleOS files, most of them help links (`::/Kernel` 1,927 times, `::/Demo` 630, `::/Doc` 331,
`::/Adam` 122, `::/Apps` 80, `::/Compiler` 43, `::/Misc` 37, `::/Tmp` 16). The kernel and the
compiler are compiled from these paths at every build, so it is done by the build, not by hand:

1. A build step (like `tools/remove_features.py`) rewrites every path in TempleOS's text files
   (`.HC`, `.HH`, `.DD`, `.PRJ`, `.IN`), and checks that no old path is left.
2. The same step writes a TempleOS script that moves the folders on the build disk, before the
   kernel and Adam are compiled.
3. Then a VM, then the HP and the MacBook, like step 1.

Found while building it: the boot installer running in Adam can't be loaded a second time (its
`BootHD` defines `BHD_CODE`), so `relayout.py` also writes a renamed copy, `RelayoutBoot.HC`, that
the build uses to compile and install the kernel from the new places. And TempleOS's install puts
copies of its start-up files in Home (`MakeHome` among them), which are found first, so those are
rewritten too. Our own `Home/Once.HC`, `HomeSys` and the personal files are left alone.

Not done yet: `Home` to `C:/Users` (waits for accounts, roadmap item 13), and the build's last
test (TempleHP) still finds an old-layout system on that VM's NVMe.

| Today | Moves to |
|---|---|
| `Kernel`, `Compiler`, `Adam` | `::/System/Kernel`, `::/System/Compiler`, `::/System/Adam` |
| `Doc` | `::/System/Help` (next to ours; no names clash, to be checked by the build step) |
| `Apps/KeepAway`, `Titanium`, `ToTheFront`, `X-Caliber`, all of `Demo/Games` | `::/Games` |
| `Apps/Budget`, `GrModels`, `Logic`, `Psalmody`, `Span`, `Strut`, `TimeClock`, `Vocabulary` | `::/Programs` |
| The rest of `Demo` | `::/Programs/Examples` |
| `Misc/Tour`, `Misc/OSTestSuite.HC` | `::/System/Tests` |
| `Misc/OSInstall.HC`, `Misc/DoDistro.HC` | `::/System/Install` |
| `Tmp` | `::/Temp` |
| `Home` | `::/Users/Steve`, with `::/Users/Default` (roadmap item 13, accounts, may change this) |
