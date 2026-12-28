# Control Panel and Start menu: small applets

Steve's direction, 28 December 2026: everyday basics like Windows 95 or KDE. A Start menu, a Control Panel, and a small interactive window for each thing you can change.

Built with the shared toolkit, in the [standard window](WINDOW-STYLE.md).

## What is wrong today

Double-clicking Mouse opens a text page with lines to choose from (`SetMenu` in `settings/Settings.HC`). It works, but it looks and feels like a text browser. All of these pages are replaced by real windows with controls.

## What every applet does

- One small window, one subject, one file of code
- Real controls: sliders, check boxes, lists, buttons. No typing where a click will do
- **You see the effect at once**, and **OK** keeps it, **Cancel** puts it back, **Defaults** returns to normal
- A change that could lock you out, such as screen size, undoes itself unless you confirm it. Display already works this way: it tries a size for one start, then asks whether to keep it
- Works with the keyboard alone too
- Shows the real state, not only what was asked for
- Opens from the Control Panel, from the Start menu, and by right-clicking the thing itself

## The mouse applet, as the example for the rest

- [ ] Pointer speed: a slider, felt while you drag it
- [ ] Double-click time: a slider, with a picture to test it on
- [ ] Left-handed: swap the buttons
- [ ] Pointer size, and black or white
- [ ] Wheel: how many lines a turn scrolls
- [ ] Trackpad, only when there is one: tap to click, two-finger scrolling

When Steve is happy with this one, the others follow its pattern.

## The applets

| Applet | Controls |
|---|---|
| Mouse, Keyboard | As above. Repeat speed and layout |
| Display | Size, colours, wallpaper, screen saver |
| Look | Theme, fonts, window colours |
| Sound | Volume, test, which card |
| Date and time | Clock, time zone, time server |
| Network | Address, name servers, status |
| Firewall | What may go in and out |
| Users | People, passwords, pictures |
| Programs | What is installed, remove |
| Disks | Space, check, format |
| Task manager | Programs, services, cores, memory |
| Hardware | Every device and its driver |
| Power | Restart, switch off, sleep later |
| About | Version, memory, processor |

An applet appears only when the part behind it works.

## The Start menu

A first version exists. To add: Programs and Games filled from their folders, Documents, Control Panel, Find, Help, Run, the user's name, Lock, Log out, Shut down. Right-click the taskbar for its own settings.

## Where settings are stored

In text files. Today:

| File | Holds |
|---|---|
| `C:/Home/Settings.TXT` | Mouse, keyboard, sound and other simple values |
| `C:/Home/NetCfg.TXT` | Network |
| `C:/Home/FwRules.TXT` | Firewall |
| `C:/VIDEO.TXT` | Screen size. The start-up loader reads it, so it stays there |

They are read as text and never run, and a value out of range is ignored. That stays.

- [ ] One format for all of them: `name=value`, one on a line, with `#` for notes
- [ ] One shared set of functions to read, check and write them. Applets never touch the files themselves
- [ ] Write to a new file first, then swap, so a power cut can't leave half a file. Keep the last good one
- [ ] A program is told when its setting changes, so nothing needs a restart
- [ ] System-wide settings in `C:/System`, personal ones in the user's `Config` folder. See [the layout](../ROADMAP.md#the-layout)
- [ ] **Stop using TempleOS's own registry** (`~/Registry.HC.Z`). It is a file of program code that runs when it is read, so anything that can write to it can take over the system
