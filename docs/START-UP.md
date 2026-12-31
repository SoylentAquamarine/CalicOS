# From the menu to the desktop

Steve, 30 December 2026: a clear menu, then the cats, then the desktop (later the login screen), with nothing flashing in between. He saw all of this on the MacBook.

## 1. The cats stay

**What he saw:** the cats for a second and a half, racing text, a terminal, a small window, then the desktop. It is one fault, not four. The cats were always meant to cover everything.

**The cause, found in QEMU, where it happens too:** `PrintErr` takes the picture away, also when the task is silent and prints nothing. The first one comes right after "Loading Compiler". `boot_revealed_by` said `PrintErr`. `AdamErr` does the same for compiler warnings. The small window is AutoComplete.

- [ ] The repair is on the branch **`fix/cats-stay`**, two lines. In QEMU with UEFI the cats then stay until the desktop. **Still to check:** the MacBook and the HP, a BIOS start, and that a start-up that really fails still shows its error
- [ ] On the MacBook, read `boot_revealed_by` before and after: there could be a second cause there, such as the keyboard
- [x] A thin black strip appears along the top edge of the picture when the kernel takes over
- [ ] The compiler warnings themselves: 57 at each start in QEMU. Repair them, or keep them for the log. Fewer also means a faster start
- [ ] A key still shows the text, for when something is wrong. It scrolls past fast because it is a lot of text: everything is in the log afterwards

## 2. A progress bar

Steve: only if it is easy, "don't spend weeks on that". It is.

- [x] A slim bar under the cats, in the logo's orange, drawn straight on the screen like the picture
- [x] The bar goes by time: the loader kept how long the last start took (`etc/StartTime.TXT`), and the bar fills in that time. It never goes back, and waits near the end until the desktop is there. Simpler than counting letters, and steadier

## 3. The menu

Today: five small lines at the top left, under technical text about the boot list.

- [x] Clear the screen first. The boot list goes to the log only
- [x] Large letters in the middle of the screen, on the same cream background as the cats, so that nothing flashes when they follow. The loader can draw letters already, for the line under the cats
- [x] Arrow keys and Enter, and the numbers still work. The chosen line is clearly marked
- [x] A visible countdown: "Starting CalicOS in 5". Any arrow key stops it
- [x] Words that say what each choice is for:

| Now | Then |
|---|---|
| Standard desktop | **Start CalicOS** |
| Standard desktop, 640x480 screen | Start CalicOS with a simple screen: if the picture is wrong |
| Safe mode | Safe mode: if CalicOS doesn't start |
| Safe mode, plain 640x480 screen | Safe mode with a simple screen |
| Command line | Command line: for experts |

- [x] The numbers keep their meaning, or the scripts and tests that press them change too
- [x] The old BIOS menu gets the same words. It has less room, so plainer looks are fine

**State, 30 December 2026:** built and tested in QEMU. Not yet seen on a real computer; the HP and the MacBook need the new loader first.

**Finished when** a video of the HP and one of the MacBook show menu, cats, desktop, and nothing else.
