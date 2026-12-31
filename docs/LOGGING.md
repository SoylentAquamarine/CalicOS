# Logging

**State: a directive from Steve, 31 December 2026. Nothing is designed or built yet.** This page says what he wants. A thinking session of Claude Code writes the design, here, and Steve reads it before anything is built.

Roadmap item 9c.

## What Steve wants

**A window called Console**
- A terminal window that shows everything from `dmesg`, "from the very beginning. From the handoff after POST to current"
- It opens and scrolls in real time
- It is also the interactive part: people can type in it, as in a terminal

**dmesg**
- The kernel's messages as plain text to read, not an interactive terminal

**Logs as files**
- In `C:/System/Logs`
- Different logs for different things, "not all merged into one log"
- All plain text, `.log` or `.TXT`
- "Logical and make sense for the structure of the operating system so that we capture everything"

**One setting for all logs in the Control Panel**
- A slider: quiet, verbose and debug

**Debug is for building CalicOS, now**
- "The highest level, debug mode, that should be something that's useful for Claude now while it's doing the development" (Steve, 31 December 2026, 11:31)
- So the coding session is debug's first user. It decides what it would have needed to find this week's faults: the attack runs that stop the system, the trackpad, the USB sticks, builds that hang. That goes in debug
- Debug is on in the test runs and on the HP and the MacBook while CalicOS is being built, and the logs are fetched over the network. Someone who installs CalicOS gets a quieter setting

**Always**
- "Don't let logs fill up. Don't let crashes happen. Keep track of everything"
- You can go back to older logs
- An AI can go through them and get what it needs

## What there is today

*Read in the source by the planning chat, 31 December. Check it.*

| Part | What it does | What is missing |
|---|---|---|
| `SysLog` (`Kernel/BlkDev/SysLog.HC`) | Keeps the last 64 KB in memory, with the seconds since the start. Works inside interrupts too | Never saved, so gone after a restart or a crash. Doesn't say who wrote a line or how serious it is |
| Start-up log (`StartUp/BootLog.HC`) | `C:/Logs/BootLog.TXT`, for this start | Separate from `SysLog`. Only one is kept |
| Start > System > Messages (`Console` in `DocTerm.HC`) | A terminal with the lines of `SysLog` as they come | Not the start-up messages from the beginning |
| Intrusion alerts | `C:/etc/IDSEvents.TXT` | A log in the settings folder |
| Updates and tests | Small files in `C:/Logs` | Some are notes a program needs, not logs |

## What the design has to answer

1. **Who writes where.** Go through every part of the system: loader, kernel, drivers, disks, USB, network, firewall and intrusion alerts, SSH, sound, updates, desktop, programs, the compiler, crashes, ring 3 programs that were stopped. For each: which log, and what is worth a line
2. **Which logs there are.** Few enough to understand, named so that anyone knows what is inside
3. **One form for every line,** the same in every log, so that people and an AI can read, search and put lines from different logs in order: date and time, seconds since the start, how serious, which part, the message. Times before the clock is set need an answer
4. **Quiet, verbose, debug:** exactly what each one writes. Errors are written in all of them. It changes at once, without a restart, and it can be chosen at start-up, for a computer that doesn't get to the desktop. Can one part be in debug while the rest is quiet?
5. **Size and age.** A limit for each log and for all together, how many older ones are kept, and what happens on a nearly full disk. A fault that repeats a thousand times becomes one line with a count
6. **Crashes.** The last lines before a crash are the ones that matter most. How do they get to the disk, or survive in memory until the next start? What if the disk is what broke?
7. **Logging may never be the cause of trouble.** No disk writes inside interrupts, no waiting, no endless loop when writing a log fails and that is logged too. With a full, missing or write-protected disk the system runs on. A slow stick doesn't slow it down
8. **Files and updates.** `C:/System` shows the system that is running, A or B. `Logs` must be the same folder for both and never be touched by an update, or the log of a failed update is gone just when it is needed. The same for safe mode, a start from a stick and an unclean switch-off
9. **Programs in ring 3** ask the kernel to write a line. They can't write in other logs, fake another part's name, or fill the disk. When there are users: who may read which log?
10. **Nothing secret in a log.** No passwords, keys, typed text or contents of files. Someone will send their logs to somebody for help, or to an AI
11. **For an AI:** a short page in `C:/System/Logs` that says which log holds what and how a line is built. A way to get a part of them over SSH: this start, the last hour, only errors, only USB. One command that puts together what is needed to look into a problem
12. **The Console:** the start-up messages first, then the live ones, with no gap and nothing twice. Typing isn't disturbed by lines that arrive. It still opens when the desktop doesn't
13. **For people:** where they read older logs, and how they choose what to see

## How to go about it

1. Think and design first, no code. Look at how Linux (`dmesg`, `journalctl`, `/var/log`), the BSDs and Windows do it, and what people complain about there
2. Write the design on this page, with the table of who writes where
3. **Show it to Steve and wait for his yes**
4. Then build it in steps, each one tested: the form of a line and the levels, saving, the separate logs, limits, crashes, the Console, the setting, reading them over SSH
5. Test the bad cases too: a full disk, a disk pulled out, a part that logs without end, a crash in the middle of a write, power cut, thousands of lines from every processor at once, a week of running

The setting goes in the Control Panel as it is today, and moves to [CalML](CALML.md) with the rest.
