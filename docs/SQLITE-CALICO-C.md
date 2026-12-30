# SQLite in Calico C: the working plan

30 December 2026. Roadmap items 11b and the part of 11a it needs. Status: plan, nothing built yet. It fills in [SQLITE-PORT.md](SQLITE-PORT.md) and changes two things there: the original's source stays **outside** the repo (no C may enter it), and the SQL part is written fresh instead of translated (section 2).

Facts marked **(checked)** were read in the source on this branch, or tried with the host's SQLite 3.55.0. **(not checked)** means: prove it before building on it.

## 1. Calico C features (11a)

Counted in SQLite 3.55.0's core, about 105,000 lines without comments and blank lines:

| In the C source | Times | Needed here? |
|---|---|---|
| `continue` | 438 | **Yes, add.** Reading loops need it all the time; `goto` works but is easy to get wrong |
| `&&` / `\|\|` used as a value | 40 or more | **Add a warning, not the change.** See 1.3 |
| `? :` | 742 | No. `if` and `else`, or `MinI64`/`MaxI64`. The compiler has no way yet to join two values after a branch, so this is a larger change |
| `(type)x` | about 2,900 | No. We write `x(type)` |
| `#define` with values | 205 | No. Small functions |
| `enum`, bit fields | 0 and 5 | No. `#define`, and flags with `&` |
| `typedef`, `const`, `struct` | everywhere | No. `class`, and leave `const` out |

So: the safety test, then two small additions. One commit each.

### 1.1 First: the machine-code safety test

Idea: keep the old source and the old kernel, change **only the compiler**, compile the same programs with both, compare the results.

Files: `tools/tests/codegen/SafeDump.HC` (runs in the VM), `tools/tests/codegen/compare.py`, `tools/tests/codegen/run.sh`, `tools/tests/codegen/skip.txt`.

**Set A, compiled to a file.** `Cmp("/System/Compiler/Compiler","C:/Temp/SafeC","C:/Temp/SafeC")`. Its addresses are relative, so the two `SafeC.BIN.Z` files must be equal byte for byte. With `FULL=1` also the kernel: `Kernel.PRJ` asks questions, so type the answers with `XTalk` into a `User` terminal, as `tools/SelfBuild.HC` does. The kernel holds its compile time (`SYS_COMPILE_TIME` in KStart16.HC **(checked)**), so allow differences in those 8 bytes only.

**Set B, programs compiled in memory.** All other `.HC` files (469 in Programs, Games, Adam, Network, Drivers, Settings, Desktop and Ring3), compiled but not run. For each file, in a new task (so the names go away with it):

1. `Cd` to the file's folder. Make `cc=CmpCtrlNew(MStrPrint("#include \"%s\"",name),0,name)`, `QueIns(cc,Fs->last_cc)`, `Lex(cc)`.
2. `while (cc->token) mc=LexStmt2Bin(cc,&type);`. Don't call `mc`. That is ExeCmdLine's loop (KTask.HC) without `Call`. Do **not** use the ready-made flag `CCF_JUST_LOAD`: it also stops `#exe{}` blocks from running.
3. Write the error and warning counts, then every function in the task's hash table: name, address, size, bytes. Size: `dbg_info->body[max_line+1-min_line]-body[0]`, as HashEntrySize in CHash.HC. Many files don't compile alone, as they belong to a bigger program. That is fine: both compilers must then report the same.
4. Before the first file, write a symbol table: every function, global variable and system symbol of the parent tasks with its address, and the address and size of each hash entry itself (calls to undefined functions go through it). For each file also its own global and static variables.

Things in `#exe{}` and starting values of global variables **do** run. Leave out Install, Kernel, Compiler, `Adam/Opt/Boot`, StartOS and Once, and what `skip.txt` names, each with its reason. Print each file name on the serial port first, so a hang shows its cause.

**Comparing set B.** Functions land at other addresses when the compiler has another size, so bytes that hold addresses differ. `compare.py` accepts a difference only if a 4 or 8 byte window around it means the same symbol plus the same offset in both dumps, as an absolute address or counted from the end of the window. Everything else is a failure, shown with file and function. No masks by hand.

**What is saved where.** `run.sh base IMAGE` stores the dump of the unchanged compiler in `build/sq/codegen-base/` (git-ignored). `run.sh check IMAGE NEW_COMPILER_BIN OPCODES` copies IMAGE, replaces only `Compiler.BIN.Z` and `OpCodes.DD.Z`, runs, compares.

**Test the test first:** base against base must give no difference; base against base with one extra `MAlloc(1000000)` in the code heap before set B must give none either; a compiler with one deliberate change (for example ICAndAnd in BackB.HC emitting an extra NOP) must fail. Only then trust it.

Time: one start (20 s, BIOS) plus compiling. Target one minute without FULL; not measured.

**Making a new compiler without a full build:** put the changed compiler files in a copy of the image, start it, run `Cmp("/System/Compiler/Compiler","Compiler",,':')`, copy out `Compiler.BIN.Z` (C1). Do it again with C1 in place (C2), and again (C3). C2 and C3 must be equal. A full `tools/build.sh` runs once at the end of part 1.

### 1.2 `continue`

Jumps to the next round of the nearest `for`, `while` or `do`. Allowed inside `if`, `{}` and `switch`. Like `break` today, not allowed inside `try`, `catch`, `lock`, or the shared code after `start:`.

No structure grows: CCodeMisc's fields `begin` and `dft` are used only by jump tables **(checked)**, so on a loop's `break` label they can hold "the loop I belong to" and "where continue goes".

- `Compiler/OpCodes.DD`: `KEYWORD continue 48;`. `Compiler/CompilerA.HH`: `#define KW_CONTINUE 48`. `KW_KWS_NUM` is 89, so there is room **(checked)**.
- `Compiler/PrsStmt.HC`:
  - PrsWhile, before its `PrsStmt`: `lb_done->begin=lb_done; lb_done->dft=lb;`
  - PrsDoWhile, before its `PrsStmt`: `lb_done->begin=lb_done;`. After it: `if (lb_done->dft) ICAdd(cc,IC_LABEL,lb_done->dft,0);`
  - PrsFor: the same two lines around the last `PrsStmt`; the label comes before `COCAppend(cc,tmpcbh)`.
  - PrsSwitch gets a last argument `CCodeMisc *lb_break=NULL`, passed by PrsStmt. After each of the two places that make `head.last->lb_break`: `if (lb_break) head.last->lb_break->begin=lb_break->begin;`
  - PrsStmt, next to `KW_BREAK`:
    ```
    case KW_CONTINUE:
      Lex(cc);
      if (!lb_break || !lb_break->begin)
        LexExcept(cc,"'continue' not allowed here at ");
      g_lb=lb_break->begin;
      if (!g_lb->dft)
        g_lb->dft=COCMiscNew(cc,CMT_LABEL);
      ICAdd(cc,IC_JMP,g_lb->dft,0);
      goto sm_semicolon;
    ```
- Risk: small. The extra label is made only when `continue` is used, so old code keeps the same instructions. No source file uses the word outside comments **(checked)**. A `while` or `do` whose step is in the condition works as in C.
- Test `tools/tests/codegen/Continue.HC`: each loop kind; nested; in `if`; in `switch` inside a loop, also with `start`/`end`; first and last round; `for` must still do its step; and one file that must be refused (`continue` outside a loop). Then the safety test.
- Help: `Help/HolyC.DD` says "There is no continue stmt". Replace the line and give an example.

### 1.3 A warning for `&&` and `||` used as a value

`return p && p->x;` runs both sides and crashes. Changing it would change old programs, and the roadmap keeps that as its own 11a item. The database code doesn't need it: it uses `if`. What it needs is that nobody forgets.

- `Kernel/KernelA.HH`: `#define OPTf_WARN_AND_OR_VALUE 0x14 //Both sides always run`, after `0x13` (free, **checked**). A define only, no structure.
- `Compiler/OptPass3.HC`, the group `case IC_AND_AND: case IC_OR_OR:`. In conditions these are already turned into branches before pass 3, so what is left is a value. Give the two their own `break`, and before it:
  ```
  if (!(tmpi->ic_flags&ICF_POP_CMP) && Bt(&cc->opts,OPTf_WARN_AND_OR_VALUE)) {
    PrintWarn("&& or || used as a value: both sides run. Line %d\n",tmpi->ic_line);
    LexWarn(cc);
  }
  ```
  `ICF_POP_CMP` marks `5<i<10`, which is harmless.
- Risk: none to old programs. Off by default, and it changes no code.
- Test: must warn for `return a&&b;`, `x=a||b;`, `F(a&&b)`, `return !(a&&b);`. Must not for `if (a&&b)`, `while (a||b&&c)`, `if (!(a&&b))`, `return 5<i<10;`. Then the safety test. Help: `Help/Options.DD`.

Both additions get one entry each in [CALICO-C-CHANGELOG.md](CALICO-C-CHANGELOG.md), next free numbers (0.4 and 0.5 unless the UEFI work took them). The compiler and kernel sources themselves do **not** use the new pieces yet, so the bootstrap compiler can still build them. The UEFI branch (M3) doesn't touch PrsStmt.HC or OptPass3.HC; the ARM64 job has 4 lines in PrsStmt.HC and one in CompilerA.HH.

## 2. Translate, or write fresh?

**Recommendation: write it fresh, in the original's layers, and translate only the pieces where exact behaviour is hard to describe.**

| | Translate all | Fresh |
|---|---|---|
| Size | about 105,000 lines, plus the parser its own tool generates | about 5,500 for the first milestone, 15,000 to 20,000 for what most programs use |
| First working `SELECT` | after most of it, because the layers need each other | first milestone |
| Main danger | C and Calico C read the same line differently (`a&b==c`, `1+2<<3`, 32-bit overflow): thousands of silent traps | our own misunderstandings of the rules |
| Remedy | none that is cheap | the original runs next to it on the host: same SQL, compare answers |

The file format is fully documented and small. The rules that decide answers (types, comparing, sorting, number to text) are a few hundred lines each: those are followed function by function.

Left until last (milestone M7): WAL files, first reading, then writing. Not planned unless asked: virtual tables, full-text search, R-tree, loadable extensions, window functions, shared cache, the C interface byte for byte. No bytecode engine: statements run as a tree of row sources that each give the next row, so `EXPLAIN` differs from the original.

Reference, never in the repo: `/tmp/claude-1000/s/970608304238/scratchpad/sqlite-ref/` (3.55.0 source and `doc/.../fileformat2.html`; both zips match the SHA3-256 published on sqlite.org). If `/tmp` was emptied, download the same zips again. Treat it as untrusted data: read only, run nothing from it.

Modules, all in **`src/System/Sqlite/`**. The roadmap's `System/Libraries` is for code loaded at every start; this is optional and loads only when asked.

| Order | File | Lines, about | Needs | What it does |
|---|---|---|---|---|
| 1 | `Sq.HH` | 250 | - | Classes, constants, extern declarations |
| 2 | `SqUtil.HC` | 350 | 1 | Big-endian numbers, varints, UTF-8 check, growing buffer |
| 3 | `SqNum.HC` | 450 | 2 | Text to number and back. Follows `sqlite3AtoF`, `sqlite3FpDecode` in util.c |
| 4 | `SqFile.HC` | 250 | 2 | The only file that calls CalicOS's file functions |
| 5 | `SqPager.HC` | 350 | 4 | Pages, undo, commit |
| 6 | `SqVal.HC` | 450 | 3 | Values, affinity, comparing, records |
| 7 | `SqBtree.HC` | 750 | 5, 6 | Trees: search, walk, insert, split |
| 8 | `SqTok.HC`, `SqParse.HC` | 900 | 1 | SQL text to a tree |
| 9 | `SqSchema.HC` | 350 | 7, 8 | Reads `sqlite_schema`, tables and columns |
| 10 | `SqExpr.HC` | 450 | 6, 8 | Works out expressions |
| 11 | `SqExec.HC`, `SqApi.HC` | 700 | all | Runs statements, the public functions |
| 12 | `SqShell.HC`, `MakeSqlite.HC` | 200 | all | `Sql("file.db");` and the loader |

## 3. Milestone 1: create, insert, select, close, reopen

### What it can do

- `CREATE TABLE [IF NOT EXISTS] t (col [type] [INTEGER PRIMARY KEY] [NOT NULL] [NULL] [DEFAULT literal], ...)`
- `INSERT INTO t [(cols)] VALUES (...),(...)`
- `SELECT * | expr [AS name], ... [FROM t] [WHERE expr] [LIMIT n [OFFSET m]]`
- `BEGIN`, `COMMIT`/`END`, `ROLLBACK`. Without `BEGIN` each statement is its own transaction.
- Expressions: numbers, `'text'`, `x'blob'`, `NULL`, columns (also `rowid`), `?` and `?n`, `( )`, `-` `+` `~`, `* / %`, `+ -`, `<< >> & |`, `< <= > >=`, `= == != <> IS IS NOT ISNULL NOTNULL`, `NOT AND OR`, `||`.
- Anything else gives SQL_ERROR with a clear message. **Refuse, never guess.**

**Host-made files:** any rowid table can be read, following the "missing column gives its default" rule. Writing is refused, before any change, when milestone 1 can't keep the file right: the table has an index (also the automatic one of UNIQUE or a non-integer PRIMARY KEY), trigger, CHECK, foreign key, generated column, COLLATE, AUTOINCREMENT or STRICT; the file uses auto-vacuum (header offset 52 not 0) or is in WAL mode. Refused altogether: UTF-16 text, WITHOUT ROWID and virtual tables, tables with generated columns, a read version above 2, and a file with a non-empty `-journal` or `-wal` next to it (an unfinished change made elsewhere: finish it there first).

### Public functions (`SqApi.HC`)

```
public I64 SqlOpen(U8 *name,CSqlDb **_db,I64 flags=SQLO_WRITE|SQLO_CREATE);
public I64 SqlClose(CSqlDb *db);          //SQL_BUSY while statements are open
public I64 SqlPrepare(CSqlDb *db,U8 *sql,CSqlStmt **_st,U8 **_tail=NULL);
public I64 SqlStep(CSqlStmt *st);         //SQL_ROW, SQL_DONE or an error
public I64 SqlReset(CSqlStmt *st);
public I64 SqlFinalize(CSqlStmt *st);
public I64 SqlBindI64(CSqlStmt *st,I64 n,I64 v);   //n counts from 1
public I64 SqlBindF64(CSqlStmt *st,I64 n,F64 v);
public I64 SqlBindText(CSqlStmt *st,I64 n,U8 *s,I64 len=-1);  //copies
public I64 SqlBindBlob(CSqlStmt *st,I64 n,U8 *b,I64 len);
public I64 SqlBindNull(CSqlStmt *st,I64 n);
public I64 SqlColCnt(CSqlStmt *st);
public U8 *SqlColName(CSqlStmt *st,I64 i);         //i counts from 0
public I64 SqlColType(CSqlStmt *st,I64 i);         //SQLT_INT 1, FLOAT 2, TEXT 3, BLOB 4, NULL 5
public I64 SqlColI64(CSqlStmt *st,I64 i);
public F64 SqlColF64(CSqlStmt *st,I64 i);
public U8 *SqlColText(CSqlStmt *st,I64 i,I64 *_len=NULL);  //valid until the next step
public I64 SqlExec(CSqlDb *db,U8 *sql,
  I64 (*row)(CSqlStmt *st,U8 *arg)=NULL,U8 *arg=NULL);     //all statements in sql
public U8 *SqlErrMsg(CSqlDb *db);
public I64 SqlLastRowId(CSqlDb *db);
public I64 SqlChanges(CSqlDb *db);
```

Result numbers are the original's: OK 0, ERROR 1, BUSY 5, LOCKED 6, NOMEM 7, READONLY 8, IOERR 10, CORRUPT 11, FULL 13, CANTOPEN 14, TOOBIG 18, CONSTRAINT 19, MISMATCH 20, MISUSE 21, RANGE 25, NOTADB 26, ROW 100, DONE 101. Internal functions start with `Sq`. No existing name in `src/` starts with `Sql` or `Sq` plus a capital **(checked)**.

### Main classes (`Sq.HH`)

- `CSqPage`: number, `U8 *data`, changed flag, undo mark.
- `CSqPager`: absolute name, page size, usable size, page count, `CSqPage **pages`, undo list, change counter as read, read-only reason.
- `CSqUndo`: page number, copy of the page, page count at that moment, next.
- `CSqVal`: type, `I64 i`, `F64 f`, `U8 *s`, `I64 n`, owned flag.
- `CSqCur`: root, depth, page and cell number for each level (at most 20 levels), at-end flag.
- `CSqTable`, `CSqCol`: name, root page, columns (name, affinity, not-null, default), rowid column, "no writing because" text, "no reading because" text.
- `CSqExpr`: kind, value, left, right, column number. `CSqlStmt`: kind, trees, cursor, parameters, result row, state. `CSqlDb`: pager, tables, error text, statement list, owner task.
- Everything a statement parses hangs in one list of its own and is freed in SqlFinalize.

### Rules for errors

Functions return result numbers and set the message with `SqErr(db,rc,fmt,...)`. Only `SqFile.HC` meets exceptions: the disk code throws `'Drv'`, `'File'`, `'NvIO'` and others. Each call sits in `try`/`catch`, sets `Fs->catch_except=TRUE`, returns SQL_IOERR or SQL_FULL. A failed statement undoes its own changes and leaves an open transaction usable. Every number read from a file is checked before use as an offset or page number: this runs in ring 0, where a wild pointer can harm the whole system. Page visits in a walk are counted, so a loop in a damaged file ends in SQL_CORRUPT.

### Storage: simple and safe first

Milestone 1 reads the **whole file into memory** and writes the **whole file** at commit. Undo is a list of page copies, made at the first change of a page after a mark; a mark is set at `BEGIN` and at each statement, so both can be undone.

Why this is safe on FAT32 **(checked in FileSysFAT.HC)**: `FileWrite` puts the data in new clusters, then rewrites the one directory sector that points to them, and only then frees the old clusters. A stop halfway leaves the old file, or the new one, and at worst lost clusters. RedSea deletes the old file **first**, so on anything but FAT the database opens read-only.

`SqFile.HC` details, all from the source:
- Use absolute names (`FileNameAbs`). Call `FileFind(name,,FUF_JUST_FILES)` before `FileRead`: FileRead otherwise searches the parent folders, and also tries the `.Z` name.
- Refuse names ending in `.Z`: they would be packed.
- Refuse names over 29 letters: names have at most 37, and `-journal` must fit, or we would miss a journal.
- Just before writing, read the first block again (`FOpen`,`FBlkRead`). If the change counter (offset 24) or the size differs from what was read, someone else wrote: SQL_BUSY, undo, no write.
- After writing, `FileFind` and compare the size. FileWrite returns 0 on failure.

**Header at commit:** counter (24) up by one, the same number at 92, page count at 28, 3055000 at 96, schema number (40) up by one after CREATE. New file: page size 4096, versions 1 and 1, format 4, encoding 1, fractions 64, 32, 32.

**What milestone 1 promises:** after SqlStep returns SQL_DONE for a commit, the data has been handed to the disk. If CalicOS stops during a commit, the file has the old or the new contents. **What it doesn't:**
- Power loss. SATA sends a flush after each write, but its result is ignored (DskAhci.HC line 134). No flush was found in the NVMe or USB drivers. The storage review in the roadmap comes first.
- Real safety with several users. One task opens a file at a time; the counter check catches others, with a small gap.
- Speed for large files. Reading: up to 256 MB. Writing: up to 16 MB, else SQL_TOOBIG, because each cluster is a separate flushed write. Measure, then adjust. A commit needs free space for a second copy.

No journal file is made, so the host never finds a half-finished one from us.

### Rules that are easy to miss

- INTEGER PRIMARY KEY (exactly the word INTEGER): the value is the rowid, and NULL is stored in the record. New rowid: largest plus one. If the largest is I64_MAX: SQL_FULL for now.
- A REAL column stores 2.0 as the integer 2; turn it back into 2.0 when reading **(checked)**. 0 and 1 use serial types 8 and 9.
- The stored SQL is `CREATE TABLE ` plus the original text from the table name to the last bracket: spaces kept, `IF NOT EXISTS` gone **(checked)**.
- Overflow: usable size U, table leaf keeps up to U-35 bytes; otherwise M=((U-12)*32/255)-23, K=M+(P-M)%(U-4), keep K if K<=U-35, else M. Page 1 has 100 bytes less room for its cells, but the same limits.
- A division by zero gives NULL, integer overflow in `+ - *` gives a real, `'10'<9` follows affinity. See `sqlite3VdbeExec` OP_Add, OP_Lt and `sqlite3BinaryCompareCollSeq`.
- Splitting a page: write our own, not `balance_nonroot` (785 lines). Collect the cells plus the new one, share them over 2 or 3 pages by size, put the dividers in the parent, repeat upward. The root keeps its number: its cells move to a new child. If the new cell is the last of the rightmost leaf, start a new page with only that cell, so rows added in order fill pages well. A page without a gap that is big enough is rebuilt from its cells. New pages are added at the end; an existing free list stays as it is.
- One statement may not insert while another is in the middle of a SELECT: SQL_LOCKED. The original allows it; milestone 3 does too.
- Parser depth at most 100: a task has a 256 KB stack and nothing guards its end. No page-sized arrays as local variables.
- Shell: double every `$` in data before printing, or text from a database could run as a DolDoc command.

### Calico C traps for the coding agent

No `? :`, no `(I64)x`, no macros with arguments, no `const`, no `typedef`. Operators bind tightest first: `` ` << >> ``, `* / %`, `&`, `^`, `|`, `+ -`, then comparing. So `a+b&c` is `a+(b&c)`: use brackets in anything mixed. Never `&&` or `||` outside a condition. `$` in a string is `$$`, and never one in a comment. Functions before use, or `extern` once in Sq.HH. Bytes to numbers through SqUtil only. `U8 *` text may hold zeros: carry the length.

## 4. Later milestones

- **M2 Change and find.** UPDATE, DELETE, DROP TABLE, free list, page merging, indexes (CREATE INDEX, UNIQUE, any PRIMARY KEY), using an index for `=`, ranges and ORDER BY. *Test:* 5,000 random changes on both sides from one seed; answers equal, `integrity_check` says ok.
- **M3 Real SQL.** ORDER BY, GROUP BY, HAVING, DISTINCT, joins, subqueries, `IN`, `LIKE`, `BETWEEN`, `CASE`, `CAST`, COLLATE, the common functions, INSERT ... SELECT, UPSERT. *Test:* the public sqllogictest files, run from outside the repo, with a pass count that may only go up.
- **M4 Real storage.** Page cache with a limit, only changed pages written, the original's rollback journal format, recovery of a journal left by us or by the host, savepoints. Needs flush in the drivers and the storage review; that touches the kernel and is a separate job. *Test:* stop the VM at 200 random moments; every time the file opens on the host, says ok, and has whole transactions.
- **M5 The rest of the schema.** Views, triggers, foreign keys, CHECK, AUTOINCREMENT, ALTER TABLE, WITHOUT ROWID, generated columns, STRICT, common table expressions. *Test:* host-made files with each, changed in CalicOS, checked on the host.
- **M6 Everyday use.** Several tasks sharing one database with locks, VACUUM, ATTACH, date functions, JSON, a window to browse a database, an entry in Start. *Test:* four tasks writing for a minute; the total is right.
- **M7 WAL files,** first reading, then writing. *Test:* a WAL file left open by the host gives the host's answers.

## 5. Tests

Work folder: `/home/steve/Projects/CalicOS-sqlite/build/sq/` (git-ignored). Run every command from `/home/steve/Projects/CalicOS-sqlite`.

**Base image, once** (a full build, 8 to 15 minutes): `OUT=$PWD/build nice tools/build.sh`, then `tools/tests/sqlite/vm.sh base build/calicos-REV.raw build/sq/base.raw`. That copies it and tags the C: and D: kernels for QEMU's SATA disk, as `~/mkbase.sh` does (read it; don't change it).

**Running without typing.** StartOS.HC runs `C:/Temp/SelfBuild.HC` at start-up if it is there **(checked)**. So:

```
tools/tests/sqlite/vm.sh run NAME BASE JOB.HC [-in HOST GUEST]... [-out GUEST HOST]... [-t SECONDS]
```

1. Copy BASE to `build/sq/NAME.raw` (`cp --sparse=always`).
2. Copy in with mtools: `export MTOOLS_SKIP_CHECK=1; mcopy -o -i build/sq/NAME.raw@@$((63*512)) FILE ::/PATH`. Remove `PATH.Z` first if it exists. JOB.HC goes to `::/Temp/Job.HC`, `tools/tests/sqlite/Run.HC` to `::/Temp/SelfBuild.HC`.
3. Start: `qemu-system-x86_64 -name sq-NAME -machine q35 -accel kvm -smp 2 -m 2048 -drive id=d0,if=none,format=raw,file=build/sq/NAME.raw,cache=writethrough -device ide-hd,drive=d0,bus=ide.0 -nic none -display none -serial file:build/sq/NAME.serial -monitor unix:build/sq/NAME.sock,server,nowait -daemonize -pidfile build/sq/NAME.pid` (BIOS start: about 20 s; UEFI takes 70).
4. Wait for `SQ-DONE n` on the serial port, or the time limit. On a limit save a screenshot and return 1. Then `quit` through the monitor; stop only the process in our own pid file.
5. Copy the results out.

`Run.HC` opens a `User` terminal, types `#include "C:/Temp/Job.HC";` with `XTalk`, waits for the job's done flag, saves the terminal's text to `C:/Temp/Job.DD`, and prints SQ-DONE. All of that is in `tools/SelfBuild.HC` already. The saved text shows compile errors: always copy it out and fail on `ERROR`.

**Same questions to both.** `tools/tests/sqlite/m1.sql` has one statement a line. `Diff.HC` runs them in CalicOS and writes a line for each: number, result number, and each value as `i:12`, `f:3FF8000000000000` (its bits), `t:hex`, `b:hex` or `n`. `diff.py` runs the same lines with Python's `sqlite3` module and compares. Statements milestone 1 refuses are marked `--refuse` and must fail in CalicOS.

| Command | What | Target |
|---|---|---|
| `python3 -m unittest tools.tests.sqlite.test_host` | The Python helpers, no VM | seconds |
| `tools/tests/sqlite/m1.sh unit` | varints, numbers (2,000 host-made pairs), records, trees with small pages | 1 min |
| `tools/tests/sqlite/m1.sh diff` | `m1.sql` on both | 1 min |
| `tools/tests/sqlite/m1.sh trip` | CalicOS makes a file: host `integrity_check` and same rows. Host makes files (page sizes 512, 4096, 65536; big blobs; added columns; deleted rows): CalicOS gives the same rows. CalicOS adds to a host file: host checks. Two starts for "reopen" | 2 min |
| `tools/tests/sqlite/m1.sh bad` | 300 damaged files from one seed: errors allowed, no crash or hang | 1 min |
| `tools/tests/sqlite/m1.sh stop` | Commits in a loop, VM killed at 10 random moments: file ok, whole transactions; `fsck.fat -n` may report only lost clusters | 5 min |
| `tools/tests/sqlite/m1.sh full` | A small FAT disk (`-drive` on ide.1) that fills up: SQL_FULL, old data intact | 1 min |
| `tools/tests/codegen/run.sh check ...` | Section 1.1, after compiler changes only | 1 min |

Killing the VM is not a power cut: QEMU's disk has already accepted the writes. Say so in the guide.

**In parallel:** at most two VMs of 2 GB, names `sq-...`. First check `free -g` (6 GB free) and `pgrep -af qemu-system` (others may be running). Good pairs: codegen with a database test, or two database tests; each has its own image copy. Not during our own full build. Never touch other jobs' VMs or images.

## 6. Work list for the coding agent

Work only in `/home/steve/Projects/CalicOS-sqlite`, branch `sqlite/calico-c`. Leave ROADMAP.md, other worktrees and `~/images` alone. No push, no merge. **One commit per step, only when its "done" is true.** Stop and report when a step can't be done as written, or when the kernel seems to need a change. Comment the code well: what, why, what can go wrong.

1. **VM runner.** `tools/tests/sqlite/vm.sh`, `Run.HC`; build the base image. *Done:* a job that writes a file and prints its text comes back in under a minute; a job with a typing error is reported as failed.
2. **Safety test.** Section 1.1. *Done:* the three tests of the test behave as described; base dump saved; run time and skipped files written at the top of `run.sh`.
3. **`continue`.** Section 1.2, changelog, help. *Done:* Continue.HC passes, safety check shows no difference, C2 equals C3.
4. **The `&&` warning.** Section 1.3, changelog, help. *Done:* as step 3. Then one full `tools/build.sh` passes both stages, and the new image becomes the base for the next steps.
5. **Numbers and values.** `Sq.HH`, `SqUtil.HC`, `SqNum.HC`, `SqVal.HC`, `MakeSqlite.HC` (switches the warning on for its own files and off again), `Unit.HC`. *Done:* unit test passes; every real number and its text equal the host's.
6. **File and pager.** `SqFile.HC`, `SqPager.HC`. *Done:* reads a host file, commits, undoes, all refusals work, disk-full test passes.
7. **Trees.** `SqBtree.HC`. *Done:* 20,000 rows in order, backwards and mixed, page sizes 512 and 4096, with values of 0 to 20,000 bytes; every row found again; the host says ok.
8. **SQL text.** `SqTok.HC`, `SqParse.HC`. *Done:* everything in "What it can do" parses, all else gives an error that names the word.
9. **Schema and running.** `SqSchema.HC`, `SqExpr.HC`, `SqExec.HC`, `SqApi.HC`. *Done:* `m1.sh diff` with at least 300 statements has no difference.
10. **Files both ways.** *Done:* `trip`, `bad`, `stop` and `full` pass.
11. **Shell, help and guide.** `SqShell.HC`: `Sql("C:/Home/my.db");` reads statements up to `;`, prints rows, `.tables`, `.quit`. Help page `src/System/Help/Sqlite.DD` with a link from `Guide.DD` and a line in `MakeHelp.HC` (it explains how). Example `src/Programs/Examples/Sqlite.HC`. Guide `docs/sqlite/README.md`: use, limits, what is safe and what isn't, how to test. Move SQLite's row in THIRD-PARTY.md to "in this project now" (public domain, which functions were followed). *Done:* the example's text runs as written; the page opens; a screenshot shows the shell.
12. **Report.** Lines written, test results, times, memory used after 100 opens and closes (it must not grow), and what was not tested.

Steps 3 and 4 touch the compiler. Step 5 may start before them if it uses neither piece, but not in the same commit.

## 7. Questions for Steve

Work goes on with the default unless he says otherwise.

1. **Fresh instead of a full translation?** Decided by Steve, 30 December 2026: translate the original. Section 2 and everything from section 3 on is being rewritten; steps 1-4 stay. Default: fresh, as in section 2. Smaller and sooner, but it will never have every corner of the original.
2. **What may be left out for good?** Default: the "not planned" list in section 2.
3. **Load it at every start?** Default: no. A program that wants it includes `::/System/Sqlite/MakeSqlite`. Loading always would let every program share one copy, and make start-up slower.

## Not checked

The run times of the new tests; the write speed that sets the 16 MB limit; that all 469 files compile in one start without a hang or an unwanted effect from `#exe{}` or starting values; that a stage 2 compiler builds itself identically (docs/BUILD.md also leaves that open); that directory and data writes reach NVMe and USB disks in order.
