# This Computer: what the hardware can tell

**State: from a brainstorm with Steve, 31 December 2026. To be designed, not started.** "This Computer" is a working name.

## What Steve wants

- Integrate the system more with the hardware: "Are there other chips on the board that can be read?"
- "Figure out what cool things we could integrate and how to present them in a non-terrible way. I don't want to bog the system down. And I don't want to clutter the system up. But sometimes people like that kind of thing."
- Asked which of the ideas below: "It sounds like all of it"
- It is different on every computer, so "we would need to be able to handle most situations"

## The idea

One window with a drawing of the machine: processor, memory, drives, screen, network, fans, battery. Click a part and it tells about itself, in plain words.

**So that it stays light and tidy**
- It asks the hardware only while it is open, slowly, and in its own task. Closed, it costs nothing
- One entry in the Control Panel. Nothing on the desktop or beside the clock unless the person puts it there
- A part this computer can't tell anything about isn't shown. No rows of "unknown"

## What is in it

| Part | What it tells | Where it comes from | How far it reaches |
|---|---|---|---|
| The machine | Maker, model, age of the firmware | The firmware's own table (SMBIOS) | Nearly every PC and Mac |
| Processor | Name, cores, what it can do, temperature | The processor itself. The temperature is read differently for Intel and AMD | Nearly all |
| Memory sticks | Maker, size, speed, which slot | SMBIOS first. More from the small chip on each stick, over a slow bus called SMBus | First part nearly all, second part by chipset |
| Drives | Hours running, starts, wear, temperature, errors | The drive's health report, SMART. NVMe and SATA each have their own | Nearly all |
| Screen | Maker, year made, size, resolutions | The screen's own label, EDID, from the firmware (UEFI) | Most with UEFI |
| Fans, temperatures | Speed, degrees | **Macs:** the SMC, which `Battery.HC` talks to already. **Others:** a chip on the board, different for each maker | Macs soon. Others one by one |
| MacBook's extras | Keyboard lights, light sensor, motion sensor | SMC | The Intel MacBooks that have them |
| Everything plugged in | Maker and name | PCI and USB numbers, looked up in lists | All |

**How it starts,** a page of its own (Steve, 12:11: "See like boot type. How does this boot? What devices are involved in it? What chips?"). The way from the power button to the desktop, as a row of pictures with a short line under each:

- The kind of start: UEFI or BIOS, or a Mac's own firmware, with its maker and version. Is Secure Boot on?
- The controller and the drive or stick it came from, the partition, and the loader file with its version
- Which system is running, A or B, and which kernel file
- The chips that took part, by name: the controller, the drive, the graphics, the processors as they woke up
- How long each part took

Nearly all of this the loader and the kernel know already, so it costs little and does no harm to read. The loader hands over what only it can see

**The cat takes part** when it is on: it pants when the computer is hot, and slides when a MacBook is tilted. This needs a glance at one sensor every few seconds, so only with the cat on, and only if it costs nearly nothing.

## Handling every kind of computer

- **The standards first.** SMBIOS, SMART, EDID and the processor's own numbers work nearly everywhere without knowing the model. That alone fills most of the window
- **Then small readers for what differs,** each its own file with a list of what it is for: the SMC, AMD and Intel temperatures, then board chips, the common ones first. A reader starts only when it recognizes its chip
- **Names from open lists.** [pci.ids](https://pci-ids.ucw.cz/) and [usb.ids](http://www.linux-usb.org/usb-ids.html) turn numbers into names of makers and products. Lists for makers of screens and memory exist too. Check each license before it goes in, and write it in THIRD-PARTY.md. They come with CalicOS, so no internet is needed, and nothing about the computer is sent anywhere
- **The makers' data sheets,** and how Linux and the BSDs do it, for what each chip means. Learn from GPL code, don't copy it
- What we learn from other people's machines comes in through the [hardware report](drivers/COVERAGE.md#the-hardware-report)

## Careful: reading can do harm

- **Only read, never write,** except the keyboard lights. No fan control: a mistake there can overheat a computer
- **SMBus is the risky one.** The chip on a memory stick can be damaged by a wrong write, and then the computer may not start. Linux refuses the bus on some older ThinkPads because even looking there [broke a chip](https://kernel.org/doc/Documentation/i2c/busses/i2c-piix4). The firmware may be using the bus at the same moment. So it comes last, only for known chipsets, only reading known addresses, off until asked for, and first in QEMU. **On the HP or the MacBook only with Steve's yes**
- Serial numbers are shown only on a click, and are never in a log or the hardware report

## Steps, in order

1. [ ] A design: the drawing of the machine, what each part says, for Steve to see
2. [ ] The window, with SMBIOS, the processor, the names from the lists, and How it starts. **Steve: "We can start with that and then take it from there"**
3. [ ] Drives: SMART for NVMe and SATA
4. [ ] The MacBook: temperatures, fans, light, motion, keyboard lights
5. [ ] The screen's label. Temperatures on the HP
6. [ ] The cat
7. [ ] Board chips and SMBus, one by one

After the new Control Panel (16b), because it needs its windows and drawing.
