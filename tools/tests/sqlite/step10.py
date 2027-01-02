#!/usr/bin/env python3
"""What step 10's tests share: the translation, the VM, its disks, and small file helpers.

Everything goes into build/sq/s10 of the worktree. A test makes a folder of files to put into
the guest, runs one job with vm.sh and reads what came back.
"""
import hashlib, os, re, shutil, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
SQ = os.environ.get('SQ_DIR') or os.path.join(TOP, 'build', 'sq')   # away.py has a folder of its own
WORK = os.path.join(SQ, 's10')
BASE = os.path.join(SQ, 'base.raw')
PART = 63 * 512                                 # C: in the image
ENV = dict(os.environ, MTOOLS_SKIP_CHECK='1')


def run(*cmd, **kw):
    kw.setdefault('check', True)
    kw.setdefault('env', ENV)
    return subprocess.run(list(cmd), **kw)


def translate(ref, asserts=True):
    """A fresh translation with live asserts in build/sq/s10/out. The same converter, runtime files
    and original give the same result, so it is kept in build/sq/made and copied next time."""
    out = os.path.join(WORK, 'out')
    shutil.rmtree(out, ignore_errors=True)
    ref, conv = os.path.expanduser(ref), os.path.join(TOP, 'tools', 'sqlite-translate')
    if not os.path.isdir(ref):                  # another computer: the original isn't there. See away.py
        sent = os.path.join(HERE, 'sent', 'asserts' if asserts else 'plain')
        if not os.path.isdir(sent):
            sys.exit('no original in %s, and no %s: run away.py --pack where it is' % (ref, sent))
        shutil.copytree(sent, out)
        return out
    h = hashlib.sha256(repr((ref, asserts)).encode())
    for folder, dirs, files in sorted(os.walk(conv)):
        for f in sorted(files):
            if not f.endswith('.pyc'):
                h.update(f.encode() + b'\0' + open(os.path.join(folder, f), 'rb').read())
    for folder, dirs, files in sorted(os.walk(ref)):
        if 'sqlite3.c' in files:
            h.update(open(os.path.join(folder, 'sqlite3.c'), 'rb').read())
    kept = os.path.join(SQ, 'made', h.hexdigest()[:24])
    if not os.path.isdir(kept):
        fresh = '%s.%d' % (kept, os.getpid())
        run(sys.executable, os.path.join(conv, 'translate.py'), '--ref', ref, '--out', fresh,
            *(['--asserts'] if asserts else []), stdout=subprocess.DEVNULL)
        try:
            os.rename(fresh, kept)
        except OSError:                         # another test was quicker
            shutil.rmtree(fresh)
    shutil.copytree(kept, out)
    return out


def guest_base(out):
    """A copy of the base image that holds the translation in C:/Temp/Sq. Kept between runs of
    one script, so that each VM only copies it."""
    img = os.path.join(WORK, 'guest.raw')
    os.makedirs(WORK, exist_ok=True)
    run('cp', '--sparse=always', BASE, img)
    disk = '%s@@%d' % (img, PART)
    run('mmd', '-i', disk, '::/Temp/Sq')
    for f in sorted(os.listdir(out)):
        run('mcopy', '-i', disk, os.path.join(out, f), '::/Temp/Sq/' + f)
    for f in ('TLib.HC', 'VfsShim.HC'):
        run('mcopy', '-o', '-i', disk, os.path.join(HERE, f), '::/Temp/' + f)
    return img


def vms():
    """Where the machines' disks are. SQ_VMS=/dev/shm/...: in memory."""
    return os.environ.get('SQ_VMS') or os.path.join(WORK, 'vm')


def vm(name, base, job, inputs=(), outputs=(), seconds=120, qemu=(), stop=None, quiet=False):
    """inputs: (host file, guest path); outputs: (guest path, host file). True if it passed."""
    cmd = [os.path.join(HERE, 'vm.sh'), 'run', name, base, job]
    for h, g in inputs:
        cmd += ['-in', h, g]
    for g, h in outputs:
        cmd += ['-out', g, h]
    for q in qemu:
        cmd += ['-q', q]
    if stop is not None:
        cmd += ['-stop', str(stop)]
    cmd += ['-t', str(seconds)]
    # cache=unsafe: the guest flushes after every write, which would cost a host fsync each.
    # A VM that is killed loses nothing QEMU was given, with either setting.
    env = dict(ENV, SQ_WORK=vms(), SQ_CACHE='unsafe')
    r = subprocess.run(cmd, env=env, capture_output=quiet, text=True)
    return r.returncode == 0


def vm_disk(name):
    return '%s@@%d' % (os.path.join(vms(), name + '.raw'), PART)


def vm_log(name):
    """The job's terminal text, printable characters only."""
    path = os.path.join(vms(), name + '.job')
    if not os.path.exists(path):
        return ''
    data = open(path, 'rb').read().decode('latin-1')
    return ''.join(c for c in data if c in '\n\t' or ' ' <= c <= '~')


def drop_vm(name):
    img = os.path.join(vms(), name + '.raw')
    if os.path.exists(img):
        os.remove(img)


def fat_disk(path, mb, bits=32, cluster=None, label='SQTEST', mbr=True):
    """A second disk: an MBR and one FAT partition at sector 2048, made with host tools."""
    sectors = mb * 2048
    with open(path, 'wb') as f:
        f.truncate(sectors * 512)
        if mbr:
            kind = {12: 0x01, 16: 0x06, 32: 0x0C}[bits]
            entry = struct.pack('<B3sB3sII', 0, b'\0\0\0', kind, b'\0\0\0', 2048, sectors - 2048)
            f.seek(446)
            f.write(entry)
            f.seek(510)
            f.write(b'\x55\xaa')
    start = 2048 if mbr else 0
    cmd = ['mkfs.fat', '-F', str(bits), '-n', label]
    if cluster:
        cmd += ['-s', str(cluster)]
    if mbr:
        cmd += ['--offset', str(start)]
    cmd += [path, str((sectors - start) // 2)]
    run(*cmd, stdout=subprocess.DEVNULL)
    return path


def mtools_disk(path, mbr=True):
    return '%s@@%d' % (path, 2048 * 512) if mbr else path


def fsck(image, offset_sectors):
    """fsck.fat -n on one partition of an image (copied out: it takes no offset). Its text."""
    part = image + '.part'
    with open(image, 'rb') as src, open(part, 'wb') as dst:
        src.seek(offset_sectors * 512)
        if offset_sectors == 63:
            size = (307326 - 63) * 512          # C: ends where D: begins
        else:
            size = os.path.getsize(image) - offset_sectors * 512
        zero = bytes(1 << 20)
        while size > 0:
            block = src.read(min(size, 1 << 20))
            if not block:
                break
            if block == zero[:len(block)]:
                dst.seek(len(block), 1)
            else:
                dst.write(block)
            size -= len(block)
        dst.truncate()
    r = subprocess.run(['fsck.fat', '-n', part], capture_output=True, text=True)
    os.remove(part)
    # the boot sector's difference from its backup is in every CalicOS image: not ours
    lines = [x for x in r.stdout.split('\n') if x.strip() and not re.match(
        r'(fsck\.fat|There are differences between boot|\s+This is mostly harmless|\s+,? *\d+:[0-9a-f])', x)]
    return r.returncode, lines


def pattern(n, seed):
    return bytes((seed * 7 + i * 13 + (i >> 8) * 31 + (i >> 16)) & 255 for i in range(n))


def fnv(data):
    h = 0xCBF29CE484222325
    for b in data:
        h = ((h ^ b) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h
