#!/usr/bin/env python3
"""Tests of a small variable compared with a constant, also one that doesn't fit into it (known problem 96).

    python3 -B tools/tests/codegen/constants.py OUTDIR
    LIMIT=200 bash tools/tests/codegen/lang.sh IMAGE COMPILER.BIN.Z OUTDIR/Const*.HC

Every type of 8, 16 and 32 bits, in memory, through a pointer, as a member, as a global and in a register; every
comparison, the constant left and right, in an if, as a value, and at the end of a loop. HolyC.DD: a value is extended
to 64 bits when it is read. The comparison is unsigned when the variable is.
The result of a test is 0, or 1: wrong in an if, 2: wrong as a value.
"""
import operator
import sys
from itertools import product
from pathlib import Path

from assign import Out

TYPES = {"U8": (0, 255), "I8": (-128, 127), "U16": (0, 65535), "I16": (-32768, 32767), "U32": (0, 2**32 - 1),
         "I32": (-2**31, 2**31 - 1)}
CONSTANTS = (0, 1, 127, 128, 200, 255, 256, 257, 32767, 32768, 40000, 65535, 65536, 65537, 2**31 - 1, 2**31, 2**32 - 1, 2**32 + 1,
             -1, -2, -128, -129, -255, -32768, -32769, -65535, -2**31)
COMPARE = {"Eq": ("==", operator.eq), "Ne": ("!=", operator.ne), "Lt": ("<", operator.lt), "Gt": (">", operator.gt),
           "Le": ("<=", operator.le), "Ge": (">=", operator.ge)}


def tests(t):
    o = Out(f"Const{t}.HC")
    low, high = TYPES[t]
    o.text.append(f"{t} co_global;\nclass CCo\n{{\n  I64 pad;\n  {t} v;\n}};\n")
    places = (("Mem", f"{t} noreg b=%d;", "b"), ("Reg", f"{t} reg b=%d;", "b"), ("Pointer", f"{t} noreg c=%d,reg *p=&c;", "*p"),
              ("Member", "CCo s;s.v=%d;", "s.v"), ("Global", "co_global=%d;", "co_global"))
    for (where, line, b), c, value in product(places, CONSTANTS, {low, high, 1}):
        body = [line % value, "Bool v;"]
        for n, ((op, fun), left) in enumerate(product(COMPARE.values(), (False, True))):
            x, y = (c, value) if left else (value, c)
            if t[0] == "U":  # unsigned as soon as one side is
                x, y = x % 2**64, y % 2**64
            want = fun(x, y)
            expr = f"({c}){op}{b}" if left else f"{b}{op}({c})"
            body += [f"if ({expr})" + (" {} else return %d;" if want else " return %d;") % (n * 2 + 1), f"v={expr};",
                     f"if (v!={int(want)}) return {n * 2 + 2};"]
        o.fun(f"Co_{t}_{where}_{str(c).replace('-', 'm')}_{str(value).replace('-', 'm')}", *body, "return 0;")
    if high < 2**17:
        o.fun(f"Co_{t}_Loop", f"{t} noreg i;", "I64 n=0;", f"for (i=0;i<{high + 1};i++)", f"  if (++n>{high}) return 0;", "return 1;")
    return o.done()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for t in TYPES:
        text = tests(t)
        (out / f"Const{t}.HC").write_text(text)
        print(out / f"Const{t}.HC", text.count("\nI64 Co_"), "tests")
