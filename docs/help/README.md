# Help pages

Inside CalicOS: the Help icon in Settings, or `Guide;`. One page: `Guide("Network");`.

| File | Page |
|---|---|
| `Guide.DD` | What is new, and links to the rest |
| `Desktop.DD` | Start menu, taskbar, windows, themes, the cat |
| `Programs.DD` | What programs in ring 3 may do, and when they ask |
| `Develop.DD` | The development window |
| `Upgrade.DD` | Updates |
| `Settings.DD` | The Control Panel |
| `Network.DD` | Turning it on, commands, solving problems |
| `Sound.DD` | Volume, and sound in your own programs |
| `Drivers.DD` | For programmers: supporting a new device |
| `MakeHelp.HC` | Loads the pages and adds the icon. Explains how to add a page |

Every new part gets a page here.

CalicOS's own index also lists our functions, with the first comment of each: `Who("+p",,"Network");`. So the first line inside every public function should be a comment that makes sense alone.

F1 opens `HelpIndex.DD`, which links to every page.

Check the pages after a change that people notice: `python3 -I tools/tests/test_help.py`. It finds links, files, functions, keys and menu entries that are gone, and old names. It can't tell whether a sentence is true: somebody has to read the page. What it checks and what it can't is at its top.

Terry A. Davis's essays (Charter, Demands, Strategy, WhyNotMore, StdCalicOSPC, BlkChain, Reliability, CutCorners, NewASCII) were removed on 31 December 2026. `Credits.DD` is now a short list of sources. His name and the credit for TempleOS stay in `AboutCalicOS.DD` and `Credits.DD`.

Tested on 25 December 2026: every page opens, the Help icon opens the first page, a link opens the next, and the index lists our network functions. The other links were not all tried.
