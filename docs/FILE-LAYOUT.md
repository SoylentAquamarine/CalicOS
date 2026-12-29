# Disk layout history

For the current layout see [the source tree](SOURCE-TREE.md). These notes describe the original migration.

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

1. A build step (like `legacy/tools/remove_features.py`) rewrites every path in TempleOS's text files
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
