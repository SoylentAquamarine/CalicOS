# Progress: SQLite in Calico C

Branch `sqlite/calico-c` (not on GitHub yet). Roadmap item 11b and the part of 11a it needs. Plan: `docs/SQLITE-CALICO-C.md` on that branch.

**Who:** an Opus agent plans, a Sonnet agent codes, the main Claude session checks both and reports to Steve.
**Rules from Steve (30 Dec):** own worktree and branch, Calico C features first, test in QEMU, stay off main, the roadmap and files other jobs use. The original C source stays outside the repository.

## Now (30 Dec 2026, 01:30)

- **Planner:** rewriting the plan as a translation of the original, with a trial on two or three real functions
- **Coder:** steps 1 to 4: test runner, a check that old programs still compile to the same machine code, `continue`, a warning for `&&` and `||` used as values. Nothing committed yet. It stops after step 4
- **No database code exists yet**

## Log

**30 Dec, about 01:25. Decision by Steve: translate the original**, bytecode engine included, as `docs/SQLITE-PORT.md` says. The planner and the main session had recommended writing it fresh: about 15,000 to 20,000 lines instead of about 105,000. Consequence: much more work, and the first `SELECT` comes later, but the behaviour is the original's.

**30 Dec, about 01:15. Coder started**, on steps 1 to 4 only, because those are needed whichever way Steve decided.

**30 Dec, 01:12. First plan** (e671853), by the planner in 9 minutes. The main session read it and found one real conflict with Steve's document, fresh or translated, and asked. It also contradicted itself on WAL files; being fixed.
