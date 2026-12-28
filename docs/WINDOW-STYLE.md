# The standard window

Steve's decision, 28 December 2026: the **CalicOS Tools** window on the desktop is the template. Every window will look like it. The old TempleOS window style goes away completely.

To be done with the shared toolkit, see [ROADMAP.md](../ROADMAP.md#one-shared-toolkit-for-everything-on-screen).

![The template: the Tools window, in an earlier version](../desktop/desktop.png)

## The template, measured

From `CDDraw`, `CDRound` and `CDPanel` in `desktop/Classic.HC`. The sizes are dots on the screen.

| Part | Now |
|---|---|
| Corners | Slightly rounded, 4 |
| Shadow | Solid black, 4 to the right and below |
| Edge | White at the top left, dark gray at the bottom right, 2 wide |
| Body | Light gray |
| Title bar | Blue, rounded, 24 high, 4 in from the edge |
| Title | White, bold, on the left |
| Buttons | Raised gray, 23 by 20, at the right end of the title bar |
| Content area | White, sunk into the body |
| Chosen line | Blue with white text |
| Text | Arial-like, smooth. Bold for names, normal for the rest |
| Bottom line | Short help text |

Colours are TempleOS's `WHITE`, `LTGRAY`, `DKGRAY`, `BLACK` and `BLUE`.

## What to add

- [ ] **Three buttons at the top right, in Windows 95's order: minimise, maximise, close.** Today there is only one, and it minimises. In a maximised window, the middle one becomes "restore"
- [ ] A window that isn't active has a gray title bar, so you always see which one you are typing in
- [ ] Drag by the title bar, resize by the edges, double-click the title to maximise
- [ ] The same scroll bars, buttons, menus, tabs, text boxes and message boxes in this style
- [ ] The bottom line uses the same smooth font as the rest. Today it is still TempleOS's 8x8 font
- [ ] The taskbar button has the same name as its window. Today it still says "Temple Tools"
- [ ] Sizes grow with the screen, so it isn't tiny at 1440x900

## Everything changes to it

The frame, title bar and buttons are drawn in **one place**, by the window manager. A program can't draw its own frame. That is what keeps all windows the same.

- [ ] Terminal: this frame, white or dark inside, a clearer font. No TempleOS border, no scrolling title, no flashing colours
- [ ] Files, Settings, Hardware, Display, Firewall and every other window of ours. `settings/IconWin.HC` has its own copy of the drawing code: replace it with the shared one
- [ ] Help pages and the editor
- [ ] Menus and message boxes that TempleOS opens itself
- [ ] Debugger and error windows. They must still work when the rest is broken, so keep a plain fallback there that only appears in a crash
- [ ] Old programs and games get the standard frame too. What they draw inside stays theirs
- [ ] **Then remove the old border code**, and check that nothing uses it

**Finished when** a test opens every window in CalicOS, takes a picture of each, and none has the old style.

If a ready-made toolkit such as LVGL is used, its theme is made to match this page, not the other way round.
