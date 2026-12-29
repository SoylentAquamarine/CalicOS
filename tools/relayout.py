"""Folder layout, step 2 (docs/FILE-LAYOUT.md): TempleOS's own folders move, and every path to
them that is written in a TempleOS file is rewritten to the new place.

    python3 tools/relayout.py TREE OVL NEW

TREE  TempleOS's source tree with our removals (tools/remove_features.py UPSTREAM TREE --tree).
OVL   The kernel overlay folder (kernel/kernel_overlay.py, with remove_features' files copied in).
      Its StageC.HC says where each of its files goes; they are put into the tree first.
NEW   Written: every moved file at its new place (paths rewritten), the root start-up files
      (rewritten), and RelayoutC.HC and RelayoutD.HC, which the build runs on each drive in the
      build VM: they delete the old folders and copy in the new ones. The build must then compile
      the compiler and the kernel from the new places before the VM restarts, because the kernel
      looks for /Compiler (now /System/Compiler) when it starts.

Paths are found where a path can start: after a quote, a colon (::/, C:/, FI:::/), a bracket, an
equals sign, a comma or a space. Only the text part of a file is changed: a DolDoc file or a
program with pictures keeps binary data after the first zero byte, and that is left as it is.
At the end every rewritten file is searched again, and the build stops if an old path is left.
"""
import re
import shutil
import sys
from pathlib import Path

TOPS = ('Kernel', 'Compiler', 'Adam', 'Doc', 'Apps', 'Demo', 'Misc', 'Tmp')
GAMES = ('KeepAway', 'Titanium', 'ToTheFront', 'X-Caliber')	# In Apps; the rest are programs
TEXT = ('.HC', '.HH', '.DD', '.PRJ', '.IN', '.TXT', '.CPP', '.H', '.MAP')
# Start-up files in the root, and TempleOS's copies in Home, that name the folders.
# TempleOS's stock start-up files, which its install also copies into Home. Not Once.HC (ours),
# HomeSys.HC (may hold the owner's changes) or the personal menu and notes.
HOME_STOCK = ('MakeHome.HC', 'HomeLocalize.HC', 'HomeWrappers.HC', 'HomeKeyPlugIns.HC')
ROOT = ('StartOS.HC', 'MakeHome.HC', 'HomeSys.HC', 'HomeKeyPlugIns.HC', 'HomeLocalize.HC',
        'HomeWrappers.HC', 'Once.HC', 'PersonalMenu.DD', 'PersonalNotes.DD')


def new_parts(parts):
    """The new place of a path under one of TOPS, as a list of names. parts[0] is the top."""
    top, rest = parts[0], list(parts[1:])
    first = rest[0] if rest else ''
    if top == 'Kernel':
        return ['System', 'Kernel'] + rest
    if top == 'Compiler':
        return ['System', 'Compiler'] + rest
    if top == 'Adam':
        return ['System', 'Adam'] + rest
    if top == 'Doc':
        return ['System', 'Help'] + rest
    if top == 'Tmp':
        return ['Temp'] + rest
    if top == 'Apps':
        if first == 'Psalmody':	# Steve, 29 Dec 2026: Psalmody is called Calico Music
            return ['Programs', 'CalicoMusic'] + rest[1:]
        return (['Games'] if first in GAMES else ['Programs']) + rest
    if top == 'Demo':
        if first == 'Games':
            return ['Games'] + rest[1:]
        return ['Programs', 'Examples'] + rest
    if top == 'Misc':
        if first == 'Tour' or first.startswith('OSTestSuite'):
            return ['System', 'Tests'] + rest
        if first.startswith(('OSInstall', 'DoDistro')):
            return ['System', 'Install'] + rest
        if first.startswith('PCIDevices'):
            return ['System', 'Help'] + rest
        return ['System'] + rest
    raise ValueError(top)


# "/Top" or "/Top/..." where a path can start. The rest stops at anything that isn't part of a
# name, so "::/Demo/*.HC*" becomes "::/Programs/Examples/*.HC*".
PATH = re.compile(r'(?<=["\':(=, \t])/(' + '|'.join(TOPS) + r')((?:/[A-Za-z0-9_.\-]*)*)(?=$|[^A-Za-z0-9_.\-])',
                  re.M)


def rewrite(text):
    def one(m):
        parts = [m.group(1)] + [p for p in m.group(2).split('/')[1:]]
        trail = m.group(2).endswith('/')
        if trail:
            parts = parts[:-1]
        return '/' + '/'.join(new_parts(parts)) + ('/' if trail else '')
    return PATH.subn(one, text)


def convert(data):
    """Rewrite the text part of a file. Returns (new bytes, number of paths changed)."""
    end = data.find(b'\0')
    head, tail = (data, b'') if end < 0 else (data[:end], data[end:])
    new, n = rewrite(head.decode('latin1'))
    return new.encode('latin1') + tail, n


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    tree, ovl, out = (Path(a) for a in sys.argv[1:])
    assert not out.exists(), f'{out} exists'

    # 1. The overlay's files into the tree, where its StageC.HC puts them
    work = out.with_name(out.name + '.work')
    if work.exists():
        shutil.rmtree(work)
    shutil.copytree(tree, work, ignore=shutil.ignore_patterns('.git'))
    for stage in ('StageC.HC', 'RemoveC.HC'):
        f = ovl / stage
        if f.exists():
            for src, dst in re.findall(r'Copy\("T:/([^"]+)","C:/([^"]+?)(?:\.Z)?"\)', f.read_text('latin1')):
                if (ovl / src).exists():
                    (work / dst).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(ovl / src, work / dst)

    # 2. Move and rewrite
    out.mkdir()
    changed = files = 0
    moved = []
    for f in sorted(work.rglob('*')):
        if not f.is_file():
            continue
        rel = f.relative_to(work).parts
        if rel[0] in TOPS:
            dst = new_parts(list(rel))
        elif len(rel) == 1 and rel[0] in ROOT:
            dst = list(rel)
        elif len(rel) == 2 and rel[0] == 'Home' and rel[1] in ROOT:
            dst = list(rel)
        else:
            continue
        data = f.read_bytes()
        n = 0
        if f.suffix.upper() in TEXT:
            data, n = convert(data)
        target = out.joinpath(*dst)
        assert not target.exists(), f'two files move to {"/".join(dst)}'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        moved.append('/'.join(dst))
        files += 1
        changed += n
    shutil.rmtree(work)

    # 3. Nothing old may be left
    left = []
    for f in out.rglob('*'):
        if f.is_file() and f.suffix.upper() in TEXT:
            head = f.read_bytes().split(b'\0')[0].decode('latin1')
            for m in PATH.finditer(head):
                left.append(f'{f.relative_to(out)}: {m.group(0)}')
    assert not left, 'old paths left:\n' + '\n'.join(left[:40])

    # 4. The scripts for the build VM. The new files go onto the disc under T:/New.
    dirs = sorted({'/'.join(m.split('/')[:i]) for m in moved for i in range(1, m.count('/') + 1)})
    for d in 'CD':
        s = [f'//Made by tools/relayout.py: folder layout step 2 on {d}:. {files} files.']
        s += [f'DelTree("{d}:/{t}");' for t in TOPS]
        s += [f'DirMk("{d}:/{x}");' for x in dirs]
        for m in moved:
            name = m if m.endswith('.Z') else m + '.Z'	# Copy to .Z compresses, as TempleOS keeps them
            if m.split('/')[-1] in ROOT:
                s.append(f'Del("{d}:/{m}.Z");')		# The old one would be found first
            s.append(f'Copy("T:/New/{m}","{d}:/{name}");')
            if '/' not in m and m in HOME_STOCK:
                # TempleOS's install puts copies of some of these in Home, and "~/MakeHome"
                # finds the Home one first: with the old paths it can't load Adam's utilities.
                s.append(f'if (FileFind("{d}:/Home/{m}.Z")) Copy("T:/New/{m}","{d}:/Home/{m}.Z");')
                s.append(f'if (FileFind("{d}:/Home/{m}")) Copy("T:/New/{m}","{d}:/Home/{m}");')
        (out / f'Relayout{d}.HC').write_text('\n'.join(s) + '\n', encoding='latin1', newline='\n')
    # 5. The boot installer for the build VM. The one running in Adam was compiled from the old
    # paths, and the file can't simply be loaded again: its #include "BootHD" would define
    # BHD_CODE a second time. So the build gets a copy without that line, under other names.
    ins = (out / 'System/Adam/Opt/Boot/BootHDIns.HC').read_text('latin1')
    assert ins.count('#include "BootHD"\n') == 1 and 'BootHDIns(' in ins and 'MakeAll' in ins
    ins = ins.replace('#include "BootHD"\n', '').replace('MakeAll', 'RelayoutMakeAll')
    ins = ins.replace('BootHDIns(', 'RelayoutBootHDIns(')
    (out / 'RelayoutBoot.HC').write_text('//Made by tools/relayout.py from BootHDIns.HC, for the build.\n'
                                         + ins, encoding='latin1', newline='\n')
    print(f'{files} files moved, {changed} paths rewritten, {len(dirs)} folders')


if __name__ == '__main__':
    main()
