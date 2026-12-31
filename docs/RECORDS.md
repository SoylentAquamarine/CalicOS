# What we keep track of

Steve, 31 December 2026, 15:18: "I don't want to miss anything as we move forward. I don't want to have not been doing something over time. If we log everything, we can go back and fix it. But if we don't know, then we miss it and we miss an opportunity."

One list of everything we write down, so that a record that has stopped is noticed. **Each thing has one place.** Another file links to it and doesn't repeat it.

| What | Where | When it is brought up to date | Seen on 31 December |
|---|---|---|---|
| What is planned, and in what order | [ROADMAP.md](../ROADMAP.md) | When Steve decides something, and when an item is finished | Kept |
| What Steve asked for and decided | [NOTES.md](progress/NOTES.md) | At once, with his words and the time | Kept |
| What was done, what went wrong, time lost | [MAIN.md](progress/MAIN.md) | Each step that finishes or fails | Kept |
| **Every known fault** | **KNOWN-PROBLEMS.md, new** | The moment it is seen, whoever sees it | **Missing.** Faults are spread over notes, logs and plans |
| What people notice, for each version | [CHANGELOG.md](../CHANGELOG.md) | In the same merge as the change | **Stopped on 26 December** |
| What each version was tested on | [VERSIONS.md](VERSIONS.md) | Before a number goes up | Kept |
| Attack tests and security reviews | [SECURITY-TESTS.md](SECURITY-TESTS.md) | After each round, passed or failed | **Stopped on 29 December.** The rounds since then are only in MAIN.md |
| What works on which computer | [HARDWARE.md](HARDWARE.md) | When a machine gets a new version, or something is tried there | **Not touched since 28 December** |
| Raw test results | A folder on the ThinkStation, named after the commit | Every full test run, failed ones too | To check. Not in the repository, only the summary |
| Speed, start-up time, memory in use | A table, one line for each version | With the tests of each version | **Missing.** Without it nobody notices that it slowly gets slower or larger |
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
- **A script checks what it can,** in the build's tests: does the change log have lines for what was merged, is every version in VERSIONS.md, do links work, is a file older than it should be
- **Once a week or at every version,** look for what isn't in the table yet: what did we have to search for, or find out twice?
