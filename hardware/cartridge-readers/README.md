# Cartridge readers

> [!CAUTION]
> **Experimental and untested. Nobody has built one of these yet.** The drawings and the program have only been checked by computer. A mistake could damage a cartridge, the reader or a computer's USB port. Try a cheap, common cartridge first, never a rare one.

Small boxes that read old game cartridges. Push in a cartridge you own, plug in the USB cable, and the box shows up as a USB stick with the cartridge's contents in a file. It needs no driver.

![The four boxes](pictures/boxes.png)

| Reader | Cartridges | The file you get | Schematic | Board files |
|---|---|---|---|---|
| Atari 2600 | 2K, 4K, F8, F6, F4 (with or without extra RAM), CBS, Parker Brothers, Tigervision | `GAME.A26` | [PDF](boards/atari2600/atari2600-schematic.pdf) | [zip](boards/atari2600/atari2600-gerbers.zip) |
| Commodore 64 and 128 | 8K, 16K, Ultimax, Ocean and Magic Desk up to 128K, C128 32K | `GAME.CRT` | [PDF](boards/c64/c64-schematic.pdf) | [zip](boards/c64/c64-gerbers.zip) |
| Commodore VIC-20 | 8K blocks at 2000, 4000, 6000 and A000 | `VIC-A000.PRG` and so on | [PDF](boards/vic20/vic20-schematic.pdf) | [zip](boards/vic20/vic20-gerbers.zip) |
| Atari 400, 800, XL and XE | 8K, 16K, XEGS, Williams and Atarimax up to 128K | `GAME.CAR` | [PDF](boards/atari8bit/atari8bit-schematic.pdf) | [zip](boards/atari8bit/atari8bit-gerbers.zip) |

A second file, `INFO.TXT`, says what kind of cartridge it is and whether two readings gave the same bytes.

**Not read yet:** M-Network, Pitfall II, Activision FE and a few rarer kinds on the 2600; Commodore 64 cartridges over 128K; OSS cartridges such as BASIC XL and Action!, and the right-hand slot of the Atari 800.

## How it works

All four readers are the same circuit with a different socket, and one program runs them all. The board tells the program which reader it is.

- A **Raspberry Pi Pico** runs the program and is the USB stick.
- **Shift registers** (74HCT595) turn three of the Pico's wires into the cartridge's address and control lines, at the 5 volts it expects.
- A **level shifter** (74LVC245) brings the data back at the 3.3 volts the Pico can take.
- A **resettable fuse** feeds the cartridge. The program also measures those 5 volts and won't read if they are too low.

![The Atari 2600 schematic](pictures/atari2600-schematic.png)

![The Atari 2600 board, from the top](pictures/atari2600-board-top.png)

## Parts

For one reader. All parts have long legs, for soldering by hand.

| Part | On the board | Notes |
|---|---|---|
| Raspberry Pi Pico, with header pins | U5 | The first Pico, not a Pico 2: the program file is for that chip |
| SN74HCT595N | U1, U2, U3 | Must be HC**T**. The Atari 2600 has no U3 |
| SN74LVC245AN | U4 | Must be LVC |
| 10k resistor network, 9 pins, bussed | RN1, RN2, RN3 | The dot marks pin 1, the square pad. The 2600 has only RN1; the Atari 400/800 has no RN3 |
| 100nF ceramic capacitor | C1 to C5 | The 2600 has no C3 |
| 10uF 16V electrolytic, up to 11 mm tall | C6, C7 | Plus leg in the square pad |
| 500mA resettable fuse, 5.08 mm legs | F1 | Bourns MF-R050 or similar |
| 10k resistor | R1 to R4, R6, R8 | R6 and up: Commodore 64 and Atari 400/800 only |
| 20k resistor | R7, R9 | Commodore 64 and Atari 400/800 only |
| 3.3k resistor | R10, R11 | Commodore 64 only |
| 1k resistor | R5 | |
| 3 mm LED | D1 | Short leg in the square pad |
| 6x6 mm push button, 9.5 mm tall | SW1 | |
| M3 countersunk screws, 16 mm, four | | They cut their own thread in the base |

**The socket (J1)**

| Reader | Socket | Contacts |
|---|---|---|
| Atari 2600 | EDAC 345-024-540-201 | 2 x 12, 2.54 mm apart |
| Commodore 64 and 128 | EDAC 345-044-540-201 | 2 x 22, 2.54 mm apart |
| VIC-20 | EDAC 307-044-520-201 | 2 x 22, 3.96 mm apart |
| Atari 400/800/XL/XE | EDAC 345-030-540-201 | 2 x 15, 2.54 mm apart |

These part numbers follow EDAC's catalog scheme. Not every one was found in stock.

The contacts sit deep inside many shells, about 8 mm in an Atari 2600 cartridge, so the socket has to stand up off the board. The `540` sockets have long legs for that, and a printed spacer goes underneath. If you can only find the short-legged `520` kind, solder two strips of 8.5 mm female header to the board and plug the socket into them. Then hold the socket down when you pull a cartridge out.

## Before you order anything

1. **Measure a cartridge.** Check how far the contacts sit behind the shell's opening. The socket stands about 20 mm above the lid (12 mm on the VIC-20), and it needs about 8 mm of that to grip.
2. **Print the board drawing at full size** and lay the real socket and the Pico on it.
3. **Atari 2600 door.** Atari's own cartridges have a sliding door that two posts push open. Nobody measured a console for this drawing, so the posts' size and place are guesses. They slide in their slots; find the right spot, then glue them. The size is at the top of `case/case.scad`.

## Building it

1. Order the circuit board from the zip file: 100 x 76 mm, 2 layers, 1.6 mm thick.
2. Load the program before closing the box. Hold the Pico's BOOTSEL button while you plug it in, then copy `firmware/cartreader.uf2` onto the drive that appears.
3. On the **underside**, solder the resistors first, then the chips, the capacitors and the Pico. The Pico's chip faces away from the board, and its USB end is at the board's edge.
4. On the **top**, solder the light, the button and the socket on its spacer. Trim every leg on top to 1.5 mm or less.
5. **Test it with no cartridge in.** Plug in the USB cable. A stick called CARTRIDGE should appear, and the light should blink slowly. With a meter, check for 5 volts between the socket's 5 V and ground contacts (see the schematic), and no more than 5 volts on any other contact.
6. Print the base, the lid for your reader, the spacer and, for the 2600, two door posts. Print the lid upside down. Then screw it all together from the top.

## Using it

1. Unplug the USB cable. **Always do this before putting in or taking out a cartridge.**
2. Push the cartridge in with its **label facing the front**, the side with the light and the button.
3. Plug in the cable and copy the file.

| Light | Meaning |
|---|---|
| On | A cartridge was read |
| Slow blink | No cartridge found |
| Fast blink | The cartridge's 5 volts are too low. Unplug it |

If the program guessed the wrong kind of Atari 2600 cartridge, press the button to try the next kind.

CalicOS uses one USB disk at a time, so start CalicOS from an inside drive before you plug the reader in.

Only read cartridges you own, and keep the files to yourself: most games are still under copyright.

## What was checked, and what wasn't

**Checked, by computer only**

- Slot wiring: compared with several published pinouts. The left-to-right order was compared with real cartridge boards for the 2600, C64 and VIC-20, and with two written descriptions for the Atari 400/800.
- Boards: every wire on the board matches the schematic, nothing is left unconnected, and KiCad's rule check finds only cosmetic notes about the printed lettering.
- A cartridge put in backwards never joins 5 volts to ground in any of the four slots. It still puts 5 volts on a wrong contact, so don't.
- Program: passed 39 tests with pretend cartridges, including empty slots and dirty contacts (`firmware/test/sim.c`).
- The finished program file, on a simulated Pico wired from the schematics, read one bank-switched or 16K cartridge on each of the four readers and handed it over as a USB stick (`firmware/test/pico.mjs`).
- CalicOS, in a virtual PC, mounted the reader's stick over USB, and listed its files when the same stick was attached as an inside drive.
- Box: all parts are solid, and a rough model of the board and its tall parts fits inside.

**Not checked:** anything real. No board was made, no box was printed, no cartridge was read. The sockets' height, the 2600's door posts and the timing with old, slow chips are the likeliest things to need changing.

**Known limit:** on Atari 2600 cartridges with F8, F6, F4 or CBS bank switching, the few bytes at the top of each bank that switch banks can come out as another bank's bytes. Games don't normally notice, but a checksum may not match a list.

## Changing it

- `tools/readers.py` holds every part and wire. `tools/make_boards.py` draws the schematics and boards from it with KiCad 7, and `tools/check_boards.py` checks them. Copper routed with Freerouting 1.9.
- `case/case.scad` is the box, for OpenSCAD.
- `firmware/` builds with the Raspberry Pi Pico SDK: `cmake -B build -DPICO_SDK_PATH=/path/to/pico-sdk && cmake --build build`.
- The first test: `gcc -o sim firmware/test/sim.c firmware/carts.c firmware/disk.c && ./sim`.

## Sources

- Atari 2600 slot: [Hardware Book](https://www.hardwarebook.info/Atari_2600_Cartridge), [ConsoleMods](https://consolemods.org/wiki/Atari_2600:Connector_Pinouts), [a2k6-cart](https://github.com/sarweiler/a2k6-cart), [atari_2600_reader](https://github.com/john-stephens/atari_2600_reader)
- Commodore 64 slot: [C64-Wiki](https://www.c64-wiki.com/wiki/Expansion_Port), [Programmer's Reference Guide](https://www.devili.iki.fi/Computers/Commodore/C64/Programmers_Reference/Chapter_6/page_366.html), [C64-cartridge-template-kicad5](https://github.com/bwack/C64-cartridge-template-kicad5)
- VIC-20 slot: [C64-Wiki](https://www.c64-wiki.com/wiki/Expansion_port_VIC20), [Denial](http://sleepingelephant.com/denial/wiki/index.php?title=Expansion_port), [VIC-20_ROMRAMCart](https://github.com/JacobMBrooks/VIC-20_ROMRAMCart)
- Atari 400/800 slot: [Hardware Book](https://www.hardwarebook.info/Atari_8-bit_Cartridge), [Jindroush's cartridge page](https://www.atarimax.com/jindroush.atari.org/acarts.html), and the cartridge types in [Atari800](https://github.com/atari800/atari800)'s `DOC/cart.txt`
- Sockets: EDAC [345](https://www.mouser.com/datasheet/2/123/4/EDAC_345_395_Series_Card_Edge_Connectors_English_O-2399220.pdf) and [307](https://files.edac.net/edac/content/series/og/English/EDAC%20307%20357%20Series%20Card%20Edge%20Connectors%20English%20Ordering%20Guide.pdf) series
- Depth of the 2600's contacts: photo in [cart-shell-70mm](https://github.com/Newbroo-Games/cart-shell-70mm)

All drawings and code here are original. The program file also contains the Raspberry Pi Pico SDK (BSD 3-Clause) and TinyUSB (MIT); see [their terms](firmware/LICENSES.txt). The pictures and boards use KiCad's standard footprints.
