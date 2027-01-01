#!/usr/bin/env python3
"""Start a built CalicOS image in QEMU, run checks in it, report pass or fail (docs/BUILD.md).

    python3 tools/qemu/smoke.py build/calicos-REV.raw
    python3 tools/qemu/smoke.py IMAGE.raw --group disks,ext --jobs 1
    python3 tools/qemu/smoke.py IMAGE.raw --group selftest     # must fail: tests the runner

Exit code 0 only if every check of every chosen group passed, 1 if any did not, 2 if the run
could not be set up.

The image is only read: each VM writes to its own qcow2 overlay over it, deleted afterwards.
An overlay holds copies of parts of the image, so keep the work folder as private as the image.
VMs have no network card. Each group is one VM:

  a second FAT disk holds the generated script; only '#include "E:/S.HC"' is typed; the script
  writes one line per result to the serial port (tools/qemu/smoke_checks.py).
"""
import argparse
import concurrent.futures
import mmap
import os
import shutil
import signal
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

from PIL import Image

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]
import smoke_checks as checks  # noqa: E402
from desktop import is_desktop  # noqa: E402
from qtype import key  # noqa: E402

TESTS = HERE.parent / 'tests'
SECTOR = 512
USB_TAG, SATA_TAG = b'CALICOS-DEV-USB!', b'CALICOS-DEV-SATA'


class Group:
    def __init__(self, checks_, fixtures=(), usb=None, limits=None):
        self.checks = checks_          # [(name, Calico C body)]
        self.fixtures = fixtures       # extra disks: 'fat', 'ext', 'iso'
        self.usb = usb                 # None: BIOS start from SATA. 2 or 3: UEFI from USB
        self.limits = limits or {}     # seconds per check, where not the default


GROUPS = {
    'disks': Group([('start-up-parts', checks.STARTUP), ('c-files', checks.FILES_C), ('fat12-files', checks.FAT12),
                    ('fat16-files', checks.FAT16), ('iso9660', checks.ISO),
                    ('diskrep', checks.DISKREP)], fixtures=('fat', 'iso')),
    'ext': Group([('ext2', checks.EXT2), ('ext3', checks.EXT3), ('ext4', checks.EXT4),
                  ('memrep', checks.MEMREP), ('drvrep', checks.DRVREP),
                  ('cdrv-size', checks.CDRV_SIZE), ('efi-hello', checks.EFI_HELLO),
                  ('efi-reject', checks.EFI_REJECT),
                  ('window-title', checks.TITLE),
                  ('text-in-front', checks.TEXT_FRONT),
                  ('console', checks.CONSOLE),
                  ('fat-names', checks.FAT_NAMES),
                  ('fat-read-fails', checks.FAT_READ_FAILS),
                  ('percent-names', checks.PERCENT_NAMES)], fixtures=('ext',)),
    'usb3': Group([('usb3-c-d', checks.USB_DRIVES),
                   ('usb3-speed', checks.USB_SPEED.replace('SPEED', '4'))], usb=3),
    'usb2': Group([('usb2-c-d', checks.USB_DRIVES),
                   ('usb2-speed', checks.USB_SPEED.replace('SPEED', '3'))], usb=2),
    # Not in the default run: one check passes, one fails, one hangs.
    'selftest': Group([('selftest-pass', checks.SELFTEST_PASS),
                       ('selftest-fail', checks.SELFTEST_FAIL),
                       ('selftest-hang', checks.SELFTEST_HANG)], limits={'selftest-hang': 15}),
}
DEFAULT_GROUPS = ['disks', 'ext', 'usb3', 'usb2']


# ---- results -------------------------------------------------------------------------------

def parse(text):
    """Serial text -> (started, {name: (ok, reason)}, running name or None, done).

    Only whole lines count: the file is read while the guest is writing it. Firmware text may
    come before the marker on a line. The first result for a name wins.
    """
    started, done, running, results = False, False, None, {}
    for line in text.split('\n')[:-1]:
        i = line.find('SMOKE|')
        if i < 0:
            continue
        f = line[i:].rstrip('\r').split('|', 3)
        kind = f[1]
        if kind == 'START':
            started = True
        elif kind == 'DONE':
            done = True
        elif kind == 'BEGIN' and len(f) > 2:
            running = f[2]
        elif kind in ('PASS', 'FAIL') and len(f) > 2:
            reason = f[3] if len(f) > 3 else ''
            results.setdefault(f[2], (kind == 'PASS', reason))
            if running == f[2]:
                running = None
    return started, results, running, done


def report(names, results, running, why):
    """[(name, 'PASS'|'FAIL'|'TIMEOUT'|'NOT RUN', reason)] for every expected check.

    A check without a result never passes. why: what ended the wait, '' if the script finished.
    """
    out, blamed = [], False
    for name in names:
        if name in results:
            ok, reason = results[name]
            out.append((name, 'PASS' if ok else 'FAIL', reason))
        elif why.startswith('time limit') and not blamed and running in (None, name):
            out.append((name, 'TIMEOUT', why))
            blamed = True
        else:
            out.append((name, 'NOT RUN', why or 'the script ended without a result'))
    return out


# ---- disks ---------------------------------------------------------------------------------

def run(*cmd, **kw):
    return subprocess.run([str(c) for c in cmd], check=True, capture_output=True, **kw)


def efi_start(image):
    """Byte offset of the MBR's EFI partition, or the image size."""
    mbr = image[:SECTOR]
    for i in range(4):
        kind, start = struct.unpack_from('<B3xI', mbr, 450 + 16 * i)
        if kind == 0xEF:
            return start * SECTOR
    return len(image)


def sata_tag_offsets(path):
    """Where the kernels for BIOS start (below the EFI partition) say they boot from USB.

    A kernel mounts the kind of disk its tag names, and BIOS start reads the kernel by block
    number, so the 16 bytes are changed where they are, in the overlay.
    """
    with open(path, 'rb') as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        end, found = efi_start(m), []
        i = m.find(USB_TAG, 0, end)
        while i >= 0:
            found.append(i)
            i = m.find(USB_TAG, i + 16, end)
        if not found and m.find(SATA_TAG, 0, end) < 0:
            raise RuntimeError('%s: no CalicOS boot disk tag' % path)
    return found


def overlay(image, out, sata):
    qcow = out / 'boot.qcow2'
    run('qemu-img', 'create', '-q', '-f', 'qcow2', '-b', image, '-F', 'raw', qcow)
    if sata:
        tag = out / 'tag.bin'
        tag.write_bytes(SATA_TAG)
        for offset in sata_tag_offsets(image):
            run('qemu-io', '-c', 'write -q -s %s %d 16' % (tag, offset), qcow)
    return qcow


def script_disk(out, group):
    disk, src = out / 'script.img', out / 'S.HC'
    src.write_text(checks.script(group.checks), encoding='ascii')
    run('mkfs.fat', '-C', disk, 1440)
    run('mcopy', '-i', disk, src, '::/S.HC')
    return disk


def fixture(kind, out):
    """Make one test disk in out; returns its path."""
    if kind == 'fat':
        run('bash', TESTS / 'make_fat_images.sh', out / 'fat')
        return out / 'fat' / 'fat-mbr.img'
    if kind == 'iso':
        run('bash', TESTS / 'make_iso.sh', out / 'data.iso', 'both')
        return out / 'data.iso'
    # ext: make_ext_images.sh's ext2, ext3 and ext4 volumes as three partitions of one disk
    env = dict(os.environ, TMPDIR=str(out))
    made = Path(run('bash', TESTS / 'make_ext_images.sh', env=env, text=True).stdout.split()[-1])
    disk, start, layout, parts = out / 'ext.img', 2048, 'label: dos\n', []
    for name in ('ext2', 'ext3', 'ext4'):
        size = (made / (name + '.img')).stat().st_size // SECTOR
        layout += '%d,%d,83\n' % (start, size)
        parts.append((start, made / (name + '.img')))
        start += size
    with disk.open('wb') as f:
        f.truncate((start + 2048) * SECTOR)
    run('sfdisk', '--quiet', disk, input=layout.encode())
    for start, part in parts:
        run('dd', 'if=%s' % part, 'of=%s' % disk, 'bs=1M', 'seek=%d' % (start * SECTOR),
            'oflag=seek_bytes', 'conv=notrunc,sparse', 'status=none')
    shutil.rmtree(made)
    return disk


def check_fat_on_host(disk, out):
    """After the VM is gone: every volume is consistent and the guest's file is really there."""
    with disk.open('rb') as f:
        mbr = f.read(SECTOR)
        for i in range(4):
            start, size = struct.unpack_from('<II', mbr, 454 + 16 * i)
            part = out / 'part.img'
            f.seek(start * SECTOR)
            part.write_bytes(f.read(size * SECTOR))
            fsck = subprocess.run(['fsck.fat', '-n', str(part)], capture_output=True, text=True)
            if fsck.returncode:
                (out / 'fsck.txt').write_text(fsck.stdout + fsck.stderr)
                return False, 'fsck.fat rejects partition %d (see fsck.txt)' % (i + 1)
            # The guest writes KEEP.BIN on the FAT12 and the first FAT16 volume.
            if i < 2:
                got = subprocess.run(['mtype', '-i', str(part), '::/KEEP.BIN'],
                                     capture_output=True).stdout
                if got != bytes((n + 3) & 255 for n in range(5000)):
                    return False, 'KEEP.BIN on partition %d is missing or wrong' % (i + 1)
    return True, ''


# ---- the VM --------------------------------------------------------------------------------

stopping = threading.Event()
running_vms = set()


class VM:
    def __init__(self, name, args, out):
        self.out = out
        self.log = (out / 'qemu.log').open('wb')
        self.p = subprocess.Popen(
            ['qemu-system-x86_64', '-name', name, '-machine', 'q35', '-accel', 'kvm', '-smp', '2',
             '-m', '2048', '-nic', 'none', '-display', 'none', '-serial',
             'file:%s' % (out / 'serial.txt'), '-monitor', 'stdio'] + args,
            stdin=subprocess.PIPE, stdout=self.log, stderr=self.log)
        running_vms.add(self)

    def alive(self):
        return self.p.poll() is None

    def monitor(self, command):
        if self.alive():
            try:
                self.p.stdin.write((command + '\n').encode())
                self.p.stdin.flush()
            except BrokenPipeError:
                pass

    def type(self, text):
        for c in text:
            self.monitor('sendkey ' + key(c))
            time.sleep(0.1)

    def screen(self):
        """A PIL image of the display, or None."""
        ppm = self.out / 'screen.ppm'
        ppm.unlink(missing_ok=True)
        self.monitor('screendump %s' % ppm)
        for _ in range(30):
            time.sleep(0.1)
            try:
                with Image.open(ppm) as im:
                    return im.convert('RGB')
            except (OSError, SyntaxError, ValueError):   # not there or half written
                pass
        return None

    def serial(self):
        try:
            return (self.out / 'serial.txt').read_text('latin-1')
        except OSError:
            return ''

    def stop(self):
        """Ends only this VM."""
        self.monitor('quit')
        try:
            self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.wait()
        self.log.close()
        running_vms.discard(self)


def wait_for(limit, vm, condition):
    """'' once condition() is true, else why not."""
    end = time.monotonic() + limit
    while not condition():
        if stopping.is_set():
            return 'interrupted'
        if not vm.alive():
            return 'QEMU ended'
        if time.monotonic() > end:
            return 'time limit of %d s' % limit
        time.sleep(0.5)
    return ''


def watch(vm, group, opt):
    """Run the guest side. Returns (results, running check, why it ended early or '')."""
    def desktop():
        im = vm.screen()
        time.sleep(1)
        return im is not None and is_desktop(im)

    why = wait_for(opt.boot_limit * (2 if group.usb else 1), vm, desktop)
    if why:
        return {}, None, why + ' waiting for the desktop'
    time.sleep(5)          # USB drives must still be there 5 s after the desktop is up
    vm.monitor('sendkey ctrl-alt-shift-t')  # The terminal with full rights asks first, and No is in front
    time.sleep(4)
    for k in ('right', 'ret'):
        vm.monitor('sendkey ' + k)
        time.sleep(0.5)
    time.sleep(4)
    vm.type('#include "%s:/S.HC"\n' % ('L' if group.usb else 'E'))
    why = wait_for(30, vm, lambda: parse(vm.serial())[0])
    if why:
        return {}, None, why + ' waiting for the script to start'
    seen, since = None, time.monotonic()
    while True:
        _, results, current, done = parse(vm.serial())
        if done:
            return results, None, ''
        if (len(results), current) != seen:
            seen, since = (len(results), current), time.monotonic()
        limit = group.limits.get(current, opt.check_limit)
        if stopping.is_set():
            return results, current, 'interrupted'
        if not vm.alive():
            return results, current, 'QEMU ended'
        if time.monotonic() - since > limit:
            return results, current, 'time limit of %d s' % limit
        time.sleep(0.5)


def run_group(name, image, work, opt):
    """One VM. Returns [(check, status, reason)]."""
    group, out = GROUPS[name], work / name
    started = time.monotonic()
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    names = [c for c, _ in group.checks]
    disks, vm = {}, None
    try:
        boot = overlay(image, out, sata=not group.usb)
        # cache=unsafe: CalicOS flushes the disk after every write, and QEMU would push each one out
        # to this PC's disk. These disks are thrown away.
        args = ['-drive', 'id=boot,if=none,format=qcow2,cache=unsafe,file=%s' % boot]
        if group.usb:
            shutil.copy(opt.firmware / 'OVMF_VARS.4m.fd', out / 'vars.fd')
            args += ['-drive', 'if=pflash,format=raw,readonly=on,file=%s'
                     % (opt.firmware / 'OVMF_CODE.4m.fd'),
                     '-drive', 'if=pflash,format=raw,cache=unsafe,file=%s' % (out / 'vars.fd'),
                     # p3=0: a controller without SuperSpeed ports, so the stick runs at USB 2
                     '-device', 'qemu-xhci,id=xhci' + (',p3=0' if group.usb == 2 else ''),
                     '-device', 'usb-storage,bus=xhci.0,drive=boot,bootindex=1']
        else:
            args += ['-device', 'ide-hd,drive=boot,bus=ide.0']
        args += ['-drive', 'id=script,if=none,format=raw,cache=unsafe,file=%s' % script_disk(out, group),
                 '-device', 'ide-hd,drive=script,bus=ide.1']
        for port, kind in enumerate(group.fixtures, 2):
            disks[kind] = fixture(kind, out)
            args += ['-drive', 'id=%s,if=none,format=raw,cache=unsafe,file=%s%s'
                     % (kind, disks[kind], ',readonly=on' if kind == 'iso' else ''),
                     '-device', '%s,drive=%s,bus=ide.%d'
                     % ('ide-cd' if kind == 'iso' else 'ide-hd', kind, port)]
        if stopping.is_set():
            raise InterruptedError
        vm = VM('smoke-%s' % name, args, out)
        results, current, why = watch(vm, group, opt)
        rows = report(names, results, current, why)
        if any(s != 'PASS' for _, s, _ in rows):
            im = vm.screen()
            if im:
                im.save(out / 'screen.png')
        vm.stop()
        if 'fat' in disks:
            if all(s == 'PASS' for c, s, _ in rows if c in ('fat12-files', 'fat16-files')):
                ok, reason = check_fat_on_host(disks['fat'], out)
                rows.append(('fat-on-host', 'PASS' if ok else 'FAIL', reason))
            else:
                rows.append(('fat-on-host', 'NOT RUN', 'the FAT checks in the guest did not pass'))
    except InterruptedError:
        rows = report(names, {}, None, 'interrupted')
    except subprocess.CalledProcessError as e:
        err = e.stderr.decode(errors='replace') if isinstance(e.stderr, bytes) else e.stderr
        rows = report(names, {}, None, 'setup failed: %s: %s' % (e.cmd[0], (err or '').strip()))
    except Exception as e:  # a broken group must be reported, not lose the others
        rows = report(names, {}, None, 'runner error: %r' % e)
    finally:
        if vm and vm.p.poll() is None:
            vm.stop()
        # Disks and overlays go; serial.txt, S.HC, screen.png and logs stay.
        for f in ('boot.qcow2', 'script.img', 'vars.fd', 'tag.bin', 'part.img', 'screen.ppm',
                  'data.iso', 'ext.img'):
            (out / f).unlink(missing_ok=True)
        shutil.rmtree(out / 'fat', ignore_errors=True)
        for d in out.glob('calicos-ext.*'):
            shutil.rmtree(d, ignore_errors=True)
    print('-- %s (%d s)' % (name, time.monotonic() - started))
    for check, status, reason in rows:
        print('  %-7s %s%s' % (status, check, ': ' + reason if reason else ''))
    sys.stdout.flush()
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('image', type=Path, help='a built CalicOS raw image (only read)')
    ap.add_argument('--group', default=','.join(DEFAULT_GROUPS),
                    help='comma list of %s (default: all but selftest)' % ', '.join(GROUPS))
    ap.add_argument('--jobs', type=int, default=2, help='VMs at the same time, 2 GB each')
    ap.add_argument('--work', type=Path, default=Path('build/smoke'), help='logs and temp disks')
    ap.add_argument('--firmware', type=Path, default=Path(os.environ.get('FW', '/usr/share/edk2/x64')))
    ap.add_argument('--boot-limit', type=int, default=90, help='s to the desktop (USB: twice)')
    ap.add_argument('--check-limit', type=int, default=60, help='s for one check')
    opt = ap.parse_args(argv)
    names = opt.group.split(',')
    unknown = [n for n in names if n not in GROUPS]
    if unknown or len(set(names)) != len(names) or opt.jobs < 1:
        ap.error('unknown or repeated group, or --jobs below 1: %s' % opt.group)
    image, work = opt.image.resolve(), opt.work.resolve()
    if not image.is_file():
        ap.error('no image %s' % image)
    if ',' in str(image) + str(work):
        ap.error("QEMU can't take a ',' in a path")
    need = ['qemu-system-x86_64', 'qemu-img', 'qemu-io', 'mkfs.fat', 'mcopy', 'mmd']
    fixtures = {f for n in names for f in GROUPS[n].fixtures}
    need += ['fsck.fat', 'mtype'] if 'fat' in fixtures else []
    need += ['mke2fs', 'e2fsck', 'sfdisk'] if 'ext' in fixtures else []
    missing = [t for t in need if not shutil.which(t)]
    if 'iso' in fixtures and not (shutil.which('xorriso') or shutil.which('genisoimage')):
        missing.append('xorriso')
    if any(GROUPS[n].usb for n in names) and not (opt.firmware / 'OVMF_CODE.4m.fd').is_file():
        missing.append('OVMF in %s' % opt.firmware)
    if missing:
        print('missing: %s (see docs/BUILD.md)' % ', '.join(missing), file=sys.stderr)
        return 2
    os.environ['MTOOLS_SKIP_CHECK'] = '1'

    def interrupted(*_):
        stopping.set()       # every wait loop sees it and its group stops its own VM
    signal.signal(signal.SIGINT, interrupted)
    signal.signal(signal.SIGTERM, interrupted)

    started = time.monotonic()
    print('image %s' % image, flush=True)
    with concurrent.futures.ThreadPoolExecutor(opt.jobs) as pool:
        futures = [pool.submit(run_group, n, image, work, opt) for n in names]
        # Waiting in steps keeps the main thread able to take a signal.
        while concurrent.futures.wait(futures, 0.5).not_done:
            pass
    rows = [r for f in futures for r in f.result()]
    bad = [r for r in rows if r[1] != 'PASS']
    print('%d checks, %d passed, %d not passed, %d s; logs in %s'
          % (len(rows), len(rows) - len(bad), len(bad), time.monotonic() - started, work))
    return 1 if bad or stopping.is_set() else 0


if __name__ == '__main__':
    sys.exit(main())
