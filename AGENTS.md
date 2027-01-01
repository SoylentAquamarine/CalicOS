# CalicOS

Develop on the ThinkStation (Arch Linux, steve). The main checkout is ~/Projects/CalicOS and images live in ~/images. Codex works in separate Git worktrees. Check the branch and working tree before editing and preserve local changes.

Edit the OS in src/. Build offline with tools/build.sh from the repository root. See docs/BUILD.md and tools/qemu/sweep.sh.

- Arm the watchdog before running new code on the HP.
- Never issue USB control transfers over SSH on the Mac.
- Never commit ssh/Keys.HC or share images containing keys.
- Verify the target before writing disks. A reset alone authorizes no power changes, tests or disk writes. Stop when asked.

## Sign-up sheet for virtual machines and builds

Several agents share each computer. Every virtual machine and every full build goes through `tools/vmslot.sh`, on whichever computer it runs. Never start QEMU, VirtualBox or a build directly.

- `tools/vmslot.sh list` shows who runs and who waits. Look before you plan a long test.
- `tools/vmslot.sh run COMMAND...` waits for a free place and runs a command that starts one virtual machine. A test that starts several at once signs up once for each.
- `tools/vmslot.sh build COMMAND...` waits for the build lock. One full build at a time on a computer.
- `tools/vmslot.sh all COMMAND...` takes the whole computer (VirtualBox runs, timing tests). Use it rarely.
- Set `VM_WHO` to your job's name. It is first come, first served. A place is freed when the command ends, and a command is ended after 15 minutes (30 for builds and `all`), so split long tests. `VM_LIMIT=seconds` changes that for one command.
- Ending the tool ends its command. A command inside `all` needs no sign-up of its own: `run` and `build` start at once there.
- Don't raise the number of places (`vmslot.sh places`, 1 to 8) to get in sooner. Steve or the overseeing session sets it.
- Each computer keeps its own sheet in `~/.vmslots`. A session signs up on the computer it works on and stays off the others.
- The tool has its own test, which starts no virtual machine: `python3 -B -m unittest tools.tests.test_vmslot`. Run it after any change to the tool.

Notes from Steve's planning chat are in docs/progress/NOTES.md. The overseeing Claude Code session checks them with tools/notes.sh when it starts and after each step. It does not keep a timer running for this (Steve, 30 December 2026). Other agents leave them alone.
