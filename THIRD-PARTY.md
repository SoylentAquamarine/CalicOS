# Other people's work: what we use, and on what terms

Rule: nothing by someone else goes into this project before it has a row here, with its licence read at the source. If a licence asks for its text or a notice to be kept, that file comes along in the same commit.

## In this project now

| What | By | Terms | Where |
|---|---|---|---|
| TempleOS 5.03, which all of this runs on | Terry A. Davis | Public domain, by his own statement | Not copied here. We only add to it |
| [SQLite](https://www.sqlite.org/copyright.html) 3.55.0 (source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985), a database | D. Richard Hipp and the SQLite developers | Public domain (its copyright page, 27 December 2026). Nothing asked; the blessing stays at the top of each file | Translated into Calico C by `tools/sqlite-translate/`, in `src/System/Sqlite/`. Compiles; not yet usable. No C is in the repository |
| Raspberry Pi Pico SDK and TinyUSB, inside the cartridge readers' program file | Raspberry Pi (Trading) Ltd.; hathach (tinyusb.org) | BSD 3-Clause; MIT | [hardware/cartridge-readers](hardware/cartridge-readers/README.md), with [their terms](hardware/cartridge-readers/firmware/LICENSES.txt) |

The drivers, network, settings and help pages were written for this project, from public standards and hardware manuals. No code was copied from other projects.

## Experimental exFAT reader

Patent and licensing review remains open. Before public distribution, determine what applies to CalicOS and record the result here. Microsoft's [2019 announcement](https://opensource.microsoft.com/blog/2019/08/28/exfat-linux-kernel/) concerned exFAT in Linux and the Open Invention Network agreement for Linux. Do not assume that protection extends to CalicOS. Experimental status and read-only access do not waive this review.

The format reference is Microsoft's [exFAT specification](https://learn.microsoft.com/en-us/windows/win32/fileio/exfat-specification). No Linux driver code was imported. Host tests optionally invoke a separately installed mkfs.exfat from exfatprogs. Set EXFAT_ENABLE to 0 in src/System/Kernel/KernelA.HH to exclude the reader from the build.

## Being considered

| What | For | Licence | Checked? | What it asks |
|---|---|---|---|---|
| [chibicc](https://github.com/rui314/chibicc) | A C compiler | MIT, Copyright (c) 2019 Rui Ueyama | Yes, its LICENSE file, 25 December 2026 | Keep the copyright line and the licence text with the code |
| [Tiny C Compiler](https://bellard.org/tcc/) | A C compiler | LGPL. Some parts are also offered under MIT | Not yet at the source | LGPL: publish our changes to it, and let people replace it |
| [BearSSL](https://bearssl.org/) | Secure web connections (TLS) | MIT | Its website, 27 December 2026. Not yet its licence file | Keep the notice. Version 0.6, which its author calls beta. Up to TLS 1.2, no 1.3 |
| [lwIP](https://github.com/lwip-tcpip/lwip) | TCP, UDP and IPv4. To be translated into Calico C | BSD 3-clause, Copyright (c) 2001, 2002 Swedish Institute of Computer Science | Yes, its COPYING file, 30 December 2026. Look at the top of each file as well | Keep the copyright notice and the licence text. Don't use the authors' names to advertise |
| [Micromod](https://github.com/martincameron/micromod) | Music player for MOD files. To be translated into Calico C | BSD 3-clause, Copyright (c) 2019, Martin Cameron | Yes, its licence.txt, 30 December 2026 | Keep the copyright notice and the licence text. Don't use the author's name to advertise |
| [minimp3](https://github.com/lieff/minimp3) | MP3 decoder for the music player. To be translated into Calico C | CC0 1.0 (public domain) | Yes, its LICENSE, 30 December 2026 | None required. Name the author, lieff, anyway |
| [doomgeneric](https://github.com/ozkl/doomgeneric), from id Software's [Doom source](https://github.com/id-Software/DOOM) | Doom, the program | GPL version 2 | Yes, both licence files, 27 December 2026 | Publish its full source with our changes, under the same licence. Keep it a separate program, not mixed into CalicOS's own code |
| [Lua](https://github.com/lua/lua) | A scripting language. To be translated into Calico C | MIT | Yes, the notice in lua.h, 30 December 2026 | Keep the copyright line and the licence text |
| [ClassiCube](https://github.com/ClassiCube/ClassiCube) | A block-building game. To be translated into Calico C | BSD 3-clause | Yes, its licence file, 30 December 2026 | Keep the copyright line and the licence text. Don't use its name to advertise ours. Its pictures are a separate question |
| [Freedoom](https://github.com/freedoom/freedoom) | Free levels, pictures and sounds for Doom | BSD style | Yes, its licence file, 27 December 2026 | Keep the copyright line and the licence text |
| [LVGL](https://github.com/lvgl/lvgl) | Toolkit for windows, buttons and menus. Since 28 December 2026 only looked at for ideas: ours is made in Calico C | MIT | Yes, its licence file, 27 December 2026 | Keep the copyright line and the licence text. LVGL Pro is separate and not free for every use: don't use it |
| [Nuklear](https://github.com/Immediate-Mode-UI/Nuklear) | The same, smaller | Public domain or MIT, our choice | Yes, in its source file, 27 December 2026 | Nothing for the code. Its built-in font is MIT: keep its notice |
| [musl](https://musl.libc.org/about.html) | C library for ring 3 programs | MIT | Its website, 27 December 2026. Not yet its licence file | Keep the copyright line and the licence text |
| [Monocypher](https://monocypher.org/) | Small encryption library, under 2,000 lines, needs no C library | CC0 (public domain) or BSD 2-clause | Its website, 27 December 2026. Not yet its licence file | Nothing under CC0. Not TLS by itself |
| [Shrine](https://github.com/minexew/Shrine), [ZealOS](https://github.com/Zeal-Operating-System/ZealOS) | Ideas from other TempleOS relatives | ZealOS: Unlicense. Shrine: see its LICENSE file | ZealOS yes, Shrine no | Credit them if we use anything |

This is a list to keep us honest, not legal advice.
