#!/usr/bin/env python3
"""Compare packed sources with a built CalicOS disk tree (pass its D directory)."""
import argparse
from pathlib import Path
from time import perf_counter
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))

from calicos_compress import compress, expand


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tree", type=Path)
    args = parser.parse_args()
    src = Path(__file__).resolve().parents[1] / "src"
    matched = total = skipped = 0
    elapsed = 0.0
    for path in (src / "PACKED.TXT").read_text().splitlines():
        if not path or path.startswith("#"):
            continue
        if path == "System/Kernel/BlkDev/DskNVMe.HC":
            skipped += 1  # The build substitutes a revision string.
            continue
        total += 1
        data = (src / path).read_bytes()
        start = perf_counter()
        packed = compress(data)
        elapsed += perf_counter() - start
        reference = (args.tree / (path + ".Z")).read_bytes()
        if packed == reference:
            matched += 1
        else:
            original = expand(reference)
            if original != data and compress(original) == reference:
                print("Source differs, image repacks exactly", path)
            else:
                print("Compression mismatch", path)
    print(f"{matched}/{total} matched, {skipped} skipped, {elapsed:.3f}s packing")
    return int(matched != total)


if __name__ == "__main__":
    raise SystemExit(main())
