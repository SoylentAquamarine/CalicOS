# Version numbers

Steve's rule, 31 December 2026. The version is **0.1.0** now.

| Number | Goes up when |
|---|---|
| First: **1**.0.0 | Steve signs off on the first finished version. Until then it stays 0 |
| Middle: 0.**2**.0 | A milestone is reached: ring 3 finished, or another large step for the system |
| Last: 0.1.**1** | A smaller version goes to the computers between milestones |

A milestone counts when it is in `main`, its tests pass, and it runs on the HP and the MacBook. The rule for the last number is Claude's suggestion, so the updater can tell versions apart.

## Milestones

| Version | Date | What |
|---|---|---|
| 0.1.0 | December 2026 | The first CalicOS of its own: built offline from its own source, desktop, network, SSH, UEFI loader |
| next | | Candidates: ring 3 for every program, SQLite, all of the memory in use |

## Before the first change

- [ ] The number is typed in about ten places. Keep it in one: `calicos_ver` in the kernel, and let the others read it
- [ ] `HomeSys.HC` has it too. The updater refuses a version that changes this file, because both systems on the disk start with it. So it has to read the number from the kernel first
