#!/usr/bin/env python3
"""Step 10, test 1 and parts of 5 to 8: the operating system layer (os_calicos.HC) alone.

    os_layer.py [--seed N] [--ops N] [--drive c|sata|nvme|fat16] [--api] [--mutate NAME]

Without --api: N random reads, writes, truncates and size questions on two files, each with two
handles, the same done here on byte arrays. Every result is compared, and at the end the files are
copied out and compared byte for byte, their sizes included; then fsck.fat looks at the volume.

With --api: names, open flags, delete, access, the lock levels, read-only drives, a full disk,
100 opens, time, sleep and random numbers, against expected lines written here.

--mutate puts one deliberate mistake into the layer. The test must then FAIL.
"""
import argparse, os, random, re, shutil, subprocess, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import step10 as S                                                 # noqa: E402

MUTATIONS = {
    # name: (text in os_calicos.HC, what it becomes)
    'size-not-written': ('    n->size=end;\n    SqOsEntry(n);', '    n->size=end;'),
    'no-zero-fill-read': ('    MemSet(buf+got,0,amt-got);\n', ''),
    'no-zero-fill-gap': ('    SqOsZero(n,n->size,pos);\n', '    no_warn need;\n'),
    'tail-block-not-read': ('    SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);\n    if (wr) {\n      MemCpy(n->bounce,buf,len);',
                            '    if (!wr)\n      SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);\n    if (wr) {\n      MemCpy(n->bounce,buf,len);'),
    'lock-not-released': ('  if (n->reserved==me)\n    n->reserved=NULL;\n', ''),
    'two-writers': ('  if (n->reserved && n->reserved!=me || ', '  if ('),
    'node-leak': ('  Free(n->clus);\n  Free(n->full);\n', '  Free(n->full);\n'),
    'empty-file-exists': ('    return de.size>0;', '    return TRUE;'),
}


def mutate(out, name):
    path = os.path.join(out, 'os_calicos.HC')
    text = open(path).read()
    old, new = MUTATIONS[name]
    if text.count(old) != 1:
        sys.exit('mutation %s: the text is there %d times' % (name, text.count(old)))
    open(path, 'w').write(text.replace(old, new))


# ---------------------------------------------------------------- random operations

MAXSIZE = 3 << 20


def position(R, size):
    k = R.randrange(8)
    if k == 0:
        p = 0
    elif k == 1:
        p = size
    elif k == 2:
        p = size + R.choice((-4096, -513, -512, -511, -12, -1, 1, 12, 511, 512, 513, 5000, 70000))
    elif k in (3, 4):
        p = R.choice((512, 4096, 32768, 65536)) * R.randrange(0, 40) + R.choice((-2, -1, 0, 0, 1))
    else:
        p = R.randrange(0, max(size, 1) + 3000)
    return min(max(p, 0), MAXSIZE)


def length(R):
    k = R.randrange(20)
    if k == 0:
        return R.choice((0, 1))
    if k < 8:
        return R.choice((1, 4, 8, 12, 28, 100, 511, 512, 513, 1024, 4096, 4104))
    if k < 17:
        return R.randrange(1, 9000)
    if k < 19:
        return R.choice((32768, 65536, 65537))
    return R.randrange(20000, 300000)


def random_case(seed, ops, folder):
    """(script lines, expected lines, {name: bytes} at the end)."""
    R = random.Random(seed)
    names = [folder + '/Ra.db', folder + '/Rb.db-journal']
    data = [bytearray(), bytearray()]
    script, want = [], []

    def add(cmd, result):
        script.append(cmd)
        want.append(result)
    isopen = [False] * 4                                    # handle h is on file h//2

    def open_(h):
        flags = 0x106 if h < 2 else 0x806
        add('O %d %d %s' % (h, flags, names[h // 2]), '0 2')
        isopen[h] = True
    for h in range(4):
        open_(h)
    counts = dict(R=0, W=0, T=0, S=0, Y=0, C=0)
    for i in range(ops):
        h = R.randrange(4)
        if not isopen[h]:
            open_(h)
            continue
        f = data[h // 2]
        k = R.randrange(100)
        if k < 36:
            pos, n, s = position(R, len(f)), length(R), R.randrange(1, 100000)
            if len(f) > MAXSIZE:
                pos = R.randrange(0, 100000)
            add('W %d %d %d %d' % (h, pos, n, s), '0')
            counts['W'] += 1
            if n:
                if pos > len(f):
                    f.extend(bytes(pos - len(f)))
                f[pos:pos + n] = S.pattern(n, s)
        elif k < 70:
            pos, n = position(R, len(f)), length(R)
            got = bytes(f[pos:pos + n])
            rc = 0 if len(got) == n else 522
            add('R %d %d %d' % (h, pos, n), '%d %X' % (rc, S.fnv(got + bytes(n - len(got)))))
            counts['R'] += 1
        elif k < 79:
            size = R.choice((0, max(len(f) - 1, 0), R.randrange(0, len(f) + 1), len(f) + R.randrange(1, 9000),
                             4096 * R.randrange(0, 60), R.randrange(0, 2000)))
            add('T %d %d' % (h, size), '0')
            counts['T'] += 1
            if size < len(f):
                del f[size:]
            else:
                f.extend(bytes(size - len(f)))
        elif k < 93:
            add('S %d' % h, '0 %d' % len(f))
            counts['S'] += 1
        elif k < 96:
            add('Y %d' % h, '0')
            counts['Y'] += 1
        else:
            add('C %d' % h, '0')                            # sometimes both: then read anew
            counts['C'] += 1
            isopen[h] = False
            if R.randrange(2) and isopen[h ^ 1]:
                add('C %d' % (h ^ 1), '0')
                isopen[h ^ 1] = False
    for h in range(4):
        if isopen[h]:
            add('C %d' % h, '0')
    return script, want, {names[0]: bytes(data[0]), names[1]: bytes(data[1])}, counts


# ---------------------------------------------------------------- the rest of the interface

def api_case(extra):
    """(script, expected) — expected is a text, a regular expression or a function of the line."""
    script, want = [], []

    def add(cmd, result):
        script.append(cmd)
        want.append(result)
    d = 'C:/Temp'
    rw, ro = 0x106, 0x101                   # create|readwrite|main db; readonly|main db
    # names
    add('CD C:/Temp', '0')
    add('F rel.db', '0 C:/Temp/rel.db')
    add('F ./sub/../rel.db', '0 C:/Temp/rel.db')
    n29 = 'n' * 26 + '.db'
    add('F %s/%s' % (d, n29), '0 %s/%s' % (d, n29))
    add('F %s/x%s' % (d, n29), re.compile(r'^14\b'))
    for bad in ('a.Z', 'a.db.z', 'a!b', 'a*b', 'a?b', 'a;b', 'a:b'):
        add('F %s/%s' % (d, bad), re.compile(r'^14\b'))
    add('O 0 %d %s/x%s' % (rw, d, n29), '14')
    add('O 0 %d %s/%s' % (rw, d, n29), '0 2')
    add('C 0', '0')
    j37 = 'n' * 26 + '.db-journal'
    add('O 0 %d %s/%s' % (0x806, d, j37), '0 2')
    add('C 0', '0')
    add('O 0 %d %s/x%s' % (0x806, d, j37), '14')
    # capitals: FAT has one file for both
    add('O 0 %d %s/Case.db' % (rw, d), '0 2')
    add('W 0 0 100 1', '0')
    add('C 0', '0')
    add('F %s/CASE.DB' % d, '0 %s/Case.db' % d)
    add('F %s/case.db' % d, '0 %s/Case.db' % d)
    # open flags
    add('O 0 %d %s/none.db' % (0x102, d), '14')                  # no create
    add('A 0 %s/none.db' % d, '0 0')
    add('O 0 %d %s/Case.db' % (rw | 16, d), '14')                # exclusive, exists
    add('O 0 %d %s/adir' % (rw, d), re.compile(r'^(14|526)$'))
    add('O 0 %d %s/nodir/x.db' % (rw, d), '14')
    # access and delete
    add('O 0 %d %s/e.db' % (rw, d), '0 2')
    add('A 0 %s/e.db' % d, '0 0')                                 # empty: as if not there
    add('A 1 %s/e.db' % d, '0 1')
    add('A 2 %s/e.db' % d, '0 1')
    add('W 0 0 10 3', '0')
    add('A 0 %s/e.db' % d, '0 1')
    add('D %s/e.db' % d, '0')                                    # deleted while open
    add('A 0 %s/e.db' % d, '0 0')
    add('R 0 0 10', re.compile(r'^266 '))
    add('W 0 0 10 3', '778')
    add('S 0', '1802 0')
    add('O 1 %d %s/e.db' % (rw, d), '0 2')
    add('S 1', '0 0')
    add('C 0', '0')
    add('C 1', '0')
    add('D %s/e.db' % d, '0')
    add('D %s/e.db' % d, '5898')
    # an open with no name: a file that goes away when closed
    # locks: three handles on one file
    add('O 0 %d %s/l.db' % (rw, d), '0 2')
    add('O 1 %d %s/l.db' % (rw, d), '0 2')
    add('O 2 %d %s/l.db' % (rw, d), '0 2')
    add('N', '1')

    def free():
        for h in (1, 2, 0):
            add('U %d 0' % h, '0')
        add('K 0', '0 0')
    # held SHARED by 0: another may read and reserve, and not take it all
    add('L 0 1', '0')
    add('L 1 1', '0')
    add('K 2', '0 0')
    add('L 1 4', '5')                                            # leaves PENDING on 1
    add('L 2 1', '5')
    add('K 2', '0 1')
    add('U 1 0', '0')
    add('L 2 1', '0')
    free()
    # held RESERVED
    add('L 0 1', '0')
    add('L 0 2', '0')
    add('K 0', '0 1')
    add('L 1 1', '0')
    add('L 1 2', '5')
    add('L 1 4', '5')
    add('K 1', '0 1')
    add('L 2 1', '0')                                            # 1 left no PENDING behind
    free()
    # held PENDING: 2 reads, 0 wants everything
    add('L 2 1', '0')
    add('L 0 1', '0')
    add('L 0 2', '0')
    add('L 0 4', '5')
    add('L 1 1', '5')
    add('K 1', '0 1')
    add('U 2 0', '0')
    add('L 0 4', '0')
    # held EXCLUSIVE
    add('L 1 1', '5')
    add('L 2 1', '5')
    add('K 1', '0 1')
    add('U 0 1', '0')                                            # down to SHARED
    add('K 1', '0 0')
    add('L 1 1', '0')
    add('L 1 2', '0')
    add('L 0 2', '5')
    free()
    # a close gives the locks back
    add('L 0 1', '0')
    add('L 0 4', '0')
    add('C 0', '0')
    add('L 1 1', '0')
    add('L 1 4', '0')
    add('L 2 1', '5')
    add('C 1', '0')
    add('L 2 1', '0')
    add('C 2', '0')
    add('N', '0')
    # 100 opens and closes, with something done each time
    for i in range(100):
        add('O %d %d %s/many%d.db' % (i % 3, rw, d, i % 7), '0 2')
        add('W %d %d 700 %d' % (i % 3, i * 100, i + 1), '0')
        add('L %d 1' % (i % 3), '0')
        add('C %d' % (i % 3), '0')
    add('N', '0')
    # RedSea: the RAM drive B:, read only here
    add('MK B:/r.db 3000 7', '0')
    add('O 0 %d B:/r.db' % rw, '0 1')
    add('R 0 100 2000', '0 %X' % S.fnv(S.pattern(3000, 7)[100:2100]))
    add('R 0 2500 1000', '522 %X' % S.fnv(S.pattern(3000, 7)[2500:] + bytes(500)))
    add('R 0 0 3000', '0 %X' % S.fnv(S.pattern(3000, 7)))
    add('S 0', '0 3000')
    add('W 0 0 10 1', '8')
    add('T 0 0', '8')
    add('A 1 B:/r.db', '0 0')
    add('A 2 B:/r.db', '0 1')
    add('C 0', '0')
    add('D B:/r.db', '2570')
    add('O 0 %d B:/new.db' % rw, '14')
    # a full disk (drive E:, 8 MB FAT16)
    add('DRIVE E:', '2 2')
    add('O 0 %d E:/f.db' % rw, '0 2')
    add('W 0 0 1000000 5', '0')
    add('W 0 1000000 3000000 6', '0')
    add('W 0 4000000 3000000 7', '0')
    add('W 0 7000000 3000000 8', '13')                            # SQLITE_FULL
    add('S 0', '0 7000000')
    old = S.pattern(1000000, 5) + S.pattern(3000000, 6) + S.pattern(3000000, 7)
    add('R 0 0 4000000', '0 %X' % S.fnv(old[:4000000]))
    add('R 0 4000000 3000000', '0 %X' % S.fnv(old[4000000:]))
    add('T 0 20000000', '13')
    add('S 0', '0 7000000')
    add('W 0 100 50 9', '0')                                     # usable afterwards
    add('T 0 0', '0')
    add('W 0 0 3000000 6', '0')
    add('W 0 5000000 2000000 7', '0')                            # with a hole
    add('R 0 3000000 100', '0 %X' % S.fnv(bytes(100)))
    add('C 0', '0')
    add('D E:/f.db', '0')
    # the same drive made read only
    add('MK E:/ro.db 100 1', '0')
    add('LOCKDRV E:', '0')
    add('O 0 %d E:/ro.db' % rw, '0 1')
    add('R 0 0 100', '0 %X' % S.fnv(S.pattern(100, 1)))
    add('W 0 0 10 1', '8')
    add('C 0', '0')
    add('D E:/ro.db', '2570')
    add('O 0 %d E:/new.db' % rw, '14')
    if 'ext' in extra:                                           # ext4 on drive L:
        add('DRIVE L:', re.compile(r'^6 '))
        add('O 0 %d L:/in.db' % rw, '0 1')
        add('R 0 0 %d' % len(extra['ext']), '0 %X' % S.fnv(extra['ext']))
        add('W 0 0 10 1', '8')
        add('C 0', '0')
        add('D L:/in.db', '2570')
        add('O 0 %d L:/new.db' % rw, '14')
    # time, sleep, random numbers
    add('CLOCK', lambda x: clock_ok(x))
    add('SLEEP 200000', lambda x: re.match(r'^200000 (\d+)$', x) and 190 <= int(x.split()[1]) <= 400)
    add('RAND', lambda x: x.startswith('4096 ') and 15700 < int(x.split()[1]) < 17100)
    return script, want


def clock_ok(line):
    rc, ms = line.split()
    now = time.time() * 1000 + 210866760000000
    off = int(ms) - now
    print('clock: %.1f s from the host\'s' % (off / 1000))
    return rc == '0' and abs(off) < 90000


# ---------------------------------------------------------------- running

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    ap.add_argument('--seed', type=int, default=10)
    ap.add_argument('--ops', type=int, default=5500)
    ap.add_argument('--drive', choices=('c', 'sata', 'fat16', 'nvme'), default='c')
    ap.add_argument('--api', action='store_true')
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    ap.add_argument('--seconds', type=int, default=400)
    a = ap.parse_args()
    out = S.translate(a.ref)
    if a.mutate:
        mutate(out, a.mutate)
    base = S.guest_base(out)
    here = os.path.join(S.WORK, 'os')
    os.makedirs(here, exist_ok=True)
    name = 's10-os'
    qemu, disk, extra, folder = [], None, {}, 'C:/Temp'
    if a.api:
        disk = S.fat_disk(os.path.join(here, 'small.img'), 8, bits=16, cluster=2)
        qemu = ['-drive', 'id=d1,if=none,format=raw,cache=unsafe,file=' + disk, '-device', 'ide-hd,drive=d1,bus=ide.1',
                '-rtc', 'base=localtime']
        src = os.path.join(here, 'extsrc')
        os.makedirs(src, exist_ok=True)
        extra['ext'] = S.pattern(5000, 3)
        open(os.path.join(src, 'in.db'), 'wb').write(extra['ext'])
        ext = os.path.join(here, 'ext.img')
        if os.path.exists(ext):
            os.remove(ext)
        S.run('mkfs.ext4', '-q', '-d', src, ext, '8M', stdout=subprocess.DEVNULL)
        qemu += ['-drive', 'id=d2,if=none,format=raw,cache=unsafe,file=' + ext, '-device', 'ide-hd,drive=d2,bus=ide.2']
        script, want = api_case(extra)
        files = {}
    else:
        if a.drive != 'c':
            disk = S.fat_disk(os.path.join(here, 'data.img'), 64 if a.drive == 'fat16' else 100,
                              bits=16 if a.drive == 'fat16' else 32,
                              cluster=8 if a.drive == 'fat16' else 1)
            dev = 'nvme,drive=d1,serial=sq1' if a.drive == 'nvme' else 'ide-hd,drive=d1,bus=ide.1'
            qemu = ['-drive', 'id=d1,if=none,format=raw,cache=unsafe,file=' + disk, '-device', dev]
            # the letters CalicOS gives a second disk when it starts from the first SATA disk
            folder = 'L:' if a.drive == 'nvme' else 'E:'
        script, want, files, counts = random_case(a.seed, a.ops, folder)
        script.insert(0, 'DRIVE ' + folder[:1] + ':')
        want.insert(0, re.compile(r'^\d+ \d+$'))
        print('seed %d: %d commands, %s' % (a.seed, len(script), counts))
    open(os.path.join(here, 'Ops.TXT'), 'w').write('\n'.join(script) + '\n')
    got_file = os.path.join(here, 'Test.TXT')
    outs = [('/Temp/Test.TXT', got_file)]
    if files and a.drive == 'c':
        outs += [(n[2:], os.path.join(here, 'end%d' % i)) for i, n in enumerate(files)]
    t0 = time.time()
    ok = S.vm(name, base, os.path.join(S.HERE, 'OsTest.HC'),
              inputs=[(os.path.join(here, 'Ops.TXT'), '/Temp/Ops.TXT')], outputs=outs,
              seconds=a.seconds, qemu=qemu)
    fail = [] if ok else ['the VM run failed']
    if not os.path.exists(got_file):
        print(S.vm_log(name)[-3000:])
        sys.exit('os_layer: FAILED, no results; see build/sq/s10/vm/%s.job' % name)
    got = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
    end = got.pop().split() if got and got[-1].startswith('END ') else None
    bad = []
    for i, (cmd, w) in enumerate(zip(script, want)):
        g = got[i] if i < len(got) else '(missing)'
        if callable(w):
            same = g != '(missing)' and w(g)
        elif isinstance(w, re.Pattern):
            same = bool(w.search(g))
        else:
            same = g == w
        if not same:
            bad.append((i, cmd, w, g))
    print('%d commands, %d differences; END %s' % (len(script), len(bad), ' '.join(end[1:]) if end else None))
    for i, cmd, w, g in bad[:10]:
        print('  %d: %s: want %s, got %s' % (i, cmd[:80], getattr(w, 'pattern', w), g[:80]))
    if bad:
        fail.append('%d differences' % len(bad))
    if not end:
        fail.append('no END line')
    elif end[2] != '0' or int(end[3]) > 0:
        fail.append('left behind: %s open files, %s bytes of heap' % (end[2], end[3]))
    if a.drive == 'nvme' or a.drive != 'c':
        print('second disk:', got[0] if got else None)
    for i, (n, data) in enumerate(files.items()):
        path = os.path.join(here, 'end%d' % i)
        if a.drive != 'c':
            if os.path.exists(path):
                os.remove(path)
            S.run('mcopy', '-n', '-i', S.mtools_disk(disk), '::' + n[2:], path, check=False)
        if not os.path.exists(path):
            fail.append('%s was not there' % n)
            continue
        got_bytes = open(path, 'rb').read()
        print('%s: %d bytes, host copy %s' % (n, len(got_bytes),
              'identical' if got_bytes == data else 'DIFFERS (want %d bytes)' % len(data)))
        if got_bytes != data:
            fail.append('%s differs' % n)
    if files:
        rc, text = S.fsck(disk or os.path.join(S.WORK, 'vm', name + '.raw'), 2048 if disk else 63)
        print('fsck.fat -n: exit %d' % rc)
        for x in text[:14]:
            print('   ', x[:150])
    S.drop_vm(name)
    for p in (disk, base):
        if p and os.path.exists(p):
            os.remove(p)
    print('os_layer: %s (%.0f s in the VM)' % ('FAILED: ' + ', '.join(fail) if fail else 'passed',
                                               time.time() - t0))
    sys.exit(1 if fail else 0)


if __name__ == '__main__':
    main()
