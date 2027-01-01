#!/usr/bin/env python3
"""Tests of bits, shifts, remainders and F64 results: the faults of the compiler review of 1 January 2027.

    python3 -B tools/tests/codegen/bits.py OUTDIR
    LIMIT=200 bash tools/tests/codegen/lang.sh IMAGE COMPILER.BIN.Z OUTDIR/Bits*.HC

One file for each finding, so a failure names it. All integer types, in a register, in memory, as a global, a member and
through a pointer; the bytes beside the variable are watched.
  BitsSet.HC    1   |=, &=~ and ^= with one bit, inside and outside the variable
  BitsTest.HC   2   if (a&bit), inside and outside
  BitsShift0.HC 3   a+(b<<0)
  BitsMod.HC    4   x%=power of two, x negative
  BitsConv.HC   5   i*1.0 and i+0.0 as an integer
  BitsJoin.HC   6   two shifts that come to 64 or more
  BitsMask.HC   7   if (a&mask) with a mask wider than a
  BitsWide.HC   8   a=(*p|=0x10000)
  BitsSmall.HC  10  switch (F64) is refused, a=(b*=1.5), lock *p+=1, 8<=(u-0), (5-f)+(3-3)
  BitsReg.HC    11  v&=~1 on a variable in a register clears its upper half
  BitsRef.HC    12  h=(*p+=x) with F64
  BitsInc.HC    13  f++ of an F64 in an expression
The result of a test is 0, or 1: wrong, 2: the variable itself is wrong, 3 and up: a byte beside it changed.
"""
import sys
from fractions import Fraction
from itertools import product
from pathlib import Path

from assign import Out

INTS = {"U8": 8, "I8": -8, "U16": 16, "I16": -16, "U32": 32, "I32": -32, "U64": 64, "I64": -64}
SMALL = [t for t in INTS if t[1:] != "64"]


def fit(t, v):
    """v as a variable of type t holds it."""
    n = abs(INTS[t])
    v %= 2**n
    return v - 2**n if INTS[t] < 0 and v >= 2**(n - 1) else v


def lit(v):
    return f"0x{v % 2**64:X}"


def name(v):
    return str(v).replace("-", "m").replace(".", "_").replace("/", "_")


def places(t, registers=True):
    """Where a variable can be: name, declarations, how it is written. Everything in memory has guards on both sides."""
    for where, decl, b, at in (("Mem", [f"CBi{t} s;"], "s.v", "&s"), ("Ptr", [f"CBi{t} s,noreg *p=&s;"], "p->v", "&s"),
                               ("PtrReg", [f"CBi{t} s,reg *r=&s;"], "r->v", "&s"),
                               ("Star", [f"CBi{t} s;", f"{t} *q=&s.v;"], "*q", "&s"), ("Global", [], f"bi_{t}.v", f"&bi_{t}")):
        yield where, decl, b, at
    yield "NoReg", [f"{t} noreg b;"], "b", None
    if registers:
        yield "Reg", [f"{t} reg b;"], "b", None


def classes(o):
    for t in INTS:
        o.text.append(f"class CBi{t}\n{{\n  U8 before[8];\n  {t} v;\n  U8 after[8];\n}};\nCBi{t} bi_{t};\n")


def guarded(t, decl, b, at, old, statement):
    """Body of a function that runs one statement on b and looks at the bytes beside it."""
    body = list(decl)
    if at:
        body += ["U8 *g;", "I64 i;", f"g=({at})(U8 *);", f"for (i=0;i<sizeof(CBi{t});i++) g[i]=0x5A;"]
    body += [f"{b}={lit(old)};", statement]
    if at:
        body += ["for (i=0;i<8;i++) if (g[i]!=0x5A) return 3+i;", f"for (i=0;i<8;i++) if (g[i+8+sizeof({t})]!=0x5A) return 11+i;"]
    return body


def bits_set():
    o = Out("BitsSet.HC")
    classes(o)
    for t in INTS:
        for (where, decl, b, at), (op, sign, fun) in product(places(t), (
                ("Or", "|=", lambda x, m: x | m), ("AndNot", "&=~", lambda x, m: x & ~m), ("Xor", "^=", lambda x, m: x ^ m))):
            for bit, old in product((0, 3, 7, 8, 12, 15, 16, 31, 32, 40, 63), (0, -1, 0x5A5A5A5A5A5A5A5A)):
                n = abs(INTS[t])
                if where == "Reg" and (bit >= n or n == 64):
                    continue  # 64 bits: BitsReg.HC; a small one may hold more than its type there (the compiler warns)
                new = fit(t, fun(fit(t, old), 1 << bit))
                if where == "Reg" and n < 64 and new != fun(fit(t, old), 1 << bit):
                    continue
                o.fun(f"Set_{t}_{where}_{op}_{bit}_{name(old)[:4]}", *guarded(t, decl, b, at, fit(t, old), f"{b}{sign}{lit(1 << bit)};"),
                      f"if ({b}!={lit(new)}) return 2;", "return 0;")
    return o.done()


def bits_test(masks, title, prefix, olds, where_=None):
    o = Out(title)
    classes(o)
    for t in INTS:
        for (where, decl, b, at), (what, mask), old in product(places(t), masks, olds):
            if where_ and where not in where_:
                continue
            value = fit(t, old)
            want = int(bool(value & mask & (2**64 - 1)))
            fill = []
            for by in ((0, 0xFF) if at else (0,)):
                fill.append((by, [] if not at else ["I64 i;", "U8 *g;", f"g=({at})(U8 *);",
                                                   f"for (i=0;i<sizeof(CBi{t});i++) g[i]={by};"]))
            for by, lines in fill:
                body = [*decl, "Bool v=0;", *(["I64 noreg m=%s;" % lit(mask)] if what[0] == "V" else []), *lines, f"{b}={lit(value)};"]
                m = "m" if what[0] == "V" else lit(mask)
                body += [f"if ({b}&{m}) v=1;", f"if (v!={want}) return 1;", f"if (!({b}&{m})) v=3; else v=4;",
                         f"if (v!={4 if want else 3}) return 1;", "return 0;"]
                o.fun(f"{prefix}_{t}_{where}_{what}_{name(old)}_{by}", *body)
        for u, (pn, x, y), old, m in product(INTS if prefix == "Mask" else (), (("Mem", "noreg", "noreg"), ("RegMem", "reg", "noreg"), ("MemReg", "noreg", "reg")),
                                             (1, -1, 0x100), (1, -1, 0x100, 0x8000, -2**31)):
            if (x == "reg" and "64" not in t) or (y == "reg" and "64" not in u):
                continue
            a, b = fit(t, old), fit(u, m)
            yes = a & b & (2**64 - 1)
            o.fun(f"{prefix}_{t}_{u}_{pn}_{name(old)}_{name(m)}", f"{t} {x} a={lit(a)};", f"{u} {y} b={lit(b)};", "if (a&b) %s;" % ("a=a; else return 1" if yes else "return 1"),
                  "if (!(a&b)) %s;" % ("return 1" if yes else "a=a; else return 1"), f"if ((a&b)!={lit(yes)}) return 2;", "return 0;")
        for n, (k, keep) in product((0, 7, 8, 20, 33, 63), (("C", ""), ("V", "noreg"))):  # Bt() on an array goes past its first element
            bit = f"{n}" if k == "C" else "n"
            o.fun(f"{prefix}_{t}_Array_{k}{n}", f"{t} a[64];", f"I64 {keep} n={n};", "MemSet(a,0,sizeof(a));", f"Bts(a,{bit});",
                  f"if (!Bt(a,{bit})) return 1;", f"if (Bt(a,{bit})) n=n; else return 1;", f"if (Bt(a,{n + 1})) return 1;",
                  f"if (!Btr(a,{bit})) return 2;", f"if (Bt(a,{bit})) return 2;", "return 0;")
    return o.done()


def shift0():
    o = Out("BitsShift0.HC")
    for (ar, a), (br, b), n, k in product((("R", "reg"), ("M", "noreg")), (("R", "reg"), ("M", "noreg")), (0, 1, 2, 3, 4), range(4)):
        expr = ("a+(b<<%d)", "(b<<%d)+a", "a-(b<<%d)", "(a+5)+(b<<%d)")[k] % n
        want = (100 + (7 << n), (7 << n) + 100, 100 - (7 << n), 105 + (7 << n))[k]
        o.fun(f"Shift_{ar}{br}_{n}_{k}", f"I64 {a} a=100,{b} b=7,c;", f"c={expr};", f"if (c!={want}) return 1;",
              f"if ({expr}!={want}) return 1;", "return 0;")
    return o.done()


def rem(x, y):
    return x - y * (abs(x) // abs(y) * (1 if (x < 0) == (y < 0) else -1))


def mod():
    o = Out("BitsMod.HC")
    classes(o)
    for t in INTS:
        for (where, decl, b, at), y, old in product(places(t), (1, 2, 8, 64, 7), (-5, -8, -1, -64, -100, 0, 5, 8, 100)):
            x = fit(t, old)
            if where == "Reg" and t == "U64" and old < 0:
                continue
            new = rem(x, y)
            o.fun(f"Mod_{t}_{where}_{y}_{name(old)}", *guarded(t, decl, b, at, x, f"{b}%={y};"), f"if ({b}!={lit(new)}) return 2;",
                  f"{b}={lit(x)};", f"if ({b}%{y}!={lit(new)}) return 1;", "return 0;")
    # The mask of a remainder has 32 bits: both sides of that border, and the ends of an I64
    for (w, keep), y, x in product((("R", "reg"), ("M", "noreg")), (2, 2**30, 2**31, 2**32, 2**62), (
            -2**63, 2**63 - 1, -2**31 - 5, 2**31 + 5, -2**32 - 5, 2**32 + 5, -2**32, 2**31, -1, 0)):
        o.fun(f"ModBig_{w}_{y}_{name(x)}", f"I64 {keep} x={lit(x)},*p=&x;".replace(",*p=&x", "" if w == "R" else ",*p=&x"), f"I64 noreg d={y},r=x%{y};",
              f"if (r!={lit(rem(x, y))} || r!=x%d) return 1;", f"{'x' if w == 'R' else '*p'}%={y};", "if (x!=r) return 2;", "return 0;")
    return o.done()


def conv():
    o = Out("BitsConv.HC")
    o.text.append("I64 BiInt(I64 x)\n{\n  return x;\n}\nF64 BiF64(F64 x)\n{\n  return x;\n}\nI64 bi_i;\nF64 bi_f;\n")
    exprs = {"MulOne": "%s*1.0", "OneMul": "1.0*%s", "AddZero": "%s+0.0", "ZeroAdd": "0.0+%s", "SubZero": "%s-0.0", "DivOne": "%s/1.0",
             "Mul2": "%s*2.0", "Zero2": "(%s+0.0)*2.0", "One2": "(%s*1.0)*2.0"}
    for (n, e), (w, keep), v in product(exprs.items(), (("R", "reg"), ("M", "noreg")), (5, -3, 0)):
        x, want = e % "i", v * (2 if "2" in n else 1)
        for how, body in {"Assign": [f"a={x};", f"if (a!={want}) return 1;"], "Arg": [f"if (BiInt({x})!={want}) return 1;"],
                          "Float": [f"f={x};", f"if (ToI64(f*4)!={want * 4}) return 1;"], "ArgF64": [f"if (ToI64(BiF64({x})*4)!={want * 4}) return 1;"],
                          "Global": [f"bi_i={x};", f"if (bi_i!={want}) return 1;"], "GlobalF64": [f"bi_f={x};", f"if (ToI64(bi_f*4)!={want * 4}) return 1;"],
                          "Cmp": [f"if ({x}>({want + .5})) return 1;", f"if ({x}<({want - .5})) return 1;"], "ToInt": [f"if (ToI64({x})!={want}) return 1;"],
                          "AddEqu": ["a=1;", f"a+={x};", f"if (a!={want + 1}) return 1;"]}.items():
            o.fun(f"Conv_{n}_{how}_{w}_{name(v)}", f"I64 {keep} i={v},{keep} a=0;", "F64 f=0;", *body, "return 0;")
        o.text.append(f"I64 BiRet_{n}_{w}_{name(v)}()\n{{\n  I64 {keep} i={v};\n  return {x};\n}}\n")
        o.fun(f"Conv_{n}_Return_{w}_{name(v)}", f"if (BiRet_{n}_{w}_{name(v)}!={want}) return 1;", "return 0;")
    for n, v in product(("x*1.0", "x+0.0", "x-0.0", "0.0+x"), ("2.5", "-0.25")):
        o.fun(f"Conv_F64_{name(n).replace('*', 'x').replace('+', 'p')}_{name(v)}", f"F64 x={v},y;", f"y={n};", f"if (y!={v}) return 1;", "return 0;")
    return o.done()


def join():
    o = Out("BitsJoin.HC")
    for (t, v), (a, b), (w, keep) in product((("I64", 12345), ("I64", -12345), ("U64", 2**63 + 12345)),
                                             ((1, 2), (32, 31), (32, 32), (40, 40), (63, 1), (63, 63), (60, 10)), (("R", "reg"), ("M", "noreg"))):
        o.fun(f"Join_{t}_{name(v)[:3]}_Left_{a}_{b}_{w}", f"{t} {keep} x={lit(v)};", f"if (x<<{a}<<{b}!={lit(v << a << b)}) return 1;", "return 0;")
        o.fun(f"Join_{t}_{name(v)[:3]}_Right_{a}_{b}_{w}", f"{t} {keep} x={lit(v)};", f"if (x>>{a}>>{b}!={lit(v >> a >> b)}) return 1;", "return 0;")
        if max(a, b) < 63:
            o.fun(f"Join_{t}_{name(v)[:3]}_Mul_{a}_{b}_{w}", f"{t} {keep} x={lit(v)};",
                  f"if (x*{lit(1 << a)}*{lit(1 << b)}!={lit(v << a << b)}) return 1;", "return 0;")
        if t == "U64" and max(a, b) < 63:
            o.fun(f"Join_{t}_Div_{a}_{b}_{w}", f"{t} {keep} x={lit(v)};", f"if (x/{lit(1 << a)}/{lit(1 << b)}!={lit(v >> a >> b)}) return 1;", "return 0;")
    return o.done()


def wide():
    o = Out("BitsWide.HC")
    classes(o)
    for t in INTS:
        for (where, decl, b, at), (op, sign, fun), c, old in product(places(t, False), (
                ("Or", "|=", lambda x, m: x | m), ("Xor", "^=", lambda x, m: x ^ m), ("And", "&=", lambda x, m: x & m)),
                (1, 0x80, 0xFF, 0x1000, 0x10000, 0x12345, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x100000000, -2), (-5, 3)):
            x = fit(t, old)
            full = fun(x, c)
            o.fun(f"Wide_{t}_{where}_{op}_{name(c)}_{name(old)}", "I64 noreg a=0;", *guarded(t, decl, b, at, x, f"a=({b}{sign}{lit(c)});"),
                  f"if ({b}!={lit(fit(t, full))}) return 2;", f"if (a!={lit(full)}) return 1;", "return 0;")
    return o.done()


def small():
    o = Out("BitsSmall.HC")
    o.text.append("""Bool BiRefused(U8 *src)
{//TRUE if the compiler refuses src. Nothing is run.
  CCmpCtrl *cc=CmpCtrlNew(src,CCF_DONT_FREE_BUF);
  Bool res=FALSE;
  U8 *mc;
  I64 type;
  QueIns(cc,Fs->last_cc);
  try {
    Lex(cc);
    while (cc->token) {
      mc=LexStmt2Bin(cc,&type);
      if (mc!=INVALID_PTR)
        Free(mc);
    }
  } catch {
    Fs->catch_except=TRUE;
    res=TRUE;
  }
  QueRem(cc);
  return res;
}
""")
    for v, want in (("1", 1), ("2", 2), ("2.9", 2), ("-3.5", -3), ("7", 99)):
        o.fun(f"Small_Switch_{name(v)}", f"F64 f={v};", "I64 r=99;",
              "switch (ToI64(f)) {\n  case -3: r=-3; break;\n  case 1: r=1; break;\n  case 2: r=2; break;\n  }", f"if (r!={want}) return 1;", "return 0;")
    for n, (kind, want) in enumerate((("F64 x=1", 1), ("F64 x=1,*y=&x", 1), ("I64 x=1", 0), ("U8 x=1", 0), ("F64 *x=NULL", 0))):
        o.fun(f"Small_SwitchType_{n}", f'if (BiRefused("I64 BiSw{n}(){{{kind}; switch (x) {{case 1: return 1;}} return 0;}}")!={want}) return 1;', "return 0;")
    for (t, old), c, (w, keep) in product((("U8", 10), ("I8", 10), ("U16", 10), ("I32", 10), ("I64", 10)), ("1.5", "2.5"), (("R", "reg"), ("M", "noreg"))):
        o.fun(f"Small_MulF64_{t}_{name(c)}_{w}", f"{t} {keep} b={old};", "I64 a;", f"a=(b*={c});", f"if (a!={int(old * Fraction(c))}) return 1;",
              f"if (b!={int(old * Fraction(c))}) return 2;", "return 0;")
    for x, (w, keep) in product((-5, -8, 5, 100), (("R", "reg"), ("M", "noreg"))):
        # unsigned as soon as one side is, whether the other side is a constant or not
        o.fun(f"Small_DivU64_{name(x)}_{w}", f"I64 {keep} x={x};", "U64 noreg u=4;", f"if (x/u!={lit(x % 2**64 // 4)}) return 2;",
              f"if (x/4(U64)!={lit(x % 2**64 // 4)}) return 1;", "return 0;")
    o.text += [f"{t} bi_c{t};" for t in INTS]
    for t, (w, d, b), old, (k, e), c in product(SMALL, (("Mem", "noreg %s b;", "b"), ("Global", "", "bi_c%s")), (-1, 100, -100), (
            ("Sub", "(%s-0)"), ("Add", "(%s+0)"), ("Mul", "(%s*1)"), ("Div", "(%s/1)"), ("Cmp", "(%s-(3==2))")), (8, 127)):
        b, x = b.replace("%s", t), fit(t, old)
        body = [(d.replace("noreg %s", t + " noreg") or "I64 n=0;"), f"{b}={lit(x)};"]
        for n, (sign, f) in enumerate((("<", int.__lt__), ("<=", int.__le__), (">", int.__gt__), (">=", int.__ge__), ("==", int.__eq__))):
            for left in (False, True):
                want = f(c, x) if left else f(x, c)
                cmp = f"{c}{sign}{e % b}" if left else f"{e % b}{sign}{c}"
                body.append(f"if ({cmp}) {'' if want else 'return 1'}; else {'return 1' if want else ''};")
        o.fun(f"Small_Cmp_{t}_{w}_{k}_{name(old)}_{c}", *body, "return 0;")
    # An F64 sum with a part that is worked out at compile time, assigned and as an argument
    o.text.append("I64 BiArgI(I64 x)\n{\n  return x;\n}\nI64 BiArgF(F64 x)\n{\n  return x*8;\n}\n")
    left = (("5-f", 5 - 1.5), ("f-5", 1.5 - 5), ("5+f", 6.5), ("f+5", 6.5), ("5*f", 7.5), ("f*5", 7.5), ("f", 1.5))
    right = (("3-3", 0), ("3+3", 6), ("2-3", -1), ("3==3", 1), ("k", 2), ("k-k", 0))
    for (n, (l, x)), (m, (r, y)), (op, sign, f) in product(enumerate(left), enumerate(right), (
            ("Add", "+", lambda a, b: a + b), ("Sub", "-", lambda a, b: a - b), ("Mul", "*", lambda a, b: a * b))):
        want = f(x, y)
        e = f"({l}){sign}({r})"
        o.fun(f"Small_Sum_{n}_{op}_{m}", "F64 noreg f=1.5,noreg h;", "I64 noreg k=2,noreg i;", f"h={e};", f"if (ToI64(h*8)!={int(want * 8)}) return 1;",
              f"i={e};", f"if (i!={int(want)}) return 2;", f"if (BiArgF({e})!={int(want * 8)}) return 3;",
              f"if (BiArgI({e})!={int(want)}) return 4;", f"f={e};", f"if (ToI64(f*8)!={int(want * 8)}) return 5;", "return 0;")
    classes(o)
    for t in INTS:
        for (where, decl, b, at), (op, sign, fun), (k, c), old in product(places(t, False), (
                ("Add", "+=", lambda x, m: x + m), ("Sub", "-=", lambda x, m: x - m), ("Or", "|=", lambda x, m: x | m),
                ("And", "&=", lambda x, m: x & m), ("Xor", "^=", lambda x, m: x ^ m)), (("C", 1), ("C", 300), ("V", 1), ("V", 0x1234)), (6, -1)):
            x = fit(t, old)
            o.fun(f"Small_Lock_{t}_{where}_{op}_{k}{c}_{name(old)}", f"I64 m={c};", *guarded(t, decl, b, at, x, f"lock {b}{sign}{c if k == 'C' else 'm'};"),
                  f"if ({b}!={lit(fit(t, fun(x, c)))}) return 2;", "return m-m;")
    return o.done()


def reg():
    o = Out("BitsReg.HC")
    for t, auto, (op, sign, fun), bit, old in product(("I64", "U64"), ("reg ", ""), (
            ("Or", "|=", lambda x, m: x | m), ("AndNot", "&=~", lambda x, m: x & ~m), ("Xor", "^=", lambda x, m: x ^ m)),
            (0, 6, 7, 8, 16, 30, 31, 32, 33, 62, 63), (-1, 0x123456789ABCDEF0, -2**63)):
        new = fun(old, 1 << bit)
        use = [] if auto else ["for (i=0;i<2;i++) n+=x&1;"]  # often enough used to get a register
        o.fun(f"Reg_{t}_{'Named' if auto else 'Own'}_{op}_{bit}_{name(old)[:3]}", f"{t} {auto}x={lit(old)};", "I64 i,n=0;", *use,
              f"x{sign}{lit(1 << bit)};", *use, f"if (x!={lit(new)}) return 2;", "return 0;")
    return o.done()


def ref():
    o = Out("BitsRef.HC")
    o.text.append("class CBiF\n{\n  I64 pad;\n  F64 v;\n  I64 after;\n};\nF64 bi_g,bi_h,bi_a[8];\nI64 BiInt(I64 x)\n{\n  return x;\n}\nF64 BiF64(F64 x)\n{\n  return x;\n}\n")
    ops = {"Add": ("+=", 4.0), "Sub": ("-=", -1.0), "Mul": ("*=", 3.75), "Div": ("/=", 0.6), "Mod": ("%=", 1.5)}
    spots = {"Star": "*p", "Member": "s->v", "Index": "a[j]", "At": "a[2]", "Global": "bi_g", "GlobalIdx": "bi_a[j]", "Local": "f"}
    for (on, (sign, res)), (pn, b), (cn, c) in product(ops.items(), spots.items(), (("Const", "2.5"), ("Var", "x"), ("Call", "BiF64(x)"), ("Int", "k"), ("IntReg", "kr"), ("IntConst", "2"))):
        if on == "Div":
            c, res = {"Const": "0.5", "Var": "h", "Call": "BiF64(h)", "Int": "k", "IntReg": "kr", "IntConst": "2"}[cn], .75 if cn[:3] == "Int" else 3.0
        elif cn[:3] == "Int":
            res = {"Add": 3.5, "Sub": -.5, "Mul": 3.0, "Mod": 1.5}[on]
        decl = ["CBiF st,*s=&st;", "I64 noreg k=2,reg kr=2;", "F64 a[8],f=0,y=0,x=2.5,h=0.5,t,*p=&t;", "I64 i=0,j=2;", "st.pad=st.after=77;", f"{b}=1.5;"]
        e = f"({b}{sign}{c})"
        q = lambda v: str(int(v * 1024))  # noqa: E731
        kept = [f"if (ToI64({b}*1024)!={q(res)}) return 2;", "if (st.pad!=77||st.after!=77) return 3;", "return 0;"]
        for how, body in {"F64": [f"y={e};", f"if (ToI64(y*1024)!={q(res)}) return 1;"], "I64": [f"i={e};", f"if (i!={int(res)}) return 1;"],
                          "Times": [f"y={e}*2;", f"if (ToI64(y*1024)!={q(res * 2)}) return 1;"],
                          "Sum": [f"y=x+{e};", f"if (ToI64(y*1024)!={q(res + 2.5)}) return 1;"],
                          "If": [f"if ({e}>({res + .25})) return 1;"], "Global": [f"bi_h={e};", f"if (ToI64(bi_h*1024)!={q(res)}) return 1;"],
                          "Arg": [f"if (ToI64(BiF64({e})*1024)!={q(res)}) return 1;"], "ArgI64": [f"if (BiInt({e})!={int(res)}) return 1;"],
                          "Alone": [f"{b}{sign}{c};"]}.items():
            o.fun(f"Ref_{on}_{pn}_{cn}_{how}", *decl, *body, *kept)
    return o.done()


def inc():
    o = Out("BitsInc.HC")
    o.text.append("F64 bi_g,bi_h,bi_a[8];\nI64 BiInt(I64 x)\n{\n  return x;\n}\nF64 BiF64(F64 x)\n{\n  return x;\n}\n")
    forms = {"PostInc": ("%s++", 2, 3), "PostDec": ("%s--", 2, 1), "PreInc": ("++%s", 3, 3), "PreDec": ("--%s", 1, 1)}
    spots = {"Local": "f", "NoReg": "n", "Star": "(*p)", "Index": "a[j]", "Global": "bi_g", "GlobalIdx": "bi_a[j]"}
    for (fn, (e, res, new)), (pn, b) in product(forms.items(), spots.items()):
        x = "(" + e % b + ")"
        decl = ["F64 f=0,y=0,t,*p=&t,a[8];", "F64 noreg n;", "I64 i=0,j=2,sp;", f"{b}=2;", "sp=GetRSP;"]
        end = ["if (sp!=GetRSP) return 3;", f"if (ToI64({b}*1024)!={new * 1024}) return 2;", "return 0;"]
        for how, body in {"F64": [f"y={x};", f"if (ToI64(y*1024)!={res * 1024}) return 1;"], "I64": [f"i={x};", f"if (i!={res}) return 1;"],
                          "Times": [f"y={x}*10;", f"if (ToI64(y)!={res * 10}) return 1;"], "From": [f"y=10-{x};", f"if (ToI64(y)!={10 - res}) return 1;"],
                          "AddEqu": ["y=1;", f"y+={x};", f"if (ToI64(y)!={res + 1}) return 1;"], "If": [f"if ({x}>{res}.5) return 1;", f"if ({b}<{new}-0.5) return 2;"],
                          "IfLess": [f"if ({x}<{res}-0.5) return 1;"], "Sqr": [f"y=Sqr({x});", f"if (ToI64(y)!={res * res}) return 1;"],
                          "ArgF64": [f"if (ToI64(BiF64({x}))!={res}) return 1;"], "Global": [f"bi_h={x};", f"if (ToI64(bi_h)!={res}) return 1;"],
                          "Arg": [f"if (BiInt({x})!={res}) return 1;"],
                          "Alone": [f"{e % b};"]}.items():
            o.fun(f"Inc_{fn}_{pn}_{how}", *decl, *body, *end)
    return o.done()


ONE = [(f"B{n}", 1 << n) for n in (0, 6, 7, 8, 15, 16, 31, 32, 40, 63)]
MANY = [(f"{k}{n}", m) for k in "CV" for n, m in (("High8", ~0xFF), ("High16", ~0xFFFF), ("High32", 0xFF00000000), ("Mix", 0x10100), ("Low", 0x81), ("All", -1))] + \
       [(f"V{n}", 1 << n) for n in (0, 7, 8, 16, 31, 32, 63)]
FILES = {"BitsSet": bits_set, "BitsTest": lambda: bits_test(ONE, "BitsTest.HC", "Test", (0, 1, -1), ("Mem", "PtrReg", "Star", "NoReg", "Reg")), "BitsShift0": shift0, "BitsMod": mod, "BitsConv": conv,
         "BitsJoin": join, "BitsMask": lambda: bits_test(MANY, "BitsMask.HC", "Mask", (0, 1, -1), ("Mem", "PtrReg", "NoReg", "Reg")), "BitsWide": wide, "BitsSmall": small, "BitsReg": reg,
         "BitsRef": ref, "BitsInc": inc}

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for f, make in FILES.items():
        text = make()
        (out / f"{f}.HC").write_text(text)
        print(out / f"{f}.HC", text.count('  AgR("'), "tests")
