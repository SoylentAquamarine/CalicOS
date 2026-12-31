# Themes

Asked for by Steve, 30 December 2026, and important to him: he loved choosing colors in Windows 3.1, **Hot Dog Stand** above all. A Themes page in the Control Panel, with all the Windows 3.1 color schemes and the fun of making your own. Built on 30 December 2026: Control Panel > Themes.

![The 22 color schemes of Windows 3.1, drawn from their values](themes/windows31.png)

**The colors are ready:** [themes/windows31.txt](themes/windows31.txt) has all 22 schemes, 21 colors each, from Microsoft's own [support article](https://techshelps.github.io/MSDN/KB/Source/winnt/q102976.htm). Its default gray scheme isn't in that list. The picture is ours, drawn from the values to check them.

## Control Panel > Themes

- [x] A list of names, and beside it a small sample desktop that shows the chosen one at once: a window in front, one behind, a menu, a button, selected text
- [x] **Use** changes the whole system right away, without a restart. Going back is one click
- [x] **Change the colors yourself,** as in Windows 3.1: click a part of the sample, then a color. Save it under a name of your own
- [ ] The background too: a color and a small repeated pattern (both done), or a picture (not yet). Patterns are 8 by 8 dots with a little editor, because playing with them was half the fun
- [x] **CalicOS**, today's look, stays the one a new system starts with
- [ ] Each person has their own, once there are accounts. Kept in the text settings

## How it is built

- One table of colors for the whole system, with the 21 names in `windows31.txt`. Every part that draws asks the table. Today the desktop, the windows and the programs have fixed colors (`LTGRAY`, `CYAN` in `Classic.HC` and elsewhere), so **finding and changing those is the real work**. It belongs with the one-theme step of the [standard window](WINDOW-STYLE.md)
- In full color, not in the nearest of 16. In 16-color mode take the nearest
- A theme is a text file, so people can share them. It holds colors and names only and can't run anything. A missing or wrong value takes the one from CalicOS
- Terry's games and programs keep their own colors: they were drawn for them
- A few of the old schemes are hard to read, on purpose or not. They stay as they were, but questions about safety, such as [permissions](PROTECTION.md#programs-ask-an-administrator-answers), are always drawn in clear colors
- Themes with the most colors changed are the test: Hot Dog Stand, Fluorescent and Plasma Power Saver show at once what was forgotten

## How it turned out

- The table is `System/Adam/Gr/GrTheme.HC`. `TH_WINDOW` and the others stand wherever a color number can stand
- The page and the files are in `System/Settings`: `Themes.HC`, and `Themes.TXT` with the 22 schemes. Your own are in `C:/etc/Themes.TXT`, the one in use in `C:/etc/Theme.TXT`
- Text windows (terminal, help, lists) follow the theme too. Their letters have 16 colors; one that can't be read on the theme's window color gets the theme's text color
- `workspace` is kept in the files, but nothing in CalicOS uses it yet
- Short questions such as "Are you sure?" in small windows stay black on white in every theme
- Not changed yet: the inside of the Hardware, Sound, Network, Firewall and Task Manager pictures and windows where they draw their own colors

## What we don't copy

Colors and their names only. The wallpapers, the pattern drawings and the icons of Windows are Microsoft's artwork: we make our own.

## Themes of the old computers

Steve, 30 December 2026: a theme for each of the [old computers](OLD-COMPUTERS.md), "to make the whole feel seem like that system". The colors are in `Themes.TXT`: Atari 800, Commodore 64, Commodore 128, VIC-20, ZX Spectrum, TRS-80, Tandy 1000. Tried in QEMU, all but the VIC-20 and the ZX Spectrum.

![The seven themes](themes/old-computers.png)

- Made after how each looked when it was switched on: screen, letters, border. The taskbar and buttons have the color of its case. Chosen by us, a little lighter where the real one is hard to read (the Commodore 64's letters)
- Only the computer's name, to say which one it is. No logos, and no letters or pictures from its ROM
- [ ] Text windows use the nearest of 16 colors, so the Commodore 64's and 128's letters are gray in the Terminal, not light blue and light green. Give text the theme's exact colors
- [ ] Letters in the style of each computer: chunky 8 by 8 ones, drawn by us
- [ ] Switching on a computer in Modules offers its theme, and never changes it unasked
- [ ] Later: its pointer and its start-up sound, made by us
