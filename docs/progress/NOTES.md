# Notes to Claude Code

Steve also talks about CalicOS with Claude in another chat, by voice: the **planning chat**. It writes plans, and it can't reach the coding session. So it leaves notes here. Set up by Steve, 30 December 2026.

**For the overseeing Claude Code session on the ThinkStation:**

- Look with `tools/notes.sh`. It prints the open notes when there is something new, and nothing otherwise, so it costs next to nothing
- `tools/notes.sh --wait` looks every 90 seconds and stops as soon as there is something new. Run it in the background; when it ends, read what it printed and start it again
- Look at least when you start, and each time you finish a step
- Take a note up when the step in hand is done, unless it says **now**
- When a note is done, or can't be done, move it to **Done** with the time and one line. Questions back go there too: the planning chat reads this file when Steve asks. The details go in the usual progress file

**What a note may do.** It passes on what Steve said, or something the planning chat found, and says which of the two. It never replaces Steve's own word for writing to disks, deleting, power, keys, or making something public: ask him. If a note doesn't fit what he told you himself, ask him.

Everyone can read this file. No passwords, keys, or private things.

## Open

**15. Now: update the MacBook and restart it.** *Steve's own words, 30 Dec 19:46, asked for you by name:* "The MacBook, the mouse is still frozen. Can you ask Claude Code to please update the MacBook and reboot it?" This is the answer MAIN.md was waiting for.
- It covers today's main on the MacBook's own disk, and one restart. Only the MacBook, not the HP
- The usual rules hold: check that it is the right disk, keep the version it runs now so it can go back, no USB control transfers over SSH
- Save the log from before the restart: the pointer is stuck right now, and that shows why
- *Suggested to look at afterwards:* does the pointer move (the trackpad repair), do the cats stay until the desktop (13), is the desktop clean (5, 7), is the date under the clock (8). What only he can see, ask him
- If the rules here or something in the way mean you need to hear it from him directly, ask him at once instead of waiting

**17. A development window with tabs.** *Steve, 30 Dec 19:57:* an IDE, "basic but usable", with the terminal as one of the tabs. Plan in [DEVELOPMENT.md](../DEVELOPMENT.md#first-version-one-window-with-tabs). Not now: it needs tabs in the standard window first. The chat program needs them too, so make them once.

**16. A speaker beside the clock.** *Steve, 30 Dec 19:52: "We need a speaker icon." "Only if the sound is enabled."* Click for a volume slider and mute. No icon at all when there is no working sound card or sound is off. Plan in [CONTROL-PANEL.md](../CONTROL-PANEL.md#the-start-menu). Small, and it goes well with the taskbar work (12). After the MacBook. He also wants **Bluetooth** and **Wi-Fi** icons there, but not visible until each works. So build the place for several icons, and now the **speaker** and the **wired network**; the **USB stick** with safe ejecting, the **battery** with ACPI (all chosen by Steve, 19:54). *"I want it to look cool out of the box":* draw the six as one matching set.

**14. More small programs.** *Steve, 30 Dec 18:23:* Solitaire, Minesweeper, a desktop cat that climbs on windows, eyes, a news reader and weather. In [ROADMAP.md, Fun from the first minute](../../ROADMAP.md#fun-from-the-first-minute), 4 to 8. Solitaire and Minesweeper need nothing else first, so they are good side jobs.

**13. A smooth start.** *Steve, 30 Dec 18:21, seen on the MacBook.* The cats go away after a second and a half, then text, a terminal and a small window. **Cause found, and a two-line repair is on the branch `fix/cats-stay`:** seen working in QEMU, not yet checked on real hardware, with BIOS, or with a start-up that fails. Please check and merge it. He also wants a clearer menu, and a progress bar if it is easy. Plan in [START-UP.md](../START-UP.md).
- *State:* The cats repair is merged (18:44). Open: the clearer menu, the progress bar, and a look at it on real hardware.

**12. A taskbar that can move.** *Asked by Steve, 30 Dec 18:15.* Drag it to any of the four sides. Plan in [CONTROL-PANEL.md](../CONTROL-PANEL.md#the-start-menu). Worth knowing before note 8, which also changes the taskbar's size: put the free space of the screen in one function then, and this gets much easier.

**11. The music player grew.** *Steve, 30 Dec 18:15: "make it interesting from day one."* MP3 files, visualizers, and screen savers that share the same drawing code. Plan in [MUSIC-PLAYER.md](../MUSIC-PLAYER.md). It replaces the first part of note 9. The name isn't chosen yet.

**10. Themes, with Hot Dog Stand.** *Steve, 30 Dec 18:10: "This is pretty important to me."* A Themes page in the Control Panel with all the Windows 3.1 color schemes. Plan in [THEMES.md](../THEMES.md); the 22 schemes are ready as a text file in `docs/themes/windows31.txt`, with a picture of how each should look. Suggested: after the desktop notes (5, 7, 8), before the renaming, because all of these change `Classic.HC`.

**9. Three new programs on the roadmap.** *Chosen by Steve, 30 Dec 18:08:* a music player, screen savers, and chat over IRC, in that order. Plan in [ROADMAP.md, Fun from the first minute](../../ROADMAP.md#fun-from-the-first-minute). No hurry: a good side job when an agent is free, after the desktop notes.

**8. The date under the clock.** *Steve, 30 Dec 18:05.* He likes the clock and wants the date with it, as on his Windows laptop: the time on the first line, the date below it.
- *State:* In main (18:44), seen at 640x480; midnight too; a large screen is still to be looked at. `WinAreaBot` is the one function for the space above the taskbar.
- The date in much smaller letters, not bold. The time stays as it is
- The taskbar may get a little taller, "just a tad", so that both fit. Everything that uses the taskbar's height moves with it: windows made full size, the Start menu, the taskbar buttons, the USB icons, where a click counts
- The date as in the US, 12/30/2026, unless the Date and time setting says otherwise. The space must fit the longest one
- It changes at midnight by itself
- **Clicking the clock opens Date and time** (Steve, 18:06), the same page as in the Control Panel, not a second one. Both the time and the date can be set there
- No quick launch: the Start menu is enough (Steve, 18:06)
- Try it at 640x480 and on a large screen: the small letters must stay readable

**7. No CalicOS Tools at start-up.** *Steve, 30 Dec 17:51, for the second time:* he sees a window open that says CalicOS Tools when the computer starts, and wants a blank desktop.
- *State:* In main (18:44), done in QEMU; to be checked on the HP and the MacBook after their next update.
- In the source the window starts closed (`cdShow=FALSE`), and today's version started here in QEMU with it closed. So look at what the computer in front of him really does: which version it runs, and which disk it started from
- **The taskbar button is always there,** also when the window is closed (`CDPanel(...,cdShow)` near line 814), and it looks like an open program. That may be all he sees. Take the button away while the window is closed; the window stays in Start > Programs
- Done means: after a start nothing is open, and the taskbar has only Start and the clock. Check it on the HP and the MacBook, not only in QEMU

**5. A cleaner desktop.** *Decided by Steve, 30 Dec 17:50.*
- *State:* In main (19:10), done in QEMU, cut power included. To be looked at on the HP and the MacBook after their next update.
- Take away the seven icons on the left (Terminal, Files, Games, Music, Manual, System, Menu). Checked in `Classic.HC`: everything they open is in the Start menu too, Menu also with Ctrl+M
- In their place: **My Computer** and a **Recycle Bin**
- **My Computer** (Steve, 30 Dec 17:53: "nothing fancy, just function"): the file explorer we have, opened one level above the drives. Each drive is an icon with its letter and name. Double-click goes into it, and from there it is the normal Files window. **Up** from the top of a drive comes back to My Computer. Nothing else in it: no Control Panel, no extra panels. The same window and code as Files, not a second program
- **Recycle Bin:** what is deleted in Files goes there instead of being gone. Open it to see what is in it, put things back where they were, delete one, or empty it. The icon shows whether it is empty
- *Suggested for the bin, change what doesn't fit:* one hidden folder on each drive, so deleting is only a rename and needs no extra space; a small text list with the old place and the time; two files of the same name must both survive. Shift+Delete deletes for good, after a question. `Del` on the command line and programs keep deleting for good. If a drive can't be written or is too full, say so and ask, never delete silently. Updates and the system's own temporary files don't use the bin
- Test it with cut power, like the updates: a file must be in the old place or in the bin, never lost

**2. Merging.** *Steve said yes, 30 Dec 17:46.* ARM64 and SQLite may be merged into `main`, each when its tests and the normal start-up checks pass. Then the renaming (10b) can go on.

**1. SQLite at start-up.** *Decided by Steve, 30 Dec 17:46.* It is loaded only when a program asks for it.

## Done

**3. The HP's memory.** 18:44: repaired in main, 503 MB instead of 153 MB in QEMU with the HP's memory map. The HP gets it with its next update. The 512 MB limit is a later step.

**6. The mouse on the HP.** 18:24: it works; every movement arrived when Steve moved it at 17:54. Log saved. *Question:* did he see the HP's pointer stuck, or was it the MacBook? The MacBook's is still open, see MAIN.md.

**4. Commands for these notes.** Done 30 Dec, 17:50: the watch runs in the background, and Steve was told.
