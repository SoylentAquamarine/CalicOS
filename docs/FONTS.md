# UEFI raw console

Calico Boot is an original 8×16 bitmap font for startup and debugging.
`tools/fonts/CalicoBoot.bdf` uses kernel byte values for printable ASCII
(32–126), border glyphs (2–13) and box drawing (179–218). The remaining
slots use the public-domain bitmaps in the CalicOS file `FontStd.HC`,
with rows repeated and bit order reversed for the framebuffer.

Run `python3 tools/generate_boot_font.py` after changing the source font.
The kernel includes the committed `src/System/Kernel/FontBoot.HC` directly.
Each glyph occupies 16 bytes, top scanline first, left pixel in bit 7.
The build needs no font downloads or conversion tools.

The UEFI console wraps at 80 columns independently of the desktop grid.
Scale is the framebuffer width divided by 640, rounded down. Up to 60
whole rows fit in the centered viewport. It starts at row zero and follows
the newest output as the 60-row buffer fills and scrolls. At 1280×800 this
gives 80×25 cells of 16×32 pixels. The debugger register panel and EdLite
address cells relative to the visible area.

## Larger text in the terminal

The desktop's Terminal uses the same font, 8x16. View > Larger Text (Ctrl-E)
switches a window between 8x16 and the old 8x8 letters. So does Tools > Larger
Text. Tools > Use for New Windows saves the window's size and colours, and new
terminals and help pages open with them (`WinNewLook()`, `win_colours` and
`win_large_text` in the settings file). The window's flag is
`DISPLAYf_TALL_TEXT`. A line of the document takes two rows of the text layer:
`ATTRF_TALL_TOP` and `ATTRF_TALL_BOTTOM` in each cell say which half to draw.
While a program draws over its window (`Fs->draw_it`), its document goes back
to 8x8, because such programs count on 8 dots a row. See `WinTall()`.

## Light letters

Calico Light is a second 8x16 font of our own, with strokes one dot wide, drawn for
CalicOS on 30 December 2026. `tools/fonts/CalicoLight.bdf` has printable ASCII (32-126);
all other characters come from Calico Boot. Tools > Light Letters Everywhere changes
between the two in every window with larger text at once, and keeps the choice
(`light_letters` in the settings file). It is one choice for the whole screen because a
cell of the text layer has no bit left to name a font. The function is `GrTallFont()`,
the table `src/System/Adam/Gr/FontLight.HC`, made by the same script. Start-up text and
the debugger always use Calico Boot.

## Calico Boot and Calico Light license (0BSD)

Copyright (C) 2026 CalicOS contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
