#!/usr/bin/env python3
"""The terminals, as a person opens them, in QEMU: python3 -B tools/tests/term_vm.py IMAGE [--src]
--src: the files in SRC from this checkout instead of the image's.

Every way to open one (Ctrl-Alt-T, the Start menu, a new tab) must give a command line in ring 3. The one
with full rights must ask first, with No in front, and look different. Keys go in through QEMU's monitor;
a task in the guest writes down which window is in front and what it says.
"""
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.qtype import key  # noqa: E402
from tools.tests import log_vm as lv, slot_vm as sv  # noqa: E402

SRC = ("System/Adam/AutoComplete/ACFill.HC", "System/Adam/AutoComplete/ACTask.HC", "System/Adam/Develop.HC",
       "System/Adam/DolDoc/DocPopUp.HC", "System/Adam/DolDoc/DocTerm.HC", "System/Adam/WinTabs.HC",
       "System/Desktop/Classic.HC", "System/Ring3/Host.HC", "System/Ring3/Term.HC", "System/Ring3/ShellLib.HC",
       "System/Ring3/ShellLoop.HC")
SPY = r"""
U0 TmSpy(I64)
{//Which window is in front, and its text. Only when something changed
  CTask *t;
  CDoc *doc;
  U8 *st,*res,*old=StrNew("");
  I64 size,r3;
  while (TRUE) {
    st=NULL;
    t=sys_focus_task;
    if (FileFind("::/Home/TAB.TXT")) {	//As a click on the +
      Del("::/Home/TAB.TXT");
      Spawn(&WTNew,t,"Tab");
      Sleep(1000);
    }
    try
      if (TaskValidate(t) && (doc=DocPut(t))) {
	st=DocSave(doc,&size);
	r3=0;
	if (t->r3_proc) r3=1;
	res=MStrPrint("%d|%d|%d|%d|%s\n%s\nEND",t->task_num,r3,t->text_attr,Bt(&t->task_flags,TASKf_CMD_LINE_PMT),t->task_title,st);
	if (StrCmp(res,old)) FileWrite("::/Home/SPY.TXT",res,StrLen(res));
	Free(old);
	old=res;
      }
    catch
      Fs->catch_except=TRUE;
    Free(st);
    Sleep(150);
  }
}
Spawn(&TmSpy,NULL,"Spy");
while (!desktop_drawn) Sleep(100);
Sleep(2500);
FileWrite("::/Home/UP.TXT","x",1);
"""
YELLOW_BLACK = 14*16


class Front:
    """What is in front."""
    def __init__(self, text):
        head, _, body = text[:-4].partition("\n")
        num, r3, attr, prompt, self.title = head.split("|", 4)
        self.num, self.r3, self.attr, self.prompt = int(num), r3 == "1", int(attr), prompt == "1"
        self.raw = body
        self.text = re.sub(r"(?<!\$)\$[A-Z][^$]*\$(?!\$)", "", body)
        self.asks = "with full rights, without walls" in self.text


class Terms(lv.VM):
    def front(self):
        for _ in range(20):
            self.wait(.3)
            text = self.text("Home/SPY.TXT")
            if text.endswith("\nEND"):
                return Front(text)
        return Front("0|0|0|0|nothing\n\nEND")

    def until(self, what, seconds=25):
        end = time.time() + seconds
        while True:
            f = self.front()
            if what(f) or time.time() > end:
                return f

    def press(self, *names):
        for name in names:
            self.say("sendkey " + name)
            time.sleep(.3)

    def type(self, text):
        for ch in text:
            self.say("sendkey " + key(ch))
            time.sleep(.08)

    def line(self, text, want, seconds=25):
        """Type a line; the window's text behind it, once WANT is there and the prompt is back."""
        before = len(self.front().text)
        self.type(text + "\n")
        f = self.until(lambda f: want in f.text[before:] and f.prompt, seconds)
        return f.text[before:]


def main():
    image = Path(sys.argv[1]).resolve()
    vm, failed = Terms(image, "term", SPY), 0
    if "--src" in sys.argv:
        for f in SRC:
            sv.run("mdel", "-i", vm.c, f"::/{f}.Z", ok=False)
            vm.write(f, (ROOT / "src" / f).read_bytes())
    sv.run("mmd", "-i", vm.c, "::/Home/Docs")

    def say(ok, what, f=None):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what, flush=True)
        if not ok and f:
            print(f"      {f.title!r} r3={f.r3} attr={f.attr} prompt={f.prompt}\n      " + f.text[-700:].replace("\n", "\n      "))
            vm.say(f"screendump {vm.folder}/fail{failed}.ppm")

    usual = lambda f: f.title == "Terminal" and f.r3 and f.prompt  # noqa: E731
    full = lambda f: f.title == "Terminal with full rights" and not f.r3 and f.attr == YELLOW_BLACK and f.prompt  # noqa: E731
    vm.start()
    try:
        if not vm.wait(120, lambda: vm.text("Home/UP.TXT")):
            print("FAIL the desktop didn't come")
            return 1
        vm.wait(8)
        vm.press("ctrl-alt-t")
        f = first = vm.until(usual)
        say(usual(f), "Ctrl-Alt-T opens the usual terminal, in ring 3", f)
        say("Docs" in f.text, "with what is in the folder")
        say("=42" in vm.line("6*7;", "=42"), "6*7;")
        vm.line('FileWrite("C:/RAN1.TXT","yes",3);', "ans=")
        say(not vm.text("RAN1.TXT"), "it can't write where the system is")
        vm.line('Cd("Docs");', "=1")
        vm.type("TermFull;\n")
        f = vm.until(lambda f: f.asks)
        say(f.asks and "No" in f.raw, "TermFull; asks", f)
        vm.press("ret")
        f = vm.until(lambda f: not f.asks)
        vm.wait(2)
        f = vm.front()
        say(not full(f), "Enter at once means no", f)
        vm.press("ctrl-alt-shift-t")
        f = vm.until(lambda f: f.asks)
        say(f.asks, "Ctrl-Alt-Shift-T asks", f)
        vm.wait(1.5)
        vm.press("right", "ret")
        f = vm.until(full)
        say(full(f), "a yes opens one in ring 0 with another title and color", f)
        say("=42" in vm.line("6*7;", "=42"), "6*7; there")
        vm.line('FileWrite("C:/Home/RAN.TXT","yes",3);', "ans=")
        say(vm.text("Home/RAN.TXT") == "yes", "it may write where it likes")
        vm.press("shift-esc")
        f = vm.until(lambda f: not full(f))
        say(not full(f), "Shift-Esc closes it", f)
        # The Start menu. Up from nothing: the first line, then Shut Down, Terminal, Help, System
        vm.press("meta_l", "up", "up", "up", "ret")
        f = menu = vm.until(lambda f: usual(f) and f.num != first.num)
        say(usual(f) and f.num != first.num, "Start > Terminal: in ring 3", f)
        vm.line('Cd("Docs");', "=1")
        vm.write("Home/TAB.TXT", b"x")
        f = vm.until(lambda f: usual(f) and f.num != menu.num)
        say(usual(f) and f.num != menu.num and "C:/Home/Docs>" in f.text, "a new tab: in ring 3, in the same folder", f)
        vm.type("exit\n")
        f = vm.until(lambda g: g.num != f.num)
        say(f.num == menu.num, "exit closes only that tab", f)
        vm.press("shift-esc")
        f = vm.until(lambda g: g.num != menu.num)
        say(f.num != menu.num, "Shift-Esc closes the usual one", f)
        vm.press("meta_l", "up", "up", "up", "up", "up", "right", "up", "ret")
        f = vm.until(lambda f: f.asks)
        say(f.asks, "Start > System > Terminal with full rights asks", f)
        vm.wait(1.5)
        vm.press("ret")
        f = vm.until(lambda f: not f.asks)
        vm.wait(2)
        f = vm.front()
        say(f.title != "Terminal with full rights", "and no closes it", f)
    finally:
        vm.stop()
    print(f"{failed} failed" if failed else "all passed")
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))
