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

**6. The mouse stopped on the HP.** *Steve, 30 Dec about 17:50, with today's version.* "The mouse is locked up on the HP." Not known yet: whether the keyboard and the clock still work, what he did before, and which USB port. Please look over SSH if it still answers, and save the log **before** a restart. Today's USB repairs are the first thing to suspect, but that is only a guess.

**5. A cleaner desktop.** *Decided by Steve, 30 Dec 17:50.*
- Take away the seven icons on the left (Terminal, Files, Games, Music, Manual, System, Menu). Checked in `Classic.HC`: everything they open is in the Start menu too, Menu also with Ctrl+M
- In their place: **My Computer** and a **Recycle Bin**
- My Computer opens a window with all drives (name, kind, size, free space), and the Control Panel. Double-click a drive to open it in Files. *Suggested:* the USB drive icons at the right edge stay as they are
- **Recycle Bin:** what is deleted in Files goes there instead of being gone. Open it to see what is in it, put things back where they were, delete one, or empty it. The icon shows whether it is empty
- *Suggested for the bin, change what doesn't fit:* one hidden folder on each drive, so deleting is only a rename and needs no extra space; a small text list with the old place and the time; two files of the same name must both survive. Shift+Delete deletes for good, after a question. `Del` on the command line and programs keep deleting for good. If a drive can't be written or is too full, say so and ask, never delete silently. Updates and the system's own temporary files don't use the bin
- Test it with cut power, like the updates: a file must be in the old place or in the bin, never lost

**3. The HP's memory.** *Found by the planning chat; Steve asked for the cause, 30 Dec 17:46.* CalicOS uses about 146 MB of the HP's 7 GB. The cause and how to test a repair are at the top of the log in [MAIN.md](MAIN.md). Suggested: before the Update button, because that needs memory.

**2. Merging.** *Steve said yes, 30 Dec 17:46.* ARM64 and SQLite may be merged into `main`, each when its tests and the normal start-up checks pass. Then the renaming (10b) can go on.

**1. SQLite at start-up.** *Decided by Steve, 30 Dec 17:46.* It is loaded only when a program asks for it.

## Done

**4. Commands for these notes.** Done 30 Dec, 17:50: the watch runs in the background, and Steve was told.
