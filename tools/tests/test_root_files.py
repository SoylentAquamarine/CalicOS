"""The start-up files in the root of C are shared by both systems of a computer (A and B). The updater
refuses a version that changes one, because the old system would have to start with it too. So they stay
as they are on the computers until each system has its own.

After an installation from a stick on every computer, or when the updater can do it, change the sums here."""
import hashlib
import re
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "src"
ON_THE_COMPUTERS = {
    "HomeKeyPlugIns.HC": "6eabb0b586dfc0591b47f6be5fb963aea2aa0bc35d8ec0ce70f56641e3fba38a",
    "HomeLocalize.HC": "42ca49026171cf30ed5a9d810fb0bee92a83b0b36a436a2afd92f2707b5cd172",
    "HomeSys.HC": "b126a89023252fc603ee0bd12ef0dbacd1f66953c7f8efd66cccc7caae65add1",
    "HomeWrappers.HC": "bcad343c2beab605bb3003a1a685dcc85d58b34f9a6f0d7b9ea4109749019612",
    "MakeHome.HC": "00bceee2f757e5969bc3853f9518a346b612529bdd61707a7bd55a96e2359bdb",
    "Once.HC": "74d578b410d3ef0248e0fe18beb970b00d8c941e604c48f08c98459ee346c29a",
    "StartOS.HC": "125327adcb4775e964222c4e30cd65afe1d2cd7401c6d788108652843b9fb3ba",
    "mach_kernel": "7a94676a411871662a87b50e8f129a80042b286d719cc78f68a99011db90e562",
}


class RootFiles(unittest.TestCase):
    def test_unchanged(self):
        for name, sum_ in ON_THE_COMPUTERS.items():
            self.assertEqual(hashlib.sha256((SRC / name).read_bytes()).hexdigest(), sum_,
                             f"{name} changed: the updater will refuse this version")

    def test_same_list_as_the_updater(self):
        text = (SRC / "System/Update/Update.HC").read_text("latin-1")
        part = text[text.index("Bool UpdRootFile"):text.index("Bool UpdSharedPath")]
        self.assertEqual(set(re.findall(r'!StrCmp\(st,"([^"]+)"\)', part)), set(ON_THE_COMPUTERS))


if __name__ == "__main__":
    unittest.main()
