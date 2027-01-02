#!/usr/bin/env python3
"""The SQLite tests on any computer, through fleet (AGENTS.md).

    away.py --pack                  first, where the original is: the translations go into sent/
    fleet run --mem 2800 WORKTREE IMAGE tools/tests/sqlite/away.py TEST.py [ARGS]

fleet starts it as "away.py IMAGE TEST.py ARGS". It makes the base image from IMAGE and runs the test in a folder
of its own (build/sq-away), so a test of the same name can run beside it. Only tests that don't compare with the
compiled original: that stays on one computer, outside of the repository.
sent/ is ignored by git. Pack again after each change in tools/sqlite-translate: a stale one is refused.
"""
import fcntl, hashlib, os, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
CAN = ('os_layer.py', 'yield.py', 'full.py', 'shell.py')


def stamp():
    """What the translation is made from, without the original."""
    h, conv = hashlib.sha256(), os.path.join(TOP, 'tools', 'sqlite-translate')
    for folder, dirs, files in sorted(os.walk(conv)):
        for f in sorted(files):
            if not f.endswith('.pyc'):
                path = os.path.join(folder, f)
                h.update(os.path.relpath(path, conv).encode() + b'\0' + open(path, 'rb').read())
    return h.hexdigest()


def pack():
    sys.path.insert(0, HERE)
    import step10 as S
    sent = os.path.join(HERE, 'sent')
    shutil.rmtree(sent, ignore_errors=True)
    S.WORK = os.path.join(S.SQ, 'pack')
    for name, asserts in (('asserts', True), ('plain', False)):
        shutil.copytree(S.translate('~/sqlite-work/sqlite-ref', asserts=asserts), os.path.join(sent, name))
    open(os.path.join(sent, 'STAMP'), 'w').write(stamp())


def main():
    if sys.argv[1:] == ['--pack']:
        return pack()
    if len(sys.argv) < 3 or sys.argv[2] not in CAN:
        sys.exit('away.py IMAGE TEST.py [ARGS], and TEST.py one of: ' + ', '.join(CAN))
    image, test, args = os.path.abspath(sys.argv[1]), sys.argv[2], sys.argv[3:]
    try:
        fresh = open(os.path.join(HERE, 'sent', 'STAMP')).read() == stamp()
    except OSError:
        fresh = False
    if not fresh:
        sys.exit('away.py: sent/ is missing or stale, run away.py --pack')
    sq = os.path.join(TOP, 'build', 'sq-away')
    os.makedirs(sq, exist_ok=True)
    with open(os.path.join(sq, 'lock'), 'w') as lock:       # one at a time on each computer
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            print('away.py: waiting for another one here', flush=True)
            fcntl.flock(lock, fcntl.LOCK_EX)
        base, made = os.path.join(sq, 'base.raw'), os.path.join(sq, 'base.from')
        key = '%s %d' % (image, os.stat(image).st_mtime)
        if not (os.path.exists(base) and os.path.exists(made) and open(made).read() == key):
            if os.path.exists(made):
                os.remove(made)
            subprocess.run([os.path.join(HERE, 'vm.sh'), 'base', image, base], check=True)
            open(made, 'w').write(key)
        env = dict(os.environ, SQ_DIR=sq, SQ_FREE=os.environ.get('SQ_FREE', '2'))
        return subprocess.run([sys.executable, '-B', os.path.join(HERE, test), *args], env=env).returncode


if __name__ == '__main__':
    sys.exit(main())
