#!/usr/bin/env python3
"""Make the two files Probe.HC needs that are easier to make than to write (probe.sh).

    probe.py OUTDIR

Fpu.HC: additions, multiplications and divisions whose result with the x87's 64-bit mantissa,
rounded again to a double, differs from the true double result; with the answers. The host's
Python floats are IEEE doubles, so they are the yardstick.
ProbeBig.HC: a table of 2566 numbers, the size of the parser's largest.
"""
import random, struct, sys
from fractions import Fraction


def bits(x):
    return struct.unpack('<Q', struct.pack('<d', x))[0]


def round_to(q, mant):
    """q>0 rounded to a mantissa of mant bits, ties to even"""
    e = q.numerator.bit_length() - q.denominator.bit_length() - mant
    while q / Fraction(2) ** e >= 2 ** mant:
        e += 1
    while q / Fraction(2) ** e < 2 ** (mant - 1):
        e -= 1
    return round(q / Fraction(2) ** e) * Fraction(2) ** e


def pairs(op, f, want, r):
    out = []
    while len(out) < want:
        a, b = 1 + r.random(), (1 + r.random()) * 2.0 ** -r.randrange(0, 16)
        exact = f(Fraction(a), Fraction(b))
        double = round_to(exact, 53)
        assert float(double) == f(a, b)
        if round_to(round_to(exact, 64), 53) != double:
            out.append((op, a, b, f(a, b)))
    return out


LITERALS = ['0.1', '0.5', '1.0', '10.0', '100.0', '1.0e10', '1.0e100', '1.0e-100', '1.0e308',
            '4294967296.0', '1000000000000000000.0', '9223372036854774784.0',
            '9223372036854775807.0', '9223372036854775808.0', '18446744073709551615.0',
            '1.0e+15', '1.7976931348623157e+308', '2.2250738585072014e-308', '3.14159265358979323846',
            '86400000.0', '5.0e-1', '1.0e-10',
            # every literal of the first version that isn't in the list above (refcheck.py)
            '0.0', '0.001', '0.999', '1.2897e+11', '1000.0', '122.1', '134217728.0', '14713.0',
            '1524.5', '176546.0', '18446744073709551616.0', '210866760000000.0', '2592000.0',
            '30.6001', '31536000.0', '32044.75', '3600.0', '365.25', '36524.25', '4.6427e+14',
            '4503599627370496.0', '464269060800000.0', '5373484.5', '5373485.0', '59.999',
            '6.0', '60.0', '7.7379e+12', '86400.0']


def main():
    out = sys.argv[1]
    r = random.Random(3)
    cases = (pairs(0, lambda a, b: a + b, 8, r) + pairs(1, lambda a, b: a * b, 8, r) +
             pairs(2, lambda a, b: a / b, 8, r))
    with open(out + '/Fpu.HC', 'w') as f:
        f.write('//Made by probe.py. Operands and true double results, as bits.\n')
        f.write('#define PR_FPU_N %d\n' % len(cases))
        f.write('I64 pr_fpu[PR_FPU_N*4]={\n')
        f.write(',\n'.join('%d,0x%016X,0x%016X,0x%016X' % (op, bits(a), bits(b), bits(c))
                           for op, a, b, c in cases))
        f.write('\n};\n')
        f.write(FPU)
        # Literals as they stand in sqlite3.c's number code, against the host's bits.
        f.write('\nI64 PrLitBad()\n{\n  I64 n=0;\n  F64 f;\n  I64 *p=&f;\n')
        for lit in LITERALS:
            f.write('  f=%s;\n  if (*p!=0x%016X) {\n    n++;\n'
                    '    CatPrint(pr_out,"     literal %s gives bits %%X\\n",*p);\n  }\n'
                    % (lit, bits(float(lit)), lit))
        f.write('  return n;\n}\n')
        f.write('F64 SqF(I64 bits)\n{//A constant given by its bits: right for any value.\n'
                '  F64 *p=&bits;\n  return *p;\n}\n')
        f.write('#define PR_F_2P63 0x%016X\n#define PR_F_93E17 0x%016X\n;;\n'
                % (bits(2.0 ** 63), bits(9.3e18)))
    table = [r.randrange(65536) for _ in range(2566)]
    with open(out + '/ProbeBig.HC', 'w') as f:
        f.write('//Made by probe.py.\n#define PT_BIG_N 2566\n#define PT_BIG_SUM %d\n' % sum(table))
        f.write('U16 pt_big[PT_BIG_N]={\n')
        for i in range(0, len(table), 12):
            f.write(','.join(map(str, table[i:i + 12])) + (',\n' if i + 12 < len(table) else '\n'))
        f.write('};\n;;\n')


FPU = r'''
U0 PrSetCW(U16 cw)
{//The x87 control word. 0x27F: round results to 53 bits, as SSE and most machines do.
  I64 noreg v=cw;
  FLDCW U16 &v[RBP]
}

U16 PrGetCW()
{
  I64 noreg v=0;
  FSTCW U16 &v[RBP]
  return v;
}

I64 PrFpuBad()
{//How many of the cases give a different last bit. The operands are read from memory, so
 //the compiler can't work the answer out beforehand.
  I64 i,n=0,*c=pr_fpu;
  F64 a,b,d;
  I64 *pa=&a,*pb=&b,*pd=&d;
  for (i=0;i<PR_FPU_N;i++,c+=4) {
    *pa=c[1];
    *pb=c[2];
    switch (c[0]) {
      case 0: d=a+b; break;
      case 1: d=a*b; break;
      case 2: d=a/b; break;
    }
    if (*pd!=c[3])
      n++;
  }
  return n;
}

I64 pr_b_on,pr_b_rounds,pr_b_bad,pr_b_first,pr_b_done;

U0 PrFpuOther(I64)
{//A task that leaves the word alone; it must not see ours.
  U16 first=PrGetCW;
  pr_b_first=first;
  while (pr_b_on) {
    if (PrGetCW!=first)
      pr_b_bad++;
    PrFpuBad;
    pr_b_rounds++;
    Yield;
  }
  pr_b_done=1;
}
'''

if __name__ == '__main__':
    main()
