# SQLite in Calico C: the working plan

30 December 2026, second version. Roadmap item 11b and the part of 11a it needs. **Decided by Steve: SQLite is translated from the original, not written fresh.** This follows [SQLITE-PORT.md](SQLITE-PORT.md) with one change: the original's source stays **outside** the repo, because no C may enter it.

Facts marked **(checked)** were read in the source on this branch, measured on SQLite 3.55.0, or tried with the host's SQLite. **(not checked)** means: prove it before building on it. **(probed)** means: tried in CalicOS by the language probe of step 5 (`tools/tests/sqlite/Probe.HC`, its header has the table of results; P7 is its question 7). Since step 8 the whole translation compiles in CalicOS; only the basics of step 6 have been tested when running.

**Step 5's answer: the translation can go on as planned, with more converter rules than first written** (section 3). The very large function compiles and runs. Several things the first version of this plan took for granted are wrong.

**In short:** a Python program on the ThinkStation reads the original and writes readable Calico C. Its output goes into the repo. What it can't translate is written by hand, function by function. First everything must *translate*, then everything must *compile*, then it is tested from the bottom layer up, each time against the host's SQLite.

## 1. Calico C features (11a)

Counted with a real C parser (libclang) in the 74,276 lines the first version needs (section 2) **(checked)**:

| In the C source | Times | What we do |
|---|---|---|
| `continue` | 324 | **Add to Calico C** (1.2) |
| `&&` / `\|\|` used as a value | 70, against 1,941 in conditions | Converter writes an `if`. **Add the warning** (1.3) to catch what slips through |
| `? :` as a whole statement | 354 | Converter writes `if` / `else` |
| `? :` inside an expression | 176 | Converter uses a helper variable and an `if`. Hard cases by hand |
| `(type)x` | about 2,900 written, 7,248 after macros | Converter: `x(type)` for data pointers only, a mask or sign extension for narrowing, nothing for widening (**probed** P2) |
| Assignment inside an expression | 683 | Works as it is |
| Comma operator | 343 | Separate statements; in `for` it works as it is |
| `typedef` | 217 | Converter uses the class or basic type itself |
| `enum` | 0 | Nothing |
| Bit fields | 45 fields | Plain `U8` or `U32` fields. They are never written to disk |
| Macros with arguments | 205 in the whole source | Small functions; the few that name a field or a statement are expanded |
| `goto` / `switch` | 615 / 66 | `goto` works as it is. `switch` too, except a `case` inside `{}`, `if` or `for` (5 places; **probed** P7) |
| Calls through pointers | 138 | Work as they are |
| Functions with `...` | 17 | Calico C's own `...`, `argc`, `argv`. `va_arg` becomes `argv[n++]`, for a `double` `*(&argv[n++])(F64 *)` (**probed** P8) |

**So no more than `continue` and the warning is added.** `? :` and short-circuit values were weighed again: together they are 600 places, and the converter handles nearly all. Adding them means joining two values after a branch, which touches every optimiser pass and could break old programs. That is a bad trade for 600 places. The same goes for `typedef` and macros: the converter removes them completely, and the result reads better without. If more than about 100 places turn out to need hand work because of one missing feature, stop and report; don't add it silently.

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

Both additions get one entry each in [CALICO-C-CHANGELOG.md](CALICO-C-CHANGELOG.md), numbers 0.7 and 0.8 (0.4 to 0.6 went to the UEFI steps and the repairs). Written before: next free numbers unless the UEFI work took them). The compiler and kernel sources themselves do **not** use the new pieces yet, so the bootstrap compiler can still build them. The UEFI branch (M3) doesn't touch PrsStmt.HC or OptPass3.HC; the ARM64 job has 4 lines in PrsStmt.HC and one in CompilerA.HH.

## 2. What is translated

### Version

**SQLite 3.55.0**, source id `2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985`. It stays pinned until the first full version is finished.

| File | SHA3-256, equal to the one on sqlite.org **(checked)** |
|---|---|
| `https://www.sqlite.org/2026/sqlite-amalgamation-3550000.zip` | `d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214` |
| `https://www.sqlite.org/2026/sqlite-src-3550000.zip` | `1f452f4ec87773effe57e6cb21a437383b90837d4ad68873de3cecca3c193f0f` |

SHA-256 of `sqlite3.c`: `d16663a4682aed21b2e595c68d94758b94c1efba655636093cf18f12b4c1df5a`. The converter checks this and refuses any other file.

Unpacked now in `~/sqlite-work/sqlite-ref/`. If it is ever gone, download the same files again and check them. Untrusted data: read it, run nothing from it, and never copy it into the repo. The converter reads `sqlite3.c` from the first zip; the second has the separate files and the tests.

### Left out of the first version: later, not never

These compile-time options make the first version smaller. The original accepts this set without errors in a syntax check **(checked)**; that it also *behaves* is **not checked**, and SQLite's own documentation doesn't promise it for the single-file source.

- *Because of CalicOS:* `OS_OTHER=1` (own file layer), `THREADSAFE=0`, `MAX_MMAP_SIZE=0`, `OMIT_LOAD_EXTENSION`.
- *Simpler start:* `DEFAULT_MEMSTATUS=0`, `TEMP_STORE=3` (temporary tables in memory), `OMIT_DEPRECATED`, `OMIT_SHARED_CACHE`, `OMIT_AUTOINIT`.
- *Whole features for later:* `OMIT_WAL`, `OMIT_JSON`, `OMIT_VIRTUALTABLE` (this also removes ALTER TABLE), `OMIT_UTF16`, `OMIT_DESERIALIZE`, `OMIT_TRACE`, `OMIT_PROGRESS_CALLBACK`, `OMIT_AUTHORIZATION`, `OMIT_LOOKASIDE`, `OMIT_INCRBLOB`, `OMIT_GET_TABLE`, `OMIT_COMPLETE`, `OMIT_TCL_VARIABLE`, `OMIT_COMPILEOPTION_DIAGS`.

| | Lines, without comments and blank lines **(checked)** |
|---|---|
| Everything, default options | 92,903 |
| Without only what CalicOS can't use and the "simpler start" | 88,863 |
| **First version** | **74,276** |

Large parts that come back later: virtual tables with ALTER 5,489, JSON 4,357, WAL 2,469, deserialize 644, UTF-16 550. Because the converter does the typing, bringing one back means: remove the option, run again, do its hand-written functions, test.

**Kept, although it looks like an extra:** triggers, views, `WITH`, window functions. Leaving them out breaks the ready-made parser **(checked)**. Foreign keys, UPSERT, VACUUM, ATTACH, ANALYZE, generated columns and date functions also stay: they compile together with the rest and need no work of their own except tests.

A statement that belongs to a left-out feature must give an error that says so. Test each one: the parser still knows the words, so silence is possible.

### Files, in the order they are tested

Output goes to `src/System/Sqlite/`, one `.HC` for each original file, same name. Lines are the original's, for the first version **(checked)**.

| Layer | Original files | Lines |
|---|---|---|
| 0. Declarations | sqlite3.h, sqliteInt.h, vdbe.h, vdbeInt.h, btree.h, btreeInt.h, pager.h, pcache.h, whereInt.h, os.h, hash.h, pragma.h, all into `Sqlite.HH`; opcodes.c, global.c | about 4,100 |
| 1. Basics | util, printf, hash, bitvec, random, malloc, mem1, fault, status, utf, rowset | 4,000 |
| 2. Storage | os, pcache, pcache1, pager, memjournal; **new:** `os_calicos.HC` instead of os_unix.c | 4,300, new about 600 |
| 3. Trees | btree, backup | 6,700 |
| 4. Engine | vdbemem, vdbeaux, vdbe, vdbeapi, vdbesort | 10,700 |
| 5. SQL text | tokenize, parse, keywordhash.h, prepare, callback, legacy, main, walker, loadext (what is left of it) | 8,000 |
| 6. Statements | build, resolve, expr, select, insert, update, delete, upsert, trigger, fkey, attach, pragma, analyze, vacuum | 24,600 |
| 7. Planner | where, wherecode, whereexpr, window | 8,600 |
| 8. SQL functions | func, date | 3,000 |

Not needed: os_unix.c, os_win.c, fts5.h, sqlite3ext.h, sqlite3rtree.h, shell.c.

**THIRD-PARTY.md:** the row exists already ("To be translated into Calico C", public domain). At the first commit with translated code, change it to: version 3.55.0 with source id, public domain, translated by `tools/sqlite-translate/`, in `src/System/Sqlite/`. Keep the original's "author disclaims copyright" blessing at the top of each translated file.

## 3. How it is translated

### The choice

| | By hand or by agent, file by file | By converter |
|---|---|---|
| 74,000 lines | All typed again. Nobody can check each line for the traps below | Written in seconds, the same way everywhere |
| A trap found late | Search 74,000 lines again | Fix one rule, run again |
| Comments and names | Tend to get lost or shortened | Kept |
| Next SQLite version | Do it again | Run again, look at the differences |
| Weak side | Silent mistakes | Unusual code; the look of the result |

**Recommendation: converter for everything mechanical, by hand for the rest.** The hand part is a folder of Calico C functions that replace the converter's version by name. Expected there: `va_list` handling, 128-bit multiplication, a few macros with odd shapes. Expected size: under 3 percent of the functions, **not checked**.

- **Where:** `tools/sqlite-translate/`: `translate.py`, `overrides/*.HC`, `names.txt`, `test_translate.py`. It is Python, not C, so it may be in the repo. Its tests may **not** hold pieces of C: they name a function in the reference and hold the expected Calico C.
- **Needs** on the host: clang and Python's `clang.cindex` (23.1.7, installed **(checked)**), and the reference folder with `--ref`.
- **`tools/build.sh` never runs it.** The output is committed like any source, so the build stays offline.
- **Generated files are never edited by hand.** Each says so in its first lines. A mistake is fixed in the converter or in `overrides/`. Otherwise the next run would destroy the fix.

### The trial **(checked)**

A prototype of about 290 lines was written for this plan (scratch only: `~/sqlite-work/conv.py`). It reads real types from the parser, and takes comments and names of constants from the source text. Below is its output; the hand changes are listed under it. **It has not been compiled in CalicOS.**

*Easy: `strHash` in hash.c. The two masks keep the number 32 bits wide, as `unsigned int` does in C.*

```
//The hashing function.
I64 strHash(U8 *z)
{
  I64 h = 0;
  while (z[0]) {  //OPTIMIZATION-IF-TRUE
    //Knuth multiplicative hashing.  (Sorting & Searching, p. 510).
    //0x9e3779b1 is 2654435761 which is the closest prime number to
    //(2**32)*golden_ratio, where golden_ratio = (sqrt(5) - 1)/2.
    //Only bits 0xdf for ASCII and bits 0xbf for EBCDIC each octet are
    //hashed since the omitted bits determine the upper/lower case difference.
    h = (h + (0xdf & *z++)) & 0xFFFFFFFF;
    h = h * 0x9e3779b1 & 0xFFFFFFFF;
  }
  return h;
}
```

*Macros and casts: `allocateSpace` in btree.c (its opening comment and the first asserts are left out here).*

```
I64 allocateSpace(CMemPage *pPage, I64 nByte, I32 *pIdx)
{
  I64 hdr = pPage->hdrOffset;  //Local cache of pPage->hdrOffset
  U8 *data = pPage->aData;  //Local cache of pPage->aData
  I64 top;  //First byte of cell content area
  I32 rc = SQLITE_OK;  //Integer return code
  U8 *pTmp;  //Temp ptr into data[]
  I64 gap;  //First byte of gap between cell pointers and cell content

  //assert(pPage->cellOffset == hdr + 12 - 4*pPage->leaf);
  gap = pPage->cellOffset + 2*pPage->nCell;
  //assert(gap<=65536);
  //EVIDENCE-OF: R-29356-02391 If the database uses a 65536-byte page size
  //and the reserved space is zero (the usual value for reserved space)
  //then the cell content offset of an empty page wants to be 65536.
  //However, that integer is too large to be stored in a 2-byte unsigned
  //integer, so a value of 0 is used in its place.
  pTmp = &data[hdr + 5];
  top = get2byte(pTmp);
  if (gap > top) {
    if (top == 0 && pPage->pBt->usableSize == 65536) {
      top = 65536;
    } else {
      return SQLITE_CORRUPT_PAGE(pPage);
    }
  } else if (top > SqI32(pPage->pBt->usableSize)) {
    return SQLITE_CORRUPT_PAGE(pPage);
  }

  //If there is enough space between gap and top for one more cell pointer,
  //and if the freelist is not empty, then search the
  //freelist looking for a slot big enough to satisfy the request.
  if ((data[hdr + 2] || data[hdr + 1]) && gap + 2 <= top) {
    U8 *pSpace = pageFindSlot(pPage,nByte,&rc);
    if (pSpace) {
      I64 g2;
      //assert(pSpace+nByte<=data+pPage->pBt->usableSize);
      g2 = SqI32(pSpace - data);
      *pIdx = g2;
      if (g2 <= gap) {
        return SQLITE_CORRUPT_PAGE(pPage);
      } else {
        return SQLITE_OK;
      }
    } else if (rc) {
      return rc;
    }
  }

  //The request could not be fulfilled using a freelist slot.  Check
  //to see if defragmentation is necessary.
  if (gap + 2 + nByte > top) {
    //assert(pPage->nCell>0 || CORRUPT_DB);
    //assert(pPage->nFree>=0);
    rc = defragmentPage(pPage,MinI64(4,pPage->nFree-(2+nByte)));
    if (rc) {
      return rc;
    }
    top = get2byteNotZero(&data[hdr+5]);
    //assert(gap+2+nByte<=top);
  }

  //Allocate memory from the gap in between the cell pointer array
  //and the cell content area.  The btreeComputeFreeSpace() call has already
  //validated the freelist.  Given that the freelist is valid, there
  //is no way that the allocation can extend off the end of the page.
  //The assert() below verifies the previous sentence.
  top -= nByte;
  put2byte(&data[hdr+5],top);
  //assert(top+nByte <= (int)pPage->pBt->usableSize);
  *pIdx = top;
  return SQLITE_OK;
}
```

*From vdbe.c: `applyNumericAffinity` (opening comment left out), and one instruction out of `sqlite3VdbeExec`.*

```
U0 applyNumericAffinity(CMem *pRec, I64 bTryForInt)
{
  F64 rValue;
  I64 rc;
  //assert((pRec->flags & (MEM_Str|MEM_Int|MEM_Real|MEM_IntReal))==MEM_Str);
  rc = sqlite3MemRealValueRC(pRec,&rValue);
  if (rc <= 0) {
    return;
  }
  if (rc & 0x10) {
    return;
  }
  if ((rc & 2) == 0 && alsoAnInt(pRec,rValue,&pRec->u.i)) {
    pRec->flags |= MEM_Int;
  } else {
    pRec->u.r = rValue;
    pRec->flags |= MEM_Real;
    if (bTryForInt) {
      sqlite3VdbeIntegerAffinity(pRec,1);
    }
  }
  //TEXT->NUMERIC is many->one.  Hence, it is important to invalidate the
  //string representation after computing a numeric equivalent, because the
  //string representation might not be the canonical representation for the
  //numeric value.  Ticket [343634942dd54ab57b7024] 2018-01-31.
  pRec->flags &= ~MEM_Str;
}

  case OP_AddImm: {  //in1
    pIn1 = &aMem[pOp->p1];
    sqlite3VdbeMemIntegerify(pIn1);
    *(&pIn1->u.i)(U64 *) += pOp->p2;
    break;
  }
```

*Changed by hand above, so to be done by the real converter:* lone `;` lines left by empty macros removed; `CMem` instead of `Csqlite3_value`; `SqI32()` where the prototype wrote `ToI64()`, which goes through a floating-point number; the bracket after `case` on the same line.

**Over the whole first version** the prototype translated 1,112 of 2,087 functions without meeting something it doesn't know: 19,316 of 93,359 source lines, comments included. Mostly the small ones. The other 975 stop at things not built yet: arrays and function pointers as types (466), `sizeof` (154), strings (134), `? :` inside expressions (70), values from `&&` (30), and a short tail. None of these is a new kind of problem.

**What a reader will think.** It is SQLite, and somebody who knows the original finds the way at once: same names, same order, same comments. It doesn't look like the rest of CalicOS: long names, spaces around operators, many small `if` blocks. That is worth keeping, because every line can be held next to the original.

### What the trial taught

1. **The converter must check itself.** The first run lost every `!`, `*`, `&` and `~`, because this version of the library gives no name for them, and most of the result still looked fine. So: anything unknown is an error, never a guess. And after writing each function, read the Calico C back with Calico C's own precedence, and compare its tree with the C parser's. Different tree: error.
2. **Signed against unsigned is the most dangerous trap.** In C, a small unsigned field (`U8`, `U16`) next to an `int` is compared as signed. In Calico C, one unsigned side makes the whole comparison unsigned (`OptFixupBinaryOp1` in OptLib.HC **(checked)**). So `i<p->nField` is wrong when `i` is -1. There are about 141 such places **(checked)**. Each needs a signed value. **(probed, P1)** It is so for fields, array elements, `*p`, narrow locals and function results, but only in comparisons: `/`, `%`, `>>` and `*` with a narrow unsigned value stay signed, as in C. `x+1` is already signed; `x+0` is not, as it is removed before the type counts.
3. **A local variable in a register is always 64 bits,** even when declared `U32`; the compiler only warns (OptPass3.HC **(checked, and probed P3)**). So local numbers become `I64` (`U64` stays), and the wrap to 32 bits is written out with `& 0xFFFFFFFF`. Variables whose address is taken keep their exact size.
4. **A postfix cast never converts (probed, P2).** On a variable or a member it reads that many bytes at its address: `p->u16(I64)` and `(p->u16)(I64)` read 8 bytes, the neighbours included. On a computed value it does nothing at all: `(x+0)(I32)` keeps all 64 bits. Never cast a number this way.
5. **Keep brackets between different kinds of operator,** even where Calico C doesn't need them: `h+0xdf&*z++` is right, but nobody who knows C believes it.
6. **The asserts are a gift.** The original has thousands. The converter gets a switch: as comments for normal use, or live as `SqAssert(...)`. With live asserts the source is 78,984 lines and has no errors in a syntax check **(checked)**. Test layers 1 to 4 with live asserts: they catch a translation mistake where it happens.

### Rules for the converter

- **32 bits:** mask the result of `+ - * <<` and of `~` and unary `-` when C's type is `unsigned int`. `SqI32(x)` is `x<<32>>32`, and so on for 16 and 8. Signed overflow isn't defined in C, so 64 bits is fine there. `int == unsigned` (9 places) is looked at one by one. **(probed, P3)** Memory wraps by itself (fields, parameters, locals whose address is taken). These don't and need the mask or `SqI32`: the value of `(p->u32+=n)`, and **what a function returns**: a `U8`, `I32` or `U32` function hands back all 64 bits, so its `return` is masked.
- **Comparisons (P1):** where C compares signed and an operand is typed `U8`, `U16` or `U32`, write `(x|0)` around that operand (a mask such as `(x&0xFFFF)` works for a field too, but would change a negative difference). `+0` does not work. Where C compares unsigned because of an `unsigned int`, mask the signed side with `&0xFFFFFFFF`; with a `u64`, one side must be a `U64`.
- **Casts of numbers (P2):** only masks and `SqI32()`, `SqI16()`, `SqI8()`. The postfix form is for data pointers. A function pointer can't take it at all (it is read as a call): compare or assign without one.
- **A cast around a step (measured, `tools/tests/sqlite/CastStep.HC`).** A postfix cast and `->` put their class on the **last instruction** of what stands before them, and `++` and `--` take their step from that class. With `I64 *p`: `*(p++)(I32 *)`, `*(++p)(I32 *)` and `*(p--)(I32 *)` move 4 bytes, not 8, and `(p++)(I64)` moves 1; the same for a global, a member, an array element and `(*pp)++`. `(++p)->a` moves 1 byte. A load through `p++` is joined with the step into one instruction, so it takes the step from **what is loaded**: `(*p++)(I8)` moves 1, `(p++)->a` moves by the member's size and `(*pp++)->a` by the structure's size instead of 8. `*(v[i]+=1)(I32 *)` crashes the compiler. Harmless: `*(p+=n)(T *)` and `*(p=q)(T *)` on a variable or a member, `->` after an assignment, `(p++)[i]`, `*p++`, `(p+n)(T *)` (scaled by the old class). **Rule: no cast and no `->` directly after `++`, `--` or a load through a post-step, and no cast after an assignment.** The converter puts `SqPtr()` around it, `*SqPtr(ap++)(I32 *)`: the class then reaches only the call, and the order of evaluation stays. Its own check (rule 1) refuses the bare shape.
- **`char` becomes `U8`.** The original runs on machines with either kind.
- **Numbers with fractions:** Calico C calculates with 80-bit x87 numbers and rounds twice when storing. In a simulation 8 of 30,000 multiplications differed from normal doubles in the last bit, additions none **(checked in simulation)**. Likely cure: set the x87 to 53 bits (control word 0x27F) while the database works and put the old value back. CalicOS saves the x87 setting with each task (FXSAVE in Sched.HC **(checked)**), so other tasks shouldn't notice. **(probed, P11)** It works: 24 operand pairs chosen to round wrongly with the default word (0x37F) are all right with 0x27F; the setting stays through `Yield`, `Sleep` and `throw`, another task and a new task keep the default.
- **Fraction constants are written as bits (P12).** The compiler reads many literals wrongly, without a word: it collects all digits in an `I64` and multiplies by a power of ten (Lex.HC). `122.1`, `30.6001`, `365.25` and `1.0e10` are off in the last bits, `4.6427e+14` is about 18 (**`e+` is misread**), `9223372036854775808.0` is 0. So: whole numbers below 2^53 written without exponent stay; every other constant becomes `SqF(0x...)`, which returns the `F64` with those bits, and in a table its bits in a `U64` array.
- **NaN and large numbers (P12).** `nan==nan` is true and `nan<1` is true in Calico C: NaN is found by its bits, never by comparing. `U64` to `F64` and back treats the number as signed: two helpers (both written in Probe.HC).
- **Initialisers (P7).** A local can't have `{...}`: assign one by one (9 places). `a[]={...}` is refused: write the size (114). Every place and member needs a value: fill with zeros (103 structures, 1 array). The name of another global array in a table is written `&a[0]` (P14).
- **Loops and switch (P7).** `for(;;)` is refused: `while (TRUE)`, or `for (;TRUE;step)` (11 loops without a condition). A `case` inside `{}`, `if` or `for` (5 places) becomes a label there, and a `case` with `goto` at the switch's own level.
- **Structure assignment** (44 places) becomes `MemCpy`; it is refused, not wrong (P4). The counts in these rules are from `refcheck.py` on the first version's options **(checked)**.
- **A structure is never passed by value (P4).** It is not refused, and the called function gets wrong members (every one tried read as the first). The 7 such parameters **(checked)** become a pointer, and the function copies what it points at. No function of the first version returns a structure **(checked)**.
- **Unions:** declared on their own first, then used as a member's type; `union X {...} u;` inside a class is refused (P4).
- **Structures:** same fields, same order, no padding. Nothing on disk depends on their layout. But memory sizes do: `ROUND8`, `SZ_...` macros, arrays at the end of a structure, and memory cut from one block. `sizeof` and `offset` also work on members and two levels deep (P5). Fields of 8 bytes should stay on 8-byte places: the converter adds `pad` fields.
- **Nested unions** become members with a class of their own, so that `pMem->u.i` stays as it is.
- **Same local name twice** in one function, in different blocks: 100 functions, 36 of them with different types **(checked)**. Calico C has one list of locals for a function and refuses this. Same type: declare once (and set it again where C does). Different type: add a number to the name.
- **Names:** `reg` is refused as a name and gets a `_` behind it; `end`, `offset` and `start` work (P10) but get one too, to be safe. `TK_IF` and `TK_ELSE` exist in CalicOS with other values: all of the original's `TK_` names become `SQTK_`. All 10,021 names of the first version were then looked up in the running system (`refcheck.py`): 13 are known to it. Only `reg`, `TK_IF` and `TK_ELSE` matter; the others (`B`, `D`, `E`, `ac`, `cmp`, `ms`, `Bool`, `end`, `offset`, `start`) are hidden by the local name or mean the same.
- **Prototypes:** each function gets exactly one `extern`, in `Sqlite.HH`. A second one binds to nothing. A program that `Load`s the compiled file gives each function it calls one `extern` (no label, no underscore) before the call (P14).
- **Compiling to a file** needs the kernel's headers first, the way `ProbeTabA.HC` includes them: `Cmp` starts from nothing, not even `I64`. Each included file ends with `;;`.
- **Tables with function addresses are filled in by code, not by initialisers (P13, P14).** This is the most serious finding. In a file made by `Cmp`, a function's address in a global or `static` initialiser is **not relocated**: the table holds the offset inside the file, and calling it hangs the system. (In memory it works, but a function compiled after the table gets a wrong address without a word; `Cmp` refuses that case.) So the converter writes `SqInitTables()`, one assignment for each entry (12 tables), called once before first use. Strings, numbers and `&x` in tables are right.
- **Arrays of function pointers** can't be declared: a class with one member, or `U8 *` and a typed pointer (P9).
- **Strings:** `$` becomes `$$`. The original's own `printf` is translated and used, never CalicOS's `Print`, because formats like `%Q`, `%z` and `%!.17g` are its own.
- **Lines** no longer than about 100 letters: break long conditions after `&&` and `||`.

### The parser

SQLite's grammar is turned into tables by its own tool, lemon. We don't run or translate lemon. The single-file source already holds its result for the full grammar: eight number tables (the largest has 2,566 entries), a loop of a few hundred lines, and one large function `yy_reduce` with a `switch` **(checked)**. The converter writes the tables as Calico C arrays and the functions like any others. The same goes for the keyword table (`keywordhash.h`, 148 words) and the opcode numbers.

`parse.HC` starts with a comment: made from parse.y by lemon, change it there. We keep the **full** grammar, so the tables stay the same when features come back. A grammar change of our own would need lemon; none is planned.

### Very large functions

`sqlite3VdbeExec` is 8,839 source lines with one `switch` of about 190 cases. Next are `sqlite3Pragma` 2,405, `yy_reduce` 1,664, `sqlite3Select` 1,410. What the compiler's source says **(checked)**:

- Jump table: up to 65,535 entries; each entry grows to 4 bytes by itself for far code. Enough.
- Jumps and labels: 32-bit distances. Labels are searched in a list from the start each time: slow, but fine for a few thousand.
- Stack: all locals of a function exist at once. For `sqlite3VdbeExec` that is 296 variables, 2.3 KB; the largest function. Tasks have 256 KB and **nothing guards the end**. The original limits expression depth to 1,000; lower it to 100 with its own setting `SQLITE_MAX_EXPR_DEPTH`, and measure.
- Registers: 8 for a function; all other variables live in memory. Slower than C, not wrong.
- One expression may use at most 255 places on the compiler's own stack, which has no check. The converter checks the depth.
- The compiler repeats its last pass until the code stops shrinking, and stops with "Compiler Optimization Error" if it grows. **This is the real risk.** No function in CalicOS is near this size.

**(probed, step 5) It works.** A made-up function of 9,000 lines (200 cases, 300 locals, 400 `goto`s) compiles in 0.22 s in memory and 0.7 to 0.8 s with `Cmp` and gives the right answer both ways; 257 KB of code in memory, 171 KB from `Cmp`; compiling in memory leaves 34 MB held by the task. Time grows a little more than linearly from 1,000 to 9,000 lines, memory linearly. No splitting is needed. The stack depth was not measured there (step 9 measured the basics).

## 4. The layer under SQLite

**Memory.** `mem1.HC` uses `MAlloc`, `Free` and `MSize`. Memory belongs to the task that asked for it, so a database belongs to the task that opened it. Its end is not noticed by SQLite: the shell and the guide say "close first". The file layer notices it for itself: the files and locks of a task that ended without closing are given back (below). SQLite's own memory of that task is gone with it, so nothing else may still use that database's pointers. When memory runs out `MAlloc` throws `'OutMem'` **(checked)**: catch it in `mem1.HC` and return NULL, as the original expects. Limit the page cache with the original's `cache_size`.

**Threads.** None (`THREADSAFE=0`), and all mutex calls disappear (but see "Long statements": the lock is now what makes yielding safe). One database is used by one task. Two tasks may not even use two different databases at the same time while they share global data (random numbers, the page cache's free list): one lock around each public function, waiting with `Yield`. That lock is ours, in the API file, which does not exist yet (step 13). The file layer has a lock of its own, below it, because the pager can be called without that file.

**Files: `os_calicos.HC`, new code,** about 900 lines, in the shape of the original's own small example `test_demovfs.c`, with the lock and access rules of `os_unix.c`. It is in `tools/sqlite-translate/runtime/`; the converter copies it into the output. It does not use `FOpen`: it reads and writes through `ClusAlloc`, `ClusNumNext`, `Clus2Blk`, `BlkRead`, `BlkWrite` and `DirNew` (step 10).

| SQLite wants | CalicOS | So |
|---|---|---|
| Read or write any bytes at any place | Blocks of 512 bytes | Parts of blocks are read, changed, written. Short reads are filled with zeros; a gap before a write is cleared |
| Exact file size | `de.size` may be any number | The directory entry is written together with the data it covers, after it |
| `xSync`: now it is on the disk | Every block write goes to the disk. **The AHCI and NVMe drivers flush the disk's cache after each** (`AhciXfer`, `NVKXfer`), and report a failed flush | Small writes are held back in memory (31 December, "Writes held back" below); `xSync` writes them out, and then they are on the disk. **No flush exists for USB sticks or old IDE (ATA PIO)** |
| `xTruncate` | Nothing | To 0: size 0 in the entry, then the chain is freed. Shorter: only the size changes, **the clusters stay reserved** |
| `xDelete`, `xAccess`, full names | `Del`, `FileFind`, `FileNameAbs` | `FileFind`, never `FileRead`. An empty file does not "exist" (as `os_unix.c`). A full name takes the capitals the disk has. `xOpen`, `xDelete` and `xAccess` look names up the same way, so `CASE.DB-JOURNAL` is the journal of `Case.db`, as on FAT |
| Locks between programs | Nothing | A list in memory with SQLite's five levels; one loaded SQLite only |
| Several tasks | Cooperative tasks; disk waits and FAT calls give the processor away | One lock of the layer round every method that touches a node or the disk. The list of open files is on the heap of the task that loaded SQLite; each handle records its task, and `xOpen`, `xDelete`, `xLock` and `xCheckReservedLock` first close the handles of tasks that no longer exist |
| Temporary files (no name) | | `::/Tmp/SqT...`, deleted when closed (savepoints over 64 KB use one) |
| Time, random numbers, waiting | `Now`, `RandU64`, `Sleep` | `Now` is local time: the zone and summer time of Settings are taken off |

Good news for truncating: a database file with extra bytes at its end is still correct for the host, because the header holds the page count. Tried: 16 KB of rubbish added, `integrity_check` says ok, and it stays ok after more inserts **(checked)**.

Names: at most 29 letters for a database (37 for its journal), no `.Z`, and no `!` (`Del` reads `!name` as "every file but this one"). Only FAT can be written: RedSea, exFAT, ext, HFS+, ISO and read-only disks open read-only. The disk code throws exceptions; each method catches them and returns `SQLITE_IOERR_...`, or `SQLITE_FULL` when `ClusAlloc` throws `'Drv'`.

**What the file layer cannot do (kernel work, each a separate job; ask first):**

- **A real truncate** (31 December 2026). A shortened file gives back the clusters behind its new end, with the kernel's `FAT32ShortenClus`, after its smaller size is on the disk. Until then it kept them, and a full disk stayed full.
- **A flush for USB and ATA PIO.**
- **One write for size and data.** FAT has no journal of its own: **nothing here is safe against a power cut**, whatever `synchronous` says. A cut while a file grows or is deleted can leave lost clusters or a damaged FAT or directory.
- **Locks between programs.** Two programs that each load SQLite have two lists.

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

**Same questions to both.** `Diff.HC` runs a file with one SQL statement a line and writes a line for each: number, result code, error text, and each value as `i:12`, `f:3FF8000000000000` (its bits), `t:hex`, `b:hex` or `n`. `diff.py` does the same with Python's `sqlite3` on the host and compares. As this is the same program, **error texts and row order must match too**.

**EXPLAIN** is the best test of all: the same SQL must give the same list of instructions. It shows a wrong planner or code generator even when the answers happen to be right. Beware: the host's SQLite has other compile options, so some listings will differ rightly. So compare with the yardstick (question 1), which has our options. A difference that remains is accepted only with a written reason in `explain-known.txt`.

**The original's own tests.** The `test/` folder has 1,211 `.test` files with 15,280 `do_execsql_test`, 1,550 `do_catchsql_test`, 429 `do_eqp_test` and about 31,000 older `do_test` **(checked)**. They are Tcl programs, and Tcl isn't on this machine. We don't need it: `take_tests.py` (ours) picks out the first two kinds when they hold plain SQL, skips what uses Tcl variables, and lets the **host's SQLite** give the expected answers. How many remain is **not checked**. The files stay outside the repo; the repo holds only our script and the list of names that pass. The pass count may only go up. The public sqllogictest files come later, the same way.

**Milestones: what really works at each**

| | Test against the host | What a user can do |
|---|---|---|
| A. It translates | Trees equal for all functions, on the host | Nothing |
| B. It compiles | The whole source compiles in CalicOS, no `&&` warning | Nothing |
| C. Basics | 5,000 numbers to text and back; the original's `printf` formats; varints; hashing | Nothing yet, but the hardest number rules are proved |
| D. Pager | CalicOS changes pages of a host file, commits, rolls back; the host says ok. A journal left by the host is rolled back here, and the other way | Nothing |
| E. Trees | 20,000 rows and an index written through the B-tree functions; host `integrity_check` ok. Host files read completely | Nothing, only test programs |
| F. Engine | Hand-made instruction lists, copied from the host's EXPLAIN, give the same rows | Nothing |
| G. **First SQL** | `CREATE`, `INSERT`, `SELECT`, close, reopen | The first real use. Comes late: parser, code generator and planner need each other |
| H. Full first version | All SQL tests, EXPLAIN, damaged files, stopped VMs | Nearly all of SQLite, except section 2's list |

Said plainly: until G there is nothing to show Steve except test results.

**Damage and stops.** 500 damaged files from one seed: errors allowed, no crash, no hang. A wild pointer here can harm the whole system. The original's `test/fuzzdata*.db` are an extra source, from outside the repo. Commits in a loop with the VM killed at 200 random moments: each time the file opens on the host, ok, with whole transactions. A small disk that fills up: `SQLITE_FULL`, old data intact. Killing a VM is not a power cut: QEMU's disk already has the writes. Say so in the guide.

**In parallel:** at most two VMs of 2 GB, names `sq-...`. First check `free -g` (6 GB free) and `pgrep -af qemu-system` (others may be running). Good pairs: codegen with a database test, or two database tests; each has its own image copy. Not during our own full build. Never touch other jobs' VMs or images.

## 6. Work list for the coding agent

Work only in `/home/steve/Projects/CalicOS-sqlite`, branch `sqlite/calico-c`. Leave ROADMAP.md, other worktrees and `~/images` alone. No push, no merge. **One commit per step, only when its "done" is true.** Stop and report when a step can't be done as written, or when the kernel seems to need a change. Comment the code well: what, why, what can go wrong.

1. **VM runner.** `tools/tests/sqlite/vm.sh`, `Run.HC`; build the base image. *Done:* a job that writes a file and prints its text comes back in under a minute; a job with a typing error is reported as failed.
2. **Safety test.** Section 1.1. *Done:* the three tests of the test behave as described; base dump saved; run time and skipped files written at the top of `run.sh`.
3. **`continue`.** Section 1.2, changelog, help. *Done:* Continue.HC passes, safety check shows no difference, C2 equals C3.
4. **The `&&` warning.** Section 1.3, changelog, help. *Done:* as step 3. Then one full `tools/build.sh` passes both stages, and the new image becomes the base for the next steps.
5. **Language probe.** `tools/tests/sqlite/Probe.HC`: small programs with known answers for everything section 3 assumes. Signed against unsigned; `(x)(I64)`; 32-bit wrap in registers and in memory; nested unions; arrays at the end of a class; tables with strings and function addresses, both compiled in memory and with `Cmp`; an address of a function that comes later; `...` functions; 53-bit x87 with two tasks. And `Big.HC`, made by a Python script: one function with 200 cases, 9,000 lines, 300 locals, 400 `goto`s. *Done:* a table of results in the test folder's header comment, section 3's rules corrected where wrong, compile time and memory of Big.HC written down. **If Big.HC fails, stop and report.**
6. **Converter, part 1: expressions and small files.** `translate.py` with the tree check, `overrides/`, tests; util, hash, bitvec, random, rowset, utf. *Done:* these files translate, compile in CalicOS, and `strHash`, varints and `sqlite3AtoF` give the host's results.
7. **Converter, part 2: everything (milestone A).** Declarations, macros, tables, parser, all 2,087 functions. *Done:* no unknowns, all trees equal, the number of overrides reported. The output isn't committed yet, only the converter.
8. **It compiles (milestone B).** Fix rules until the whole output compiles, first in memory, then to a file with `Cmp`. *Done:* no errors, no warnings except "Using 64-bit reg var"; code size, compile time and load time measured; output committed; THIRD-PARTY.md.
9. **Basics (C),** with live asserts, also printf, malloc, mem1.
10. **Files and pager (D).** `os_calicos.HC`, pcache, pager, memjournal. Includes: disk full, exceptions, journals both ways, size of the journal exact to the byte.
11. **Trees (E).** Page sizes 512, 4096 and 65536; values of 0 to 100,000 bytes; insert, delete, balance.
12. **Engine (F).** A small loader for instruction lists; vdbemem, vdbeaux, vdbe, vdbeapi, vdbesort.
13. **First SQL (G).** main, prepare, parser, build, the rest. *Done:* 300 statements in `first.sql` equal on both sides, and a file made here opens on the host.
14. **SQL in full.** `take_tests.py`, at least 5,000 statements from the original's tests. *Done:* every difference is fixed or has a written reason.
15. **EXPLAIN and planner.** Same for EXPLAIN and EXPLAIN QUERY PLAN. *Done:* 1,000 listings equal, or with a reason.
16. **Damage, stops, full disk (H).** Then without asserts, and memory must not grow over 100 opens and closes. Speed next to the host's, only reported.
17. **For people.** Public functions keep the original's names (`sqlite3_open`, `sqlite3_step`), so its documentation applies. Shell `Sql("C:/Home/my.db");` in new code: statements up to `;`, `.tables`, `.quit`; double every `$` in data before printing, or text from a database could run as a DolDoc command. Help page `src/System/Help/Sqlite.DD`, example `src/Programs/Examples/Sqlite.HC`, guide `docs/sqlite/README.md`. *Done:* the example's text runs as written, a screenshot shows the shell.
18. **Report,** and a full `tools/build.sh`.

Later, each one stage: **19** ALTER TABLE and virtual tables; **20** JSON; **21** WAL, reading and writing, without shared memory between programs; **22** UTF-16, incremental blobs, authorizer, trace, progress, the small rest; **23** full-text search and R-tree, if wanted (not in the counts above); **24** several tasks on one database.

### How much work

- **Written by us:** converter about 2,500 lines of Python, overrides about 1,500, file layer 600, shell 300, tests 2,500. About 7,500 lines.
- **Made by the converter:** about 75,000 lines plus comments, and roughly 10 percent more because of split `? :` and added brackets.
- **Stages:** steps 5 to 18 are 14. Steps 7, 8, 13 and 14 are the hard ones and may each need two or three runs. **Count on 18 to 22 runs of the coding agent** for the first full version, then 5 or 6 for the later features. The estimate rests on the trial; correct it after step 8, when the largest unknowns are gone.
- **Points to stop and think again:** Big.HC fails (5); more than 5 percent of functions need overrides (7); compiling takes so long that daily testing becomes impossible (8).

### What step 6 changed (the converter's first part)

Where this differs from the text above, this is what the converter does.

- **Testing it:** `tools/sqlite-translate/test_translate.py` (the converter itself) and `tools/tests/sqlite/convtest.py` (the translation against a yardstick, in CalicOS; `--asserts` for live asserts).
- **Comparing F64** goes through `SqFEq`, `SqFLt` and so on: besides NaN, `-0.0<0.0` is true against a constant.
- **The value of an assignment** to something narrower than 8 bytes, `x=p->n=0`, has the right low bytes only. The converter widens it again, or splits a chain into two statements.
- **Pointers compare signed** in Calico C. `(u8*)-1`, used as "no end", becomes `0x7FFFFFFFFFFFFFFF`. Real addresses are all far below that.
- **A narrow local that is changed** stays at its exact width with `noreg` (written after the type: `U32 noreg i;`), not as `I64` with masks.
- **Live asserts need `SQLITE_DEBUG`:** many of them call functions that exist only then. Preconditions are then strict, also for tests that call inner functions.
- **`va_list`, 128-bit arithmetic** and the odd macros needed no override: `va_arg` is rewritten in the source before parsing, `SQLITE_DISABLE_INTRINSIC` leaves no 128-bit code, and macros are expanded. No override so far.
- **void pointers** are `U8 *` (`U0 *` warns), and only the externs that are needed are written (unused ones warn).

### What step 7 changed (the converter translates everything)

All 2,087 functions of the first version translate and read back with equal trees, and every variable has its starting value. **One override: `osLocaltime`** (the original asks the C library for local time). The output is not committed yet; `translate.py --ref ... --out DIR` writes it, about 110,000 lines, 3.8 MB.

- **A structure passed by value** (the parser's `Token`) becomes a pointer: the caller copies into a helper variable and passes its address, the callee uses `->`. The same rule writes function pointer types. `c ? a : b` of two structures is two `MemCpy`.
- **A `case` inside a block** stays as a label `sq_caseN:`; the switch gets `case X: goto sq_caseN;` at its end.
- **Arrays sized with structure sizes** get Calico C's size, not C's: bit fields make some classes larger. `srcSpace` and `fromSpace` are 96 bytes (80 in C), the variable length array `saveBuf` is 136. `tables.py` checks every class's `sizeof` in CalicOS against the converter's figure (237 agree).
- **Library functions** go to `runtime/Runtime.HC`: `malloc`, `free`, `realloc` (NULL when `MAlloc` throws), `fabs`, `signbit`, and for `--asserts` also `fprintf`, `fflush`, `abort`; `stdout` and `stderr` are NULL. glibc's `_Generic` wrappers of `strchr` and friends are undefined before parsing.
- **C's `float`** (one table in date.c) is `F64` here, holding the float-rounded value.
- **Files:** one `.HC` for each original file, included by `MakeSqlite.HC` in the order of section 2's table. A variable is at the top of its file; `Globals.HC` holds the one an earlier file names (`sqlite3_version`). `SqInitTables()` in `Init.HC` fills 67 variables. `Stubs.HC` holds 18 functions nothing defines: `sqlite3_os_init` and `sqlite3_os_end` (for `os_calicos.HC`), 16 of left-out ALTER TABLE and virtual tables.
- **`--asserts`** translates everything too (2,172 functions; the tree dumps of treeview.c are stand-ins).
- **Testing it:** `tools/tests/sqlite/tables.py` compiles the declarations and variables in CalicOS with stand-ins for all functions and compares 13,725 values with the yardstick. One differs rightly: the limit on expression depth (100 here).

**Found for step 8** (the output was patched by hand, only in a copy, to see past the first error; with those patches the whole output compiled in memory and `SqInitTables` ran, with and without asserts, with the `&&` warning on):

1. A string literal can't be subscripted: `"abc"[i]` and `&"abc"[n]` (printf.HC, build.HC, resolve.HC, analyze.HC).
2. No declaration between `switch (x) {` and the first `case` (`yy_reduce`): move it before the `switch`.
3. `NULL->pMod->...` in code of the left-out virtual tables (delete.HC): the cast's type is lost.
4. 171 "Unused var" warnings: parameters and locals the original marks unused. Write `no_warn`.

### What step 8 changed (it compiles, milestone B)

The output is in `src/System/Sqlite/` (65 files, 110,249 lines, 3.8 MB). It compiles in memory and with `Cmp`, with and without `--asserts`, with the `&&` warning on: no errors, no warnings at all. Nothing at start-up includes it. **Only step 6's basics and the starting values are tested when running.**

- **Rules added:** a string literal that is subscripted goes through a `U8 *` helper; declarations before the first `case` move in front of the `switch`; `NULL->member` goes through a typed helper; unused parameters and locals get `no_warn`.
- **`Cmp` refuses `&F` while `F` is only declared** (in memory it is right). Where a function's address is taken at or before its definition (9 functions, 11 with asserts), a variable `sq_fn_F` stands for it, filled by `SqInitTables()`.
- **The files:** `Files.HC` includes everything (compile in memory: `#include "::/System/Sqlite/Files"`, then `SqInitTables;`). `Sqlite.PRJ` puts the kernel's headers in front, for `Cmp`. `MakeSqlite.HC` compiles `Sqlite.BIN.Z` if it isn't there, loads it and calls `SqInitTables`. It does **not** notice changed sources: delete the `.BIN.Z` then.
- **`SqInitTables` stays.** 0.6 sets function addresses in tables of `Cmp` files, but dropping it would change the converter for no gain now.
- **`tables.py`** now also compares the loaded file: the real translation and the dumper, compiled together by `Cmp`. 0 differences both ways.

| Measured in QEMU/KVM on the ThinkStation, 30 December 2026 | |
|---|---|
| Code | 659 KB; `Sqlite.BIN.Z` 447 KB (730 KB unpacked) |
| Compile in memory | 0.7 s; holds 7.2 MB (8.3 MB with asserts) |
| `Cmp` and load (first use of `MakeSqlite`) | 4 to 5 s on a full build; 9 to 11 s on an image of `STAGE2=0` |
| Load only | 0.11 s; holds 1.4 MB |
| The image's used space | 3.9 MB more on C: and on D: each |

**Seen for step 9** (not looked into): `sqlite3_snprintf(100,buf,"%d|%x",42,255)` gives `42|0`, and a call mixing `%d %s %x %.3f %Q` faulted in `SqStrLen`. Plain text, `%d`, `%.3f`, `%s` and `%Q` alone were right. Without `sqlite3_initialize` (which needs `os_calicos.HC`) there is no allocator: `sqlite3_mprintf` needs `sqlite3MemSetDefault()` at least.

### What step 9 changed (milestone C, "Basics")

- **The bug: a cast around a step** (section 3, "A cast around a step"). `sqlite3_snprintf(100,b,"%d|%d",42,43)` gave `42|0`, and step 8's fault in `SqStrLen` was the same thing: `va_arg(ap,int)` was written `*(ap++)(I32 *)`, which moves 4 bytes. 87 lines of the output had that shape (main.HC 68, printf.HC 16, vdbeaux.HC 2, date.HC 1). All read `*SqPtr(ap++)(I32 *)` now. The cause is the compiler's: `tools/tests/sqlite/CastStep.HC` measures it.
- **x87.** `Runtime.HC` has `SqFpuEnter()` and `SqFpuLeave()`. The kernel already keeps the control word per task, so it needs no change. **Nothing calls them yet:** there is no API file of our own. When it is written (step 13), each public entry must call them, and restore on a throw too. Number text is not affected: 3.55 converts with integers only.
- **Without `sqlite3_initialize`** (the OS layer is a stub) printf and malloc work after `sqlite3_config(SQLITE_CONFIG_MEMSTATUS,1)` and `sqlite3MallocInit()`.
- **Testing it:** `tools/tests/sqlite/basics.py` (`--asserts`; `--mutate NAME` puts in a mistake that must be noticed). About a minute.

| Measured in QEMU/KVM on the ThinkStation, 30 December 2026, seed 9 | |
|---|---|
| Cases, with and without `--asserts` | 13,341, no difference from the yardstick |
| Number texts and F64 bit patterns | 7,459 (1,198 exactly halfway, 803 beside it, 196 at integer limits, 2,516 bit patterns), bits and nine formats each; also 314 integers at the limits |
| printf, over six public routes | 2,160 cases, 130 of them under a hard heap limit |
| `malloc.c`, `mem1.c` | 2,524 operations; counters, sizes, contents equal; SQLite holds 0 bytes at the end, the task's heap grew by 0 |
| x87 | 250 sums with `func.c`'s summation: 101 differ with the default word, 0 with 53 bits; 10,434 other lines equal both ways while a second task calculated (317 rounds, its word and results unchanged) |
| Deepest stack in these tests | 3,176 bytes of the task's 263,104. Nothing deep runs yet: measure again at step 13 |
| Mistakes put in on purpose | 7 of 7 noticed: va_list step (hang), rounding digit (2,014 differences; a live assert with `--asserts`), halfway rounding (30), `+` flag (477), realloc size (hang), realloc leak (memory grew), x87 word not set (101) |

`convtest.py` (34,441 cases, with and without asserts) and `tables.py` still find no difference.

### What step 10 changed (milestone D, files and pager)

- **`os_calicos.HC`** (section 4) is the VFS; `sqlite3_initialize` works and there are no `os_init` stubs any more. `pcache`, `pcache1`, `pager` and `memjournal` needed no override and no converter rule.
- **The committed output is checked:** `test_translate.py` now fails when `src/System/Sqlite` differs from a fresh translation (in step 9 `Runtime.HC` was left behind).
- **Section 4 was wrong about flushing.** AHCI and NVMe do flush after every write.
- **The pager's error state:** after `SQLITE_FULL` the journal stays on the disk and the next reader plays it back. That is the original's behaviour, and so is a second pager's `B` on a read-only file succeeding: the B-tree must ask `sqlite3PagerIsreadonly`.
- **Testing it:** `tools/tests/sqlite/os_layer.py` (random operations against a host file; `--api` for names, locks, errors; `--drive c|sata|fat16|nvme`) and `pager.py combos|hot|crash|errors|kill` (the same pager calls in CalicOS and on the yardstick; results, VFS calls and written bytes must be equal). Both take `--mutate NAME`. `vm.sh` has two new options: `-q ARGUMENT` for QEMU, `-stop SECONDS` to kill the VM that long after the job prints `SQ-GO`.

### What step 11 changed (milestone E, trees)

- **Nothing had to be changed in the converter:** `btree.c` and `backup.c` behave as the original in every test. No override. The parts of `vdbeaux.c` that compare and unpack records, and `sqlite3_open(":memory:")`, ran for the first time and needed nothing either.
- **Testing it:** `tools/tests/sqlite/btree.py random|big|host|damage` with `Btree.HC`. The host makes the script while it runs the same calls on the yardstick; results, VFS calls, written bytes and final files must be equal, with nothing left out. `--no-asserts`, `--seed`, `--mutate NAME` (12 mistakes, all noticed). `Pager.HC`'s recording VFS is now `VfsShim.HC`, used by both. Each group takes 1 to 3 minutes.
- **Fixed damaged files, added after step 11.** With some seeds no random change reached the check that a child page has cells, so the mistake `child-check` passed. `damage` now first runs 16 files that are the same whatever the seed, one thing wrong in each, in a table tree and in an index tree: an interior child and a leaf without cells, a child of the other kind, child number 0, its own page, past the end, and a cell pointer outside the page (leaf and interior).
- **A mistake can hide behind the seed.** `backup-update` passed with seed 4714, whose only backup was of a temporary tree, which nothing writes to during the copy. Now every file sequence ends with a backup, and each backup copies one page, changes page 1 and goes on. After that all eleven `random` mistakes are noticed with seeds 4711 and 4714.
- **A schema without a schema layer:** page 1 is the root of `sqlite_schema`, an ordinary tree with integer keys. The host script builds the records `(type,name,tbl_name,rootpage,sql)` and they are inserted as bytes. A dropped table in auto-vacuum may move another table's root: rewrite that row.
- **The original's rules for callers**, found by live asserts in the first runs of the driver. Whoever calls the B-tree (the engine of step 12) must keep them:
  - When a rollback ends the transaction, every cursor is closed or tripped. `sqlite3BtreeRollback(p,0,0)` with a write cursor open is refused.
  - `BTREE_SAVEPOSITION` on insert: no seek result for a table; for other trees the cursor is already on the entry.
  - `sqlite3BtreeIsEmpty` only on a cursor that is not on a row.
  - `sqlite3VdbeAllocUnpackedRecord` and `RecordUnpack` leave `default_rc` and `eqSeen` as they were.
- **A shorter file gives back its clusters** also when auto-vacuum shrinks a database (section 4).
- **Speed with small pages:** the cache counts pages, so 2,000 pages of 512 bytes are 1 MB and nearly every page of a large insert is written by itself.

| Measured in QEMU/KVM on the ThinkStation, 30 December 2026 | 512 | 4096 (full auto-vacuum) | 65536 |
|---|---|---|---|
| 20,000 rows (to 100,000 bytes) and an index, one transaction, cache 2,000 pages | 19.3 s | 3.7 s | 0.5 s |
| A third deleted, 1/7 rewritten, everything read again | 21.7 s | 6.9 s | 0.6 s |
| Database size | 13.5 MB | 9.7 MB | 14.7 MB |

The times are of the translation without live asserts, on a disk whose flushes QEMU ignores (`cache=unsafe`). Heap after closing: as before. Deepest stack in all groups: 8,480 bytes of 263,104.

### File layer repairs after step 11

A read-only review of `os_calicos.HC` (step 10) listed seven faults. All seven were real. `os_layer.py --faults 1` to `7` shows each one; all seven failed before the repair and pass after it. The switches the test needs (a directory write or `Del` that fails, a wait inside an open and inside a read) are put into the translated copy by the test; the layer itself has none.

1. A write whose directory entry failed left the new size in memory, so a retry skipped the entry and `xSync` reported success. The old size is put back.
2. A truncate that failed left the shorter size in memory, and the retry returned `SQLITE_OK` with the old journal still on the disk. Size and cluster list are put back.
3. Nodes, names and cluster lists were on the heap of the task that opened first. Now on the loading task's heap; a dead task's handles are closed and its locks given back (the text above said nothing about the VFS here).
4. A handle opened read-only accepted `xWrite` and `xTruncate`. Now `SQLITE_IOERR_WRITE` and `SQLITE_IOERR_TRUNCATE`, which is what `os_unix.c` returns when the system refuses (read in its source, not run). Locks are not refused.
5. A `Del` that threw after the entry was gone left open handles writing to freed clusters. The node is marked gone when the entry no longer exists.
6. Two tasks opening one file got two nodes, and two readers shared a node's bounce block. The layer's lock covers both.
7. A journal in other capitals than its database was not found. Handled as FAT does.

Two HolyC traps cost time, in the test and in the layer: a function declared ahead without `extern` gets calls that do nothing, with no message; and swapping a task's data heap round `FOpen` also moves the task's current directory there (the layer copies the `CFile` instead).

Still so: a task killed in the middle of an `xOpen` leaves that half-made node's memory behind; a write that failed on an empty file, followed by a delete, can leave lost clusters; `xAccess` for a missing file now lists its directory, which was not timed.

### What step 13 changed (milestone G, first SQL)

CREATE, INSERT, SELECT, close and reopen work in CalicOS. The parser, the code generator and the planner ran for the first time and behaved as the original in every comparison: **no translation rule had to be changed for a wrong answer.** What was added:

- **The API file (`runtime/Api.HC`).** 20 public functions that can reach a file (open, close, prepare, step, reset, finalize, exec, initialize, shutdown, backup and a few more) set the FPU to 53 bits, take one lock (a task may enter again; a killed task's lock is taken over) and put both back, also on a throw. The translated functions behind them are named `sqi_*`; the converter reads the list from `Api.HC`. A program's callbacks run inside the lock and at 53 bits.
- **ALTER TABLE and virtual tables (`runtime/Omitted.HC`).** The single-file source keeps their grammar rules but not their functions: the original built with our options jumps to address 0 on either (the yardstick crashed). The translation had 16 stand-ins that printed "Not translated" and threw. Now each statement fails with "ALTER TABLE is not in this version" or "virtual tables are not in this version". There are no stand-ins left.
- **A stack guard.** Without it, `SELECT ... UNION ALL ...` with 500 terms damaged the heap (the job hung; the screen showed a bad `Free` in a later `MStrPrint`). A compound SELECT costs 1.3 KB of stack a term and a chain of triggers 2.1 KB a trigger, measured; the original allows 500 and 1,000. `sqlite3Select` and `codeRowTrigger` now fail with "statement is nested too deeply" when less than 48 KB is left (`GUARDS` in `decls.py`). About 150 terms or 90 chained triggers fit; that is worked out from these figures, not tried at the edge. Nested FROM clauses and expressions are held by the expression depth limit (100). **This is the one place where a statement the original runs is refused.** The other recursions of the original have no guard; only the statements of `deep` and `left` were measured.

**Testing it:** `tools/tests/sqlite/first.py GROUP` with `First.HC` and `Tasks.HC` (`--seed`, `--no-asserts`, `--cmp` for the file made by `Cmp`, `--mutate NAME`). The yardstick is built with `SQLITE_MAX_EXPR_DEPTH=100` in `~/sqlite-work/yardstick/first` (with `SQLITE_DEBUG`) and `first-noassert`. Compared for every statement: rows and types, column names and declared types, parameter count, result codes, extended codes, error texts and places, the tail, `changes`, `total_changes`, `last_insert_rowid`, autocommit, the EXPLAIN and EXPLAIN QUERY PLAN listings (not of PRAGMAs), every call that changes a file or a lock with a hash of what is written, and at the end the database files byte for byte. Both sides use the same made-up "random" bytes and clock.

| Group | What | Final runs, 30 December 2026: all the same |
|---|---|---|
| `sql` | `first.sql`, 530 statements | seeds 3, 11 (`--cmp`), 101 (no asserts), 77 (both). With asserts 31,254 lines, 17,097 rows, 5,778 writes; without 29,402 lines |
| `random` | statements from a seed | 400 statements with seeds 5, 6, 7 and 1,200 with seeds 8 and 9; up to 155,594 lines a run |
| `host` | files made by this PC's SQLite 3.55.0, pages of 512, 4096 and 65536, read and changed | seeds 5 and 9 |
| `deep` | deeply nested statements | with and without asserts |
| `left` | CalicOS only: 330 statements, left-out ones and ones too deep | with asserts, and without them on the `Cmp` file |
| `tasks` | CalicOS only: three tasks at once, a call in a call, a throw and a kill inside, the FPU word | with and without asserts |

Every file that CalicOS left passed `PRAGMA integrity_check` on this PC. No compiler warnings. The older tests still pass: `test_translate.py`, `convtest.py`, `tables.py`, `basics.py`, the seven `vdbe.py` groups, the four `btree.py` groups, `pager.py combos`, `os_layer.py` (each once, with asserts).

**Mistakes put in on purpose: 9 of 10 noticed** (OFFSET step, `avg` divisor, scan direction, REPLACE with two conflicts, unary minus, the foreign key counter, no 53 bits, no lock, no stack guard). Not noticed: `cost`, which leaves the IN list's size out of one row estimate of the planner; no plan of these statements changes with it. Two others passed at first (`replace`, and a foreign key counter change on a path nothing ran); statements were added for the first, and the second mistake was moved to the counter's usual path. So step 15 has real work: the plans tested here are not many.

| Measured in QEMU/KVM on the ThinkStation, 30 December 2026 | |
|---|---|
| Compile in memory | 0.71 s; holds 7.4 MB |
| `Cmp` | 0.82 s (disk flushes ignored, `cache=unsafe`); `Sqlite.BIN.Z` 456 KB |
| Load only | 0.022 s; holds 1.37 MB |
| Deepest stack of 263,104 bytes | 22,848 for `first.sql`; 170,896 in `deep`; 216,352 in `left`, at the guard |
| Left after closing and after `sqlite3_shutdown` | no allocation, 0 bytes of the task's heap, no open file; the same after 20 opens and closes |

Opcodes: 162 of 178 ran in these groups. Not run: `ClrSubtype`, `CursorLock`, `CursorUnlock`, `DbLock`, `GetSubtype`, `SetSubtype`, `IFindKey`, `IfEmpty`, `IfNoHope`, `IfSizeBetween`, `IsTrue`, `MaxPgcnt`, `Permutation`, `SeekHit`, `SeekScan`, `Trace`, `VColumn`, `VDestroy` (some ran in step 12's groups).

**Not tested:** `sqlite3_open_v2`, `prepare_v3`, backup, user functions and collations from SQL beyond `tasks`, `sqlite3_interrupt`, damaged files and full disks through SQL, a real machine, and a full `tools/build.sh` with this output.

### What step 14 changed (SQL in full)

116,360 statements from 762 of the original's 1,211 `test/*.test` files give the same results in CalicOS as on the yardstick. **No translation fault was found: the converter, the runtime files and the overrides are unchanged.**

- **`take_tests.py`** takes the statements out, runs each test file alone on the yardstick, drops what can't be compared, and runs the rest in 38 VMs, two at a time. **`tclsql.py`** is enough of Tcl (no Tcl is installed): variables, loops, procs, `if`, `ifcapable`, `expr`, strings, lists. Nothing of the tests runs; what needs a result or a test command is skipped. Extracted SQL goes to `build/sq/s14` only.
- **New command `N`** (First.HC, first.py): close, write length and hash of the three database files, delete them. So the files are compared after each test file, not only at the end.
- **Compared:** everything `first.py` compares, the EXPLAIN and EXPLAIN QUERY PLAN listings of every statement except PRAGMAs included. So step 15 is largely covered already.

| Runs, 30 and 31 December 2026 | Result |
|---|---|
| With asserts, compiled in memory | 140,981 commands, 6,636,252 lines (4,307,196 rows, 412,873 writes): no difference. 29 minutes |
| Without asserts, the file made by `Cmp` | the same 38 batches: no difference |
| Older groups of `first.py`: `sql` (with the new statements), `random`, `host`, `deep`, `left`, `tasks` | passed, each once, with asserts |

10,880 of the 116,360 statements end in an error on both sides (9 percent); 5,092 of those are "no such function", mostly functions the Tcl tests add themselves.

**Opcodes:** not run by anything: `DbLock`, `GetSubtype`, `SetSubtype`, `Trace`, `VColumn`, `VDestroy`.

**Differences seen, all faults of the test, not of the translation:**

| What differed | Cause, and what was done |
|---|---|
| `ATTACH ':mem' \|\| 'ory:'` | The test had renamed half of an expression to a file name. Fixed |
| `'localtime'` and `'utc'` | CalicOS uses its time zone setting (UTC-5, US summer time as installed). The yardstick now runs with the same zone, so `osLocaltime` of `overrides/` is compared too |
| `ATTACH $uri` with a relative name | CalicOS makes the full path, the yardstick's files in memory have none. Such statements are skipped (29) |

No statement was refused by the stack guard.

**Skipped** (the counts are of places that would have run SQL, loops counted each round, so they are rough):

| Why | Count |
|---|---|
| Past the cap of 1,000 commands for one file | 67,776 |
| Needs a result, a variable or a command only Tcl with the original's test harness has (`if`, loops, unknown commands) | about 28,800 |
| A connection to another database file | 3,753 |
| `ifcapable`: a feature we leave out | 1,115 |
| Rest of a file after the yardstick got too slow (0.25 s a command), ran too long or made more than 3 MB of files | 1,429, and 79 single commands |
| `do_eqp_test` (its SQL does run and its plan is compared) | 372 |
| Virtual tables (ALTER TABLE statements are dropped too) | 37 |
| Debugging and heap limit PRAGMAs, over 100,000 bytes, too many attached files, printing too much | under 100 |

**The original itself stops on two statements** (dropped): `ATTACH` of a 9,000 character URI (failed assert), and a schema naming a virtual table (jumps to address 0). CalicOS gives "malformed database schema (h) - virtual tables are not in this version" for the second and the file can be repaired; that is now in `left`. The first was not tried in CalicOS.

**Mistakes put in on purpose** (`take_tests.py --stop-at-first --mutate NAME`): `offset`, `avg`, `reverse`, `replace`, `unary`, `fkcount`, `likebound`, `autoindex`, `winapp`, `windesc`, `sortcost` and `cost` (which step 13 missed) were noticed. `sumover` (a `sum()` past 64 bits gives a number, not "integer overflow") was **not** noticed by the original's statements; statements added to `first.sql` notice it.

**Not tested:** large databases and slow statements (the limits above); rows past the 2,000th of a statement; in these statements, `sqlite3_exec` and binding of values beyond what Tcl variables gave; functions, collations and hooks the Tcl tests register; several connections to different files; multi-statement scripts as one string (they are split); damaged files and full disks as such; a real machine; a full `tools/build.sh`.

### What step 15 changed (EXPLAIN and planner)

**No translation fault was found.** 44,180 EXPLAIN and EXPLAIN QUERY PLAN listings, with their rows, errors and file writes, are the same as the original's. `sqlite_stat4` is not in this build (no `SQLITE_ENABLE_STAT4`), so only `sqlite_stat1` steers the planner.

- **`planner.py`** (new) makes databases with plain, DESC, UNIQUE, partial, expression and collated indexes, asks them about skip-scan, automatic indexes, OR, partial sorts, co-routines, materialized CTEs, LIKE, row values, window functions and joins of up to five tables, first without statistics, then after ANALYZE, then with made-up `sqlite_stat1` rows. `--dry` shows the paths without a VM.
- **`take_tests.py`** now counts listings and the paths the plans name. `TLib.HC`'s result buffer is 96 MB and a full one is an ERROR: with `--cap 3000` one file (`where8`) filled 32 MB and the rest was dropped without a word.

| Run, 31 December 2026, all the same on both sides | EXPLAIN | QUERY PLAN |
|---|---|---|
| `take_tests.py --only 'where\|eqp\|analyze\|skipscan\|join' --cap 3000`: 9,732 statements, 44 files | 12,043 | 6,885 |
| `planner.py --seed 15 --worlds 24` (asserts) | 7,151 | 5,487 |
| `planner.py --seed 1501 --worlds 24 --no-asserts` | 7,361 | 5,253 |

Every path of the list in `take_tests.PATHS` was taken, among them skip-scan in 649 plans, automatic index 1,917, multi-index OR 2,506, partial sort 678, expression index 108, RIGHT JOIN 1,563. `take_tests.py` lost 1,118 statements to "rest of a file after: too slow on the yardstick".

**Mistakes put in on purpose: 7 of 7 noticed** by `planner.py --worlds 12`, with the number of statements that differed: `cost` (21; step 13 missed it), `skipscan` (3), `partial` (26), `multior` (3), `unordered` (75), `sortextra` (1), `scancost` (1,569). The thin ones depend on the seed. The build with asserts reads the planner's constants from a table, so these mistakes fit that build only.

### What step 16 changed (damage, stops, full disk)

**No translation fault and no crash or hang was found.** Everything that could be compared with the original is the same: result codes, texts, rows, every call that changes a file or a lock. WAL is not in this version, so only the rollback journal was tried.

- **New commands of `First.HC`** (`Stress.HC`, and `class Original` in `first.py`): stop the machine at the n-th change, let the n-th call of one kind fail, let the n-th allocation fail, open a damaged file. `VfsShim.HC` and `pager.Yard` can now fail a chosen call.
- **`damage.py`** `cut|io|oom|files` (with the original) and **`full.py`** `full|mem|leak|kill` (CalicOS alone, checked on this PC). `damage.py --quick` takes about 2 minutes a group.

| Run, 31 December 2026 | What | Result |
|---|---|---|
| `damage.py cut` | 12 transactions (delete, truncate and persist journals, auto-vacuum, VACUUM, savepoints, two files with a super-journal, statement journal, overflow, WITHOUT ROWID, trigger) stopped at 1,529 changes (all but 210 of one), between two writes and in the middle: 3,058 stops | 3,047 as before, 11 as after, none between |
| `damage.py io` | 1,526 failed calls: write (IOERR and FULL), read, sync, truncate, delete, size, lock (IOERR and BUSY), unlock, reserved lock, open, access; once or from then on | 1,449 as before, 77 as after |
| `damage.py oom` | 1,920 failed allocations; the sequence of allocations is the original's | 1,907 as before, 13 as after; 0 allocations held after closing |
| `damage.py files` (asserts) | 600 damaged files and 600 of 9,384 small `fuzzdata*.db` of the original: integrity_check, reads, writes, DROP, VACUUM | same on both sides; 20,733 SQLITE_CORRUPT, 1,650 NOTADB |
| `damage.py files --no-asserts --seed 99` | the same with other files, and 48 with a page without cells | same on both sides: 1,248 files, 21,749 CORRUPT, 1,998 NOTADB |
| `damage.py cut`, `io`, `oom` with `--no-asserts` | the same stops and faults on the build without asserts | the same as the original; 3,047 / 11, 1,449 / 77, 1,893 / 17 (before / after), none between |
| `full.py full` | a real FAT16 disk of 8 MB: commit until full, one statement too large in four journal modes, free space varied 60 times (52 filled it), VACUUM, CREATE INDEX, two files | SQLITE_FULL and the old data every time; both files open on this PC |
| `full.py mem` | a VM of 512 MB: huge string, blob, row, `:memory:` database, sort | SQLITE_NOMEM, data intact |
| `full.py leak` (no asserts) | 101 opens and closes | 0 allocations left, heap does not grow |
| `full.py kill --kills 100` | the VM killed while committing, 6,407 commits, 83 times with a journal left | every file opens here, ok, whole transactions, no reported commit lost |

**Mistakes put in on purpose:** a hot journal that is not seen (`cut` notices it); a child page without cells that is accepted (`files` did **not** notice it with 160 damaged files; the 48 fixed files were added and it does).

**What a user will meet** (none of it a fault of the translation; the kernel's file system was not changed here):

- **A full disk stayed full.** A shortened file kept its clusters. Repaired on 31 December 2026 (section 4): `full.py full` checks after each failed statement that the files hold only the clusters they need, and that deleting one row works. A large DELETE can still get `SQLITE_FULL`, because its journal needs room for every page it changes. The way out, tested: `PRAGMA journal_mode=memory`, then delete.
- **`fsck.fat` after that** says "File size is 8192 bytes, cluster chain length is > 8192 bytes" for the file that was rolled back.
- **A killed VM** left the FAT untidy 27 times in 100 (the two FAT copies differ, or a chain is longer than its file says). SQLite's data was whole. FAT32 has no journal; a real power cut is worse than this and was not simulated: the stops of `damage.py cut` are between SQLite's calls, not between the disk blocks of one.
- Seen by the way: `fsck.fat` reports "Invalid '..' entry" for `/etc`, `/Logs` and `/0000Boot` in the fresh base image too.

**Speed**, translation without asserts in QEMU/KVM with disk flushes ignored, next to this PC's SQLite 3.55.0 (other options, other disk; other jobs ran on the machine): 200,000 rows inserted 1.8 s against 0.35; CREATE INDEX 0.8 / 0.27; count and sum 0.043 / 0.019; GROUP BY 0.21 / 0.06; 50,000 index lookups 0.09 / 0.025; an UPDATE and DELETE over the whole table in one transaction 5.3 / 0.50; VACUUM 5.0 / 0.37. The two that write the journal are the slow ones, 10 to 13 times; where the time goes was measured later ("Writes held back").

**Not tested:** WAL (not there); a real machine, USB or NVMe; a power cut between disk blocks; journal modes `off` and `memory` under stops (not safe by design); damaged journals through SQL (step 10 did it at the pager); damaged files the original stops on (none of those made were such, so the CalicOS-only run for them never ran); faults during `open` of a connection; several tasks; a full `tools/build.sh`.

### What step 17 changed (for people)

The shell `Sql()`, `SqlLoad`, the help page, the guide ([sqlite/README.md](sqlite/README.md)) and the example. All new code is hand-written and in `src/System/Sql/`, outside the translation; the translation and the converter are unchanged.

- **Loading.** Only the stub `Sql.HC` is compiled at start-up (from `MakeAdam.HC`). The first use compiles `Sqlite.BIN.Z` when it is missing or older than the sources or the kernel (`Sqlite.STAMP`), then the Adam task loads it, so all tasks share one copy and one list of file locks. `MakeSqlite.HC` still loads a private copy; don't use both.
- **`SqlApi.HH`** declares every public function for all tasks. It is made from the translation by `tools/tests/sqlite/make_api.py`: **run it after running the converter.** The test checks it (`--check`).
- **`SqlSafe`** doubles dollar signs and writes control characters as `\xNN`. All text from a database goes through it.
- **A closed window** rolls back through `task_end_cb`, unless the task is inside a call of SQLite; then the journal does it at the next opening.
- **Seen:** a long `sqlite3_step` never yielded (a 2.2 s count: another task ran 0 times). Repaired: see "Long statements" below.
- **`tools/update_notes.json`** had no entry for any file of `System/Sqlite`; added.

**Test:** `python3 -B tools/tests/sqlite/shell.py` (two VMs, one after the other, about 2.5 minutes). `--mutate` puts a deliberate mistake into the shell.

31 December 2026: 186 checks, none failed. **Mistakes put in on purpose, 5 of 5 noticed:** dollar signs not doubled (24 checks failed), control characters not escaped (the batch job did not reach its end, 93), quotes ignored when looking for `;` (14), no rollback for a closed window (2), no close at all (6). Not run: the built image of a full `tools/build.sh`, a real machine, a system disk that really can't be written (the in-memory way was forced once: 0.7 s, 7.5 MB, shell and example ran).

### Long statements (31 December 2026)

Until now one `sqlite3_step` never gave up the processor: other windows stood still, Ctrl-Alt-C waited, and an endless statement needed a restart.

**What yields.** The original reads `db->u1.isInterrupted` in 9 places (once a loop in the engine, and in the parser, the planner, `count` and `integrity_check`). The converter turns each into `SqInterrupted()` (`runtime/Runtime.HC`), which yields when 10 ms have passed (`cfront.py`, `yielding`; it stops if the count changes in a new version). `sqlite3_progress_handler` stays left out: this needs no change to the yardstick, covers every connection, and a program can't replace it.

**Is this build thread safe? No,** and it does not need to be. `THREADSAFE=0` leaves SQLite without locks of its own; until now only one task got in because of the lock of `Api.HC` and because little yielded. **The lock stays held while a statement yields:** one database call at a time, for all connections. Giving it up in the middle of a step would let a second task into the allocator, the page cache, the random numbers and the file layer, and each would need checking. So other windows get the processor, but their *database* work waits. A task that leaves the lock while another asks for it yields once, so a task calling in a loop does not starve the others.

Functions outside the lock (bind, column, errmsg, malloc, mprintf, randomness, `sqlite3_interrupt`) can now run while another task's statement is half way. They never yield themselves and, except for `sqlite3_interrupt`, work on their caller's own objects. **One connection belongs to one task**, as before, and it now matters more: memory allocated while another task runs a statement dies with that task (a test of mine did this by mistake and got "Bad Free" at `sqlite3_close`). `sqlite3_initialize` returns at once when it has been done, so `SqlLoad` does not wait for another window.

**Ctrl-Alt-C.** The outermost call holds it (`BreakLock`). `SqInterrupted()` sees it waiting and sets the interrupt flag, so the statement ends the original's own way, with `SQLITE_INTERRUPT`; the break is thrown when the call returns. The kernel drops the lock at the first press, and the FAT functions that write lock and unlock it themselves, so `SqBreakHold` takes it again after each yield and before each of those calls. A second press with no yield in between still breaks through: the way out of a callback that never ends. The shell waits for another task's statement where Ctrl-Alt-C can end the wait.

**A task killed in a step** leaves the lock to the next task, and its files and file locks to the file layer (step 11). The journal undoes what it was writing.

| `yield.py gap`, without asserts, QEMU/KVM, host's disk flushes ignored | Statement | Longest wait of another task, before / after |
|---|---|---|
| `count` over 2,000,000 generated rows | 1.6 s | 1,600 / 12 ms |
| sort in memory, 200,000 rows | 0.65 s | 660 / 73 ms |
| 200,000 inserts in one statement | 2.4 to 3 s | 114 / 11 ms |
| `CREATE INDEX` | 2 s | 123 / 109 ms |
| `GROUP BY` | 0.2 s | 139 / 72 ms |
| `integrity_check`, `UPDATE`, `VACUUM`, `DELETE` | up to 10 s | 3 to 21 / 4 to 21 ms |
| `BEGIN; DELETE half; ROLLBACK` | 30 s | 180 / 209 ms |
| one function over megabytes (`hex(zeroblob())`, `replace`) | 0.1 s | the whole time, both |

The waits of about 0.1 to 0.2 s left are in a disk write or in one instruction; more places to yield were not put in. Three tasks writing plain files, without SQLite, made another wait 75 ms; with SQLite up to 630 ms was seen once in `yield.py tasks`; the cause was found later ("Writes held back" below).

**Cost,** medians of six runs before and after with nothing else asking for the processor: 200,000 `step`+`reset` of a trivial statement 81 to 96 ms (19%, about 40 ns a call that takes the lock), the 2,000,000-row `count` 1.55 to 1.69 s (9%), the `ROLLBACK` 29 to 33 s (11%), in-memory sort 6%. The other statements differ by less than one run does from the next (inserts alone ran from 2.4 to 3.8 s). With other windows drawing meanwhile, a statement also shares the processor with them, as it should.

**Testing it:** `tools/tests/sqlite/yield.py gap|speed|tasks`. `tasks` (`Yield.HC`): the screen and another task during a long statement; two and three tasks on their own files and on one; calls outside the lock; `sqlite3_interrupt`; Ctrl-Alt-C set the way the scheduler sets it, with and without the caller's `BreakLock`; tasks killed while reading, writing and waiting. `shell.py` presses the real keys. **Mistakes put in on purpose, 6 of 6 noticed:** no yield, no waiting for the lock, no interrupt on Ctrl-Alt-C, no `BreakLock`, no turn for the waiter, a dead task keeps the lock (the last as a hang).

**Known limits.** Another task's database work waits for a long statement. `sqlite3_busy_timeout` does not help inside one system: the sleeping task holds the lock the other one needs to finish (so since step 13). A user's `sqlite3_exec` callback that itself locks and unlocks Ctrl-Alt-C (file or print functions can) may be broken out of in the middle. A step of one huge function (a `LIKE` with many `%` over long text) is neither yielded nor interrupted until it ends. Only the first core was tried.

### Writes held back, 100 MB, the long wait (31 December 2026, evening)

**Where the time went** (`speed.py --profile`: the timer notes 1,000 times a second what runs). In large updates, deletes, `VACUUM` and `ROLLBACK`, 93 to 95% of the time was in the file layer's write, 77 to 86% in waiting for the disk. SQLite writes its journal in three small pieces for each page. Each piece was a read of the block, a write, a flush, and a directory entry with a flush of its own.

**Now small writes are held back:** up to 128 KB that lie side by side in one file go out in one piece. The rules, in `os_calicos.HC`:

- Only one file holds writes back at a time, temporary files aside. Before another file is written, shortened or deleted, the held writes go out. **So the disk sees the changes in the same order as before.** A database page never gets there before its journal, also with `synchronous=off`.
- Everything is on the disk when `xSync` returns, when a lock is given back, at the end of a transaction with `synchronous=off`, and when the file is closed. No flush was left out: there are fewer of them because there are fewer writes.
- Reading looks at the held writes first.
- If they can't be written they stay held, the call that wanted them gone fails, and they are tried again. A failure stops the files of the same database, not those of another one.
- A task that is killed: its held writes go out when the layer notices that it is gone.

What changes for a power cut: up to 128 KB that were not yet promised (no `COMMIT` had returned) can now be missing. Before, up to one write was missing.

**Tests for it.** `damage.py power`: the machine "stops" with the held writes lost, or with half of them written, in each place, also with `synchronous=off`; the answer must be the state before or after. `os_layer.py --faults 8`: what the disk holds after each step, and directory entries that fail. Seven deliberate mistakes in the new rules (held writes not read, forgotten by sync, wrong order, deleted too early, kept at unlock, lost with a killed task, not cut), 7 of 7 noticed. As before, a "stop" is a stopped program or virtual machine, not a real power cut.

**Speed** (`speed.py`; middle of three runs, seconds; QEMU/KVM, disk flushes ignored; load of the computer 2.7 to 10.7 on 4 cores, other virtual machines ran):

| Statement | Before | Writes held back | Memory 8 bytes at a time too | SQLite on this PC, file in memory | on its disk |
|---|---|---|---|---|---|
| 200,000 rows inserted | 1.86 | 0.57 | 0.57 | 0.12 | 0.37 |
| `CREATE INDEX` | 0.95 | 0.26 | 0.27 | 0.07 | 0.24 |
| `count` and `sum` | 0.047 | 0.045 | 0.043 | 0.018 | 0.019 |
| `GROUP BY` | 0.22 | 0.21 | 0.22 | 0.06 | 0.06 |
| 50,000 index lookups | 0.09 | 0.09 | 0.09 | 0.025 | 0.025 |
| sort | 0.39 | 0.40 | 0.35 | 0.12 | 0.12 |
| `UPDATE` of a third | 5.7 | 0.40 | 0.38 | 0.08 | 0.47 |
| `DELETE` of a tenth | 5.8 | 0.24 | 0.25 | 0.03 | 0.40 |
| `ROLLBACK` of a large change | 5.8 | 0.34 | 0.34 | 0.10 | 0.10 |
| `VACUUM` | 5.3 | 0.25 | 0.23 | 0.04 | 0.34 |
| 100 small transactions | 1.87 | 0.50 | 0.41 | 0.01 | 13.5 |
| `DELETE` of half | 5.0 | 0.33 | 0.31 | 0.08 | 0.43 |

The older comparisons in this file ("10 to 13 times") were with the PC's disk, which really waits for flushes while QEMU ignored ours. The fair one is the file in memory: now 2 to 8 times slower, before up to 180 times for single statements. (100 small transactions: 40 times; each makes and deletes a journal file.) On a real computer each flush costs real time, so the gain there should be at least as large; not measured.

**What is left** (profile of the new state): in large changes still about half in waiting for the disk, in the kernel's AHCI driver, which looks every 0.1 ms whether a command is done. In inserts and `GROUP BY` a quarter in `MAlloc` and `Free`; SQLite's own small store for that (`LOOKASIDE`) is left out of this version, in the yardstick too. The rest is spread over the engine, compiled by a compiler that optimizes little.

**A value of 100 MB works.** `full.py huge`, virtual machine with 4 GB: 100,000,000 random bytes and 92,888,897 letters written, read, changed, copied and compared, twice, in memory and on a FAT32 disk; no "out of memory", and the values were right on this PC too. The earlier failure was the system's memory code, which has been repaired since. In memory it needs about 300 MB for these values, and the heap keeps that until the database is closed.

**The wait of 0.6 seconds is not ours.** `yield.py wait` runs three tasks at a time, 24 times, and notes what ran during the longest wait. With the virtual machine's disk on this PC's disk, which other jobs kept busy, the longest waits were 790, 144, 943 and 1,034 ms. All but one or two of those milliseconds were spent inside the disk driver, waiting for **one** write and its flush. With the machine's disk in the PC's memory the longest waits were 75, 78 and 76 ms, and those were the window manager writing the whole screen to the slow VGA card. So: the PC's disk was busy, and CalicOS's AHCI driver lets no other task run while it waits for a command. SQLite can't change that. On a real computer a disk that wakes from sleep would stop everything in the same way, for seconds (not tried; the driver waits up to 30 s). Repair, if wanted: let `AhciCmdTry` give the processor away while it waits. That is work on the disk driver, for a job of its own.

### Step 18: the report (31 December 2026)

**What works.** SQLite 3.55.0 in Calico C: the shell `Sql()`, `SqlLoad` for programs, database files that move both ways between CalicOS and Linux, everything of SQLite except the left-out list. In the comparisons with the original (steps 13 to 16) no wrong answer is left. Long statements leave other windows alive and can be interrupted. `main` (with its command line in ring 3) is merged; no conflicts.

**Left out:** `ALTER TABLE`, virtual tables (and full-text search), JSON, WAL, UTF-16, loadable extensions, shared cache, progress handler, authorizer, trace, incremental blobs, serialize, `get_table`, `complete`. Programs in ring 3 can't use SQLite.

**Checked on the full build.** `buildtest.sh`: the build's 25 start-up checks and the UEFI compiler tests passed (`smoke 0, efi 0`), twice: after the merge, and after the repair below.

| On that build, seed 3112 unless said | Result |
|---|---|
| `shell.py` (sources in the image packed as .Z) | **first build: failed**, the shell did not compile (`sq_api_waited` unknown to it). Repaired; second build 189 checks, 0 failed |
| `first.py sql`, `random`, `tasks` | passed (556 and 401 commands, 0 differ); again with seed 4217 on the repaired tree |
| `yield.py tasks` | passed; with the lock's wait taken out it fails, as it should |
| `planner.py` | 2,604 commands, 0 differ |
| `damage.py --quick cut`, `io`, `oom`, `files` | 0 differ, 0 broken: 96 stops, 486 failed calls, 96 failed allocations, 66 files |
| `full.py full`, `mem`, `leak`, `kill --kills 15` | passed (698 and 40 checks; 101 opens without growth; 1,065 commits found, 2 volumes `fsck.fat` remarks on) |
| `pager.py crash`, `errors`; `os_layer.py` | passed |
| `ccfix_vm.py`, `shell_vm.py`, `ring3_vm.py` | all passed |

The runs from `first.py` to `os_layer.py` were on the first build's base image and translate the sources afresh; the repair changed only how the shell waits.

**Main moved again** (the compiler now checks its limits); merged a second time without conflicts. Full build `smoke 0, efi 0`, then on that image `shell.py` (189 checks, 0 failed), `first.py sql`, `random`, `tasks` with seed 5120, `yield.py tasks`, `shell_vm.py`, `ring3_vm.py` and `ccfix_vm.py`: all passed. The other rows above and the figures below are from the builds before it.

**Start-up, size, memory** (three starts each, QEMU/KVM; "without" is the same image with the stub's `#include` and `System/Sqlite`, `System/Sql` removed):

| | With | Without |
|---|---|---|
| To the first job after start-up, host's clock | 10.94, 10.99, 10.94 s | 10.64, 11.04, 10.69 s |
| Adam task's memory after start-up | 165,459,944 bytes | 164,379,192 (1,080,752 less) |
| Used on C: (and the same files on D:) | | 3,977,216 bytes less |
| `sqlite3_open` known after start-up | no | no |

Nothing of SQLite is loaded at start-up except the stub, which is about 13 KB. **But the other 1 MB is SQLite too:** `HomeSys.HC` calls `ACInit("/*")`, which reads every text file on the disk for word completion, so the translation's sources are read and their words kept. With `ACInit("/*;!*/System/Sqlite/*")` the Adam task needs 1,009,648 bytes less. Not changed here: it is the system's start-up. No difference in time could be told from the noise (about 0.4 s).

The image file keeps its size. The first use compiles `Sqlite.BIN.Z` (457 KB) in 1.1 to 1.6 s (step 17); a later load took 0.1 s; loaded, it holds 1.8 MB.

**Speed** next to this PC's SQLite: step 16. Cost of yielding: "Long statements".

**After two reviews (1 January 2027).** Codex found four faults in the held-back writes, all real, each with a test that failed before its repair (`os_layer.py --faults 9` to `12`):

1. A last write that failed at the close, or after its task was killed, was lost. A database's is now kept and tried again.
2. A database called `x-journal` lost its order with its own journal after a disk error.
3. After an unlock whose write failed, another connection got the lock at once. Now nobody gets it before the write is done.
4. `xFileSize` could see a size in the middle of another task's change.

The third repair brought a worse fault, which `full.py full` showed: when a transaction filled the disk, the database couldn't be opened for anything, `SQLITE_FULL` each time. What was held back had no room, and the rollback that would have removed it got no lock. Now a hot journal is an exception: the lock is given, and the rollback cuts off what didn't fit. For the same reason a journal's own failed write isn't kept any longer. Nothing was synced, so no change of the database counts on it.

**The kernel's new flush rules fit** (read, `DskBlk.HC`): the file layer writes with `BlkWrite` only, which flushes before and after. What may wait (`BlkWriteLater`) is the FAT. A file's new chain goes to the disk with the next `BlkWrite`, which is its data; what can still be waiting after `xSync` is freed clusters, and a power cut then loses room, no data. When a disk fails at a flush, `BlkWrite` throws from then on: the database can be read, and each change gives an I/O error.

**Known limits,** besides those under "Long statements": no protection from a power cut (FAT has no journal; USB and old IDE disks can't be flushed); large writes slower than on Linux (much faster since the evening: "Writes held back"); a statement nested very deeply is refused; `fsck.fat` may remark on clusters after a killed machine.

**Not tested:** a real machine, USB, NVMe under load; a real power cut; a second core; WAL (not there); Ctrl-Alt-C from a real keyboard in a program that is not the shell (set as the scheduler sets it instead); `sqlite3_busy_timeout` with a second task; user callbacks that run long or lock Ctrl-Alt-C themselves; more than three tasks; `damage.py`, `full.py` without `--quick` on the final tree.

### A later SQLite version

1. Download, check its hash, change the pin.
2. Run the converter on it. Look at the difference between old and new output, in Calico C.
3. An override is marked with a hash of the original function it replaces. Changed original: the converter stops and names it.
4. Run all tests against a host SQLite of the **same** version.

New files or new syntax may need new rules. Do this rarely, for a real reason such as a security fix.

## 7. Questions for Steve

Work goes on with the default unless he says otherwise.

1. **Compiling the original as a yardstick: yes** (Steve, 30 December 2026: "yes things like that are good just keep things separated and be conscious of space"). Only in `~/sqlite-work/yardstick/`, with exactly our options, only to compare with; never in the repo, never installed. Run none of the original's scripts. Keep one build, and remove test databases and disk images after each step.
2. **Load it at every start?** Default: no. A program that wants it includes `::/System/Sqlite/MakeSqlite`, which loads a compiled file. Step 8 measures what that costs.

Not a question, but good to know: the first `SELECT` comes at step 13. The fresh version would have had it sooner; this one then has nearly everything at once.

## Not checked

- Compiling the translated code itself: the trial output was only read. Step 5 tried the language on small programs and one made-up large function.
- From step 5: the stack depth; a `Cmp` file much larger than 9,000 lines; x87 precision on real machines (only QEMU/KVM).
- The behaviour of the chosen options together; only a syntax check was done.
- The file layer's tricks: setting `de.size`, close and reopen as sync, a shorter size with clusters left over. What `fsck.fat` says about the last one.
- That 53-bit x87 gives exactly the host's results for all of SQLite's arithmetic (24 chosen cases do).
- Compile time, load time, code size and speed of the whole translation.
- How many of the original's tests can be used without Tcl.
- The run times of the tests in 1.1; that all 469 files compile in one start without a hang or an unwanted effect from `#exe{}` or starting values; that a stage 2 compiler builds itself identically (docs/BUILD.md also leaves that open); that directory and data writes reach NVMe and USB disks in order.
