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
    'size-not-written': ('    try\n      SqOsEntry(n);\t\t//after the data', '    try\n      no_warn need;\t\t//after the data'),
    'no-zero-fill-read': ('    MemSet(buf+got,0,amt-got);\n', ''),
    'no-zero-fill-gap': ('    SqOsZero(n,n->dsize,pos);\n', '    no_warn need;\n'),
    'tail-block-not-read': ('    SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);\n    if (wr) {\n      MemCpy(n->bounce,buf,len);',
                            '    if (!wr)\n      SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);\n    if (wr) {\n      MemCpy(n->bounce,buf,len);'),
    'lock-not-released': ('  if (n->reserved==me)\n    n->reserved=NULL;\n', ''),
    'two-writers': ('  if (n->reserved && n->reserved!=me || ', '  if ('),
    'node-leak': ('  Free(n->clus);\n  Free(n->full);\n', '  Free(n->full);\n'),
    # the writes held back
    'held-not-read': ('      MemCpy(buf+(from-pos),n->hold+(from-n->hold_pos),to-from);', '      no_warn end;'),
    'sync-forgets': ('    rc=SqOsFlush(p->node);\n  catch\n    rc=SqOsErr(SQLITE_IOERR_FSYNC);',
                     '    rc=SQLITE_OK;\n  catch\n    rc=SqOsErr(SQLITE_IOERR_FSYNC);'),
    'order-lost': ('  CSqNode *h=sq_os_held;\n  I64 rc=SQLITE_OK;\n',
                   '  CSqNode *h=sq_os_held;\n  I64 rc=SQLITE_OK;\n  if (h) return rc;\n'),
    'delete-first': ('  if (!temp)\n    rc=', '  if (FALSE)\n    rc='),
    'unlock-keeps': ('  if (p->lock>SQLITE_LOCK_SHARED)\n', '  if (FALSE)\n'),
    'killed-loses': ('    try\n      rc=SqOsFlush(n);', '    try\n      rc=SQLITE_OK;'),
    'hold-not-cut': ('\tn->hold_len=size-n->hold_pos;', '\tn->hold_len=old_hold;'),
    'empty-file-exists': ('    return de.size>0;', '    return TRUE;'),
}


# --faults: switches put into the layer, so that a directory write or Del() fails on demand and
# another task can get in where the disk would let it. The texts must be there before and after
# a repair.
SWITCHES = (
    ('U0 SqOsPush(CSqNode *n,I64 c)\n',
     '#define SQ_TEST_FAULTS\nI64 sq_t_fail_entry=0,sq_t_fail_del=0,sq_t_slow=0;\n\n'
     'I64 SqTestDel(U8 *full)\n{\n  I64 res;\n  if (sq_t_fail_del==2)\n    throw(\'Test\');\n'
     '  res=Del(full,FALSE,FALSE,FALSE);\n  if (sq_t_fail_del==1)\n    throw(\'Test\');\n'
     '  return res;\n}\n\nU0 SqOsPush(CSqNode *n,I64 c)\n', 1),
    ('ok=DirNew(d->dv,Fs->cur_dir,&n->de,FALSE);',
     'if (sq_t_slow)\n      Sleep(sq_t_slow);\n    if (sq_t_fail_entry) {\n      sq_t_fail_entry--;\n      ok=FALSE;\n    } else\n'
     '      ok=DirNew(d->dv,Fs->cur_dir,&n->de,FALSE);', 1),
    ('Del(full,FALSE,FALSE,FALSE)<1', 'SqTestDel(full)<1', 1),
    ('  found=FileFind(n->full,&de,FUF_JUST_FILES);\n',
     '  found=FileFind(n->full,&de,FUF_JUST_FILES);\n  if (sq_t_slow)\n    Sleep(sq_t_slow);\n', 1),
    ('    SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);\n',
     '    SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);\n    if (sq_t_slow)\n      Sleep(sq_t_slow);\n', 2),
)


def add_switches(out):
    path = os.path.join(out, 'os_calicos.HC')
    text = open(path).read()
    for old, new, times in SWITCHES:
        found = text.count(old)
        if found < 1 or (times == 1 and found != 1):
            sys.exit('switch: the text is there %d times: %s' % (found, old))
        text = text.replace(old, new)
    open(path, 'w').write(text)


def fault_case(group):
    """(script, the lines it must print). Faults 1 to 7 of the review of os_calicos.HC; 8 is
    what the layer holds back in memory, and when it must be on the disk."""
    script, want = [], []

    def add(cmd, *result):
        script.append(cmd)
        want.extend(result)
    d, rw = 'C:/Temp', 0x106

    def rd(h, size):
        add('S %d' % h, '0 %d' % size)
    if group == 1:      # a write whose directory entry fails
        add('O 0 %d %s/g.db' % (rw, d), '0 2')
        add('W 0 0 100 5', '0')
        add('FAILENTRY 1')
        add('W 0 0 700 5', '0')                  # held back: the error comes with the sync
        add('Y 0', '1034')
        add('DS %s/g.db' % d, '0')
        add('RC 0 0 700 5', '0 1')
        add('Y 0', '0')
        add('DS %s/g.db' % d, '700')
        add('C 0', '0')
        add('O 0 %d %s/g.db' % (rw, d), '0 2')
        rd(0, 700)
        add('RC 0 0 700 5', '0 1')
        add('FAILENTRY 1')                       # extending by truncate
        add('T 0 5000', '1546')
        rd(0, 700)
        add('T 0 5000', '0')
        add('C 0', '0')
        add('O 0 %d %s/g.db' % (rw, d), '0 2')
        rd(0, 5000)
        add('C 0', '0')
    elif group == 2:    # a truncate whose directory entry fails
        for n, size in (('z', 0), ('s', 100)):
            add('O 0 %d %s/%s.db' % (rw, d, n), '0 2')
            add('W 0 0 40000 5', '0')
            add('Y 0', '0')
            add('FAILENTRY 1')
            add('T 0 %d' % size, '1546')
            rd(0, 40000)
            add('RC 0 0 40000 5', '0 1')
            add('T 0 %d' % size, '0')
            add('Y 0', '0')
            add('C 0', '0')
            add('O 0 %d %s/%s.db' % (rw, d, n), '0 2')
            rd(0, size)
            add('W 0 0 %d 5' % (size + 9000), '0')  # the clusters are still usable
            add('RC 0 0 %d 5' % (size + 9000), '0 1')
            add('C 0', '0')
    elif group == 3:    # the task that opened the file ends
        add('O 0 %d %s/t.db' % (rw, d), '0 2')
        add('W 0 0 3000 5', '0')
        add('C 0', '0')
        for how, level in (('END', 2), ('KILL', 4)):
            add('SPAWN 0')
            add('IN 0 O 1 %d %s/t.db' % (rw, d), '0 2')
            add('IN 0 L 1 1', '0')
            add('IN 0 L 1 %d' % level, '0')
            add('O 2 %d %s/t.db' % (rw, d), '0 2')
            add('N', '1')
            add('%s 0' % how)
            add('DROP 1')
            add('JUNK')
            add('L 2 1', '0')                    # the ended task's locks are gone
            add('L 2 2', '0')
            add('L 2 4', '0')
            add('RC 2 10 2000 5', '0 1')
            add('W 2 0 3100 5', '0')
            add('W 2 0 3000 5', '0')
            add('C 2', '0')
            add('N', '0')
        # it closed its own handle; the node it made lives on
        add('SPAWN 0')
        add('IN 0 O 1 %d %s/t.db' % (rw, d), '0 2')
        add('O 2 %d %s/t.db' % (rw, d), '0 2')
        add('IN 0 C 1', '0')
        add('END 0')
        add('JUNK')
        add('RC 2 10 2000 5', '0 1')
        rd(2, 3100)
        add('W 2 0 43100 5', '0')
        add('RC 2 0 43100 5', '0 1')
        add('C 2', '0')
        add('N', '0')
        # the same on a read-only drive, which reads through a CFile
        add('MK B:/t.db 3000 5', '0')
        add('SPAWN 0')
        add('IN 0 O 1 %d B:/t.db' % rw, '0 1')
        add('O 2 %d B:/t.db' % rw, '0 1')
        add('IN 0 C 1', '0')
        add('END 0')
        add('JUNK')
        add('RC 2 10 2000 5', '0 1')
        add('C 2', '0')
        add('N', '0')
        # a file to be deleted at close, whose task ends
        add('SPAWN 0')
        add('IN 0 O 1 %d %s/del.tmp' % (rw | 8, d), '0 2')
        add('END 0')
        add('DROP 1')
        add('O 2 %d %s/t.db' % (rw, d), '0 2')
        add('N', '1')
        add('A 1 %s/del.tmp' % d, '0 0')
        add('C 2', '0')
    elif group == 4:    # a handle opened read-only
        add('O 0 %d %s/r.db' % (rw, d), '0 2')
        add('W 0 0 3000 5', '0')
        add('O 1 %d %s/r.db' % (0x101, d), '0 1')
        add('W 1 0 100 9', '778')
        add('T 1 0', '1546')
        add('T 1 9000', '1546')
        rd(1, 3000)
        add('RC 1 0 3000 5', '0 1')
        add('W 0 0 3100 5', '0')                  # the other handle still may
        add('C 0', '0')
        add('W 1 0 100 9', '778')
        add('RC 1 0 3100 5', '0 1')
        add('C 1', '0')
    elif group == 5:    # Del() fails
        add('O 0 %d %s/x.db' % (rw, d), '0 2')
        add('W 0 0 3000 5', '0')
        add('FAILDEL 2')                         # before anything happened
        add('D %s/x.db' % d, '2570')
        add('FAILDEL 0')
        add('W 0 0 3100 5', '0')
        add('RC 0 0 3100 5', '0 1')
        add('FAILDEL 1')                         # after the entry and the chain are gone
        add('D %s/x.db' % d, '2570')
        add('FAILDEL 0')
        add('W 0 0 100 9', '778')
        rd_gone = '1802 0'
        add('S 0', rd_gone)
        add('O 1 %d %s/x.db' % (rw, d), '0 2')
        rd(1, 0)
        add('C 0', '0')
        add('C 1', '0')
        add('N', '0')
    elif group == 6:    # two tasks at once
        add('O 0 %d %s/q.db' % (rw, d), '0 2')
        add('W 0 0 3000 5', '0')
        add('C 0', '0')
        add('SPAWN 0')
        add('SPAWN 1')
        add('SLOW 50')
        add('GO 0 O 1 %d %s/q.db' % (rw, d))
        add('GO 1 O 2 %d %s/q.db' % (rw, d), '0 2', '0 2')
        add('WAIT 0')
        add('WAIT 1')
        add('N', '1')
        add('GO 0 RC 1 10 100 5')                # both read parts of blocks
        add('GO 1 RC 2 1000 100 5', '0 1', '0 1')
        add('WAIT 0')
        add('WAIT 1')
        add('SLOW 0')
        add('IN 0 L 1 1', '0')
        add('IN 1 L 2 1', '0')
        add('IN 0 L 1 2', '0')
        add('IN 1 L 2 2', '5')
        add('IN 0 C 1', '0')
        add('IN 1 C 2', '0')
        add('N', '0')
        # one node for both, opened one after the other: its block for parts is shared
        add('O 1 %d %s/q.db' % (rw, d), '0 2')
        add('O 2 %d %s/q.db' % (rw, d), '0 2')
        add('SLOW 50')
        add('GO 0 RC 1 10 100 5')
        add('GO 1 RC 2 1000 100 5', '0 1', '0 1')
        add('WAIT 0')
        add('WAIT 1')
        add('SLOW 0')
        add('C 1', '0')
        add('C 2', '0')
        add('END 0')
        add('END 1')
        # a task killed inside the layer must not leave it shut
        add('SPAWN 2')
        add('SLOW 2000')
        add('GO 2 O 1 %d %s/q.db' % (rw, d))
        add('PAUSE 200')
        add('KILL 2')
        add('SLOW 0')
        add('O 3 %d %s/q.db' % (rw, d), '0 2')
        add('C 3', '0')
    elif group == 7:    # a journal whose capitals differ
        add('O 0 %d %s/Case.db' % (rw, d), '0 2')
        add('W 0 0 100 1', '0')
        add('MK %s/CASE.DB-JOURNAL 700 5' % d, '0')
        add('A 0 %s/Case.db-journal' % d, '0 1')
        add('O 1 %d %s/Case.db-journal' % (0x806, d), '0 2')
        rd(1, 700)
        add('RC 1 0 700 5', '0 1')
        add('O 2 %d %s/case.DB-journal' % (0x806, d), '0 2')
        add('N', '2')                            # one node for the journal
        add('C 1', '0')
        add('C 2', '0')
        add('D %s/Case.db-journal' % d, '0')
        add('A 0 %s/Case.db-journal' % d, '0 0')
        add('A 0 %s/CASE.DB-JOURNAL' % d, '0 0')
        add('C 0', '0')
    elif group == 8:    # writes held back in memory
        db, jr, tmp = d + '/v.db', d + '/v.db-journal', d + '/v.tmp'

        def disk(name, size):
            add('DS ' + name, str(size))
        add('O 0 %d %s' % (rw, db), '0 2')
        add('O 1 %d %s' % (0x806, jr), '0 2')
        add('WA 1 0 1000 5', '0')
        disk(jr, 0)
        rd(1, 1000)
        add('A 0 ' + jr, '0 1')                  # it exists, though the disk has no byte of it
        add('RC 1 0 1000 5', '0 1')
        add('WA 0 0 1500 5', '0')                 # another file changes: the older write goes first
        disk(jr, 1000)
        disk(db, 0)
        add('Y 1', '0')
        disk(db, 0)
        add('Y 0', '0')
        disk(db, 1500)
        add('WA 0 1400 600 5', '0')
        add('RC 0 0 2000 5', '0 1')              # partly from the disk, partly from memory
        add('RC 0 1990 10 5', '0 1')
        disk(db, 1500)
        add('O 2 %d %s' % (rw | 8, tmp), '0 2')  # temporary: does not count for the order
        add('WA 2 0 3000 5', '0')
        disk(db, 1500)
        disk(tmp, 0)
        add('RC 2 0 3000 5', '0 1')
        add('FAILENTRY 1')                       # the journal must not go before the change is there
        add('D ' + jr, '778')
        add('A 0 ' + jr, '0 1')
        add('D ' + jr, '0')
        add('A 0 ' + jr, '0 0')
        disk(db, 2000)
        add('C 1', '0')
        add('C 2', '0')
        disk(tmp, -1)
        for level in (1, 2, 4):
            add('L 0 %d' % level, '0')
        add('WA 0 2000 100 5', '0')
        disk(db, 2000)
        add('U 0 1', '0')
        disk(db, 2100)
        add('WA 0 2100 200000 5', '0')            # too large to hold back
        disk(db, 202100)
        add('T 0 2100', '0')
        add('WA 0 2100 100 5', '0')
        add('C 0', '0')
        disk(db, 2200)
        add('SPAWN 0')                           # a task killed with something held back
        add('IN 0 O 1 %d %s' % (rw, db), '0 2')
        add('IN 0 WA 1 2200 100 5', '0')
        add('KILL 0')
        add('DROP 1')
        disk(db, 2200)
        add('O 0 %d %s' % (rw, db), '0 2')
        disk(db, 2300)
        add('RC 0 0 2300 5', '0 1')
        add('WA 0 2300 500 5', '0')               # shortened in the middle of what is held back
        add('T 0 2500', '0')
        rd(0, 2500)
        add('RC 0 0 2500 5', '0 1')
        add('Y 0', '0')
        disk(db, 2500)
        add('WA 0 2500 500 5', '0')               # and before it
        add('T 0 1000', '0')
        disk(db, 1000)
        rd(0, 1000)
        add('WA 0 1000 100 5', '0')
        add('FAILENTRY 1')
        add('Y 0', '1034')                       # kept, and tried again
        add('RC 0 0 1100 5', '0 1')
        add('Y 0', '0')
        disk(db, 1100)
        # a failure stops the files of the same database, and no others
        add('O 1 %d %s' % (0x806, jr), '0 2')
        add('O 2 %d %s/w.db' % (rw, d), '0 2')
        add('WA 1 0 100 5', '0')
        add('FAILENTRY 1')
        add('WA 0 1100 100 5', '778')
        rd(0, 1100)
        add('WA 0 1100 100 5', '0')
        disk(jr, 100)
        add('FAILENTRY 1')
        add('WA 2 0 100 5', '0')
        disk(db, 1100)
        add('RC 0 0 1200 5', '0 1')
        add('Y 2', '0')
        disk(d + '/w.db', 100)
        disk(db, 1100)
        add('Y 0', '0')                          # its own sync tries again
        disk(db, 1200)
        # a journal that failed while another database wrote still goes before its database
        add('WA 1 100 100 5', '0')
        add('FAILENTRY 1')
        add('WA 2 100 100 5', '0')
        add('Y 2', '0')
        disk(jr, 100)
        add('FAILENTRY 1')
        add('WA 0 1200 100 5', '778')
        disk(jr, 100)
        add('WA 0 1200 100 5', '0')
        disk(jr, 200)
        add('Y 0', '0')
        disk(db, 1300)
        add('C 1', '0')
        add('C 2', '0')
        add('C 0', '0')
        add('N', '0')
    elif group == 9:    # the last write of a file fails when it is closed, or its task is killed
        db = d + '/v.db'

        def disk(name, size):
            add('DS ' + name, str(size))
        add('O 0 %d %s' % (rw, db), '0 2')       # a new file: not even its first cluster is there
        add('WA 0 0 1300 5', '0')
        add('FAILENTRY 1')
        add('C 0', '4106')
        add('N', '1')                            # not forgotten
        disk(db, 0)
        add('A 0 ' + db, '0 1')
        add('O 0 %d %s' % (rw, db), '0 2')       # tried again
        disk(db, 1300)
        add('RC 0 0 1300 5', '0 1')
        add('C 0', '0')
        add('N', '0')
        add('SPAWN 0')
        add('IN 0 O 1 %d %s' % (rw, db), '0 2')
        add('IN 0 WA 1 1300 200 5', '0')
        add('KILL 0')
        add('DROP 1')
        add('FAILENTRY 1')
        add('O 0 %d %s' % (rw, db), '0 2')
        disk(db, 1300)
        add('RC 0 0 1500 5', '0 1')              # the next user sees it, though the disk has not got it
        add('Y 0', '0')
        disk(db, 1500)
        add('O 1 %d %s' % (rw, db), '0 2')       # an error at the unlock comes out of the close
        for level in (1, 2, 4):
            add('L 0 %d' % level, '0')
        add('WA 0 1500 100 5', '0')
        add('FAILENTRY 1')
        add('C 0', '2058')
        add('RC 1 0 1600 5', '0 1')
        add('Y 1', '0')
        disk(db, 1600)
        add('WA 1 1600 100 5', '0')              # somebody else replaces the file meanwhile
        add('FAILENTRY 1')
        add('C 1', '4106')
        add('MK %s 300 5' % db, '0')
        add('O 0 %d %s' % (rw, db), '0 2')
        add('S 0', '0 300')
        add('RC 0 0 300 5', '0 1')
        add('WA 0 300 100 5', '0')               # and deleting forgets it
        add('FAILENTRY 1')
        add('C 0', '4106')
        add('D ' + db, '0')
        add('A 0 ' + db, '0 0')
        add('N', '0')
    elif group == 10:   # a database whose own name ends like a journal's
        for name, tail in (('/s-journal', '-journal'), ('/s-mj12', '-journal'),
                           ('/s-journal', '-mj00AB12903')):
            db, jr = d + name, d + name + tail
            kind = 0x806 if tail == '-journal' else 0x4006
            add('O 0 %d %s' % (rw, db), '0 2')
            add('O 1 %d %s' % (kind, jr), '0 2')
            add('WA 1 0 100 5', '0')
            add('FAILENTRY 1')
            add('WA 0 0 100 5', '778')           # not before its journal
            add('WA 0 0 100 5', '0')
            add('DS ' + jr, '100')
            add('C 1', '0')
            add('WA 0 100 100 5', '0')
            add('FAILENTRY 1')
            add('D ' + jr, '778')                # the journal not before the change
            add('A 0 ' + jr, '0 1')
            add('D ' + jr, '0')
            add('DS ' + db, '200')
            add('C 0', '0')
            add('D ' + db, '0')
        add('N', '0')
    elif group == 11:   # the write at an unlock fails
        db = d + '/v.db'
        add('O 0 %d %s' % (rw, db), '0 2')
        add('O 1 %d %s' % (rw, db), '0 2')
        for level in (1, 2, 4):
            add('L 0 %d' % level, '0')
        add('WA 0 0 900 5', '0')
        add('FAILENTRY 1')
        add('U 0 0', '2058')
        add('DS ' + db, '0')
        add('FAILENTRY 1')
        add('L 1 1', '3850')                     # nobody gets in while the disk refuses it
        add('DS ' + db, '0')
        add('L 1 1', '0')                        # and then it is on the disk
        add('DS ' + db, '900')
        add('RC 1 0 900 5', '0 1')
        add('L 1 2', '0')
        add('U 1 0', '0')
        jr = db + '-journal'                     # with a hot journal the lock is given: the rollback needs it
        add('O 2 %d %s' % (0x806, jr), '0 2')
        add('WA 2 0 100 5', '0')
        add('Y 2', '0')
        add('WA 2 100 100 5', '0')               # what a journal could not write is forgotten
        add('FAILENTRY 1')
        add('C 2', '4106')
        add('DS ' + jr, '100')
        for level in (1, 2, 4):
            add('L 0 %d' % level, '0')
        add('WA 0 900 300 5', '0')
        add('FAILENTRY 1')
        add('U 0 0', '2058')
        add('FAILENTRY 1')
        add('L 1 1', '0')
        add('DS ' + db, '900')
        add('RC 1 0 1200 5', '0 1')
        add('L 1 4', '0')
        add('T 1 900', '0')
        add('D ' + jr, '0')
        add('U 1 0', '0')
        add('DS ' + db, '900')
        add('C 1', '0')
        add('C 0', '0')
        add('N', '0')
    elif group == 12:   # the size asked for while another task's change of it is not decided
        db = d + '/v.db'
        add('O 0 %d %s' % (rw, db), '0 2')
        add('O 1 %d %s' % (rw, db), '0 2')
        add('WA 0 0 1000 5', '0')
        add('Y 0', '0')
        add('SPAWN 0')
        add('SLOW 400')
        add('FAILENTRY 1')
        add('GO 0 T 0 500')
        add('PAUSE 150')
        add('S 1', '1546', '0 1000')
        add('WAIT 0')
        add('SLOW 0')
        add('END 0')
        add('C 0', '0')
        add('C 1', '0')
        add('N', '0')
    return script, want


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
    ap.add_argument('--faults', type=int, choices=range(1, 13))
    ap.add_argument('--seconds', type=int, default=400)
    a = ap.parse_args()
    out = S.translate(a.ref)
    if a.faults:
        add_switches(out)
    if a.mutate:
        mutate(out, a.mutate)
    base = S.guest_base(out)
    here = os.path.join(S.WORK, 'os')
    os.makedirs(here, exist_ok=True)
    name = 's10-os'
    qemu, disk, extra, folder = [], None, {}, 'C:/Temp'
    if a.faults:
        script, want = fault_case(a.faults)
        files = {}
    elif a.api:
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
    if a.faults:
        open(os.path.join(here, 'got%d.txt' % a.faults), 'w').write('\n'.join(
            '%d want %s got %s' % (i, w, got[i] if i < len(got) else '-') for i, w in enumerate(want)) + '\n')
    if a.faults:        # not every command prints a line, so lines are compared by place
        script = ['line %d' % i for i in range(len(want))]
        if len(got) > len(want):
            bad.append((len(want), 'extra line', '', got[len(want)]))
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
    elif end[2] != '0' or int(end[3]) > 0 and a.faults != 6:    # 6 kills a task inside an open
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
        rc, text = S.fsck(disk or os.path.join(S.vms(), name + '.raw'), 2048 if disk else 63)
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
