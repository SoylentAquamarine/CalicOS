<p align="center"><img src="docs/img/calicos-logo.png" width="340" alt="CalicOS, with two calico cats sitting on the name"></p>

# A whole operating system on a USB stick

CalicOS is a small, friendly operating system for real PCs, with a desktop you already know how to use. Start it from a USB stick, look around, and install it if you like it. It is built on TempleOS, by Terry A. Davis.

<p align="center"><img src="docs/img/desktop.png" width="640" alt="The CalicOS desktop: icons for Terminal, Files, Games and Music on the left, the Start menu open, and a Files window with folders behind it"></p>

**[See more on the website](https://soylentaquamarine.github.io/CalicOS/)** · [Roadmap](ROADMAP.md) · [What it runs on](docs/HARDWARE.md) · [Build it](docs/BUILD.md)

## What we're making

A complete system that one person can understand: a Start menu, windows, files, sound, a network, games. It should start on almost any PC. It begins simple, and you switch on what you want.

- **One stick for everything.** It runs from the stick, and the installer is on it too.
- **One language for everything,** invented by Terry A. Davis. Kernel, drivers, desktop and games are written in Calico C. The command line is the compiler, and the source comes with the system.
- **It builds itself.** The compiler, the kernel and the UEFI loader are all compiled by CalicOS.
- **Safe by design is the goal.** Programs kept apart from the system, asking before they use your files or the network. The first part is in; the rest is on the roadmap.

## Where it stands

Version 0.1.0. It is young and changes every day, so **don't put it on a computer that holds anything you need.**

| | |
|---|---|
| **Runs on our own computers** | HP EliteDesk 705 G4 (Ryzen) and MacBook Pro 2009, both from their own disk. SATA, NVMe, USB, wired network, firewall, SSH |
| **New, tried only in QEMU** | Smooth lettering, full-color icons, larger screens, programs in ring 3, the repaired installer, the loader in Calico C |
| **Being built** | Updates that undo themselves, SQLite in Calico C, an ARM64 version |
| **Planned** | Accounts, permissions, encryption, Wi-Fi, a browser, an Atari 2600 emulator |

There is no ready-made download yet.

<table>
<tr><td valign="top"><img src="docs/img/settings.png" width="400" alt="The Control Panel window with icons for mouse, keyboard, clock, hardware, sound, display, help, firewall and network"><br><b>Control Panel</b><br>New in CalicOS</td><td valign="top"><img src="docs/img/game.png" width="400" alt="A skier seen from behind, going downhill between green fir trees and grey rocks"><br><b>Black Diamond</b><br>Written by Terry A. Davis, like all 35 games in CalicOS</td></tr>
<tr><td valign="top"><img src="docs/img/terminal.png" width="400" alt="A terminal window where a small Fibonacci function was typed and the answer, 832040, printed"><br><b>The terminal</b><br>Terry's idea, from TempleOS: the command line is the compiler</td><td valign="top"><img src="docs/img/system-menu.png" width="400" alt="The Start menu open at System, listing the task manager, messages, memory, USB devices, network status, packet viewer and Install CalicOS"><br><b>Start menu and system tools</b><br>New in CalicOS, around Terry's system</td></tr>
</table>

## Build it

On Linux, with QEMU and a few common tools:

```
tools/build.sh
```

It needs no network. The result is `build/calicos-<revision>.raw`, which starts in QEMU or from a USB stick. See [Building CalicOS](docs/BUILD.md) for what to install and how to write the stick.

## Find your way

| | |
|---|---|
| [src/](src/) | The operating system, laid out [as on an installed disk](docs/SOURCE-TREE.md) |
| [docs/](docs/) | Designs, test results, and [progress from day to day](docs/progress/) |
| [tools/](tools/) | The build, the tests and helpers |
| [bootstrap/](bootstrap/) | The compiler, kernel and loader the first build starts from |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How changes are made |

## How it came about

CalicOS is a new name and a new chapter for TempleOS. Everything up to our starting point, December 24, 2026, is the work of Terry A. Davis. We're simply trying to grow it into something bigger. The credit we'd like is for building on his work, not for the work itself.

CalicOS is made by Steve, who decides what it should be and tries it on his own computers, with Claude Code and Codex, two AI coding assistants, which write most of the code and check each other's work.

| | |
|---|---|
| **December 24, 2026** | The start: reading the TempleOS source and running it in a virtual machine |
| **December 25** | The first version of the desktop, and the first network code |
| **December 26** | It starts on a modern PC from its own disk, and another computer can log in to it |
| **December 27** | It gets its name, and its two cats |
| **December 29** | The whole system builds from this project alone, without the internet |
| **December 30** | It compiles its own start-up loader. SQLite is at step 11 of 18 |

The day-to-day details are in the [progress notes](docs/progress/), mistakes included.

## Credits: Terry A. Davis and TempleOS

CalicOS stands on the work of Terry A. Davis. He spent years writing TempleOS, alone: a complete operating system, with its own language, compiler, graphics and games. Then he gave it to everyone, free, in the public domain. [TempleOS](https://templeos.org/) 5.03 is our starting point, and without it there would be no CalicOS.

Terry's language is called HolyC. We carry it on under the name Calico C, and add what newer programs need. Around his system we're building drivers for today's hardware, a network, a desktop and protection between programs, and we're translating well-known free software, such as the SQLite database, into Calico C. All 35 games are his.

We started from the [source kept by the cia-foundation](https://github.com/cia-foundation/TempleOS). [NOTICE.md](NOTICE.md) says where everything came from, and [THIRD-PARTY.md](THIRD-PARTY.md) lists other people's work. CalicOS is an independent project.
