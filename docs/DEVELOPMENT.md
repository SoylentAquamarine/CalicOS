# The Development section: plan and free software list

Status: plan only, 27 December 2026. Its place in the order is in [ROADMAP.md](../ROADMAP.md).

**Since 29 December 2026** ELF and borrowed C are paused (Steve), so everything below that is written in C waits.

**Steve's aim:** a Development section in CalicOS, not a system that is only for developers. Calico C at home, contemporary languages next to it, game making at the level of a Commodore 64, and tools for making real Nintendo and Atari games. Gather the free options instead of writing our own.

## The section itself

A **Development** folder on the desktop and in the Start menu, with an icon for each installed tool. As with the Control Panel, an icon appears only when the tool behind it works.

### One editor window for everything (IDE)

Built with the shared toolkit.

- [ ] Files on the left, code in the middle, output below, **Claude in a side panel**. The panel is added when the Claude steps in the roadmap are done. The editor works without it
- [ ] Calico C first, with what CalicOS already has: running code at once, auto-complete, jump to the source, debugger, profiler, sprites inside the code, and the built-in x86 assembler
- [ ] Other languages plug in with a small description each: how to colour it, run it and read its errors
- [ ] Claude can explain, write and fix code. It shows each change and waits for a yes
- [ ] Git: see changes, commit, get and send

Calico C is CalicOS's name for HolyC, Terry A. Davis's language. Version 0.1 is a direct copy of it. See [REBRAND.md](../REBRAND.md#calico-c).

## How to read the lists

- **Licence** was read in each project's own files on 27 December 2026. Check again on the day the code goes in, and add the row to [THIRD-PARTY.md](../THIRD-PARTY.md).
- **C** needs only the ELF loader and musl. **C++** also needs a C++ library, so those come later.
- **MIT, BSD, zlib:** use freely, keep the notice. **LGPL and GPL:** free to use and share, but publish the source with our changes. Keep these as separate programs, not mixed into CalicOS's own code.

## Languages

| Name | What | Licence | Made in | Notes |
|---|---|---|---|---|
| Calico C and assembler | Home language | Public domain (TempleOS) | - | Already here |
| [Lua](https://github.com/lua/lua) | Small, simple, much used in games | MIT | C | **Start with this one.** The smallest useful step |
| [MicroPython](https://github.com/micropython/micropython) | Python for small systems | MIT | C | Most of the language, few of the big add-on libraries |
| [QuickJS](https://github.com/quickjs-ng/quickjs) | JavaScript | MIT | C | |
| [MY-BASIC](https://github.com/paladin-t/my_basic) | BASIC | MIT | C | For the Commodore feeling |
| [TinyCC](https://github.com/TinyCC/tinycc) | C compiler that runs on CalicOS | LGPL 2.1 | C | Makes ELF files by itself |
| [chibicc](https://github.com/rui314/chibicc) | C compiler, easy to read | MIT | C | Needs a separate assembler and linker. Not changed since 2020 |
| [zForth](https://github.com/zevv/zForth) | Forth | MIT | C | Tiny |
| Rust, Zig | Contemporary languages | - | - | Their compilers are too big to run here. Write on CalicOS, compile on the laptop over SSH, run the result on CalicOS. Programs using threads need more system calls from us |

## Making games

| Name | What | Licence | Made in | Notes |
|---|---|---|---|---|
| TempleOS sprites and games | Sprite editor (Ctrl-R), drawing functions, dozens of example games | Public domain | - | Already here. The tribute part: keep it, document it, and offer it first |
| [TIC-80](https://github.com/nesbox/TIC-80) | A small imaginary game console with its own code, sprite, map, sound and music editors | MIT | Mostly C | **The best single addition.** Games in Lua, JavaScript, Python and more. Start with only the languages written in C |
| [libxmp](https://github.com/libxmp/libxmp) | Plays old-style music files (MOD, XM, S3M, IT) | MIT | C | |

- [ ] **A Calico C version of the same idea:** sprite, map, sound and music editors that give data straight to a Calico C program. Reuse CalicOS's sprite editor

## Making games for real old machines

| Name | For | Licence | Made in |
|---|---|---|---|
| [cc65](https://github.com/cc65/cc65) | NES, Commodore 64, Atari 8-bit: C and assembler | zlib | C |
| [WLA DX](https://github.com/vhelin/wla-dx) | Super Nintendo, NES, Game Boy and others: assembler | GPL 2 or later | C |
| [DASM](https://github.com/dasm-assembler/dasm) | Atari 2600: assembler | GPL 2 | C |
| [RGBDS](https://github.com/gbdev/rgbds) | Game Boy: assembler | MIT | C++ |
| [NASM](https://github.com/netwide-assembler/nasm) | PC: assembler | BSD 2-clause | C |

- [ ] **Write, build, play in one key:** the IDE builds the game and opens it in the matching emulator

## Playing them: emulators

Emulators run the original game files directly. Translating each game to Calico C would be far more work and isn't needed.

| Machine | First choice | Licence | Made in | Later or instead |
|---|---|---|---|---|
| NES | [agnes](https://github.com/kgabis/agnes) | MIT | C, very small | [Nestopia](https://github.com/0ldsk00l/nestopia): far more games, GPL 2, C++ |
| Super Nintendo | [LakeSnes](https://github.com/angelo-wf/LakeSnes) | MIT | C | Slow, and its author has stopped. [bsnes](https://github.com/bsnes-emu/bsnes): very accurate, GPL 3, C++ |
| Game Boy, Game Boy Color | [SameBoy](https://github.com/LIJI32/SameBoy) | MIT (Expat), except its iOS and HexFiend folders | C | [Peanut-GB](https://github.com/deltabeard/Peanut-GB): MIT, one file |
| **Atari 600XL** and other Atari 8-bit | [atari800](https://github.com/atari800/atari800) | GPL 2 | Mostly C | Comes with free replacements for Atari's own system software |
| Commodore 64, VIC-20 | [chips](https://github.com/floooh/chips) | zlib | C | Needs the C64's own system software, which isn't free |
| Atari 2600 | [Stella](https://github.com/stella-emu/stella) | GPL 2 | C++, large | We write our own in Calico C instead: see [Programs to write](../ROADMAP.md#programs-to-write). Stella is what we compare it with |

- **Not Snes9x:** its licence forbids commercial use, so it isn't fully open source.
- **Not GameCube (Dolphin):** needs real 3D graphics drivers. Out of reach for years.
- **Games aren't included.** CalicOS ships only the emulators and free homebrew games. Steve's own games stay on his disk, never in the repository.

Needed first: video, sound, the ELF loader, and **USB game controllers**, which aren't in the plan elsewhere.

- [ ] USB game controller driver, with its own Control Panel icon
- [ ] A game library window: pictures, one click to play, saves

## Useful pieces for the tools

| Name | For | Licence | Made in |
|---|---|---|---|
| [tree-sitter](https://github.com/tree-sitter/tree-sitter) | Colouring and understanding code in many languages | MIT | C |
| [libgit2](https://github.com/libgit2/libgit2) | Git | GPL 2, with permission to use it in any program | C |
| [curl](https://github.com/curl/curl) | Web requests | MIT style | C |
| [zlib](https://github.com/madler/zlib) | Compressed files | zlib | C |
| [kilo](https://github.com/antirez/kilo) | A tiny text editor, good for testing | BSD 2-clause | C |

## Order

While C is paused, start with the editor (4) for Calico C. The rest of this list is for when C comes back.

1. Lua: proves that borrowed C programs work
2. agnes with a free homebrew NES game: proves video, sound and controllers together
3. TIC-80
4. The IDE with Calico C, Lua and Claude
5. cc65, and build-and-play for the NES
6. MicroPython, QuickJS, MY-BASIC, TinyCC
7. The other emulators and assemblers, C before C++
