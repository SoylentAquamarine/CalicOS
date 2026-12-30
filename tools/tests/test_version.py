"""The version number stands in several files. They must all say the same."""
import re
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "src"


class Version(unittest.TestCase):
    def test_same_everywhere(self):
        kernel = (SRC / "System/Kernel/BlkDev/DskNVMe.HC").read_bytes()
        version = re.search(rb'calicos_ver\[16\]="([0-9.]+)"', kernel)[1]
        self.assertRegex(version, rb"^\d+\.\d+\.\d+$")
        found = {}
        for path in SRC.rglob("*"):
            if path.is_file() and path.suffix in (".HC", ".HH", ".DD"):
                for said in re.findall(rb"CalicOS V?(\d+\.\d+\.\d+)", path.read_bytes()):
                    found.setdefault(said, []).append(str(path.relative_to(SRC)))
        self.assertGreater(len(found.get(version, [])), 5)
        self.assertEqual(set(found), {version}, found)


if __name__ == "__main__":
    unittest.main()
