# A database for programs in ring 3: design

31 December 2026. A design only: nothing of it is built or tested. "Read in the source" means the facts were looked up on this branch. Numbers without a source are marked as estimates.

**The question.** A program in ring 3 can't touch the system's memory. SQLite is loaded in ring 0, so such a program can't use it. How could it get a database of its own, without a hole in the wall?

**The answer in short.** Load SQLite *into the program*, and let the system do only small, checked file operations on the program's own folder. A mistake in SQLite, or a database made to attack it, then harms that program and nothing else.

## What is there today

Read in the source (`src/System/Ring3/`, `KernelA.HH`):

- A program has its own folder, `~/Ring3/Files/NAME/`. It reads and writes **whole files** there, at most 16 MB each and 256 MB together.
- It has 256 KB of stack, as a program in ring 0, up to 128 MB for itself, and up to 4 GB of memory it asks for (256 MB on a computer without memory above 2 GB).
- The kernel's text, math, memory and exception sources are compiled into it. Changing the FPU's rounding (SQLite needs 53 bits) is allowed in ring 3.
- The system checks every address page by page and copies names before it uses them.

Whole files are not enough. SQLite must change one page, know that it is on the disk, and only then change the next file. Writing the whole file again for each change would be slow, and a stop in the middle would lose the database.

## Three ways

| | A. SQLite in the program | B. SQLite in ring 0 works for the program | C. A helper program in ring 3 with SQLite |
|---|---|---|---|
| What crosses the wall | "Read 4096 bytes at place N of my file" | SQL text, values, rows | SQL text, values, rows, between two programs |
| What a mistake in SQLite can harm | that program | **the whole system** | the helper, and every database it has open |
| Endless statement | holds up only itself: ring 3 programs can be interrupted at any moment | holds the one database lock: every other database waits | holds up everybody who uses the helper |
| Memory | about 2 MB more for each running program, and its page cache (up to 2 MB as SQLite is set) | only the cache | about 2 MB once, and a cache for each file |
| Time | a system call for each page that isn't in the cache | a system call for each statement and row | two task changes for each statement and row |
| New code in the system | about 10 file operations | every function a program may call, with all its types | messages between programs, which don't exist yet |
| Several programs on one database | possible, with locks in the system | yes | yes |

**Why not B.** It looks like the least work, but it lowers the wall. SQLite is 110,000 translated lines, and it would read text and files that a hostile program made. The original is well tested against that, and `damage.py` found no crash here. But one mistake is enough, and in ring 0 it would be a mistake with all rights.

**Why not C now.** It is the right shape for databases that several programs share. It needs messages between programs and a rule for who may open what. Neither exists. If it comes later, everything built for A stays useful, because the helper needs the same file operations.

## A in detail

**1. File operations with a place in the file.** New calls next to `R3S_FILE`, on numbered open files that belong to the program (at most 16):

| Call | Does |
|---|---|
| open | A name in the own folder; may make the file, may ask for "delete at close". Gives a number |
| read at, write at | At most 64 KB at a time (128 KB with the size SQLite's layer collects) |
| size, shorten | |
| sync | Comes back when everything written before is on the disk |
| lock, unlock, "is it reserved?" | SQLite's levels, for two tasks or two copies of the same program |
| close, delete, "is it there?" | |

The hard parts already exist in `os_calicos.HC`: the cluster lists, the order of writes, the exact size, the locks, and giving back what a killed task held. That file should be split. The lower half, without anything of SQLite in it, would be loaded with the system's side of ring 3; the upper half stays a small translation of names. Then there is *one* list of open files and locks for ring 0 and ring 3, and one piece of code to test. (The file must then be loaded without SQLite. About 25 KB of source, an estimate.)

**2. The same walls as for whole files.**

- Names go through `R3FileName`, so nothing outside the own folder can be named. The number of an open file is looked up in the program's own list, never used as an address.
- The buffer is checked page by page for the whole length, and the program's page tables are put back after anything that gives up the turn (the disk does).
- Length and place are checked for being negative or too large *before* they are added.
- **The limit of 256 MB counts when a file grows,** not only when it is opened. The limit of 16 MB a file should not hold for these files. Growing past the limit gives "disk is full", which SQLite handles without damage.
- New clusters are cleared before the program can read them, or it could read what others deleted. (`SqOsZero` does this for gaps. The rest of a file's last block must be looked at too.)
- When the program ends in any way, its files are closed and its locks given back.
- A database in a folder of the person's (`#needs read`) opens read-only. If a journal of a stopped change lies beside it, the open is refused, because repairing means writing.

**3. The library in the program.** A line in the source, `#needs database`, makes `R3Make` put the translated files in front, with a file `os_ring3.HC` that turns SQLite's calls into the new ones. Unlike `#needs network` it asks the person nothing: the program gets no new right, only its own folder.

- *Compiling:* about 1 to 1.6 s more, once for each version of a program (measured for the ring 0 copy). It happens in ring 0, but only from the system's own sources.
- *Starting:* about 0.1 s more to load (measured for ring 0).
- *Memory:* 1.8 MB for each running copy (measured for ring 0), and 0.5 MB on the disk for each program.
- *Sharing one copy of the code* between programs would save most of that. It isn't possible today, because the compiler puts variables between the functions, so the pages can be written. Worth doing only when several such programs run at once.

**4. What a call costs.** Not measured. A system call with its checks should be far below a millisecond, and a disk write is slower than that. With SQLite's cache most reads need no call at all. Measure it first (step 1 below).

## Order of work

Each step can be tested alone.

1. Split `os_calicos.HC`. All of today's SQLite tests must pass unchanged.
2. The new calls and their checks, with a hostile test program: wrong numbers, lengths past the end, buffers that aren't its own, names with `..`, 17 files, a file that grows past the limit, a program killed while it writes.
3. `os_ring3.HC` and `#needs database`. The statements of `first.py` run in ring 3 and must give the same answers.
4. Stops (`damage.py cut` and `power`, `full.py kill`) with the program in ring 3.
5. The help page, and an example program.

Steps 1 and 2 need `Host.HC` and `KernelA.HH`. `Ring3.HC` should not need a change (to be checked): open files can be given back the way the layer already does for killed tasks, when somebody next opens a file.

## Recommendation

**A, steps 1 to 5, after ring 3 itself is finished.** Don't build B, not even as a stopgap: a program that got used to it would be hard to take off it. Leave C until two programs really need the same data.

**To decide:** whether a program may have more than 256 MB when its database needs it. Suggested: no, until somebody asks.
