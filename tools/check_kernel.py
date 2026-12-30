#!/usr/bin/env python3
"""Check that the UEFI loaders and the kernel agree on where things are.

  python3 tools/check_kernel.py                  the sources
  python3 tools/check_kernel.py Kernel.BIN.C     a built kernel too

The loaders write into Kernel.BIN.C at fixed offsets. An EFI project can't include
KernelA.HH, so src/System/Boot/UEFI/LdrKernel.HH and tools/uefi/loader.c repeat them.
tools/build.sh runs this, so moving a field stops the build, not the computer.
"""
from pathlib import Path
import re
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
KERNEL = ROOT / "src/System/Kernel"
SIZES = {"U8": 1, "U16": 2, "U32": 4, "U64": 8, "I64": 8, "CDate": 8, "U0": 0}
# KernelA.HH's field, or a value: names in LdrKernel.HH and loader.c.
FIELDS = {"h": 0, "h.patch_table_offset": ("LDRK_PATCH_OFF", "K_PATCH_OFF"),
          "h.file_size": ("LDRK_FILE_SIZE", "K_FILE_SIZE"), "boot_src": ("LDRK_BOOT_SRC", "K_BOOT_SRC"),
          "boot_blk": ("LDRK_BOOT_BLK", "K_BOOT_BLK"),
          "boot_patch_table_base": ("LDRK_PATCH_BASE", "K_PATCH_BASE"),
          "sys_run_level": ("LDRK_RUN_LEVEL", "K_RUN_LEVEL"), "boot_base": ("LDRK_BOOT_BASE", "K_BOOT_BASE"),
          "mem_E801": ("LDRK_E801", "K_E801"), "mem_E820": ("LDRK_E820", "K_E820"),
          "mem_physical_space": ("LDRK_PHYS", "K_PHYS"), "sys_gdt_ptr": ("LDRK_GDT_PTR", "K_GDT_PTR"),
          "sys_pci_busses": ("LDRK_PCI", "K_PCI"), "sys_gdt": ("LDRK_GDT", "K_GDT")}


def plain(text):
    text = re.sub(r"\$LK,.*?\"\$", "", text)
    return re.sub(r"//[^\n]*|/\*.*?\*/", "", text, flags=re.DOTALL)


def defines(text):
    return {n: int(v, 0) for n, v in re.findall(r"^#define\s+(\w+)\s+(0x[0-9A-Fa-f]+|\d+)(?:ULL)?\b", text,
                                                re.MULTILINE)}


def layout(text, name, sizes, numbers):
    """Offsets of a class's fields and its size. Calico C adds no padding."""
    body = re.search(rf"\bclass {name}\s*\{{(.*?)\n\}};", text, re.DOTALL)[1]
    at, res = 0, {}
    for statement in filter(None, (s.strip() for s in body.split(";"))):
        if statement == "$$=($$+15)&-16":
            at = (at + 15) & -16
            continue
        kind, names = re.fullmatch(r"(\w+)\s+(.*)", statement, re.DOTALL).groups()
        for item in names.split(","):
            stars, field, count = re.fullmatch(r"\s*(\**)\s*(\w+)\s*(?:\[(\w+)\])?\s*", item).groups()
            res[field] = at
            count = 1 if count is None else int(count) if count.isdigit() else numbers[count]
            at += (8 if stars else sizes[kind]) * count
    return res, at


def source():
    """What doesn't agree in the sources, as a list of texts."""
    text = plain((KERNEL / "KernelA.HH").read_text("latin-1"))
    numbers, sizes, bad = defines(text), dict(SIZES), []
    fields = {}
    for name in ("CBinFile", "CMemE820", "CSysLimitBase", "CGDTEntry", "CGDT", "CKernel"):
        fields[name], sizes[name] = layout(text, name, sizes, numbers)
    at = {**{f"h.{k}": v for k, v in fields["CBinFile"].items()}, **fields["CKernel"]}
    calico = defines((ROOT / "src/System/Boot/UEFI/LdrKernel.HH").read_text())
    c = defines((ROOT / "tools/uefi/loader.c").read_text())

    def same(what, want, name, have):
        if have.get(name) != want:
            bad.append(f"{what} is {want}, {name} is {have.get(name)}")

    for field, names in FIELDS.items():
        if names:
            for name, have in zip(names, (calico, c)):
                same(f"offset of CKernel.{field}", at[field], name, have)
    same("sizeof(CBinFile)", sizes["CBinFile"], "LDRK_FILE_HDR", calico)
    for field, name in (("boot_ds", "LDRK_BOOT_DS"), ("boot_cs", "LDRK_BOOT_CS"), ("cs32", "LDRK_CS32"),
                        ("cs64", "LDRK_CS64"), ("ds", "LDRK_DS")):
        same(f"offset of CGDT.{field}", fields["CGDT"][field], name, calico)
    if sizes["CMemE820"] != 20 or numbers["MEM_E820_ENTRIES_NUM"] != calico["LDR_E820_INFO"] + 2:
        bad.append("the E820 table's size has changed")
    for name, ours in (("BOOT_SRC_HARDDRV", "LDR_SRC_HARDDRV"), ("RLF_16BIT", "LDR_RUN_16BIT"),
                       ("RLF_VGA", "LDR_RUN_VGA"), ("BOOT_RAM_BASE", "LDR_KERNEL_AT")):
        same(name, numbers[name], ours, calico)
    same("BOOT_RAM_LIMIT", numbers["BOOT_RAM_LIMIT"], "LDR_LOW_END", calico)
    same("BOOT_RAM_LIMIT less 0x2000", numbers["BOOT_RAM_LIMIT"] - 0x2000, "LDR_KERNEL_END", calico)
    # The start of KStart32.HC: ten U64 zeros, then the two bytes the loader sets.
    start = plain((KERNEL / "KStart32.HC").read_text("latin-1"))
    names = re.findall(r'"?(\w+)::\s*(DU\d+)\s+(\S+?);', start.split("SYS_HEAP_INIT_FLAG")[0])
    if ([(k, v) for _, k, v in names[:10]] != [("DU64", "0")] * 10
            or [(n, k) for n, k, _ in names[10:]] != [("SYS_MEM_INIT_FLAG", "DU8"), ("SYS_MEM_INIT_VAL", "DU8")]
            or not re.search(r"ALIGN\s+8,OC_NOP\s+MEM_HEAP_BASE::", start)):
        bad.append("the variables at the start of KStart32.HC have changed")
    same("size of KStart32.HC's zeros", 80, "LDRK_MEM_INIT_FLAG", calico)
    same("SYS_MEM_INIT_VAL behind them", 81, "LDRK_MEM_INIT_VAL", calico)
    return bad


def binary(k):
    """What a loader wouldn't accept in a built kernel, or would write over."""
    n = defines((ROOT / "src/System/Boot/UEFI/LdrKernel.HH").read_text())
    if len(k) < n["LDRK_GDT"] + 0x90:
        return ["the file is too short"]

    def u(size, at):
        return int.from_bytes(k[at:at+size], "little")

    bad = []
    if u(8, n["LDRK_FILE_SIZE"]) != len(k):
        bad.append("the file's size isn't what it says")
    if len(k) > n["LDR_KERNEL_END"] - n["LDR_KERNEL_AT"]:
        bad.append("too big for the loaders")
    flat = 0x00CF92000000FFFF, 0x00CF9A000000FFFF, n["LDRK_CS64_VAL"]
    if tuple(u(8, n["LDRK_GDT"] + n[s]) for s in ("LDRK_BOOT_DS", "LDRK_BOOT_CS", "LDRK_CS64")) != flat:
        bad.append("the GDT isn't at LDRK_GDT")
    if u(2, n["LDRK_GDT_PTR"]) != 0x80 + 2*128*16 - 1 or u(8, n["LDRK_GDT_PTR"] + 2):
        bad.append("the GDT register's value isn't at LDRK_GDT_PTR")
    # E801, E820, the end of memory and what the 16-bit start fills in are zero in the file.
    if any(k[n["LDRK_BOOT_BASE"]:n["LDRK_GDT_PTR"]]) or u(2, n["LDRK_PCI"]):
        bad.append("the memory tables aren't zero")
    entry = end = 0
    for i in range(32, min(0x10000, len(k) - 40)):
        if k[32+i:34+i] == b"\x66\xea" and k[38+i:40+i] == bytes([n["LDRK_BOOT_CS"], 0]):
            entry, end = u(4, 34 + i), i + 8
            break
    if not end <= entry < len(k) - 32 or not end or entry % 16:
        bad.append("no far jump to the 32-bit start")
    mem = 32 + ((end + 7) & -8)
    if any(k[mem:mem+n["LDRK_MEM_SIZE"]]):
        bad.append("the MEM_ variables don't follow the far jump")
    table = u(8, n["LDRK_PATCH_OFF"])
    if not entry < table < len(k) or k[table] != 20 or table + 6 + 4*u(4, table + 1) > len(k):
        bad.append("no patch table")
    return bad


if __name__ == "__main__":
    wrong = source()
    for path in sys.argv[1:]:
        wrong += [f"{path}: {w}" for w in binary(Path(path).read_bytes())]
    for w in wrong:
        print("loader and kernel disagree:", w)
    if not wrong:
        print("the loaders and the kernel agree")
    sys.exit(bool(wrong))
