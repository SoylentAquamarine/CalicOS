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

**4. Commands for these notes.** *Asked by Steve, 30 Dec 17:47.* Please start `tools/notes.sh --wait` in the background, and tell Steve that it runs.

**3. The HP's memory.** *Found by the planning chat; Steve asked for the cause, 30 Dec 17:46.* CalicOS uses about 146 MB of the HP's 7 GB. The cause and how to test a repair are at the top of the log in [MAIN.md](MAIN.md). Suggested: before the Update button, because that needs memory.

**2. Merging.** *Steve said yes, 30 Dec 17:46.* ARM64 and SQLite may be merged into `main`, each when its tests and the normal start-up checks pass. Then the renaming (10b) can go on.

**1. SQLite at start-up.** *Decided by Steve, 30 Dec 17:46.* It is loaded only when a program asks for it.

## Done

Nothing yet.
