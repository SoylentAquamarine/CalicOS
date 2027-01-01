#!/usr/bin/env python3
"""Tests of an assignment whose result is used: a=b=0; a=(s.v+=1); p[i]=(*q=3) (known problem 95).

    python3 -B tools/tests/codegen/assign.py OUTDIR
    LIMIT=200 bash tools/tests/codegen/lang.sh IMAGE COMPILER.BIN.Z OUTDIR/Assign*.HC

Writes two Calico C tests for lang.sh: every small type, every assigning operator, and the places a variable can be in.
  AssignMem.HC  the inner target is a member, a pointer's target or a global. The bytes behind it are watched: a result
                written back too wide shows there
  AssignMore.HC the result is the whole value, also what didn't fit (HolyC.DD: j1=i1=0x12345678); an index that is also
                the result, i=k^p[i]; globals of another size; parts of a variable; *p++=3
  AssignNoReg.HC AssignMore.HC without variables in registers
  AssignLoc.HC  the inner target is a variable of the function, in a register (R) or in memory (M); then other users of
                the result, wider outer targets, chains of three and F64
A name such as Ag_U8_Field_Add_RM: type, inner target, operator, where the outer target and the pointer are.
The result of a test is 0, or 1: wrong result, 2: wrong inner target, 3 and up: a byte behind it changed.
A compiler with the fault can damage the stack in AssignLoc.HC, so that it doesn't finish. That counts as failed.
"""
import sys
from itertools import product
from pathlib import Path

TYPES = {"Bool": "1", "U8": "0xD5", "I8": "-43", "U16": "0xD5A3", "I16": "-12345", "U32": "0xD5A31234",
         "I32": "-123456789", "I64": "-1234567890123456789", "U64": "0x7123456789ABCDEF"}
PLACES = {"R": "reg", "M": "noreg"}
# name, inner target before, expression, the result, inner target after
OPS = [("Zero", 1, "{b}=0", 0, 0), ("Call", 1, "{b}=AgZero", 0, 0), ("Add", 6, "{b}+=1", 7, 7),
       ("AddCall", 6, "{b}+=AgOne", 7, 7), ("Sub", 8, "{b}-=1", 7, 7), ("Mul", 3, "{b}*=2", 6, 6),
       ("MulCall", 3, "{b}*=AgOne", 3, 3), ("Div", 14, "{b}/=2", 7, 7), ("Div3", 21, "{b}/=3", 7, 7),
       ("Mod", 15, "{b}%=8", 7, 7), ("And", 15, "{b}&=7", 7, 7), ("Or", 6, "{b}|=1", 7, 7),
       ("Xor", 6, "{b}^=1", 7, 7), ("Shl", 3, "{b}<<=1", 6, 6), ("Shr", 14, "{b}>>=1", 7, 7),
       ("AndBit", 15, "{b}&=~4", 11, 11), ("OrBit", 6, "{b}|=8", 14, 14), ("XorBit", 6, "{b}^=8", 14, 14),
       ("PreInc", 6, "++{b}", 7, 7), ("PreDec", 8, "--{b}", 7, 7), ("PostInc", 6, "{b}++", 6, 7),
       ("PostDec", 8, "{b}--", 8, 7)]

HEAD = """//%s - made by tools/tests/codegen/assign.py. Run by lang.sh: one line a fault, then PASS or FAILED.

U8 *ag_out=MAlloc(0x10000);
*ag_out=0;
I64 ag_fails=0,ag_checks=0;

U0 AgR(U8 *name,I64 got)
{
  ag_checks++;
  if (got) {
    ag_fails++;
    if (ag_fails<=400)
      CatPrint(ag_out,"FAIL %%s: %%d\\n",name,got);
  }
}

U0 AgSave()
{
  FileWrite("C:/Temp/Test.TXT",ag_out,StrLen(ag_out));
}

I64 AgZero()
{
  return 0;
}

I64 AgOne()
{
  return 1;
}

I64 AgSecond(I64 a,I64 b)
{
  return b-a+a;
}
"""


class Out:
    def __init__(self, name):
        self.text, self.tests = [HEAD % name], []

    def fun(self, name, *body):
        self.tests.append(name)
        self.text.append("I64 %s()\n{\n%s\n}\n" % (name, "\n".join("  " + line for line in body)))

    def done(self):
        calls = []
        for n in range(0, len(self.tests), 32):
            calls.append("AgGroup%d;" % (n // 32))
            self.text.append("U0 AgGroup%d()\n{\n%s\n%s}\n" % (n // 32, "\n".join(
                '  AgR("%s",%s);' % (t, t) for t in self.tests[n:n + 32]), "" if n // 32 % 12 else "  AgSave;\n"))
        calls.append('CatPrint(ag_out,"%d checks, %d failed\\n",ag_checks,ag_fails);')
        calls.append('if (ag_fails)\n  CatPrint(ag_out,"FAILED\\n");\nelse\n  CatPrint(ag_out,"PASS\\n");')
        calls.append("AgSave;")
        return "\n".join(self.text + calls) + "\n"


def mem():
    o = Out("AssignMem.HC")
    for t, value in TYPES.items():
        o.text.append(f"{t} ag_global_{t}[9];\nclass CAg{t}\n{{\n  I64 pad;\n  {t} v;\n  U8 guard[8];\n}};\n")
        ops = OPS + [("Value", 0, "{b}=" + value, value, value)]
        if t not in ("Bool", "U8", "I8"):
            ops += [("OrHigh", 6, "{b}|=0x1000", 0x1006, 0x1006), ("XorHigh", 6, "{b}^=0x1000", 0x1006, 0x1006)]
        for (ar, outer), (op, old, expr, res, new) in product(PLACES.items(), ops):
            guard = ["for (i=0;i<8;i++)", "  if (s.guard[i]!=0xA5) return 3+i;"]
            fill = "for (i=0;i<8;i++) s.guard[i]=0xA5;"
            g = f"ag_global_{t}[0]"
            o.fun(f"Ag_{t}_Global_{op}_{ar}", f"{t} {outer} a=0;", "I64 i;", "for (i=1;i<9;i++)", f"  ag_global_{t}[i]=85;",
                  f"{g}={old};", "a=(" + expr.format(b=g) + ");", f"if ({g}!={new}) return 2;", "for (i=1;i<9;i++)",
                  f"  if (ag_global_{t}[i]!=85) return 2+i;", f"if (a!={res}) return 1;", "return 0;")
            o.fun(f"Ag_{t}_Member_{op}_{ar}", f"CAg{t} s;", f"{t} {outer} a=0;", "I64 i;", f"s.v={old};", fill,
                  "a=(" + expr.format(b="s.v") + ");", f"if (s.v!={new}) return 2;", *guard, f"if (a!={res}) return 1;",
                  "return 0;")
            for pr, place in PLACES.items():
                o.fun(f"Ag_{t}_Field_{op}_{ar}{pr}", f"CAg{t} s;", f"CAg{t} {place} *p=&s;", f"{t} {outer} a=0;", "I64 i;",
                      f"p->v={old};", fill, "a=(" + expr.format(b="p->v") + ");", f"if (s.v!={new}) return 2;", *guard,
                      f"if (a!={res}) return 1;", "return 0;")
                for kind, target, at in (("Ptr", "*p", 0), ("Offset", "p[3]", 3), ("Index", "p[j]", 3)):
                    if kind == "Ptr" and op.startswith("Post"):
                        target = "(*p)"
                    o.fun(f"Ag_{t}_{kind}_{op}_{ar}{pr}", f"{t} buf[16];", f"{t} {place} *p=buf;", f"{t} {outer} a=0;",
                          "I64 i;", *(["I64 reg j=3;"] if kind == "Index" else []), "for (i=0;i<16;i++) buf[i]=85;",
                          f"buf[{at}]={old};", "a=(" + expr.format(b=target) + ");", f"if (buf[{at}]!={new}) return 2;",
                          "for (i=0;i<16;i++)", f"  if (i!={at} && buf[i]!=85) return 3+i;", f"if (a!={res}) return 1;",
                          "return 0;")
    return o.done()


def loc():
    o = Out("AssignLoc.HC")
    two = list(product(PLACES.items(), repeat=2))
    for t, value in TYPES.items():
        for ((ar, outer), (br, inner)), (op, old, expr, res, new) in product(two, OPS + [
                ("Value", 0, "{b}=" + value, value, value)]):
            o.fun(f"Ag_{t}_Local_{op}_{ar}{br}", f"{t} {outer} a=0,{inner} b={old};", "a=(" + expr.format(b="b") + ");",
                  f"if (a!={res}) return 1;", f"if (b!={new}) return 2;", "return 0;")
        for br, inner in PLACES.items():
            decl = f"{t} {inner} b=1;"
            o.fun(f"Ag_{t}_If_{br}", decl, "if ((b=AgZero)) return 1;", "return b;")
            o.fun(f"Ag_{t}_IfSub_{br}", decl, "if ((b-=1)) return 1;", "return b;")
            o.fun(f"Ag_{t}_Ret_{br}", decl, "return b=0;")
            o.fun(f"Ag_{t}_RetSub_{br}", decl, "return b-=1;")
            o.fun(f"Ag_{t}_Right_{br}", decl, "return (123+(b=0))-123;")
            o.fun(f"Ag_{t}_RightSub_{br}", decl, "return (123+(b-=1))-123;")
            o.fun(f"Ag_{t}_Left_{br}", decl, "return ((b=0)+123)-123;")
            o.fun(f"Ag_{t}_Equal_{br}", decl, "if (AgOne+4==(b=5)) return 0;", "return 1;")
            o.fun(f"Ag_{t}_Arg_{br}", decl, "return AgSecond(5,b=0);")
            o.fun(f"Ag_{t}_Value_{br}", decl, f"return (AgOne+(b={value}))-1-({value});")
            o.fun(f"Ag_{t}_Subscript_{br}", decl, "I64 i,d[8];", "for (i=0;i<8;i++) d[i]=i;", "return d[b=3]-3;")
        for (ar, outer), (br, inner) in two:
            # A wider outer target gets the whole value, and only the value
            o.fun(f"Ag_{t}_WideZero_{ar}{br}", f"I64 {outer} a=-1;", f"{t} {inner} b=1;", "a=b=0;", "if (a) return 1;",
                  "if (b) return 2;", "return 0;")
            o.fun(f"Ag_{t}_WideValue_{ar}{br}", f"I64 {outer} a=0;", f"{t} {inner} b=0;", f"a=b={value};",
                  f"if (a!={value}) return 1;", f"if (b!={value}) return 2;", "return 0;")
            o.fun(f"Ag_{t}_IntoF64_{ar}{br}", f"F64 {outer} f=0;", f"{t} {inner} b=1;", "f=b=101;", "if (f!=101.0) return 1;",
                  "if (b!=101) return 2;", "f=(b-=1);", "if (f!=100.0) return 3;", "if (b!=100) return 4;", "return 0;")
            o.fun(f"Ag_{t}_FromF64_{ar}{br}", f"{t} {outer} a=1;", f"F64 {inner} f=1.0;", "a=f=101.5;", "if (a!=101) return 1;",
                  "if (f!=101.5) return 2;", "a=(f-=1.0);", "if (a!=100) return 3;", "if (f!=100.5) return 4;", "return 0;")
            o.fun(f"Ag_{t}_F64Sum_{ar}{br}", f"F64 {outer} f=0;", f"{t} {inner} b=1;", "f=2.5+(b=3);", "if (f!=5.5) return 1;",
                  "if (b!=3) return 2;", "return 0;")
            o.fun(f"Ag_{t}_Narrow_{ar}{br}", f"U8 {outer} a=1;", f"{t} {inner} b=1;", "a=b=101;", "if (a!=101) return 1;",
                  "if (b!=101) return 2;", "return 0;")
    for (ar, a), (br, b), (cr, c) in product(PLACES.items(), repeat=3):
        for t in TYPES:
            o.fun(f"Ag_{t}_Three_{ar}{br}{cr}", f"{t} {a} a=1,{b} b=1,{c} c=1;", "a=b=c=0;", "return a*100+b*10+c;")
    for (ar, outer), (br, inner) in two:
        for op, expr, res in (("Value", "b=2.5", "2.5"), ("Add", "b+=1.5", "2.5"), ("Mul", "b*=4.0", "4.0"),
                              ("Div", "b/=2.0", "0.5"), ("Sub", "b-=0.5", "0.5")):
            o.fun(f"Ag_F64_Local_{op}_{ar}{br}", f"F64 {outer} a=0,{inner} b=1.0;", f"a=({expr});", f"if (a!={res}) return 1;",
                  f"if (b!={res}) return 2;", "return 0;")
    for ar, outer in PLACES.items():
        for lock in "", "L":
            o.fun(f"Ag_{lock}Bits_{ar}", "I64 x=0,r=0;", f"Bool {outer} a=9;", f"a={lock}Bts(&x,3);", "if (a) return 1;",
                  "if (x!=8) return 2;", f"a={lock}Bts(&x,3);", "if (a!=1) return 3;", f"a={lock}Btr(&x,3);",
                  "if (a!=1) return 4;", "if (x) return 5;", f"a={lock}Btc(&x,40);", "if (a) return 6;",
                  "if (x!=1<<40) return 7;", "a=Bt(&x,40);", "if (a!=1) return 8;", "r=a;", "return r-1;")
    # As the system writes it: no place named, the compiler chooses
    o.fun("Ag_WinMgr", "Bool top,done;", "I64 i,n=0;", "top=done=FALSE;", "for (i=0;i<4 && !done;i++) {", "  n+=top;",
          "  if (i==2) done=TRUE;", "}", "return n*10+(i!=3);")
    return o.done()


def more(name, first=""):
    o = Out(name)
    o.text.append(first)
    big = {"U8": 0x1234, "I16": 0x12345678, "U32": 0x123456789A}
    for t in big:
        o.text.append(f"{t} ag_over_{t};\n")
    for (t, n), (ar, outer) in product(big.items(), PLACES.items()):
        bits = int(t[1:])
        for where, line, b in (("Mem", f"{t} noreg b=100;", "b"), ("Reg", f"{t} reg b=100;", "b"),
                               ("Global", f"ag_over_{t}=100;", f"ag_over_{t}"),
                               ("Pointer", f"{t} noreg c=100,reg *p=&c;", "*p"),
                               ("Index", f"{t} noreg c[4],reg *p=c;I64 reg i=2;c[2]=100;", "p[i]")):
            for op, expr, res in (("Set", "{b}=%d" % n, n), ("Value", "{b}=big", n), ("Mul", "{b}*=mul", 100 * 0x3000000),
                                  ("Shl", "{b}<<=shl", 100 << 30), ("Add", "{b}+=big", 100 + n), ("Or", "{b}|=big", 100 | n),
                                  ("Three", "{b}=x.u16[0]=big", n)):
                low = res & (1 << bits) - 1
                if t[0] == "I" and low >> (bits - 1):
                    low -= 1 << bits
                o.fun(f"Ag_{t}_Over_{where}_{op}_{ar}", "I64 noreg x=0;", f"I64 reg big={n},reg mul=0x3000000,reg shl=30,{outer} a=0;",
                      line, "a=(" + expr.format(b=b) + ");", f"if (a!={res}) return 1;",
                      *([] if where == "Reg" else [f"if ({b}!={low}) return 2;"]), "return 0;")
    top = {"U8": 255, "I16": 32767, "U32": 0xFFFFFFFF}
    for (t, n), (ar, outer) in product(top.items(), PLACES.items()):
        low = {"U8": 0, "I16": -32768, "U32": 0}[t]
        for where, line, b in (("Mem", f"{t} noreg b={n};", "b"), ("Global", f"ag_over_{t}={n};", f"ag_over_{t}"),
                               ("Pointer", f"{t} noreg c={n},reg *p=&c;", "*p"), ("Reg", f"{t} reg b={n};", "b"),
                               ("Index", f"{t} noreg c[4],reg *p=c;I64 reg i=2;c[2]={n};", "p[i]")):
            for op, expr, res in (("One", "+=1", n + 1), ("Small", "-=-1", n + 1), ("Or", "|=0x100000000", n | 1 << 32),
                                  ("Xor", "^=0x100000000", n ^ 1 << 32), ("Many", "+=0x10000001", n + 0x10000001)):
                left = res & (1 << int(t[1:])) - 1
                left = left - (1 << 16) if t == "I16" and left > 32767 else left
                o.fun(f"Ag_{t}_Top_{where}_{op}_{ar}", f"I64 {outer} a=0;", line, f"a=({b}{expr});", f"if (a!={res}) return 1;",
                      *([] if where == "Reg" else [f"if ({b}!={left}) return 2;"]), "return 0;")
    for t, (op, left), c in product(("U8", "I8", "U16", "I16", "U32", "I32"), (("+", 5), ("-", 5), ("|", 5), ("^", 5), ("&", 0x12345)),
                                    (1, 200, 1000, 40000, 100000, 0x7FFFFFFF, 0x80000000, 0x123456789)):
        if first or t[1:] == "8" and c > 255 or t[1:] == "16" and c > 65535:  # first: b is in memory, and has only its own size
            continue
        res = {"+": left + c, "-": left - c, "|": left | c, "^": left ^ c, "&": left & c}[op]
        name = {"+": "Add", "-": "Sub", "|": "Or", "^": "Xor", "&": "And"}[op]
        o.fun(f"Ag_{t}_Const_{name}_{c}", f"{t} reg b={left};", f"b{op}={c};", f"return b(I64)!={res};")
    for t, c in product(("U8", "I16", "U32"), () if first else (1, 100, 1000, 100000)):  # in memory: known problem 96
        o.fun(f"Ag_{t}_RegCompare_{c}", f"{t} reg b=1;", "I64 n=0;", f"if (b=={c}) n++;", f"if ({c}==b) n++;", f"if (b<{c}) n+=10;",
              f"if ({c}>b) n+=10;", f"return n!={2 if c == 1 else 20};")
    for t, sign, step in product(("U8", "I32", "I64"), "+-", (1,)):
        d = 1 if sign == "+" else -1
        o.fun(f"Ag_{t}_After_{'Inc' if d > 0 else 'Dec'}", f"{t} d[4],reg *p=d;", "I64 reg i=1;", "d[0]=d[2]=d[3]=77;", "d[1]=7;",
              f"i=p[i]{sign}{sign};", "if (i!=7) return 1;", f"if (d[1]!={7 + d}) return 2;", "return d[0]!=77 || d[2]!=77 || d[3]!=77;")
        o.fun(f"Ag_{t}_AfterDeref_{'Inc' if d > 0 else 'Dec'}", f"{t} d[4],*q[4],reg **p=q;", "I64 reg i=1;",
              "d[0]=5;", "d[1]=6;", "d[2]=8;", "q[0]=q[1]=q[2]=q[3]=&d[1];", f"i=*p[i]{sign}{sign};", "if (i!=6) return 1;",
              f"if (q[1]!=&d[{1 + d}]) return 2;", "return q[0]!=&d[1] || q[2]!=&d[1] || q[3]!=&d[1];")
        o.fun(f"Ag_{t}_AfterAssign_{'Inc' if d > 0 else 'Dec'}", f"{t} d[4],*q[4],reg **p=q;", "I64 reg i=1;",
              "d[0]=5;", "d[1]=6;", "d[2]=8;", "q[0]=q[1]=q[2]=q[3]=&d[1];", f"i=(*p[i]{sign}{sign}=3);", "if (i!=3) return 1;",
              f"if (q[1]!=&d[{1 + d}] || d[1]!=3) return 2;", "return q[0]!=&d[1] || q[2]!=&d[1] || q[3]!=&d[1];")
    for (pr, place), (ar, outer) in product(PLACES.items(), repeat=2):
        for how, left in (("", "*p"), ("Inc", "*p++"), ("Dec", "*p--")):
            o.fun(f"Ag_IntoItself{how}_{pr}{ar}", "I64 noreg x=0x1234;", f"U8 {place} *p=&x.u8[1];", f"I64 {outer} a=0;",
                  f"a=({left}=x);", "if (a!=0x1234) return 1;", "return x!=0x3434;")
    ops = (("Xor", "k^{x}", lambda x: 2 ^ x), ("Add", "k+{x}", lambda x: 2 + x), ("AddR", "{x}+k", lambda x: x + 2),
           ("Sub", "k-{x}", lambda x: 2 - x), ("SubR", "{x}-k", lambda x: x - 2), ("Mul", "k*{x}", lambda x: 2 * x),
           ("And", "k&{x}", lambda x: 2 & x), ("Or", "k|{x}", lambda x: 2 | x), ("Div", "k/{x}", lambda x: 2 // x),
           ("Mod", "k%{x}", lambda x: 2 % x), ("Shl", "k<<{x}", lambda x: 2 << x), ("DivR", "{x}/k", lambda x: x // 2),
           ("ModR", "{x}%k", lambda x: x % 2), ("ShlR", "{x}<<k", lambda x: x << 2))
    for t, (op, expr, fun), (how, x, value) in product(
            ("U8", "I32", "I64"), ops, (("Set", "(p[i]=3)", 3), ("Read", "p[i]", 7), ("Add", "(p[i]+=1)", 8), ("Own", "(p[i]=i+2)", 3))):
        for res in "ij":
            o.fun(f"Ag_{t}_Index_{op}_{how}_{res}", f"{t} d[4],reg *p=d;", "I64 reg i=1,reg j=5,reg k=2;", "d[0]=d[2]=d[3]=77;", "d[1]=7;",
                  f"{res}={expr.format(x=x)};", f"return {res}!={fun(value)};")
    o.text.append("I64 ag_wide;\n")
    for (t, n), (ar, outer) in product(big.items(), PLACES.items()):
        o.fun(f"Ag_{t}_GlobalToWide_{ar}", f"I64 {outer} a=-1;", f"a=ag_over_{t}=3;", f"if (ag_over_{t}!=3) return 2;", "return a!=3;")
    o.fun("Ag_GlobalToPart", "I64 noreg x=-1;", "x.u8[1]=ag_wide=3;", "if (ag_wide!=3) return 2;", "return x!=0xFFFFFFFFFFFF03FF;")
    o.fun("Ag_Parts", "I64 noreg x=-1,noreg y=-1;", "x.u8[1]=y.u16[0]=0;", "if (x!=0xFFFFFFFFFFFF00FF) return 1;",
          "return y!=0xFFFFFFFFFFFF0000;")
    o.fun("Ag_PartOfItself", "I64 noreg x=0x1234;", "I64 a;", "a=x.u8[1]=x.u16[0];", "if (a!=0x1234) return 1;", "return x!=0x3434;")
    o.fun("Ag_NextPointer", "U16 d[3],a;", "U16 reg *p=d;", "d[0]=d[1]=d[2]=9;", "a=(*p++=3);", "if (a!=3 || p!=d+1 || d[0]!=3) return 1;",
          "a=(*p--=5);", "if (a!=5 || p!=d || d[1]!=5) return 2;", "return d[2]!=9;")
    o.fun("Ag_ShiftMod", "I16 noreg b=-36;", "I64 reg a,reg k=2,reg m=5;", "a=(b>>=k);", "if (a!=-9 || b!=-9) return 1;", "a=(b%=m);",
          "return a!=-4 || b!=-4;")
    o.fun("Ag_BitsInSum", "I64 noreg x=8;", "I64 reg a;", "a=10+LBts(&x,3);", "if (a!=11 || x!=8) return 1;", "a=10+Bts(&x,4);",
          "return a!=10 || x!=24;")
    o.fun("Ag_ConstantLeft", "U8 noreg b=0;", "if (257==(b=1)) return 1;", "return b!=1;")
    return o.done()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, text in (("AssignMem.HC", mem()), ("AssignLoc.HC", loc()), ("AssignMore.HC", more("AssignMore.HC")),
                       ("AssignNoReg.HC", more("AssignNoReg.HC", "Option(OPTf_NO_REG_VAR,ON);;\n"))):
        (out / name).write_text(text)
        print(out / name, text.count("\nI64 Ag_"), "tests")
