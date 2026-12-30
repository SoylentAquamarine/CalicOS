#!/usr/bin/env python3
"""Compile the EFI examples in CalicOS and run them under OVMF (docs/CALICO-C-M3.md).

  python3 tools/tests/efi_vm.py build/calicos-REV.raw

Works on a copy in build/vm. The first VM (BIOS start-up, no network) compiles every
example with this source tree's copies of src/System/Boot/UEFI and a set of small
sources that must be refused with the given message. The host then checks the PE files
and OVMF starts each good one. One VM at a time, each with a time limit. Exit 0: all passed.
"""
import mmap
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.check_pe import check  # noqa: E402

FW = Path(os.environ.get("FW", "/usr/share/edk2/x64"))
C_DRIVE = 63 * 512
DIR = "::/System/Boot/UEFI/"
# name, entry, text OVMF must show, --hello check, L strings
GOOD = [("HelloAsm", "EFI_MAIN", "Hello CalicOS", True, ()),
        ("Hello", "EFI_MAIN", "Hello CalicOS", True, ()),
        ("Probe", "EFI_PROBE", "Hello CalicOS", False, ()),
        ("HelloWide", "efi_main", "Hello from HelloWide.HC", False,
         ("Hello from HelloWide.HC\r\n",)),
        ("WideTest", "EFI_MAIN", "M3 OK", False,
         ("M3 OK\r\n", "BootCurrent", "\\EFI\\BOOT\\BOOTX64.EFI", "a\0b",
          "A\u00e9\U0001f600z", "write me")),
        ("Crossing", "efi_main", "Crossing OK", False, ("Crossing OK\r\n",))]
BAD = [("BadAbi", "Incompatible efiapi function pointer"), ("Reject", "Undefined"),
       ("BadWide", "Invalid Unicode scalar"), ("BadArray", "needs room for terminator")]


def body(code):
    return "U0 F()\n{\n  U16i *p;\n  " + code + "\n}\n"


# Compiled before Hello.HC, so only the first part can fail.
REFUSED = {
    "low surrogate": (body(r'p=L"\uDC00";'), "Invalid Unicode scalar"),
    "too large": (body(r'p=L"\U00110000";'), "Invalid Unicode scalar"),
    "short \\u": (body(r'p=L"\u12";'), "needs 2, 4 or 8 hex digits"),
    "unknown escape": (body(r'p=L"\q";'), "Invalid UTF-16 escape"),
    "font character": (body('p=L"\xe9";'), "need ASCII"),
    "open string": (body('p=L"abc;'), "Unterminated UTF-16 string"),
    "array type": (body('U8 a[8]=L"abc";'), "Expected UTF-16 array initializer"),
    "number in array": (body("U16i a[4]=5;"), "Expected UTF-16 array initializer"),
    "array size": (body('U8 a[L"abc"];'), "not a constant"),
    "case": (body('switch (1) {\n    case L"a": p=0;\n  }'), "not a constant"),
    "default": ('U0 F(U16i *p=L"abc")\n{\n  p=0;\n}\n', "outside an EFI function"),
    "asm data": ('asm {\nX::\n  DU64 L"abc";\n}\n', "outside an EFI function"),
    "asm FS memory": ("asm {\nX::\n  MOV RAX,U64 FS:[0]\n}\n", "EFI segment reference"),
    "asm 16 bits": ("asm {\nX::\n  USE16\n  NOP\n}\n", "Unsupported EFI directive"),
    "asm 32-bit address": ("asm {\nX::\n  USE32\n  MOV EAX,U32 [X]\n}\n",
                           "EFI absolute address requires 64 bits"),
    "asm 32-bit pointer": ("asm {\nX::\n  USE32\n  MOV EAX,X\n}\n",
                           "EFI absolute address requires 64 bits"),
    "assert": (body("#assert sizeof(U16i)==3;"), "EFI assert failed"),
    "no sections": (body('p=L"abc";') + "//LAST\n", "L strings need EFI_RO"),
}

GUEST = r'''
U0 EvSerial(U8 *s)
{
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
}
I64 ev_done=0;
U0 EvR(I64 n,I64 r)
{//Its compile result, for the terminal's text.
  "EVRES %d %d\n",n,r;
  ev_done=n+1;
}
U0 EfiVm(I64)
{
  CTask *t;
  I64 n,k=0,size;
  U8 *b,*s,*e;
  Bool ok=TRUE;
  Sleep(3000);
  Del("C:/Temp/SelfBuild.HC");
  EvSerial("EV-START\n");
  t=User;
  b=FileRead("C:/Temp/EvCmds.HC");
  s=b;
  while (ok && *s) {//One line at a time: an error drops the input typed ahead.
    e=s;
    while (*e!='\n')
      e++;
    *e=0;
    XTalk(t,s);
    XTalk(t,"\n");
    k++;
    for (n=0;ev_done!=k && n<200;n++)
      Sleep(50);
    if (ev_done!=k)
      ok=FALSE;
    Sleep(200);
    s=e+1;
  }
  Free(b);
  Sleep(500);
  b=DocSave(DocPut(t),&size);
  FileWrite("C:/Temp/EvLog.DD",b,size);
  Sleep(1500);
  if (ok)
    EvSerial("EV-DONE 1\n");
  else
    EvSerial("EV-DONE 0\n");
}
Spawn(&EfiVm,NULL,"EFI tests");
'''


def run(*cmd):
    subprocess.run([str(c) for c in cmd], check=True, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"))


def poke(path):
    """QEMU sometimes sits in the firmware until its monitor is used (see build.sh)."""
    try:
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(1)
            s.connect(str(path))
            s.send(b"info status\n")
            time.sleep(0.2)
            s.recv(4096)
    except OSError:
        pass


def qemu(work, name, wanted, seconds, *args):
    """Start a VM and return its serial text once WANTED appears or time is up."""
    serial = work / f"{name}.serial"
    serial.unlink(missing_ok=True)
    monitor = work / "mon.sock"
    monitor.unlink(missing_ok=True)
    vm = subprocess.Popen(["qemu-system-x86_64", "-name", f"m3-{name}", "-machine", "q35",
                           "-accel", "kvm", "-nic", "none", "-display", "none", "-monitor",
                           f"unix:{monitor},server,nowait", "-serial", f"file:{serial}", *map(str, args)],
                          env=dict(os.environ, TMPDIR=str(work)))
    try:
        end = time.time() + seconds
        text, used = "", time.time()
        while time.time() < end and vm.poll() is None:
            time.sleep(0.5)
            if time.time() > used + 5:
                poke(monitor)
                used = time.time()
            text = serial.read_text("latin-1") if serial.exists() else ""
            if re.search(wanted, text):
                time.sleep(1)
                break
        return serial.read_text("latin-1") if serial.exists() else text
    finally:
        vm.kill()
        vm.wait()


def compile_jobs(image, work, jobs, files):
    """Compile (name, source, entry) JOBS in CalicOS after copying FILES, (path, target).

    Return {name: (result, messages)}. The EFI files are copied out as work/NAME.EFI.
    """
    disk = work / "guest.raw"
    run("cp", "--sparse=always", "--reflink=auto", image, disk)
    with open(disk, "r+b") as f:  # let the kernel find QEMU's SATA disk
        m = mmap.mmap(f.fileno(), 616448 * 512)
        i = m.find(b"CALICOS-DEV-USB!")
        while i >= 0:
            m[i:i+16] = b"CALICOS-DEV-SATA"
            i = m.find(b"CALICOS-DEV-USB!", i + 16)
        m.close()
    files = [(path, DIR + path.name)
             for path in sorted((ROOT / "src/System/Boot/UEFI").iterdir())] + files
    cmds = ""
    for i, (name, source, entry) in enumerate(jobs):
        extra = f',"{entry}"' if entry else ""
        cmds += f'EvR({i},EfiCompile("{source}","::/Temp/Ev{i}.EFI"{extra}));\n'
    (work / "EvCmds.HC").write_text(cmds)
    (work / "SelfBuild.HC").write_text(GUEST)
    files += [(work / n, f"::/Temp/{n}") for n in ("EvCmds.HC", "SelfBuild.HC")]
    drive = f"{disk}@@{C_DRIVE}"
    for path, target in files:
        run("mcopy", "-o", "-i", drive, path, target)
    text = qemu(work, "compile", r"EV-DONE \d", 150, "-smp", 2, "-m", 2048, "-drive",
                f"id=d0,if=none,format=raw,file={disk},cache=unsafe",
                "-device", "ide-hd,drive=d0,bus=ide.0")
    if "EV-DONE 1" not in text:
        sys.exit(f"the compile VM did not finish: {text[-300:]!r}")
    run("mcopy", "-n", "-o", "-i", drive, "::/Temp/EvLog.DD", work / "EvLog.DD")
    log = (work / "EvLog.DD").read_bytes().decode("latin-1")
    parts = re.split(r"EVRES (\d+) (\d+)", log)
    results = {}
    for i, (name, source, entry) in enumerate(jobs):
        at = next((k for k in range(1, len(parts), 3) if int(parts[k]) == i), None)
        if at is None:
            results[name] = (None, "no result")
            continue
        out = work / f"{name.replace(' ', '_')}.EFI"
        out.unlink(missing_ok=True)
        subprocess.run(["mcopy", "-n", "-i", drive, f"::/Temp/Ev{i}.EFI", str(out)],
                       stderr=subprocess.DEVNULL, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"))
        results[name] = (int(parts[at+1]), parts[at-1])
    return results


def compile_all(image, work):
    """Compile every example and every source that must be refused."""
    jobs = [(name, f"{DIR}{name}.HC", entry) for name, entry, *_ in GOOD]
    jobs += [(name, f"{DIR}{name}.HC", None) for name, _ in BAD]
    files = []
    for i, (name, (text, _)) in enumerate(REFUSED.items()):
        if "//LAST" not in text:
            text += f'#include "{DIR}Hello.HC"\n'
        path = work / f"Bad{i}.HC"
        path.write_bytes(text.encode("latin-1"))
        files.append((path, f"::/Temp/Bad{i}.HC"))
        jobs.append((name, f"::/Temp/Bad{i}.HC", None))
    return compile_jobs(image, work, jobs, files)


def main():
    image = Path(sys.argv[1]).resolve()
    work = ROOT / "build/vm/efi"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    results = compile_all(image, work)
    failed = 0

    def report(name, ok, detail):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", name, "-", detail, flush=True)

    for name, _, shown, hello, wide in GOOD:
        code, text = results[name]
        path = work / f"{name}.EFI"
        if code != 0 or not path.exists():
            report(name, False, f"compile result {code}: {text[-400:]!r}")
            continue
        try:
            detail = check(path.read_bytes(), hello, wide)
            if name == "Crossing" and int(re.search(r"\((\d+) across", detail)[1]) < 7:
                raise ValueError(f"pointers no longer cross pages: {detail}")
        except ValueError as error:
            report(name, False, f"check_pe: {error}")
            continue
        esp = work / name
        (esp / "EFI/BOOT").mkdir(parents=True)
        shutil.copy(path, esp / "EFI/BOOT/BOOTX64.EFI")
        shutil.copy(FW / "OVMF_VARS.4m.fd", work / f"{name}.fd")
        text = qemu(work, name, "BootManagerMenuApp|M3 FAIL", 60, "-m", 256, "-drive",
                    f"if=pflash,format=raw,readonly=on,file={FW}/OVMF_CODE.4m.fd", "-drive",
                    f"if=pflash,format=raw,cache=unsafe,file={work}/{name}.fd", "-drive",
                    f"format=raw,file=fat:rw:{esp}")
        report(name, shown in text and "BootManagerMenuApp" in text,
               f"{detail}; OVMF: {shown!r} {'shown' if shown in text else 'MISSING'}, "
               f"{'returned' if 'BootManagerMenuApp' in text else 'DID NOT RETURN'}")
    for name, want in BAD + [(n, w) for n, (_, w) in REFUSED.items()]:
        code, text = results[name]
        wrote = (work / f"{name.replace(' ', '_')}.EFI").exists()
        report(name, code == 1 and want in text and not wrote,
               f"refused, {want!r}" if code == 1 and want in text and not wrote else
               f"result {code}, file {wrote}, wanted {want!r} in {text[-400:]!r}")
    print(f"{failed} failed" if failed else "all passed")
    for path in work.glob("*.raw"):
        path.unlink()
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())
