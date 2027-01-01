#!/usr/bin/env python3
"""Move the mouse of a running VirtualBox machine: python3 -B tools/tests/vbox_mouse.py NAME "DX DY BUTTONS" ...

VBoxManage can type but has no command for the mouse. VirtualBox's own interface for programs can do it. It is
reached here with nothing but Python: the C library VBoxXPCOMC.so gives the first object, and the file
VirtualBox_XPCOM.xpt says at which place in each object's table a function stands, so no numbers of one version
are written down here. Used by vbox_vm.py, in a process of its own, because a mistake here ends the process.
BUTTONS: 1 left, 2 right, 4 middle, 0 none. Steps are sent 20 ms apart.
"""
import ctypes as c
import struct
import sys
import time
from pathlib import Path

HOME = Path("/usr/lib/virtualbox")


class Interfaces:
    """The type file: each interface's identity, and its functions in the order of its table."""

    def __init__(self, path):
        self.b = b = path.read_bytes()
        if b[:16] != b"XPCOM\nTypeLib\r\n\x1a":
            raise RuntimeError(f"{path} is no type file")
        count, = struct.unpack_from(">H", b, 18)
        directory, self.pool = struct.unpack_from(">II", b, 24)
        self.all = []
        for i in range(count):
            at = directory - 1 + 28*i
            name, _, body = struct.unpack_from(">III", b, at + 16)
            self.all.append((b[at:at + 16].hex(), self.text(name), body))
        self.known = {name: i for i, (_, name, _) in enumerate(self.all)}

    def text(self, at):
        at += self.pool - 1
        return self.b[at:self.b.index(b"\0", at)].decode()

    def skip(self, at):
        """Past the description of one argument's type."""
        kind = self.b[at] & 31
        if kind == 20:
            return self.skip(at + 3)
        return at + 1 + {18: 2, 19: 1, 21: 2, 22: 2}.get(kind, 0)

    def functions(self, i):
        _, name, body = self.all[i]
        if name == "nsISupports":  # What all begin with; it isn't written out in the file
            return ["QueryInterface", "AddRef", "Release"]
        if not body:
            raise RuntimeError(f"{name} is not described")
        at = self.pool + body - 1
        parent, count = struct.unpack_from(">HH", self.b, at)
        at += 4
        out = self.functions(parent - 1) if parent else []
        for _ in range(count):
            flags, called, args = struct.unpack_from(">BIB", self.b, at)
            at += 6
            for _ in range(args + 1):
                at = self.skip(at + 1)
            out.append(("get " if flags & 0x80 else "set " if flags & 0x40 else "") + self.text(called))
        return out

    def place(self, interface, function):
        return self.functions(self.known[interface]).index(function)

    def identity(self, interface):
        h = self.all[self.known[interface]][0]
        return "-".join((h[:8], h[8:12], h[12:16], h[16:20], h[20:]))


def main():
    name, steps = sys.argv[1], [tuple(map(int, a.split())) for a in sys.argv[2:]]
    types = Interfaces(HOME / "components/VirtualBox_XPCOM.xpt")
    library = c.CDLL(str(HOME / "VBoxXPCOMC.so"))
    library.VBoxGetXPCOMCFunctions.restype = c.c_void_p
    table = library.VBoxGetXPCOMCFunctions(0x40001)
    if not table:
        raise RuntimeError("the C library has another version")

    def call(thing, interface, function, *args):
        where = c.c_void_p.from_address(thing.value).value + 8*types.place(interface, function)
        kinds = [c.c_int32 if isinstance(a, int) else c.c_void_p for a in args]
        result = c.CFUNCTYPE(c.c_uint32, c.c_void_p, *kinds)(c.c_void_p.from_address(where).value)(thing, *args)
        if result & 0x80000000:
            raise RuntimeError(f"{interface}.{function}: {result:#x}")

    def get(thing, interface, function, *args):
        out = c.c_void_p()
        call(thing, interface, function, *args, c.cast(c.byref(out), c.c_void_p))
        if not out.value:
            raise RuntimeError(f"{interface}.{function}: nothing")
        return out

    client = c.c_void_p()
    # The table: size, version, then GetVersion, GetAPIVersion, ClientInitialize
    begin = c.CFUNCTYPE(c.c_uint32, c.c_char_p, c.c_void_p)(c.c_void_p.from_address(table + 24).value)
    result = begin(types.identity("IVirtualBoxClient").encode(), c.cast(c.byref(client), c.c_void_p))
    if result & 0x80000000 or not client.value:
        raise RuntimeError(f"no connection: {result:#x}")
    box = get(client, "IVirtualBoxClient", "get virtualBox")
    session = get(client, "IVirtualBoxClient", "get session")
    wide = c.create_string_buffer((name + "\0").encode("utf-16-le"))
    machine = get(box, "IVirtualBox", "findMachine", c.cast(wide, c.c_void_p))
    call(machine, "IMachine", "lockMachine", session, 1)  # 1: shared, the machine keeps running
    try:
        mouse = get(get(session, "ISession", "get console"), "IConsole", "get mouse")
        for dx, dy, buttons in steps:
            call(mouse, "IMouse", "putMouseEvent", dx, dy, 0, 0, buttons)
            time.sleep(0.02)
    finally:
        call(session, "ISession", "unlockMachine")
    print("sent", len(steps))


if __name__ == "__main__":
    main()
