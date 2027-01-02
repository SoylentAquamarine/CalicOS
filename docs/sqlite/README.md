# SQLite in CalicOS

CalicOS has SQLite 3.55.0, translated into Calico C. A database is one file. In CalicOS itself, the help page is `::/System/Help/Sqlite.DD`; a program to read is `::/Programs/Examples/Sqlite.HC`. The public functions keep the original's names, so [SQLite's documentation](https://www.sqlite.org/docs.html) applies.

## The shell

```
Sql("C:/Home/my.db");
```

It opens the file, or makes it. Without a name the database is in memory. End each statement with `;`. A statement may go over several lines.

```sql
CREATE TABLE IF NOT EXISTS city(name TEXT PRIMARY KEY, people INTEGER);
INSERT OR REPLACE INTO city VALUES('Lima', 10000000), ('Oslo', 700000);
SELECT name, people FROM city
  ORDER BY people DESC;
.tables
.schema city
```

| Command | What it does |
|---|---|
| `.tables` | Names of the tables and views |
| `.schema [name]` | How they were made |
| `.cancel` | Forget a statement that isn't finished |
| `.help` | A short list |
| `.quit` | Close |

A CalicOS terminal takes a typed dollar sign for the start of a command: type two to get one.

The prompt shows when a transaction is open. Closing the shell or its window rolls it back.

`Sql(name,"statements")` runs the text, asks nothing, stops at the first error and returns its result code (0 when all went well).

## From a program

```c
SqlLoad;
U0 Sum()
{
  Csqlite3 *db=NULL;
  Csqlite3_stmt *st=NULL;
  U8 *safe;
  if (!sqlite3_open(":memory:",&db) &&
      !sqlite3_prepare_v2(db,"SELECT 'the sum is '||(2+2)",-1,&st,NULL) &&
      sqlite3_step(st)==SQLITE_ROW) {
    safe=SqlSafe(sqlite3_column_text(st,0));
    "%s\n",safe;
    Free(safe);
  }
  sqlite3_finalize(st);
  sqlite3_close(db);
}
Sum;
```

- `SqlLoad` stands on a line of its own. After it the functions and constants are declared for every task; don't declare them again.
- Print text from a database only through `SqlSafe`. A dollar sign in printed text starts a command in CalicOS.
- A database belongs to the task that opened it, and only that task may use it (one exception: `sqlite3_interrupt`). Close it before the task ends.
- Programs in ring 3 can't use SQLite yet.
- For allocation counts: `SqlLoad(FALSE); sqlite3_config(9,1); sqlite3_initialize;` before anything has used the database since start-up.
- To compile SQLite into one program instead: `#include "::/System/Sqlite/Files"`, then `SqInitTables;`. Don't also use `SqlLoad` there: two copies don't see each other's locks.

## Loading

Nothing of SQLite is loaded at start-up, only the two names `Sql` and `SqlLoad` (`::/System/Sql/Sql.HC`). The first use compiles `::/System/Sqlite/Sqlite.BIN.Z`, and compiles it again when the sources or the kernel have changed. The Adam task then loads it once for everybody. On a system disk that can't be written it is compiled in memory after each start.

Measured in QEMU/KVM on the ThinkStation, 31 December 2026:

| | |
|---|---|
| At start-up | 13 KB in the Adam task, and 1 MB more for word completion, which reads the sources; no difference in boot time could be seen (10.6 to 11.0 s with and without, three starts each) |
| First use: compile and load | about 1.1 to 1.6 s (step 8 measured 4 to 5 s for compile and load on an earlier day) |
| Later starts: load only | about 0.1 s |
| Memory once loaded | 1.8 MB, held until restart |
| `Sqlite.BIN.Z` on the disk | 457 KB; the sources 3.8 MB on C: and on D: each |

## Good to know

- Put many inserts between `BEGIN` and `COMMIT`.
- In QEMU, large changes take 2 to 8 times as long as SQLite on Linux with the file in memory, reading 2 to 4 times. Many small transactions are slower: each writes and deletes a journal file (about 4 ms each in QEMU, more on a real disk).
- Small writes are held back in memory, at most 128 KB, and go to the disk together. When `COMMIT` has returned, everything is on the disk.
- One value may be large: 100 MB was tried, in a virtual machine with 4 GB. Count on about three times its size in memory.
- Only FAT disks can be written. Others open read-only.
- Other windows stay alive during a long statement. It gives the processor away about every 10 ms. Single steps inside it that don't can still be felt: a big sort or `replace()` over megabytes, about 0.1 s.
- Ctrl-Alt-C interrupts the statement (`SQLITE_INTERRUPT`); a change it was making is undone, with the whole transaction if one was open. A program gets the Ctrl-Alt-C as an exception when the call returns. Another task can call `sqlite3_interrupt(db)`. One huge function call, such as a `LIKE` with many `%` over a long text, is only interrupted when it is done.
- One database call runs at a time, for all databases together. Another task's database work waits until the statement is done. In the shell, Ctrl-Alt-C gives up such a wait. Don't call SQLite from a task that must not wait, such as the window manager in a `DrawIt()` of yours.
- A name is at most 29 letters, without `!` and not ending in `.Z`.
- **FAT has no journal. A power cut can damage more than SQLite can repair**, the directory or the FAT too. Keep copies of what matters. USB and old IDE disks also have no way to empty their write cache. The tests stop virtual machines, which is gentler than a real power cut.
- "Out of memory" and "database or disk is full" are ordinary errors; the data stays as it was.
- On a full disk a large `DELETE` can fail too, because its journal needs room. `PRAGMA journal_mode=memory;` first gets round that. It is not safe against a crash while the statement runs. Set `delete` again afterwards.
- Left out: `ALTER TABLE`, virtual tables (and with them full-text search), JSON functions, WAL mode, UTF-16, loadable extensions.
- Files move both ways between CalicOS and Linux. A file in WAL mode needs `PRAGMA journal_mode=delete;` on Linux first.
- Text is bytes. Letters outside plain ASCII written on Linux (UTF-8) are kept, but CalicOS shows them as other signs.

How the translation was made and tested: [../SQLITE-CALICO-C.md](../SQLITE-CALICO-C.md).
