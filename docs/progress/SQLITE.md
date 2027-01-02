# Progress: SQLite in Calico C

Branch `sqlite/calico-c`. Roadmap item 11b and the part of 11a it needs. Plan: `docs/SQLITE-CALICO-C.md` on that branch.

**Who:** an Opus agent plans, a Sonnet agent codes, the main Claude session checks both and reports to Steve.
**Rules from Steve (30 Dec):** own worktree and branch, Calico C features first, test in QEMU, stay off main, the roadmap and files other jobs use. The original C source stays outside the repository.

## Now (31 Dec 2026, evening)

- **Finished and in `main`.** `Sql("C:/Home/my.db");`, with a help page, an example and a guide
- Loaded only when a program asks for it. Autocomplete skips its sources too, which had cost about 1 MB at start-up
- **Speed in QEMU against the original on the same PC, its file in memory:** reading 2 to 4 times slower, large changes 2 to 8 times
- **Not done:** a try on the HP and the MacBook; ring 3 programs can't use it yet (a design waits for a decision: `docs/sqlite/RING3.md`)

## Log

**1 Jan, evening. All SQLite tests passed on a build with that afternoon's `main` in it** (branch `claude/sqlite2`, not merged into `main`, build `e2cf63fb`). In virtual machines only.
- *Passed:* all 4,334 stops with held writes lost (0 wrong), 18 killed virtual machines, failed disk calls, too little memory, damaged files, a full disk, 100 MB, SQL, planner, several tasks at once, the file layer with its 12 groups of disk faults, and the shell with real flushes on the PC's own disk, which had failed in the morning
- *New test, because other tasks now run while the disk works:* a task that writes transactions is killed 90 times. Three runs, nothing lost, each file sound. What stays behind is lost room: 169 clusters in one run
- *Failed on the way, none of it SQLite:* the computer had too little memory to start some machines, two test scripts stumbled while tidying up, a script was changed while it ran, and the new test counted wrong at first. Repeated, all passed
- *Speed with a busy PC* (load 4 to 6, middle of three runs): inserts 0.66 s, `UPDATE` of a third 0.54 s, `DELETE` of a tenth 0.43 s, `VACUUM` 0.41 s. 100 single commits take 0.9 s, the PC needs 0.4 on its disk
- *Other computers help:* tests that don't need the original can run on any of them (`tools/tests/sqlite/away.py`)
- *Not tested:* the HP and the MacBook, and a disk that fails a flush

**1 Jan, morning. Two reviews of the held-back writes, and today's `main` merged in** (branch `claude/sqlite2`, not merged into `main`). In QEMU only.
- *Codex found four faults,* all real, all repaired with tests: a last write that failed at the close was lost; a database named like a journal lost its order; a lock was given before a failed write was done; a size was read in the middle of a change
- *The third repair made a worse one:* after a transaction that filled the disk, the database couldn't be used at all. The full-disk test found it. Repaired, and that test passes again (698 checks)
- *The kernel's new flush rules fit:* SQLite's files only use the kind of write that is flushed at once. Read, not tested with a disk that fails a flush
- *The test with several tasks* failed twice: another task waited 2.8 and 4.8 seconds. In the longer one nearly all the time went into waiting for the disk, on a busy PC. Answered since: the driver gives the processor away
- *With the disks in memory* that test passes, and so does the shell with real flushes (three times of three). On the PC's own disk the shell ran out of time when the PC was busy
- *The long runs were cut off* when the PC was switched off for a new disk. They are done since: see the evening

**31 Dec, evening. Four open points worked on (branch `claude/sqlite2`, not merged).** In QEMU only.
- *A value of 100 MB works:* written, read, changed, copied and compared twice, in memory and on a disk. The earlier failure was the system's memory code, repaired since
- *Large changes are 15 to 25 times faster:* an `UPDATE` of a third of 200,000 rows 5.7 → 0.4 s, a `DELETE` 5.8 → 0.25 s, `VACUUM` 5.3 → 0.23 s, inserts 1.9 → 0.57 s. Nine tenths of the time went into writing each small piece and flushing the disk after it. Small writes now go out together. No flush, lock or check was left out, and the order on the disk is the same
- *Sorting 10% faster:* memory is moved and compared 8 bytes at a time
- *The wait of 0.6 seconds:* not SQLite. The disk driver lets nothing else run while it waits for the disk, and the PC's disk was busy (up to 1.0 s seen). With the disk in memory it is gone. Since build 9 the driver gives the processor away while it waits
- *Mistakes on the way:* an error in one database first stopped another one's work; a full disk showed it. A size of the file inside a transaction is now older on the disk than in SQLite, and one test had to learn that
- *Tests* on a full build of that night: all 4,334 stops with held writes lost (0 wrong), 16 + 10 killed virtual machines, failed calls and memory in full length, 100 MB, the shell with the PC's disk flushes ignored. Two failed: see 1 January
- *Not tested:* a real computer, USB, a real power cut

**31 Dec, 11:45. Checked by the main session and merged.** Several windows on one database, 500 random statements with other numbers than the agent's, and the shell's 189 checks passed. A deliberate mistake was noticed. The build with everything together passed the 25 start-up checks, the compiler, ring 3 and command line tests. The shell test failed 6 checks once, when other virtual machines kept the PC busy: it types with fixed waits. Alone it passed, twice.

**31 Dec, 07:30. Step 17 done: something to use it with.** In QEMU only.
- *The shell:* statements over several lines, tables and columns shown, plain errors. It shows when a transaction is open and undoes it when you leave, also when the window is closed
- *Loaded only when asked for* (note 1): 18 KB at start-up, no slower start measured. The first use compiles it, 1.1 to 1.7 s; after that about 0.1 s. 1.8 MB of memory
- *Data can't act as a command:* every `$` and control character from a database is shown as text
- *Repeated by the main session:* all 186 checks, and one of the five deliberate mistakes (no undo when a window closes), which was noticed
- *Flaw:* a long query gives no time to other windows, and Ctrl-Alt-C waits for it. Being repaired before it goes into main
- *Not tested:* a full build, a real computer, two windows typing at once. Ring 3 programs can't use it yet

**31 Dec, 06:27. Main merged, shortened files give back their space.** Full build, 25 of 25 start-up checks, and seven of nine SQLite tests repeated without a difference; two still run.
- *Mistake:* the change first went into the generated copy in `src/`, not into `tools/sqlite-translate/runtime`, which the tests compile. All tests passed on the old code. It showed only because a delete on a full disk still failed. About 25 minutes lost
- *New check:* after each statement that didn't fit, every file must hold only the clusters its size needs. It failed on the old code and passes now
- *Stays a limit:* a large DELETE on a full disk needs room for its journal

**31 Dec, 05:38. Steps 15 and 16 done: the planner, damage, stops, full disks.** By the agent's report, in QEMU:
- *Planner:* 44,180 query plans equal to the original's
- *Damage and stops:* about 2,450 damaged files without a crash or hang. 3,058 stops, 1,526 failed file calls and 1,920 failed memory requests: always the state before or after, never between. 100 killed virtual machines: every file whole, no confirmed change lost
- *Speed next to SQLite on this PC:* reading 1.6 to 4 times slower, inserting 200,000 rows 5 times, large updates and deletes 10 to 13 times. Not looked into
- *Repeated by the main session* with other numbers: planner, damaged files, stops, failed calls, a full disk, 15 kills. No difference. Two deliberate mistakes, both noticed
- *Found in CalicOS:* a shortened file kept its space, so a full disk could stay full. Repaired in main (`FAT32ShortenClus`). A killed machine can leave clusters that belong to no file (27 of 100 times); the databases were whole
- *Not noticed at first:* one of the agent's deliberate mistakes, in damaged files. 48 fixed files added for it
- *Not tested:* a real computer, USB, NVMe, several tasks at once

**31 Dec, 01:40. Step 14 done: SQL in full.** By the agent's report, 116,360 statements from 762 of the original's 1,211 test files: 6.6 million compared lines, no difference, with and without the internal checks. The translation needed no change.
- *Repeated by the main session:* the written statements, random ones with another seed, and one deliberate mistake, which was noticed
- *Not compared:* about 100,000 statements, two thirds of them because of a limit per test file, most others because they need the original's test program
- *Not noticed at first:* one of 13 deliberate mistakes (a sum past 64 bits). A statement added for it now notices it
- *Not tested:* large databases, slow statements, a real computer, a full build
- *Time lost:* about 10 minutes on a 10,000-digit number, and restarts in the middle of a run

**30 Dec, 22:16. Step 13 done: the first SQL.** The parser and planner ran for the first time and gave the original's answers; no rule of the translation had to change. By the agent's report about 530 written statements and up to 1,200 random ones a run are equal in every row, error and file byte, and files go both ways between CalicOS and Linux.
- *Repeated by the main session* with other numbers: the written statements, 400 random ones, and files made on Linux. 0 differences. One deliberate mistake (a wrong average) also tried
- *One difference from the original, on purpose:* a statement nested too deeply is refused ("statement is nested too deeply"), from about 150 `UNION ALL` parts. CalicOS's stack is smaller, and without this check the system hung
- *Left out, with a plain message:* ALTER TABLE and virtual tables. The single-file original doesn't have them with our options either
- *Not noticed:* 1 of the agent's 10 deliberate mistakes, a wrong estimate in the planner. More planner tests come in step 15
- *Not tested:* a full build, a real computer, full disks and damaged files through SQL
- *Time lost:* one 5-minute hang from that small stack, and about five tries to load the compiled file in a test

**30 Dec, 20:00. Step 12 done: the engine.** The translation needed no change. By the agent's report 7 groups of tests, two sets of random numbers, 0 differences; 168 of 174 instructions ran; 10 of 10 deliberate mistakes noticed.
- *Repeated by the main session* with other numbers, four of the groups: 0 differences in about 80,000 lines, and one deliberate mistake noticed
- *Not run:* the tests of earlier steps after a small change to a shared helper, a full build, faults such as full memory
- *Missing:* the notes on this step in the plan. The agent's edit was blocked, because its draft gave final results while the last run was still going
- *Time lost:* a list in a test that was too short looked like a hang

**30 Dec, 16:12. The seven faults in the file layer were real and are repaired,** by the agent's report (6 hours, with the stronger tests). Each fault was first shown on the old version, then gone on the new one. Not repeated by the main session.
- *Two tasks at once:* opening the same file gave two separate records of it, and two readers could get each other's bytes. The layer has its own lock now
- *Stronger tests:* 16 fixed damaged files in every run, and backups of files that change during the copy. All 11 deliberate mistakes are now noticed with both sets of random numbers that had let one through
- *Not run for these changes:* the full build and start-up checks, and the tests of the basics and the converter
- *Left:* a task killed in the middle of opening a file leaves some memory behind; a failed first write to an empty file, then a delete, can lose disk space

**30 Dec, 12:31. Step 11 repeated by the main session with other random numbers: 0 differences** in 56,000 result lines, 9 files made on Linux, 48 damaged files, and 20,000 rows at three page sizes.
- *A weak test found:* one of two deliberate mistakes I tried went unnoticed with my numbers, though the agent's numbers had caught it. The test with damaged files gets fixed cases as well
- *Not repeated:* the converter's own tests, which need more than the 100 seconds I gave them

**30 Dec, 12:17. A review by Codex found faults in step 10's file layer, which had passed all its tests.** They show when a disk write fails or a task is killed at the wrong moment.
- *Confirmed in the source:* after a failed write of the directory entry, a second try reports success although the file on disk kept its old length. A rollback journal could come back to life that way
- *Being checked by the agent:* memory of a killed task still in use, read-only files that accept writes, a delete that fails halfway, two tasks opening one file at once
- *Two were in CalicOS itself* and are being repaired on main: a failed read of the FAT could lead to clusters in use being given out again, and a `%` in a file name was read as a command
- *Lesson:* the tests killed the VM and counted differences, but never made a single disk write fail

**30 Dec, 12:17. Step 11 finished, by the agent's report** (2 hours): tables and indexes are stored as the original stores them.
- *Its tests:* about 80,000 result lines, 9 files made on Linux, 48 damaged files and 20,000 rows at each page size, with no difference from the original; 12 of 12 deliberate mistakes noticed
- *Slow:* 20,000 rows with pages of 512 bytes take 19 s; with the usual 4096 bytes 4 s
- *Not tested:* real hardware, disk full, two connections on one file

**30 Dec, 10:02. Step 10 done, checked and pushed; step 11 started.** SQLite reads and writes real database files on CalicOS's FAT disks, and undoes a half-finished change.
- *By the agent (2 hours):* 0 differences from the original in results, file calls and written bytes, at four page sizes and five journal modes; 30 of 30 real VM kills recovered; 12 of 12 deliberate mistakes noticed
- *Repeated by me with other random numbers:* files on C: and NVMe, names and locks, 9,378 page commands, 12 journals from the host, 339 simulated stops, errors 28 of 28, 12 VM kills, and the converter's 34,441 cases: 0 differences
- *Not safe against a power cut:* FAT has no journal, and USB and old IDE disks can't be told to finish writing
- *Found in CalicOS, not repaired:* a file can't be cut shorter from outside the kernel; `Del` treats a name that starts with `!` as "all except"; making `A.DB` beside `a.db` would damage a FAT folder; `/etc`, `/Logs` and `/0000Boot` have a wrong `..` entry in our images
- *Slip of mine:* my first test on C: couldn't start, because Git doesn't record the run permission here; repaired for `vm.sh`


**30 Dec, 07:47. Step 9, the basics, finished** (66 minutes). Repeated by the main session with another seed: 13,360 cases, 0 differences from the original.
- *Numbers and printing:* 7,478 number texts and bit patterns, 2,160 printed lines, all the same
- *Memory:* 2,524 operations the same, nothing left over at the end. Deepest stack 3 KB of 257 KB
- *The `42|0` bug* is repaired in all 87 places, and the converter refuses that form from now on
- *Found in the Calico C compiler, not repaired:* a cast or `->` right after `++` or `--` moves the pointer by the wrong distance, and one form crashes the compiler. CalicOS's own source has no such place
- *Slip found by the main session:* the saved Runtime.HC was older than the converter's. Made again, compiled and loaded

**30 Dec, 06:35. Step 8, all of it compiles, finished** (51 minutes). Repeated by the main session.
- *110,249 lines of Calico C* in src/System/Sqlite on the branch, all from the converter; running it again gives exactly the same files
- *Compiling* takes 0.7 s in memory; loading the finished file 0.1 s
- *Bug found while checking:* two numbers in one printed line came out as `42|0`. In Calico C a cast around `p++` changes how far the pointer moves (4 bytes or 1, not 8). About 87 lines have that form. The converter must avoid it: first task of step 9

**30 Dec, 05:47. Step 7, the converter for everything, finished** (37 minutes).
- *All 2,087 functions* translate and pass the self-check, one by hand (the local time)
- *The 166 tables* were compared with the original inside CalicOS: 13,725 values, 0 unexpected differences; repeated by the main session
- *Two arrays would have been too small* in CalicOS, a memory fault that is hard to find later; the converter now works out the size
- *It doesn't compile as it is:* three kinds of error, tried by hand in a copy, after that it does. That is step 8
- *The branch now has the repaired Calico C in it.* `continue` is Calico C 0.7 there, the `&&` warning 0.8

**30 Dec, 05:08. Step 6, the converter part 1, finished** (47 minutes) and repeated by the main session with other random numbers: 34,441 comparisons with the original, 0 differences.
- *Works:* text, numbers, hashing, bit sets, random numbers, row sets, translated by the converter without any hand-written replacement
- *2,066 of all 2,087 functions* get through the converter with its self-check. Converted, not yet compiled or run. The other 21 need special rules
- *The comparison found three mistakes in the converter,* all repaired; one would have been very hard to find later
- *Step 7 started* (Sonnet): the last 21 functions, all tables and declarations

**30 Dec, 04:10. Step 5, the language probe, finished** in 35 minutes; both parts repeated by the main session with the same results.
- *The 9,000-line function* (200 cases, 300 variables, 400 jumps): right answer, compiled in 0.2 s in memory and 0.7 s to a file
- *249 small checks, 49 differ from what the plan or C expects.* The converter gets more rules; the plan is corrected
- *Faults in Calico C itself,* given to a repair job, see MAIN: some decimal numbers are slightly wrong, `1.0e+15` gives 16, function addresses in tables of compiled files are wrong
- *The branch now has today's main in it.* `continue` became Calico C 0.5, the `&&` warning 0.6

**30 Dec, 03:34. Steps 1 to 4 finished** after 2 hours 18 minutes; compiler changes read by the main session, tests not repeated by it.
- *Safety test:* the old and the new compiler make the same machine code for 453 files (3,849 functions). It notices a single extra instruction. 72 of the files don't compile on their own and are only partly compared
- *`continue`:* 20 of 20 checks. *Warning:* 21 of 21, off by default. Full two-stage build passes
- *Time lost:* five builds hung in stage 1, one of them with untouched code. See MAIN
- *Found on the way:* the desktop freeze, see MAIN
- *Version numbers:* this branch and UEFI step M3 both call their change Calico C 0.4. M3 reaches main first, so these become 0.5 and 0.6 when merged
- The accepted translation plan is now in the branch, with the compiler fix from M3

**30 Dec, 01:57. Decision by Steve: the original may be compiled on the ThinkStation as a yardstick,** outside the repository, only to compare results with. "Keep things separated and be conscious of space." It gets exactly our options, so every difference is a real one.

**30 Dec, about 01:40. Translation plan finished** by the planner in 12 minutes, checked by the main session.
- *Method:* a converter in Python on the ThinkStation reads the original (kept outside the repository) and writes Calico C with the original's names and comments. What it can't do is written by hand. The build never runs it, and no C comes into the repository
- *Size:* 74,276 lines for the first version. JSON, WAL files, virtual tables with ALTER TABLE and UTF-16 come later
- *Estimate:* 18 to 22 runs of the coding agent, then 5 or 6 for the later parts. To be corrected after step 8
- *Trial:* a small converter got through 1,112 of 2,087 functions. Its output was read, not compiled. The first try silently lost every `!`, `*`, `&` and `~`, so the real one must read its own output back and compare
- *Largest risk:* one function of 8,839 lines, far larger than anything in CalicOS. A made-up one of that size is tested first, in step 5
- *Answered by Steve, 30 Dec:* SQLite is loaded only when a program asks for it, not at every start

**30 Dec, about 01:25. Decision by Steve: translate the original**, bytecode engine included, as `docs/SQLITE-PORT.md` says. The planner and the main session had recommended writing it fresh: about 15,000 to 20,000 lines instead of about 105,000. Consequence: much more work, and the first `SELECT` comes later, but the behaviour is the original's.

**30 Dec, about 01:15. Coder started**, on steps 1 to 4 only, because those are needed whichever way Steve decided.

**30 Dec, 01:12. First plan** (e671853), by the planner in 9 minutes. The main session read it and found one real conflict with Steve's document, fresh or translated, and asked. It also contradicted itself on WAL files; being fixed.
