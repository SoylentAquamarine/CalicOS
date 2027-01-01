#!/usr/bin/env python3
"""A long statement and the other tasks (docs/SQLITE-CALICO-C.md, "Long statements").

    yield.py gap|speed|tasks|wait|kills [--no-asserts] [--mutate NAME] [--tree DIR]

gap    Gap.HC: the time of some long statements and the longest time another task waited.
speed  Gap.HC: each statement three times with no other task, for comparing two trees.
wait   Yield.HC: only the part with three tasks, 24 times.
kills  Yield.HC: a task that writes transactions is killed 90 times; then the disk is checked.
tasks  Yield.HC: windows alive, two and three tasks on the same and on different files,
       interrupt, Ctrl-Alt-C, a task killed in the middle of a step, the answers afterwards.

The translation is made from tools/sqlite-translate (converter and runtime/), not from src/.
--tree takes a folder of translated files as it is, for measuring an older one.
--mutate puts a deliberate mistake into the translation; the test must then FAIL.
"""
import argparse, collections, os, re, shutil, sqlite3, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import step10 as S                                                 # noqa: E402

# name: (file of the translation, old text, new text)
MUTATIONS = {
    'noyield': ('Runtime.HC', '    Yield;\n    sq_breathe_at', '    sq_breathe_at'),
    'nowait': ('Api.HC', 'while (SqApiTurn) {', 'while (FALSE) {'),
    'nointr': ('Runtime.HC', '    *flag=1;\n', ''),
    'nohold': ('Api.HC', 'if (sq_api_depth==1 && BreakLock)', 'if (FALSE)'),
    'nofair': ('Api.HC', 'if (cnts.jiffies<sq_api_waited+SQ_WAITER_MS)', 'if (FALSE)'),
    'deadowner': ('Api.HC', 'TaskValidate(t) && t->task_num==sq_api_owner_num;', 'TRUE;'),
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('group', choices=('gap', 'speed', 'tasks', 'wait', 'kills'))
    ap.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    ap.add_argument('--no-asserts', action='store_true')
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    ap.add_argument('--tree')
    ap.add_argument('--tag', default='')
    ap.add_argument('--seconds', type=int, default=600)
    a = ap.parse_args()
    tag = a.group + ('-noassert' if a.no_asserts else '') + \
        ('-' + a.mutate if a.mutate else '') + a.tag
    S.WORK = os.path.join(S.SQ, 'y-' + tag)
    shutil.rmtree(S.WORK, ignore_errors=True)
    os.makedirs(S.WORK)
    out = a.tree or S.translate(a.ref, asserts=not a.no_asserts)
    if a.mutate:
        file, old, new = MUTATIONS[a.mutate]
        path = os.path.join(out, file)
        text = open(path).read()
        if text.count(old) != 1:
            sys.exit('mutation %s: the text is there %d times' % (a.mutate, text.count(old)))
        open(path, 'w').write(text.replace(old, new))
    base = S.guest_base(out)
    ops = os.path.join(S.WORK, 'Ops.TXT')
    open(ops, 'w').write(a.group + '\n')
    got_file = os.path.join(S.WORK, 'Test.TXT')
    name = 'sy-' + tag[:28]
    job = os.path.join(HERE, 'Yield.HC' if a.group in ('tasks', 'wait', 'kills') else 'Gap.HC')
    fail = []
    if not S.vm(name, base, job, inputs=[(ops, '/Temp/Ops.TXT')],
                outputs=[('/Temp/Test.TXT', got_file)], seconds=a.seconds):
        fail.append('the VM run failed')
    log = S.vm_log(name)
    warned = [x for x in log.split('\n') if 'WARNING' in x]
    if warned:
        fail.append('%d compiler warnings: %s' % (len(warned), warned[0][-100:]))
    if not os.path.exists(got_file):
        print(log[-3000:])
        fail.append('no results')
    else:
        got = open(got_file, 'rb').read().decode('latin-1').split('\n')
        ticks = [[re.sub(r'\+.*', '', x.replace('&', '')) for x in y.split()[1:]]
                 for y in got if y.startswith('W ')]
        got = [x for x in got if not x.startswith('W')]
        print('\n'.join(got))
        if ticks:
            print('in the longest wait there ran, of %d ticks:' % len(ticks))
            count = collections.Counter(k for t in ticks for k in set(t))
            print('   ' + ', '.join('%s %d' % x for x in count.most_common(40)))
            print('   itself: ' + ', '.join('%s %d' % x for x in
                                            collections.Counter(t[0] for t in ticks).most_common(12)))
        if 'END' not in got:
            fail.append('the results are cut off')
        fail += [x for x in got if x.startswith('FAIL')]
    if a.group == 'kills' and not fail:
        rc, lines = S.fsck(os.path.join(S.vms(), name + '.raw'), 63)
        print('fsck.fat: %d' % rc)
        print('\n'.join('   ' + x for x in lines[:30]))
        # lost clusters are the price of a task killed in the middle; two files with one cluster are not
        fail += ['fsck: ' + x for x in lines if re.search('share|shorter|larger|bad|loop', x, re.I)]
    S.drop_vm(name)
    os.remove(base)
    for x in fail:
        print('FAIL:', x)
    print('%s: %s' % (tag, 'FAILED' if fail else 'passed'))
    sys.exit(1 if fail else 0)


if __name__ == '__main__':
    main()
