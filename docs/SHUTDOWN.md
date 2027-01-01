# Shutting down and restarting

**State: built and tested in QEMU (1 January 2027). Not tried on the HP or the MacBook.** Asked for by Steve, 31 December 2026: "a graceful shutdown process that quiesces and closes read/writes and logs the event not just the kill command out of the blue, maybe a dim screen and dialog box for 5 seconds". And: "the power button soft tap should trigger the graceful shutdown and there should be standard power options in the control panel".

**In short.** There is one way down, `ShutDown` in `System/Adam/ShutDown.HC`. Everything that switches off or restarts goes through it. It writes who asked into the log, shows a box with a countdown at the desktop, lets programs end, writes the disks out, stops the log and only then resets or switches off.

```
ShutDown(SD_OFF);                       // switch off, after the wait set in the Control Panel (5 s)
ShutDown(SD_RESTART,0,"my program");    // restart without a wait; the text is for the log
Reboot;                                 // the same as the line above: the kernel's Reboot calls ShutDown
```

## Who comes through it

| Who | How | Wait |
|---|---|---|
| Start > Shut Down: power off, restart | `SDDo` in `Desktop/Classic.HC` calls `ShutDown` | the setting, 5 s |
| The power button, a short press | the task "Power" looks at the button five times a second | the setting |
| Ctrl-Alt-Del, once | the same task | the setting |
| The updater: "Restart now", "Go back", a trial that failed | `Update/Update.HC`, `StartUp/SlotWatch.HC` | none |
| Control Panel > Display: try a screen size | `Drivers/DispWin.HC` | none |
| `Reboot`, from anywhere: SSH (`Spawn(&Reboot,NULL,"Reboot");`, which `tools/hw_test.py` and `tools/push_update.py` send), the installer, old programs | the kernel's `Reboot` calls `ShutDown` | none |

The third choice of the Start menu's question, "Close the desktop", is as it was.

**Not through it, on purpose:**

- **Ctrl-Alt-Del pressed twice.** The second press, while a shutdown waits or runs, resets at once and saves nothing. This is the way out when the system hangs. The next start says that the stop wasn't clean
- **The power button held for four seconds.** The hardware switches off by itself
- **A crash.** The system stops where it is, and the log keeps a crash record ([LOGGING.md](LOGGING.md))
- **The watchdog** on the HP, and the loader's own reset
- **The debugger,** or any call with interrupts off: `Reboot` there is the bare reset (`RebootNow`)
- **`BootRAM`,** which starts another kernel from memory. It is a tool from TempleOS for building kernels

## The order

1. **The log.** One line: power off or restart, who asked, how long the wait is. In `System.log`, as a note
2. **The box,** only at the desktop. The screen dims, and a box in the middle counts down. **Esc** or **Cancel** stops everything, and that is logged too. **Enter** or the button "now" goes on at once. Tab and the arrow keys change the button
   - **Text that isn't saved.** If an editor window has text that differs from its file, the box names the windows (four at most, then "and N more") and doesn't count down. Enter is Cancel there. "Shut down anyway" loses the text, except in development windows: their text is kept aside and offered again at the next start
   - With nobody at a desktop (SSH, the text-only start) there is no box and no wait. Unsaved text is named in the log
3. **Programs end.**
   - Every window gets the key its close button sends (Shift-Esc), and 3 seconds
   - A ring 3 program that is still there gets its stop flag, which ends it at its next system call or timer tick, and 1 second
   - What is left is ended. First no program may begin a new file, writes that are going on finish (5 s at most), and every disk is locked. So no program is ended in the middle of a file. Each one is named in the log
   - **SSH:** the server stops listening. A session that is logged in reads "CalicOS is shutting down." and is closed (1 s)
   - **SQLite:** a database closes when its window's task ends. That is how it was. One that is still open after this step is named as skipped
4. **The disks.** For each disk in turn: lock it, write the part of its table that is held back, and tell the disk to empty its own cache. USB sticks too. 5 seconds a disk, 12 for all. Then **the log stops** and writes "Clean stop", so the next start doesn't say "without a clean stop" (3 s). Then every disk is locked for good and empties its cache once more
5. **The end.** A reset, or the power goes off. If the computer is still on two seconds later, the screen says "It's now safe to turn off your computer", as before

One note in the log says what the steps did, for example `Shutdown steps: 2 programs closed, SSH stopped, disks written out: C D; 81 ms; nothing skipped`.

**Every step has a limit,** so a program that hangs or a stick that doesn't answer can't keep the computer on. What was skipped is a warning in the log and a line in the box. With everything at its limit the whole way takes about 35 seconds. With nothing in the way it takes less than a second after the wait.

## Switching off

`System/Adam/Power.HC` reads two things from the computer's ACPI tables: the ports of its power registers, and the two numbers that mean "off". It doesn't run ACPI's own program code. `PowerRep;` shows what it found.

- **In QEMU** it switches off, started by BIOS and by UEFI
- **On the HP and the MacBook it has never been tried.** If the tables can't be found or the numbers aren't there, nothing is written to any port, and the screen says that it is safe to turn the computer off
- Started by UEFI, the tables are looked for in the memory that the firmware marks as ACPI's. A firmware that keeps them elsewhere isn't understood

## The power button

A short press sets a bit in one of those registers. The task "Power" reads and clears it five times a second. The bit's interrupt stays switched off at the interrupt controller, as the kernel leaves it, so nothing is raised that nobody handles.

- On a computer where the firmware still looks after the power hardware (most that start by BIOS, and QEMU), CalicOS asks it at the start to hand over. Every system that uses ACPI does this. **Not tried on real hardware.** After it, the firmware no longer reacts to the button itself
- Not in safe mode, and not while the setting is "do nothing": then ACPI is left alone until something is switched off. That is the way to keep CalicOS from the power hardware of a computer that doesn't take it well
- A computer whose button isn't of the simple kind (the tables say so) isn't watched. Control Panel > Power says which it is

## To check on the HP and the MacBook

Nothing of this was tried on them. In this order, with the watchdog armed on the HP first:

1. `PowerRep;` over SSH. It only reads. Expected: "ACPI: PM1 port ..., off 1, button 1". "off 0" means the tables weren't understood: then power off ends at the "safe to turn off" screen, and the button isn't watched
2. The second line of `PowerRep`: "ACPI mode" and "button watched". Both started by UEFI, the firmware has most likely handed ACPI over already (mode 1), and nothing had to be asked. If the mode is 0, CalicOS asked the firmware at the start, which is the step with the most risk on old hardware. A computer that takes it badly (fans, keys, a hang three seconds after the desktop): set the power button to "do nothing" or start in safe mode, and report it
3. Start > Shut Down > Restart: the box, then the restart, and `System.log` has "Clean stop"
4. Start > Shut Down > Shut down: the computer should go off. On the MacBook (NVIDIA MCP79) the register write is the usual one and is expected to work; on the HP too. If it stays on, the screen says so after two seconds and nothing is lost
5. A short press of the power button: the box. On the MacBook the button may go through its own controller and not set the usual bit: then nothing happens on a short press, which is as before
6. The updater and `tools/hw_test.py` restart through the same path with no wait. In QEMU SSH was back in the usual time

## The settings

Control Panel > Power, in `::/etc/Settings.TXT`:

| Name | Values | Default |
|---|---|---|
| `power_button` | 0 shut down, 1 restart, 2 ask (the Start menu's question), 3 do nothing | 0 |
| `shut_secs` | 0 to 30: how long the box waits | 5 |
| `blank_minutes` | 0 never, or 1 to 120: the screen goes black when nothing was touched for so long. Any key or the mouse brings it back | 0 |

The dark screen is only black: the display isn't switched off, because CalicOS can't do that yet. **Sleep, hibernate and closing the lid aren't there:** CalicOS can't suspend.

## What is not covered

- **Files that a program has open** with `FOpen` are not closed by anybody when the program is ended. The system has no list of them. Each block that was written is on the disk, but the file's length may be the old one. Whole-file writes (`FileWrite`, which saving, copying and the editor use) are never cut
- **A program that never looks at its keys** loses what it had in memory. It gets 3 seconds, like a window whose close button was clicked
- **Ring 3 programs without a window** have no signal they could answer: they get the stop flag at once
- **Network connections other than SSH** are not closed one by one. The other side notices that CalicOS is gone
- **The second processor** and later ones are halted at the very end, as `Reboot` always did

## For whoever changes it

- The kernel knows only four names: `shut_fp` (what `Reboot` calls), `shut_key` (Ctrl-Alt-Del was pressed), `fs_gate` and `fs_writes` (in `FileWrite`). They are in no header. `ShutDown.HC` finds them by name, because the first stage of a build runs Adam on an older kernel, and there it must do nothing
- SSH, the settings and the desktop are loaded after Adam. They are found by name too
- The test is `tools/tests/shutdown_vm.py IMAGE [part ...]`. `control` with an image from before this work shows that the checks can fail
