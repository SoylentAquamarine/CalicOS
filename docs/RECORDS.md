# What we keep track of

Steve, 31 December 2026, 15:18: "I don't want to miss anything as we move forward. I don't want to have not been doing something over time. If we log everything, we can go back and fix it. But if we don't know, then we miss it and we miss an opportunity."

One list of everything we write down, so that a record that has stopped is noticed. **Each thing has one place.** Another file links to it and doesn't repeat it.

| What | Where | When it is brought up to date | Last looked at: 31 December 2026, about 16:00 |
|---|---|---|---|
| What is planned, and in what order | [ROADMAP.md](../ROADMAP.md) | When Steve decides something, and when an item is finished | Kept |
| What Steve asked for and decided | [NOTES.md](progress/NOTES.md) | At once, with his words and the time | Kept |
| What was done, what went wrong, time lost | [MAIN.md](progress/MAIN.md) | Each step that finishes or fails | Kept |
| Every known fault | [KNOWN-PROBLEMS.md](KNOWN-PROBLEMS.md) | The moment it is seen, whoever sees it | Started. Nothing has been taken from the oldest plans yet, only from the notes, the logs and git since 28 December |
| What people notice, for each version | [CHANGELOG.md](../CHANGELOG.md) | In the same merge as the change | Caught up, to build 5 of 0.1.4. The text for 0.1.5 is a draft |
| What each version was tested on | [VERSIONS.md](VERSIONS.md) | Before a number goes up | Kept |
| Attack tests and security reviews | [SECURITY-TESTS.md](SECURITY-TESTS.md) | After each round, passed or failed | Caught up, to round 34. Round 30 failed and has to be repeated. The network wasn't tested since 29 December |
| What works on which computer | [HARDWARE.md](HARDWARE.md) | When a machine gets a new version, or something is tried there | Caught up. Sound, games and three restarts aren't tried with today's version |
| Raw test results | A folder on the ThinkStation, named after the commit | Every full test run, failed ones too | **Not as described.** The results of 31 December are there, but not sorted by commit, and a repeated test overwrites the first result. Not in the repository, only the summary |
| Speed, start-up time, memory in use | [The table below](#numbers-for-each-version), one line for each version | With the tests of each version | Started. **Start-up time was never measured,** and speeds only by chance |
| Other people's work and licences | [THIRD-PARTY.md](../THIRD-PARTY.md) | Before it goes in | Kept |
| Changes to the language | [CALICO-C-CHANGELOG.md](CALICO-C-CHANGELOG.md) | With each compiler change | Kept |
| What the system itself writes down | `C:/System/Logs` ([LOGGING.md](LOGGING.md)) | By itself | To be designed, next |

Not in the repository, but written down where they are: the keys, the sticks and what is on them, and the copies of the machines. **Never the keys themselves.**

## Known problems, how it works

One list, one line or a few for each: a number, the date, who saw it, on which machine and version, what happens, how to make it happen, how bad it is, and what we know. Then its end: repaired in which commit and version, and which test would notice it now. Closed ones stay in the list.

- **A fault that happened once and not again goes in too,** marked "seen once"
- "Not tested" and "I don't know why" are entries as well
- The change log's *Known problems* are taken from here

## So that nothing stops without being noticed

- **At every version,** go through the table above and write the date in the last column. A record that wasn't kept is caught up first
- **A script checks what it can,** `tools/tests/test_records.py`: is every version of VERSIONS.md in the change log and in the table below, is *Coming next* there, do the links work, are the numbers in KNOWN-PROBLEMS.md right. *Still to come:* does the change log have lines for what was merged, and is a file older than it should be
- **Once a week or at every version,** look for what isn't in the table yet: what did we have to search for, or find out twice?

## Numbers for each version

So that we notice when CalicOS slowly gets slower or larger. One line for each version, filled in with its tests. *Not measured* stays there honestly: nothing is worked out afterwards.

| Version, build | Start-up time | Memory in use, HP | Memory in use, MacBook | Image | Files on C: | Speeds |
|---|---|---|---|---|---|---|
| 0.1.0, ae37a93 | Not measured | 180 MB after 14 minutes | 195 MB after 9 minutes | 333 MB | 31.7 MB | Not measured |
| 0.1.1, 23bc0a6 | Not measured | 244 MB after 14 minutes | 259 MB after 11 minutes | 333 MB | 31.7 MB | Not measured |
| 0.1.2, b28e6ba | Not measured | 266 MB after 3 minutes | Not installed there | 333 MB | 35.5 MB | HP: SQLite, 20,000 rows with an index, 2.4 s |
| 0.1.3, 99044fe | Not measured | 245 MB after 6 minutes | Not installed there | 333 MB | 35.6 MB | QEMU: about 105 pointer positions a second |
| 0.1.4, 5520e5d | Not measured | 245 MB after 5 minutes | 260 MB after 6 minutes | 333 MB | 35.6 MB | Not measured |
| 0.1.4, build 5, 8d4e8ff | Not measured | 118 MB after 5 minutes | 133 MB after 2 minutes | 333 MB | 35.6 MB | QEMU: 94 lines in the ring 3 command line, 0.69 s |

- **Memory in use** is the pool below 2 GB, from the log that is taken every 10 minutes on both computers. The minutes say how long the computer had been running. It grew in 0.1.1 and fell in build 5; the second is because the disk's cache lies above 2 GB now. Why 0.1.2 used more than the others isn't known
- **Image** is the size of the file for the stick. It is fixed, whatever is in it. So **Files on C:** says more: the space in use on C: in the finished image, counted from the images on 31 December. The step in 0.1.2 came with SQLite
- **Start-up time:** the only times we have are older and not exact. A build of 30 December (1b345a0) needed 10 s with BIOS and 16 s with UEFI in QEMU. The version of that afternoon needed about 20 s on both computers, restart included
- **To measure from now on, the same way each time:** from the loader to the desktop; 20,000 rows in SQLite; writing and reading a file of 4 MB; each in QEMU and on both computers
