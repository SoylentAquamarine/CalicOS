# CalicOS

Develop on the ThinkStation (Arch Linux, steve). The main checkout is ~/Projects/CalicOS and images live in ~/images. Codex works in separate Git worktrees. Check the branch and working tree before editing and preserve local changes.

Edit the OS in src/. Build offline with tools/build.sh from the repository root. See docs/BUILD.md and tools/qemu/sweep.sh.

- Arm the watchdog before running new code on the HP.
- Never issue USB control transfers over SSH on the Mac.
- Never commit ssh/Keys.HC or share images containing keys.
- Verify the target before writing disks. A reset alone authorizes no power changes, tests or disk writes. Stop when asked.

Notes from Steve's planning chat are in docs/progress/NOTES.md. The overseeing Claude Code session checks them with tools/notes.sh when it starts and after each step. It does not keep a timer running for this (Steve, 30 December 2026). Other agents leave them alone.
