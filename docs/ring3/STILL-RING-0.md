# What still runs in ring 0

A list, made on 31 December 2026 by reading the source. Nothing here is decided. Ring 0 is the part of the system without walls: what
runs there can change everything. The goal is that only the kernel, the drivers and the compiler run there ([roadmap](../../ROADMAP.md) 16a).

## Programs

| What | Why it is still there | What has to come first |
|---|---|---|
| `C:/Programs/Examples` (171 source files) and `System/Tests` | They show and test the system itself. Some use assembler, the disk or the screen's memory directly | Decide for each: change it, leave it out, or only for the Owner |

## Places where code from a person starts

| What | Why it is still there | What has to come first |
|---|---|---|
| Terminal, and each other window with the usual command line | What is typed is compiled and run with full rights | `R3Shell` as the usual one ([plan](COMMAND-LINE.md), steps 5 to 7), and a ring 0 one for the Owner that looks different |
| F5 in the editor, and opening a source file in Files | Only the programs that `ProgWalled` knows go to ring 3. Every other source runs in ring 0 | Turn the rule round: ring 3 unless it is a part of the system |
| `#include` at the usual command line | It is the compiler working in that window | The same as for Terminal |
| Macros and links in documents, when clicked | A macro is a line for the ring 0 command line | A small set of things a document may do (open a page, start a program), or run macros in ring 3 |
| Commands over SSH | They are compiled in ring 0. Updating and testing use this | Accounts (13). Then ring 3 for people, and ring 0 only for the Owner |
| The start files in `C:/Home` (`HomeSys.HC`, `Once.HC`, `HomeKeyPlugIns.HC`) | They run in ring 0 at each start. A ring 3 program can't write them, but a person can put anything in | Settings in text files instead of code |
| `#exe` in a source | It runs while compiling, in ring 0. It is refused for ring 3 programs already | Nothing for those. It stays for building the system |

## Parts of the system that look like programs

Files, the editor, Settings, the Task manager, the Packet viewer, the reports, the Start menu, the taskbar, the cat, AutoComplete, the
install and update programs, and the SSH server. They share memory with the system and call it directly. Some read files or network
data from strangers, so a mistake in them counts most:

1. The SSH server and the network code read what comes from outside
2. The document reader and the unpacker read every file that is opened
3. The Packet viewer reads packets of others

Each needs a decision: a part of the system that stays, or a program that moves. A program that moves needs calls for what it shows
(lists of tasks, settings, packets), only to read, and only after a yes.

SQLite (`Sql()`) is loaded into the system's own task, so it runs in ring 0 for everyone who uses it. It has to be loaded into each program
instead, or answer requests from a task of its own.

## Stays in ring 0

The kernel, the drivers and the compiler. The compiler reads sources from strangers, so mistakes in it count too.

## The missing calls

Each check is made in the kernel, and nothing the program says is believed.

**A. More sources while a program runs.** Done: [More sources while it runs](README.md#more-sources-while-it-runs). To The Front uses it.

**B. A file or folder that the person picked, and C. Save where the person says.** Done: [Files that the person picks](README.md#files-that-the-person-picks).
The music player and OldDisks use them. Calico Music too, and its songs run as [programs without rights](README.md#songs).

**D. A stream of sound.** Done: [Sound that is made while it plays](README.md#sound-that-is-made-while-it-plays). The music player uses it.

## An order that would work

1. Call A: done. It freed To The Front, the last game
2. Calls B, C and D: done. They freed the music player, OldDisks and Calico Music, the last programs
3. Macros in documents
4. The usual command line, F5 and Files: ring 3 unless it is the system
5. Accounts, then SSH and the start files
6. The examples, one decision each
7. Then ring 0 is closed to applications
