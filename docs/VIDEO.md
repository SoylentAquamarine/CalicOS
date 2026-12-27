# Video and windows: roadmap

Status: plan only, 27 December 2026. No code exists yet. This is the next thing to build, see [ROADMAP.md](../ROADMAP.md).

**Goal:** a sharper, larger desktop with proper windows, on both the HP and the 2009 MacBook Pro. Get the most out of one simple driver that works on both before writing one for a particular graphics chip.

## Two words

- **Framebuffer:** a piece of memory where each spot is a dot on the screen. Write a colour there and it shows. The computer's firmware sets it up before CalicOS starts, so it works on almost any machine.
- **Video driver:** code that talks to one particular graphics chip. It can change the resolution while running and let the chip do the drawing.

## What we have now

| | Today | Where |
|---|---|---|
| Drawing size | Fixed at 640x480 | `GR_WIDTH`, `GR_HEIGHT` in `Kernel/KernelA.HH` (upstream) |
| Colours | 16 | `COLORS_NUM` in the same file |
| UEFI start | The loader **picks 640x480 when the firmware offers it**. Otherwise it keeps the current mode, and the picture is enlarged by a whole number and centred | `gop_setup` in `tools/uefi/loader.c`, `EfiFbInit` in `kernel/kernel_overlay.py` |
| Old BIOS start | Plain VGA, 640x480, 16 colours | Upstream |
| Screen updates | The processor compares every dot and writes the changed ones, about 30 times a second | `GrUpdateEfiFb` in the overlay |
| Windows | Text windows on a grid of 8x8 characters. The window manager redraws them | `Adam/WinMgr.HC`, `Adam/Gr/GrScrn.HC` (upstream) |
| Classic desktop | A full-screen launcher drawn at fixed 640x480 positions. No task switching | `desktop/Classic.HC` |

So the framebuffer already works. What holds us at 640x480 is our own code, not the hardware.

**A limit to plan around:** the firmware can only change the resolution *before* CalicOS takes over the machine. The framebuffer keeps working afterwards, but its size is fixed until the next restart ([OSDev](https://wiki.osdev.org/GOP)). Changing it live needs a driver for the chip.

## The design

```
desktop, windows, programs
          |
   graphics layer        one set of drawing functions, any size, 32-bit colour
          |
   display driver        "here is my screen, its size, and how to update it"
     |        |        |
 framebuffer  VGA   chip drivers (later)
```

- Programs ask the layer how big the screen is. Nobody assumes 640x480.
- Display drivers register with `HwBus`, the way sound and network cards do. If no chip driver claims the card, the framebuffer driver is used.
- A chip driver only has to do more than the framebuffer. If it fails, we fall back to the framebuffer.
- **Old programs keep working.** They get a 640x480, 16-colour picture, enlarged or shown in a window.

## Steps, in order

Each step is tested on both machines, and in the QEMU tests, before the next one starts.

1. [ ] **Know the screens.** Record every resolution the firmware offers on the HP and the MacBook, the one we get, and how long a full redraw takes. The loader already prints the list.
2. [ ] **The graphics layer.** Put today's 640x480 output behind it, with nothing looking different. This is the step the rest stands on.
3. [ ] **Higher resolution.** The loader picks the screen's own size, or one saved in Settings, instead of 640x480. A choice that doesn't work must go back to 640x480 by itself, like the try-once kernel does.
4. [ ] **Full colour.** 32-bit colour for new drawing. The 16 colours stay for old programs.
5. [ ] **Faster updates.** Redraw only the parts that changed. Look at write-combining memory for the framebuffer. Measure before and after.
6. [ ] **Windows.** Move, resize, overlap, minimise, a taskbar that switches between programs, and mouse and keyboard working everywhere. Move the classic desktop onto it.
7. [ ] **Fonts and icons** that suit the larger screen.
8. [ ] **Display page in Settings**, a help page, and a guide.

Steps 1 to 5 are the video part. Step 6 is the windowing environment and is the largest. It gets its own design first.

## Chip drivers: later, and only if we need them

Both would bring live resolution changes and faster drawing. Neither is needed for the steps above.

| Machine | Graphics | What to expect |
|---|---|---|
| HP EliteDesk | AMD Raven Ridge, Radeon Vega, `1002:15dd` | Very large. AMD's display code alone was [about 132,000 lines](https://www.phoronix.com/news/AMDGPU-DC-Pull-Request-4.15) when it was submitted to Linux |
| 2009 MacBook Pro | NVIDIA. The board uses the MCP79 chipset. **Exact chip to be confirmed from its boot log**; some models have two | Probably the easier one to start with. The open-source nouveau driver lists screen setup and basic 2D as [done for the NV50 family](https://nouveau.freedesktop.org/FeatureMatrix.html). Check that the chip belongs to it |

Decide after step 5, using the measurements. If the framebuffer is fast enough, leave this alone.

## Learn from

- [TinkerOS](https://github.com/tinkeros/TinkerOS): keeps TempleOS programs working on a 32-bit framebuffer that can be larger than 640x480. The closest to what we want.
- [ZealOS](https://github.com/Zeal-Operating-System/ZealOS): 32-bit colour and variable resolution, but it changes more of the system.

Record anything we borrow in [THIRD-PARTY.md](../THIRD-PARTY.md).

## Still to decide

- What size should old programs appear at: enlarged to fill the screen, or in a window?
- Do existing text windows stay on the 8x8 grid inside the new windows? Keeping it is much less work.
- Is the old BIOS start still worth supporting beyond 640x480?

## Risk while this comes first

The firewall moves to second place. Until it is built, the HP and the MacBook are on the home network behind the temporary fence only, which blocks everything past the router.
