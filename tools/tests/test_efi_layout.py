"""Compare EFI.HH with the C definitions the clang-built loader uses.

Sizes, offsets and GUIDs come from tools/uefi/efi.h and loader.c, laid out by the
x64 rules, and are kept in efi_layout.json. EFI.HH must give the same numbers when
laid out as Calico C does it (no hidden padding). LayoutCheck.HC repeats them as
#asserts, so EfiCompile checks the compiler's own numbers too.

  python3 -m unittest tools.tests.test_efi_layout      compare everything
  python3 tools/tests/test_efi_layout.py --write       after a deliberate change
"""
import json
from pathlib import Path
import re
import struct
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
UEFI = ROOT / "src/System/Boot/UEFI"
MANIFEST = Path(__file__).with_name("efi_layout.json")

NAMES = {  # C type: Calico C class
    "EFI_GUID": "CEfiGuid", "EFI_TABLE_HEADER": "CEfiTableHeader",
    "EFI_INPUT_KEY": "CEfiInputKey", "EFI_SIMPLE_TEXT_INPUT_PROTOCOL": "CEfiTextIn",
    "EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL": "CEfiTextOut", "EFI_MEMORY_DESCRIPTOR": "CEfiMemory",
    "EFI_BOOT_SERVICES": "CEfiBoot", "EFI_SYSTEM_TABLE": "CEfiSystem",
    "EFI_LOADED_IMAGE_PROTOCOL": "CEfiLoadedImage", "EFI_FILE_PROTOCOL": "CEfiFile",
    "EFI_SIMPLE_FILE_SYSTEM_PROTOCOL": "CEfiFileSystem", "EFI_FILE_INFO": "CEfiFileInfo",
    "EFI_GOP_MODE_INFO": "CEfiGopInfo", "EFI_GOP_MODE": "CEfiGopMode", "EFI_GOP": "CEfiGop",
    "CONSOLE_CONTROL": "CEfiConsoleControl", "KEY_DATA": "CEfiKeyData",
    "INPUT_EX": "CEfiTextInEx", "E820": "CLdrE820", "CALICOS_EFI_INFO": "CLdrEfiInfo",
}
GUIDS = {"gLoadedImage": "LOADED_IMAGE", "gSimpleFs": "SIMPLE_FS", "gFileInfo": "FILE_INFO",
         "gGop": "GOP", "gConCtl": "CONSOLE_CONTROL", "input_guid": "TEXT_IN_EX",
         "gDevPath": "DEVICE_PATH", "gAppleBoot": "APPLE_BOOT", "gGlobalVar": "GLOBAL_VARIABLE",
         "gBlockIo": "BLOCK_IO"}
C_SIZES = {"UINT64": 8, "INT64": 8, "UINT32": 4, "UINT16": 2, "UINT8": 1, "UINTN": 8,
           "CHAR16": 2, "EFI_STATUS": 8, "EFI_HANDLE": 8, "EFI_EVENT": 8}
CC_SIZES = {"U64i": 8, "U32i": 4, "U16i": 2, "U8": 1}


def without_calls(text):
    """Drop the argument list of each function pointer, nested ones too."""
    out, i = "", 0
    while (m := re.compile(r"\(\s*(?:EFIAPI\s*)?\*\s*(\w+)\s*\)\s*\(").search(text, i)):
        out += text[i:m.start()] + " *" + m[1]
        depth, i = 1, m.end()
        while depth:
            depth += {"(": 1, ")": -1}.get(text[i], 0)
            i += 1
    return out + text[i:]


def fields(body, sizes, padded):
    """Return size, alignment and {field: [offset, size]}."""
    place, widest, res = 0, 1, {}
    for statement in filter(None, (s.strip() for s in without_calls(body).split(";"))):
        m = re.fullmatch(r"(?:struct\s+)?(\w+)\b(.*)", statement, re.DOTALL)
        for item in m[2].split(","):
            f = re.fullmatch(r"\s*(?:efiapi\s*)?(\**)\s*(\w+)\s*(?:\[(\d+)\])?\s*", item)
            assert f, statement
            size, align = (8, 8) if f[1] else sizes[m[1]]
            if padded:
                place = -(-place // align) * align
                widest = max(widest, align)
            size *= int(f[3] or 1)
            assert f[2] not in res, f"{f[2]} twice"
            res[f[2]] = [place, size]
            place += size
    return (-(-place // widest) * widest if padded else place), widest, res


def uncomment(text):
    return re.sub(r"//[^\n]*|/\*.*?\*/", "", text, flags=re.DOTALL)


def from_c():
    text = uncomment((ROOT / "tools/uefi/efi.h").read_text() +
                     (ROOT / "tools/uefi/loader.c").read_text())
    sizes = {k: (v, v) for k, v in C_SIZES.items()}
    sizes["void"] = (1, 1)
    classes = {}
    for packed, body, name in re.findall(
            r"typedef struct (?:(__attribute__\(\(packed\)\)) )?(?:\w+ )?\{(.*?)\}\s*(\w+);",
            text, re.DOTALL):
        if name in NAMES:
            size, align, members = fields(body, sizes, not packed)
            sizes[name] = size, align
            classes[NAMES[name]] = {"size": size, "fields": members}
    # loader.c counts GetVariable (9) and SetVariable (11) in the table as pointers,
    # and packs the GDT register in a nameless struct.
    slots = {int(n) + 3 for n in re.findall(r"rt\[3 \+ (\d+)\]", text)}
    assert slots == {9, 11}, slots
    classes["CEfiRuntime"] = {"size": 112, "fields": {
        "Hdr": [0, 24], "GetVariable": [72, 8], "GetNextVariableName": [80, 8],
        "SetVariable": [88, 8], "ResetSystem": [104, 8]}}
    # is_removable reads EFI_BLOCK_IO_PROTOCOL as numbers: Media is the second pointer,
    # RemovableMedia the byte at 4 behind it.
    assert "((UINT8 *)io[1])[4]" in text
    classes["CEfiBlockIo"] = {"size": 16, "fields": {"Media": [8, 8]}}
    classes["CEfiBlockMedia"] = {"size": 5, "fields": {"RemovableMedia": [4, 1]}}
    body, = re.findall(r"struct __attribute__\(\(packed\)\) \{([^}]*)\} gd, id;", text)
    size, _, members = fields(body, sizes, False)
    classes["CLdrGdtr"] = {"size": size, "fields": members}
    guids = {}
    for name, value in re.findall(r"static EFI_GUID (\w+) = (\{.*?\}\});", text):
        n = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]+", value)]
        guids[GUIDS[name]] = struct.pack("<IHH8B", *n).hex()
    return {"classes": classes, "guids": guids}


def from_calico():
    text = uncomment((UEFI / "EFI.HH").read_text())
    for name, value in re.findall(r"#define\s+(\w+)\s+(U\w+(?: \*)?)\s*\n", text):
        text = re.sub(rf"\b{name}\b", value, text)
    sizes = {k: (v, 1) for k, v in CC_SIZES.items()}
    sizes["U0"] = (0, 1)
    classes = {}
    for name, body in re.findall(r"class (\w+)\s*\{(.*?)\n\};", text, re.DOTALL):
        size, _, members = fields(body, sizes, False)
        sizes[name] = size, 1
        classes[name] = {"size": size, "fields": members}
    guids = {}
    for name, a, bc, d in re.findall(
            r"EFI_GUID_(\w+)::\s*DU32\s+(\w+);\s*DU16\s+([^;]*);\s*DU8\s+([^;]*);", text):
        n = [int(x, 16) for x in [a, *bc.split(","), *d.split(",")]]
        guids[name] = struct.pack("<IHH8B", *n).hex()
    return {"classes": classes, "guids": guids}


def asserts(manifest):
    out = ["// Made by tools/tests/test_efi_layout.py --write from efi_layout.json.",
           "// EFI.HH against the C loader's layout. Inside EfiCompile a failed #assert",
           "// is an error. In a function, so each #assert ends with a semicolon.",
           "U0 EfiLayoutCheck()", "{"]
    for name, c in manifest["classes"].items():
        out.append(f"  #assert sizeof({name})=={c['size']};")
        out += [f"  #assert offset({name}.{f})=={v[0]};" for f, v in c["fields"].items()]
    return "\n".join(out + ["}", ""])


class Layout(unittest.TestCase):
    def setUp(self):
        self.manifest = json.loads(MANIFEST.read_text())

    def test_c(self):
        self.assertEqual(from_c(), self.manifest)

    def test_calico(self):
        got = from_calico()
        self.assertEqual(got["guids"], self.manifest["guids"])
        self.assertEqual(got["classes"].keys(), self.manifest["classes"].keys())
        for name, want in self.manifest["classes"].items():
            with self.subTest(name=name):
                have = got["classes"][name]
                self.assertEqual(have["size"], want["size"])
                extra = {f for f in have["fields"] if f not in want["fields"]}
                if name == "CEfiRuntime":  # the C loader has no names for these
                    extra -= {"GetTime", "SetTime", "GetWakeupTime", "SetWakeupTime",
                              "SetVirtualAddressMap", "ConvertPointer", "GetNextHighMonotonicCount"}
                if name.startswith("CEfiBlock"):
                    extra -= {"Revision", "MediaId"}
                self.assertTrue(all(f.startswith("pad") for f in extra), extra)
                self.assertEqual({f: have["fields"].get(f) for f in want["fields"]},
                                 want["fields"])

    def test_known(self):
        c = self.manifest["classes"]
        self.assertEqual(c["CEfiGuid"]["size"], 16)
        self.assertEqual(c["CEfiSystem"]["fields"]["BootServices"][0], 96)
        self.assertEqual(c["CEfiMemory"]["fields"]["PhysicalStart"][0], 8)
        self.assertEqual([c[n]["size"] for n in ("CLdrE820", "CLdrEfiInfo", "CLdrGdtr")],
                         [20, 40, 10])
        self.assertTrue(self.manifest["guids"]["LOADED_IMAGE"].startswith("a1311b5b6295d211"))

    def test_asserts(self):
        self.assertEqual((UEFI / "LayoutCheck.HC").read_text(), asserts(self.manifest))


if __name__ == "__main__":
    if sys.argv[1:] == ["--write"]:
        data = from_c()
        rows = json.dumps(data, indent=1)
        MANIFEST.write_text(re.sub(r"\[\s+(\d+),\s+(\d+)\s+\]", r"[\1, \2]", rows) + "\n")
        (UEFI / "LayoutCheck.HC").write_text(asserts(data))
    else:
        unittest.main()
