# Classic desktop and reading view

![Desktop](desktop.png)

The desktop and reading view are in `src/System/Desktop/Classic.HC`. The font tables and reading copy are included in that file.

Space toggles Start. Use arrows and Enter to open tools. Escape dismisses the menu or exits the launcher. Tools hides or restores the launcher panel. The clock uses guest time.

![Manual](manual.png)

Manual opens a reading copy. Up and Down scroll by line. Enter opens the interactive original with its stock font, links and macros. Escape returns.

Verified desktop and manual rendering in VirtualBox. Earlier tests covered keyboard navigation, Start, Files and Escape. Mouse input, other tools and full compatibility testing remain outstanding.

## Personal Menu

![Tabbed launcher](personal.png)

The Menu desktop icon, Start > Menu and desktop Ctrl+M open a curated launcher. The four tabs use static entries in Classic.HC. Tab cycles through categories, arrows select a tile and Enter opens it. Esc goes back.

Essentials > Original menu sends Ctrl+M to a native terminal. TempleOS 5.03 handles this in Adam/DolDoc/DocPutKey.HC lines 516-518, calling DocRead("~/PersonalMenu.DD.Z") followed by DocMenu in Adam/DolDoc/DocForm.HC. Changes to that document are visible in the original view only.

Verified Ctrl+M, category cycling, selection, Applications and the original menu launch on the test VM. Individual game launches and mouse input remain untested.
