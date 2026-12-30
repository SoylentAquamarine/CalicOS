#!/usr/bin/env python3
"""Make Big.HC: one very large Calico C function shaped like sqlite3VdbeExec.

docs/SQLITE-CALICO-C.md step 5. The function is a loop over instructions with one large
switch, many locals and many gotos. This script also runs the same function itself (on a
tree of the same statements) and so knows the right answer.

    big.py LINES OUTDIR [NAME [aot]]

writes OUTDIR/NAME.HC (default NAME: Big<LINES>), NAME.BIN (the instructions the function
runs) and prints one line: name, lines, cases, locals, gotos, expected result.
Full size is 9000 lines: 200 cases, 300 locals, 400 gotos; other sizes scale with LINES.
"""
import random, struct, sys

M = 0xFFFFFFFF


class Goto(Exception):
    def __init__(self, label):
        self.label = label


class Jump(Exception):
    """break or continue of the inner for loop"""
    def __init__(self, kind):
        self.kind = kind


class Gen:
    def __init__(self, lines, seed=1):
        self.r = random.Random(seed)
        self.ncase = max(2, round(200 * lines / 9000))
        self.nlocal = max(20, round(300 * lines / 9000))
        self.ngoto = max(4, round(400 * lines / 9000))
        self.lines = lines
        # A few locals have their address taken: I32, never in a register (as in the plan).
        self.niv = max(4, self.nlocal // 30)
        # The loop's own locals: pOp, pIn1, pOut, h, i, j, nStep
        self.nv = self.nlocal - self.niv - 7
        self.nlabel = 0
        self.gotos = 0

    def label(self):
        self.nlabel += 1
        return 'L%d' % self.nlabel

    def v(self):
        return self.r.randrange(self.nv)

    # A statement is (kind, args...). emit() writes it, run() does it; keep them side by side.
    def simple(self):
        r = self.r
        k = r.randrange(8)
        if k == 0:
            return ('add', self.v(), self.v(), self.v())
        if k == 1:
            return ('mul', self.v(), self.v(), r.randrange(3, 0xFFFFF))
        if k == 2:
            return ('xor', self.v(), self.v(), self.v(), r.randrange(1, 31))
        if k == 3:
            return ('rot', self.v(), self.v(), r.randrange(1, 31))
        if k == 4:
            return ('mput', self.v())
        if k == 5:
            return ('mget', self.v(), self.v())
        if k == 6:
            return ('call', self.v(), self.v(), self.v())
        return ('bump', r.randrange(self.niv), self.v())

    def cond(self):
        r = self.r
        k = r.randrange(4)
        if k == 0:
            return ('lt', self.v(), self.v())
        if k == 1:
            return ('bit', self.v(), 1 << r.randrange(12))
        if k == 2:
            return ('flag', 1 << r.randrange(8))
        return ('mod', self.v(), r.randrange(2, 9))

    def block(self, n):
        return [self.simple() for _ in range(n)]

    def case_body(self, budget, ngoto):
        r = self.r
        body = [('pin',)]
        used = 3  # case, pin, break
        # The case's gotos: a skip forward, a way out to shared code, sometimes a loop back.
        extra = []
        for g in range(ngoto):
            k = r.choice(['skip', 'shared', 'skip', 'shared', 'back'])
            self.gotos += 1
            if k == 'skip':
                lb = self.label()
                extra.append([('ifgoto', self.cond(), lb)] + self.block(3) + [('label', lb)])
                used += 5
            elif k == 'shared':
                extra.append([('ifgoto', self.cond(), r.choice(
                    ['jump_to_p2', 'next_op', 'too_big', 'no_mem', 'check_step']))])
                used += 1
            else:
                lb, c = self.label(), self.v()
                extra.append([('set', c, 0), ('label', lb)] + self.block(2) +
                             [('again', c, r.randrange(2, 4), lb)])
                used += 5
        pieces = []
        while used < budget:
            k = r.randrange(12)
            if k == 0 and budget - used >= 7:
                pieces.append([('if', self.cond(), self.block(2), self.block(2))])
                used += 7
            elif k == 1 and budget - used >= 6:
                inner = [('brk', 'continue', r.randrange(0, 3)), self.simple(),
                         ('brk', 'break', r.randrange(2, 5)), self.simple()]
                pieces.append([('for', r.randrange(3, 7), inner)])
                used += 6
            elif k == 2 and budget - used >= 9:
                pieces.append([('switch', self.v(), [self.simple() for _ in range(3)],
                                self.simple())])
                used += 9
            else:
                pieces.append([self.simple()])
                used += 1
        pieces += extra
        r.shuffle(pieces)
        for p in pieces:
            body += p
        return body

    def make(self):
        head = 60 + self.nlocal // 6  # lines outside the cases
        per = max(8, (self.lines - head) // self.ncase - 6)
        gotos = [self.ngoto // self.ncase] * self.ncase
        for i in self.r.sample(range(self.ncase), self.ngoto % self.ncase):
            gotos[i] += 1
        self.cases = [self.case_body(per, gotos[i]) for i in range(self.ncase)]
        # The program: every case several times. A jump goes forward only, so it ends.
        ops = list(range(self.ncase)) * 4
        self.r.shuffle(ops)
        n = len(ops)
        self.prog = []
        for i, op in enumerate(ops):
            self.prog.append((op, self.r.randrange(256), min(n, i + self.r.randrange(1, 9))))
        self.prog.append((self.ncase, 0, 0))  # halt
        return self

    # --- emitting ---
    def c_cond(self, c):
        if c[0] == 'lt':
            return 'v%d<v%d' % (c[1], c[2])
        if c[0] == 'bit':
            return '(v%d&0x%X)!=0' % (c[1], c[2])
        if c[0] == 'flag':
            return '(pIn1->flags&0x%X)!=0' % c[1]
        return 'v%d%%%d==0' % (c[1], c[2])

    def emit(self, out, stmts, ind):
        t = '  ' * ind
        for s in stmts:
            k = s[0]
            if k == 'add':
                out.append(t + 'v%d=(v%d+v%d)&0xFFFFFFFF;' % s[1:])
            elif k == 'mul':
                out.append(t + 'v%d=((v%d*%d)+1)&0xFFFFFFFF;' % s[1:])
            elif k == 'xor':
                out.append(t + 'v%d=v%d^(v%d>>%d);' % s[1:])
            elif k == 'rot':
                out.append(t + 'v%d=((v%d<<%d)&0xFFFFFFFF)|(v%d>>%d);'
                           % (s[1], s[2], s[3], s[2], 32 - s[3]))
            elif k == 'mput':
                out.append(t + 'pIn1->i=(pIn1->i+v%d)&0xFFFFFFFF;' % s[1])
            elif k == 'mget':
                out.append(t + 'v%d=(pIn1->i^v%d)&0xFFFFFFFF;' % s[1:])
            elif k == 'call':
                out.append(t + 'v%d=BigMix(v%d,v%d);' % s[1:])
            elif k == 'bump':
                out.append(t + 'BigBump(&iv%d,v%d);' % s[1:])
            elif k == 'pin':
                out.append(t + 'pIn1=&big_mem[pOp->p1];')
                out.append(t + 'pIn1->flags=(pIn1->flags+pOp->p1)&0xFF;')
            elif k == 'set':
                out.append(t + 'v%d=%d;' % s[1:])
            elif k == 'label':
                out.append('%s:' % s[1])
            elif k == 'ifgoto':
                out.append(t + 'if (%s) goto %s;' % (self.c_cond(s[1]), s[2]))
            elif k == 'again':
                out.append(t + 'if (++v%d<%d) goto %s;' % s[1:])
            elif k == 'if':
                out.append(t + 'if (%s) {' % self.c_cond(s[1]))
                self.emit(out, s[2], ind + 1)
                out.append(t + '} else {')
                self.emit(out, s[3], ind + 1)
                out.append(t + '}')
            elif k == 'for':
                out.append(t + 'for (i=0;i<%d;i++) {' % s[1])
                self.emit(out, s[2], ind + 1)
                out.append(t + '}')
            elif k == 'brk':
                out.append(t + 'if (i==%d) %s;' % (s[2], s[1]))
            elif k == 'switch':
                out.append(t + 'switch (v%d&3) {' % s[1])
                for n, x in enumerate(s[2]):
                    out.append(t + '  case %d:' % n)
                    self.emit(out, [x], ind + 2)
                    out.append(t + '    break;')
                out.append(t + '  default:')
                self.emit(out, [s[3]], ind + 2)
                out.append(t + '}')

    def source(self, name, aot=False):
        o = []
        o.append('//Made by tools/tests/sqlite/big.py %d. Do not edit, do not commit.' % self.lines)
        if aot:  # Cmp knows nothing, not even I32: it needs the kernel's headers, as Compiler.PRJ
            o.append('#include "/System/Kernel/KernelA.HH"')
            o.append('#include "/System/Compiler/CompilerA.HH"')
            o.append('#exe {Option(OPTf_EXTERNS_TO_IMPORTS,ON);};')
            o.append('#include "/System/Kernel/KernelB.HH"')
            o.append('#include "/System/Kernel/KernelC.HH"')
            o.append('#exe {Option(OPTf_EXTERNS_TO_IMPORTS,OFF);};')
        o.append('class CBigOp { I32 op,p1,p2; };')
        o.append('class CBigMem { I64 i; U32 flags; U16 n; U8 enc,pad; };')
        o.append('CBigMem big_mem[256];')
        o.append('')
        o.append('I64 BigMix(I64 a,I64 b)')
        o.append('{')
        o.append('  return ((a*31)+(b^(a>>7)))&0xFFFFFFFF;')
        o.append('}')
        o.append('')
        o.append('U0 BigBump(I32 *p,I64 x)')
        o.append('{')
        o.append('  *p=(*p+x)&0x7FFFFFFF;')
        o.append('}')
        o.append('')
        o.append('I64 %s(CBigOp *aOp)' % name)
        o.append('{')
        o.append('  CBigOp *pOp;')
        o.append('  CBigMem *pIn1,*pOut;')
        o.append('  I64 h=0,i,j,nStep=0;')
        for n in range(self.nv):
            o.append('  I64 v%d=%d;' % (n, (n * 2654435761 + 7) & M))
        for n in range(self.niv):
            o.append('  I32 iv%d=%d;' % (n, n + 1))
        o.append('  MemSet(big_mem,0,sizeof(CBigMem)*256);')
        o.append('  pOp=aOp;')
        o.append('op_top:')
        o.append('  switch (pOp->op) {')
        for n, body in enumerate(self.cases):
            o.append('    case %d: {' % n)
            self.emit(o, body, 3)
            o.append('      } break;')
        o.append('    default:')
        o.append('      goto halt;')
        o.append('  }')
        o.append('next_op:')
        o.append('  pOp++;')
        o.append('  goto op_top;')
        o.append('jump_to_p2:')
        o.append('  pOp=&aOp[pOp->p2];')
        o.append('  goto op_top;')
        o.append('too_big:')
        o.append('  h+=3;')
        o.append('  goto next_op;')
        o.append('no_mem:')
        o.append('  h+=5;')
        o.append('  goto next_op;')
        o.append('check_step:')
        o.append('  nStep++;')
        o.append('  goto next_op;')
        o.append('halt:')
        o.append('  h=(h*131)+nStep;')
        for n in range(self.nv):
            o.append('  h=((h*131)+v%d)&0xFFFFFFFFFFFF;' % n)
        for n in range(self.niv):
            o.append('  h=((h*131)+iv%d)&0xFFFFFFFFFFFF;' % n)
        o.append('  for (j=0;j<256;j++) {')
        o.append('    pOut=&big_mem[j];')
        o.append('    h=((h*131)+pOut->i+pOut->flags)&0xFFFFFFFFFFFF;')
        o.append('  }')
        o.append('  return h;')
        o.append('}')
        return '\n'.join(o) + '\n'

    # --- running ---
    def test(self, c):
        v = self.V
        if c[0] == 'lt':
            return v[c[1]] < v[c[2]]
        if c[0] == 'bit':
            return v[c[1]] & c[2] != 0
        if c[0] == 'flag':
            return self.mem[self.p1][1] & c[1] != 0
        return v[c[1]] % c[2] == 0

    def run(self, stmts):
        v, iv = self.V, self.IV
        n = 0
        while n < len(stmts):
            s = stmts[n]
            n += 1
            k = s[0]
            try:
                if k == 'add':
                    v[s[1]] = (v[s[2]] + v[s[3]]) & M
                elif k == 'mul':
                    v[s[1]] = (v[s[2]] * s[3] + 1) & M
                elif k == 'xor':
                    v[s[1]] = v[s[2]] ^ (v[s[3]] >> s[4])
                elif k == 'rot':
                    v[s[1]] = ((v[s[2]] << s[3]) & M) | (v[s[2]] >> (32 - s[3]))
                elif k == 'mput':
                    self.mem[self.p1][0] = (self.mem[self.p1][0] + v[s[1]]) & M
                elif k == 'mget':
                    v[s[1]] = (self.mem[self.p1][0] ^ v[s[2]]) & M
                elif k == 'call':
                    a, b = v[s[2]], v[s[3]]
                    v[s[1]] = (a * 31 + (b ^ (a >> 7))) & M
                elif k == 'bump':
                    iv[s[1]] = (iv[s[1]] + v[s[2]]) & 0x7FFFFFFF
                elif k == 'pin':
                    m = self.mem[self.p1]
                    m[1] = (m[1] + self.p1) & 0xFF
                elif k == 'set':
                    v[s[1]] = s[2]
                elif k == 'label':
                    pass
                elif k == 'ifgoto':
                    if self.test(s[1]):
                        raise Goto(s[2])
                elif k == 'again':
                    v[s[1]] += 1
                    if v[s[1]] < s[2]:
                        raise Goto(s[3])
                elif k == 'if':
                    self.run(s[2] if self.test(s[1]) else s[3])
                elif k == 'for':
                    for self.i in range(s[1]):
                        try:
                            self.run(s[2])
                        except Jump as j:
                            if j.kind == 'break':
                                break
                elif k == 'brk':
                    if self.i == s[2]:
                        raise Jump(s[1])
                elif k == 'switch':
                    c = v[s[1]] & 3
                    self.run([s[2][c] if c < 3 else s[3]])
            except Goto as g:
                # A label in this list: go there. Else it belongs to an outer one.
                for m, t in enumerate(stmts):
                    if t == ('label', g.label):
                        n = m
                        break
                else:
                    raise

    def expect(self):
        self.V = [(n * 2654435761 + 7) & M for n in range(self.nv)]
        self.IV = [n + 1 for n in range(self.niv)]
        self.mem = [[0, 0] for _ in range(256)]
        h = nstep = pc = 0
        self.ran = 0
        while True:
            op, self.p1, p2 = self.prog[pc]
            if op == self.ncase:
                break
            self.ran += 1
            try:
                self.run(self.cases[op])
                pc += 1
            except Goto as g:
                pc = p2 if g.label == 'jump_to_p2' else pc + 1
                h += {'too_big': 3, 'no_mem': 5}.get(g.label, 0)
                nstep += g.label == 'check_step'
        h = h * 131 + nstep
        for x in self.V + self.IV:
            h = (h * 131 + x) & 0xFFFFFFFFFFFF
        for i, flags in self.mem:
            h = (h * 131 + i + flags) & 0xFFFFFFFFFFFF
        return h


def main():
    lines, out = int(sys.argv[1]), sys.argv[2]
    name = sys.argv[3] if len(sys.argv) > 3 else 'Big%d' % lines
    g = Gen(lines).make()
    want = g.expect()
    src = g.source(name, 'aot' in sys.argv[4:])
    with open('%s/%s.HC' % (out, name), 'w') as f:
        f.write(src)
    with open('%s/%s.BIN' % (out, name), 'wb') as f:
        for op in g.prog:
            f.write(struct.pack('<iii', *op))
    print(name, src.count('\n'), g.ncase, g.nlocal, g.gotos, want, g.ran)


if __name__ == '__main__':
    main()
