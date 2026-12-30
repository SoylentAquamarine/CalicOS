# Growing Calico C

Status: plan only, 28 December 2026. Roadmap item 11a.

**Version numbers:** the [compiler changelog](CALICO-C-CHANGELOG.md) decides (Steve, 29 December 2026). 0.1 is the copy of HolyC, and the newest is 0.3. Each addition below takes the next free number when it is finished.

 The name is explained in [REBRAND.md](../REBRAND.md#calico-c).

**Steve's aim:** make Calico C more compatible with C, without letting it lose what it is.

## What makes it Calico C

These never change, whatever is added:

- You type a line and it runs. The command line, scripts, programs and the system are one language
- No `main` needed. Code outside functions runs from top to bottom
- `"Hello\n";` prints. A function without arguments can be called without brackets
- `5<i<10` means what it looks like
- Ranges in `case`, `start` and `end` in `switch`, `#exe{}`, information about classes, assembler in the middle of code, pictures in the source
- Small enough for one person to understand. The compiler is about 18,000 lines today

## The rule for every addition

1. **Every old program gives exactly the same result.** If an addition changes what existing code means, it doesn't go in Calico C
2. It must be useful in new Calico C programs too, not only for bringing C over
3. It has a test, a help page and an example before it is used in the system
4. When in doubt, leave it out

## Where the two really disagree

Some differences aren't missing pieces. The same line means something else, without any error:

| Line | Calico C | C |
|---|---|---|
| `1+2<<3` | `<<` first: 17 | `+` first: 24 |
| `a & b == c` | `&` first | `==` first |
| `5<i<10` | i is between them | compares 0 or 1 with 10 |
| `"text";` | prints | does nothing |
| Whole-number sums | always 64 bits | usually 32 bits, and they can run over |

So Calico C can't simply turn into C. That is why step 3 below is a separate mode.

## Step 1: the small missing pieces

Checked on 28 December 2026: none of the original 526 source files uses `continue`, `enum` or `typedef` as a word, so adding them can't break one.

- [ ] `continue`
- [ ] `enum`
- [ ] `a ? b : c`
- [ ] `const`: accepted, with a warning when something constant is changed
- [ ] `#include <file>` as well as `"file"`

## Step 2: the larger ones

- [ ] `typedef`
- [ ] `#define` with values, such as `#define MAX(a,b)`
- [ ] The C way of converting, `(I64)x`, beside `x(I64)`
- [ ] `F32`, the small float, for storing and for files. Sums stay in `F64`
- [ ] `struct`, and naming the fields when filling one in
- [ ] Bit fields
- [ ] **Type warnings** you can switch on. Today the compiler checks almost nothing. This helps our own code most
- [ ] A header, `CTypes.HH`, with the C names (`int`, `char`, `size_t`) for programs that want them. They aren't built in

## For safety

Two additions Steve liked on 30 December 2026. They make CalicOS harder to break into, and old programs aren't affected by either.

- [ ] **A program says what it needs**, at the top of its source. The spelling is still to be chosen, for example `#needs network "to fetch the forecast"`. Small for the compiler: it reads the lines, refuses unknown words, and hands the list to the system. The system asks and decides, see [Programs ask, an administrator answers](PROTECTION.md#programs-ask-an-administrator-answers). Goes with roadmap 11c
- [ ] **Arrays that know their length.** Today `a[i]` reads or writes anywhere, also outside the array, and most break-ins in C programs start there. In small steps:
  1. where the compiler already knows the size, such as `U8 buf[64]`, a switch makes it check every index. On for programs in ring 3, off for the old ones until they are moved
  2. an array type that carries its length with it, so a function knows how much it was given
  3. text functions that take the size of the place they write to, and stop there
  4. then our own network, file and picture-reading code, first of all what reads things from outside

A failed check ends the program with the file and line. In the kernel it goes to the log and the debugger. Measure what the checks cost in speed before they are switched on everywhere.

## Step 3: C mode (paused)

Paused with ELF and borrowed C, Steve, 29 December 2026.

For a whole C file, switched on by a line at its top. Not by the file name: on this disk a name ending in `.C` already has another meaning.

- [ ] In that file only, everything in the table above follows C, including 32-bit sums and the order of operators
- [ ] It uses the same compiler, so C and Calico C functions can call each other
- [ ] Started only after steps 1 and 2, and only if there are C programs worth it. **The ELF environment already runs C programs**, compiled on Linux. C mode is for small and middle-sized ones we want to have as our own

Not a goal: every feature of modern C.

**Changed on 29 December 2026:** Steve paused ELF and borrowed C. SQLite is now translated or rewritten in Calico C, see [SQLITE-PORT.md](SQLITE-PORT.md). The encryption library is undecided.

## Turning C into Calico C by hand

Works today for small programs, and gets easier with each step.

- [ ] A checklist for whoever does it, Claude Code included: operator order, 64-bit sums, printing strings, and the pieces that are missing
- [ ] Run the original on Linux and the new one on CalicOS with the same input, and compare
- [ ] The licence of the original still counts. It gets its row in [THIRD-PARTY.md](../THIRD-PARTY.md)

## Doing it safely

The compiler builds the kernel and itself. A mistake can stop CalicOS from starting.

- [ ] **First the tests:** compile every original source file and save the machine code it makes. After each addition, code that doesn't use the new piece must come out identical
- [ ] The new compiler must be able to build itself twice, with the same result both times
- [ ] One addition at a time. Try it in a VM, then through the try-once kernel
- [ ] Our own system code may use a new piece only after it has worked for a while, because the old compiler can't read it
