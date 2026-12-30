# SQLite native port plan

Status: chosen by Steve on 29 December 2026, roadmap item 11b, after Calico C has grown (11a). It replaces the idea of running the C version as an ELF program, which is paused. Not started.

Goal: embedded SQLite-compatible database engine written in Calico C, running locally without a server or external runtime. Preserve SQLite's database file format and SQL behavior. Keep the module optional.

1. Pin a stable upstream SQLite release. Import the amalgamation, headers, public-domain notice and available tests into a reference-only directory; audit separately licensed optional extensions.
2. Map C types, pointers, allocation, memory operations, strings and numeric behavior to Calico C. Establish a native SQLite API compatible with open, prepare, bind, step, finalize and close.
3. Implement the OS/VFS adapter for file access, random bytes, clocks, locking, flush/sync, truncation and error handling. Verify RedSea filesystem durability and locking before enabling concurrent writers.
4. Translate the pager, rollback journal, B-tree, record encoding and database format. Validate round trips with upstream SQLite; test crash recovery and corruption handling.
5. Translate tokenizer, parser, query planner, bytecode engine, expressions, transactions, indexes and constraints. Preserve SQL semantics and parameter binding.
6. Add optional WAL only after shared-memory, locking and durability requirements are met. Add optional extensions incrementally.
7. Provide a native SQL shell and Calico C library examples. No resident database service required.
8. Run upstream available tests, differential SQL tests, file-format interoperability, fault injection and power-loss tests on supported hardware. Measure footprint and performance.

Initial milestone: create, insert, select, close and reopen a database locally. Do not claim full compatibility or ACID durability until verified. Reference import and implementation remain pending.
