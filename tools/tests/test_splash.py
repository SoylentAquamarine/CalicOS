"""Check both boot decoders' input without requiring Pillow on build hosts."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class SplashTest(unittest.TestCase):
    def test_vga(self):
        source = (ROOT / 'src/System/Settings/Logo.HC').read_text()
        rows = re.findall(r'"([.06F]{160})"', source)
        self.assertEqual(len(rows), 138)
        encoded = (ROOT / 'src/System/Kernel/BootInks.HC').read_text()
        runs = bytes(map(int, re.findall(r'\d+', encoded.split('{')[1])))
        self.assertEqual(''.join('.06F'[r >> 6] * (1 + (r & 63)) for r in runs), ''.join(rows))

    def test_gop(self):
        source = (ROOT / 'tools/uefi/splash.h').read_text()
        logo, prompt = source.split('static const UINT8 prompt')
        rows = [row for row in logo.splitlines() if row.startswith('0x')]
        self.assertEqual(len(rows), 207)
        for row in rows:
            lengths = [int(run, 16) >> 24 for run in row.rstrip(',').split(',')]
            self.assertTrue(all(lengths))
            self.assertEqual(sum(lengths), 240)
        # The Calico C loader has the same numbers.
        art = (ROOT / 'src/System/Boot/UEFI/SplashArt.HC').read_text()
        self.assertEqual(re.findall(r'0x\w{8}', art), re.findall(r'0x\w{8}', logo))
        rows = re.findall(r'^DU8 (.*);$', art, re.MULTILINE)
        letters = re.findall(r'\d+', ','.join(rows))
        self.assertEqual(letters[:33*16], re.findall(r'\d+', prompt.split('=')[1]))
        font = (ROOT / 'src/System/Kernel/FontBoot.HC').read_text()
        glyphs = bytes(int(x, 16) for x in re.findall(r'0x(..)', font))
        self.assertEqual(bytes(map(int, re.findall(r'\d+', prompt.split('=')[1]))),
                         b''.join(glyphs[c*16:c*16+16] for c in b'press a key to watch the start-up'))
        # The start menu's letters: space to ~
        self.assertEqual(bytes(map(int, letters[33*16:])), glyphs[32*16:127*16])
