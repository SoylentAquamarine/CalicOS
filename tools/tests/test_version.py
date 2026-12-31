"""The version number stands in one place in the system. README and the web page say the same."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOME = "System/Kernel/BlkDev/DskNVMe.HC"


class Version(unittest.TestCase):
    def test_one_place(self):
        kernel = (ROOT / "src" / HOME).read_bytes()
        version = re.search(rb'calicos_ver\[16\]="([0-9.]+)"', kernel)[1]
        self.assertRegex(version, rb"^\d+\.\d+\.\d+$")
        self.assertRegex(re.search(rb'calicos_build\[16\]="(.*?)"', kernel)[1], rb"^(, build \d+)?$")
        for path in (ROOT / "src").rglob("*"):
            if path.is_file() and path.suffix in (".HC", ".HH", ".DD"):
                self.assertIsNone(re.search(rb"CalicOS V?\d+\.\d+\.\d+", path.read_bytes()), path)
        for name in ("README.md", "docs/index.html"):
            said = re.findall(rb"[Vv]ersion (\d+\.\d+\.\d+)", (ROOT / name).read_bytes())
            self.assertEqual(set(said), {version}, name)


if __name__ == "__main__":
    unittest.main()
