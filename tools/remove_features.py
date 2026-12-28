"""Take the oracle ("God") features and the Bible out of the original system files.

    python3 tools/remove_features.py UPSTREAM OUT     changed files for the build disc
    python3 tools/remove_features.py UPSTREAM TREE --tree   whole changed source tree, to read or compare

Works like kernel/kernel_overlay.py: every edit asserts that the text it replaces is there the
expected number of times, so a different upstream stops the build. UPSTREAM is only read.

What goes, and why it is safe: see the removal plan in docs/TERMS_AUDIT.md. The system compiles
/Adam each time it starts, so ONE leftover call to a removed function can stop it from starting.
check() therefore looks for every removed name in everything that is left.

OUT gets the changed files (flat, for the disc root) and RemoveC.HC and RemoveD.HC, which copy them
into place and then delete the removed files. Run those AFTER StageC/StageD, before the reboot that
compiles Adam.

NOT TESTED IN A RUNNING SYSTEM YET, and not called by tools/build-image.sh.
"""
import re
import shutil
import sys
from pathlib import Path

args = [a for a in sys.argv[1:] if a != '--tree']
if len(args) != 2:
    sys.exit(__doc__)
UP, OUT = Path(args[0]), Path(args[1])
TREE = '--tree' in sys.argv
changed = {}	# path from the root -> new bytes

def edit(rel, *edits):
    """Each edit is (old, new) or (old, new, how many times old must be there)."""
    t = changed.get(rel) or (UP / rel).read_bytes()
    for e in edits:
        old, new = e[0].encode('latin1'), e[1].encode('latin1')
        want = e[2] if len(e) > 2 else 1
        assert t.count(old) == want, (rel, e[0], t.count(old))
        t = t.replace(old, new)
    changed[rel] = t

def cut(rel, start, end, new=''):
    """Remove from the start text up to, not including, the first end text after it."""
    t = changed.get(rel) or (UP / rel).read_bytes()
    s, e = start.encode('latin1'), end.encode('latin1')
    assert t.count(s) == 1, (rel, start, t.count(s))
    a = t.index(s)
    b = t.index(e, a + len(s))
    changed[rel] = t[:a] + new.encode('latin1') + t[b:]

# ---- 1. The keys: F6, Shift+F6, F7, Shift+F7, and their pull-down entries ----
cut('Adam/DolDoc/DocPutKey.HC', '\t\t  case SC_F6:\n', '\t\t}\n\t      }\n')
cut('Doc/EdPullDown.DD', '  GodWord(', '  IndentIn(')

# ---- 2. The music editor: random tune (comma) and the jukebox "reward" (r) ----
cut('Apps/Psalmody/PsalmodyMain.HC', "\t      case ',':\n", '\t      case CH_CTRLO:\n')
edit('Apps/Psalmody/PsalmodyMain.HC', ('\t"  Random(,\',\');"\n', ''))
cut('Apps/Psalmody/JukeBox.HC', "    } else if (ch=='r') {\n", '    } else if (ch==CH_SPACE||ch==CH_ESC)\n')
edit('Apps/Psalmody/JukeBox.HC', ('  CDirEntry *tmpde;\n  I64 i;\n  U8 *st;\n  CDoc *doc2;\n', '  CDirEntry *tmpde;\n  CDoc *doc2;\n'),
     ("\\tto rate a song.\\n\"\n\t  \"'$$GREEN$$r$$FG$$'\\tto get your reward from God.\\n\");",
      "\\tto rate a song.\\n\");"))
edit('Apps/Psalmody/Help.DD', ('  You can request your reward from God by pressing $FG,2$r$FG$.', ''))

# ---- 3. Bible links. Type 8 and the name "BF" stay reserved: the types are numbered by their
# place in ST_LINK_TYPES, so taking one out would change every type after it. An old BF: link is
# now a bad link, as a link to an unknown book always was.
L = 'Adam/DolDoc/DocLink.HC'
edit(L, ('"BF:haystack_bible_book,needle_str"\n', ''),
     ('#define LK_BIBLE_FIND\t8\n', '#define LK_RETIRED\t8 //"BF:", was Bible links. Keeps the numbers after it.\n'),
     ('      case LK_BIBLE_FIND:\n\tflags=DOCF_PLAIN_TEXT|DOCF_NO_CURSOR;\n\tbreak;\n', ''),
     ('\t  case LK_BIBLE_FIND:\n\t    res=DocFind(doc,*_num,needle_str);\n\t    break;\n', ''),
     ('  U8 *st,*ptr,*src,*filename=NULL', '  U8 *st,*ptr,*filename=NULL'),
     ('      case LK_BIBLE_FIND:\n\tres=StrNew(BIBLE_FILENAME,mem_task);\n\tbreak;\n', ''))
cut(L, '      case LK_BIBLE_FIND:\n\tif (ptr=', '      case LK_FILE_LINE:\n',
    '      case LK_RETIRED:\n\tres=-1;\n\tbreak;\n')
cut(L, '      case LK_BIBLE_FIND:\n\tst=StrNew(link_st+3);', '      default:')
W = 'Adam/DolDoc/DocWidgetWiz.HC'
edit(W, ('\t"$$MU,\\"To Bible chapter line and verse\\",LE=LK_BIBLE_FIND$$\\n"\n', ''))
cut(W, 'class CEdBibleLink\n', 'class ')
cut(W, '      case LK_BIBLE_FIND:\n', '      case LK_DEF:\n')
edit('Adam/DolDoc/MakeDoc.HC', ('#help_index "God"\n#define BIBLE_FILENAME\t"::/Misc/Bible.TXT.Z"\n\n', ''))
edit('HomeKeyPlugIns.HC', ('  U8 *st1,*st2;\n', '  U8 *st2;\n'))
cut('HomeKeyPlugIns.HC', '\t  st1=FileNameAbs(BIBLE_FILENAME);\n', '\t  Free(st2);\n',
    '\t  st2=FileNameAbs(DocPut->filename.name);\n'
    '\t  DocPrint(sys_clip_doc,"$$LK,\\"FL:%s,%d\\"$$",\n\t\tst2,DocPut->cur_entry->y+1);\n')
H = 'Demo/ToHtmlToTXTDemo/ToHtml.HC'
cut(H, 'U8 *URLBibleGateway(U8 *src)\n', 'U8 *TOSLinkCvt1(')
edit(H, ('  static CDoc *bible=NULL;\n  static I64 locks=0;\n', ''))
cut(H, '      case LK_BIBLE_FIND:\n', '      default:\n')

# ---- 4. What opened the Bible file ----
TEXT = '"::/Doc/HolyC.DD.Z"'	# another text that is always there
edit('Demo/MultiCore/Palindrome.HC', ('Palindrome(BIBLE_FILENAME);', f'Palindrome({TEXT});'))
T = 'Misc/OSTestSuite.HC'
cut(T, 'U0 DoNumBible()\n', 'U0 ')
edit(T, ("  TS(\"NumBible\");\tif (DrvIsWritable('~')) DoNumBible;\n", ''),
     ('FileFind(BIBLE_FILENAME)', f'FileFind({TEXT})'))
edit('Doc/DemoIndex.DD', ('$LK,"::/Demo/DolDoc/NumBible.HC"$\n', ''))
edit('Demo/DolDoc/TextDemo.HC', ('\\"Genesis,1:1\\",\\"BF:Genesis,1:1\\"', '\\"Welcome\\",\\"FI:::/Doc/Welcome.DD\\"'),
     ('$LK,"Genesis,1:1",A="BF:Genesis,1:1"$', '$LK,"Welcome",A="FI:::/Doc/Welcome.DD"$'))
edit('Misc/Tour/Tour9.IN', ('::/Misc/Bible.TXT.Z', '::/Doc/HolyC.DD.Z'), ('"new song"', '"function"'))
edit('Misc/Tour/Tour6.IN', ('::/*;!*/Bible.TXT*', '::/*'))
edit('HomeSys.HC', ('/*;!*/Bible.TXT*', '/*'),
     # CalicOS clean start-up (docs/PROTECTION.md, "No more terminal windows"): one window, full
     # screen with no border, showing the start-up screen until Once.HC starts the desktop in it.
     # Command line and safe mode (boot menu 2 and 3) keep TempleOS's two terminals.
     ('U0 StartUpTasks()\n{\n  CTask *user1,*user2;\n  user1=User;\n  user2=User;\n'
      '  WinToTop(user1);\n  WinTileVert;\n',
      'U0 BootLogoDraw(CTask *task,CDC *dc)\n'
      '{//CalicOS start-up screen. Once.HC removes it if the desktop can\'t start.\n'
      '  I64 w=task->pix_width,h=task->pix_height,x=w/2-90,y=h/2-32,i;\n'
      '  dc->color=CYAN;\n  GrRect(dc,0,0,w,h);\n'
      '  dc->color=DKGRAY;\n  GrRect(dc,x+4,y+4,180,64);\n'
      '  dc->color=LTGRAY;\n  GrRect(dc,x,y,180,64);\n'
      '  dc->color=BLUE;\n  GrRect(dc,x+2,y+2,176,14);\n'
      '  dc->color=WHITE;\n  GrPrint(dc,x+8,y+5,"CalicOS");\n'
      '  dc->color=BLACK;\n  GrPrint(dc,x+8,y+28,"Starting");\n'
      '  for (i=0;i<ToI64(tS*3)%8;i++)\n    GrPrint(dc,x+72+i*8,y+28,".");\n'
      '  GrPrint(dc,x+8,y+46,"SHIFT: show messages");\n}\n\n'
      'U0 StartUpTasks()\n{\n  CTask *user1,*user2;\n  user1=User;\n'
      '  if (sys_boot_blk==2 || sys_boot_blk==3) {\n    user2=User;\n'
      '    WinToTop(user1);\n    WinTileVert;\n  } else {\n'
      '    WinBorder(OFF,user1);\n'
      '    WinHorz(0,TEXT_COLS-1,user1);\n    WinVert(0,TEXT_ROWS-1,user1);\n'
      '    user1->draw_it=&BootLogoDraw;\n    WinToTop(user1);\n  }\n'))

# ---- 5. The folder itself is no longer loaded ----
edit('Adam/MakeAdam.HC', ('#include "::/Adam/God/GodExt"\n', ''), ('#include "God/MakeGod"\n', ''))

# ---- 6. Help pages that named the keys or linked to a verse ----
edit('Doc/Features.DD', ('* Oracle in with $FG,2$<F7>$FG$ for words or $FG,2$<SHIFT-F7>$FG$ for passages.'
     '  See $LK,"tongues",A="FI:::/Adam/God/HSNotes.DD"$.\n\n', ''))
cut('Doc/StandBy.DD', '$FG,4$$TX+CX+L+PU+UL,"Tongues"', '$FG,2$<SHIFT-F6>  $FG$God Doodle')
edit('Doc/StandBy.DD', ('$FG,2$<SHIFT-F6>  $FG$God Doodle', ''))
edit('Doc/HelpIndex.DD', ('$LK,"God",A="HI:God"$\n', ''))
edit('Doc/DolDocOverview.DD', ('9)$LK,"Bible Link",A="BF:Acts,2:3"$ The chapter:verse actually just does a text search.\n', ''),
     ('\n10) $LK,"Help Index Link"', '\n9) $LK,"Help Index Link"'), ('\n11) $LK,"Address Link"', '\n10) $LK,"Address Link"'),
     ('\n12) For in-memory', '\n11) For in-memory'))
edit('Doc/Glossary.DD', ('In the Bible, $LK,"Seth",A="BF:Genesis,4:25"$$FG$ is Adam and Eve\'s child.  ', ''))
edit('Doc/Welcome.DD', ('  It\'s Biblical!  See $LK,"Luke,5:37",A="BF:Luke,5:37"$.', ''))
edit('Doc/StdTempleOSPC.DD', ('$LK,"Exodus,25:10-10",A="BF:Exodus,25:10-10"$', 'Exodus 25:10'))
cut('Doc/StdTempleOSPC.DD', '$LK,"Deuteronomy,15:1"', '.  The Commodore', 'Deuteronomy 15:1')
cut('Doc/Credits.DD', ' and $LK,"The King James Bible"', ' from $FG,4$$TX,"Project Gutenberg"')
edit('Doc/FileUtils.DD', ('/*.DD*;!*/Bible*', '/*.DD*;!*/PCIDev*'), ('$FG,2$*/Bible*$FG$', '$FG,2$*/PCIDev*$FG$'))
edit('Doc/ChgLog.DD', ('$LK,"GodWord",A="MN:GodWord"$', 'GodWord'))

GONE_FILES = ['Misc/Bible.TXT', 'Doc/God.DD', 'Demo/DolDoc/NumBible.HC']
GONE_DIR = 'Adam/God'

# ---- Nothing that is left may use what went ----
# Terry's personal account (Demo/AcctExample) is not part of the system, is never compiled at
# start-up, and still has calls to the removed functions. Whether it stays is not decided.
EXEMPT = 'Demo/AcctExample/'

def check():
    names = set()
    for f in (UP / GONE_DIR).glob('*.HC'):
        t = f.read_bytes().decode('latin1')
        names |= set(re.findall(r'^(?:public )?(?:extern )?\w+ \*?(\w+)\(', t, re.M))
        names |= set(re.findall(r'^#define\s+(\w+)', t, re.M)) | set(re.findall(r'"(ST_BIBLE\w+)"', t))
        names |= set(re.findall(r'^(?:public )?class (\w+)', t, re.M))
    names |= {'LK_BIBLE_FIND', 'BIBLE_FILENAME', 'CEdBibleLink', 'NumBible', 'DoNumBible'}
    names.discard('main')
    word = re.compile(r'(?<!\w)(?:' + '|'.join(sorted(names)) + r')(?!\w)|(?<!\w)god\.|Adam/God|Bible\.TXT|A="BF:|\\"BF:|HI:God')
    bad = []
    for f in sorted(UP.rglob('*')):
        rel = f.relative_to(UP).as_posix()
        if (not f.is_file() or f.suffix not in ('.HC', '.HH', '.DD', '.IN', '.PRJ') or rel in GONE_FILES
                or rel.startswith((GONE_DIR + '/', EXEMPT, '.git/'))):
            continue
        t = changed.get(rel) or f.read_bytes()
        for n, line in enumerate(t.decode('latin1').split('\n'), 1):
            m = word.search(line)
            if m and not (rel == 'Doc/ChgLog.DD' and m.group() == 'GodWord'):	#history, plain text
                bad.append(f'{rel}:{n}: {m.group()}')
    assert not bad, 'still used:\n' + '\n'.join(bad)
    # Every cut must take out whole blocks. Compare the brackets of the old and the new text.
    for rel, t in changed.items():
        if rel.endswith('.HC'):
            old = (UP / rel).read_bytes()
            for a, b in (b'{}', b'()', b'[]'):
                assert old.count(a) - old.count(b) == t.count(a) - t.count(b), (rel, chr(a), chr(b))
    return names

names = check()
if TREE:
    assert not OUT.exists(), f'{OUT} exists'
    shutil.copytree(UP, OUT, ignore=shutil.ignore_patterns('.git'))
    for rel, t in changed.items():
        (OUT / rel).write_bytes(t)
    shutil.rmtree(OUT / GONE_DIR)
    for rel in GONE_FILES:
        (OUT / rel).unlink()
else:
    OUT.mkdir(exist_ok=True)
    stage = '//Made by tools/remove_features.py. Run after Stage%C, before the reboot.\n'
    for rel, t in changed.items():
        name = Path(rel).name
        assert not (OUT / name).exists(), f'{name}: two build steps change this file'
        (OUT / name).write_bytes(t)
        stage += f'Copy("T:/{name}","%C:/{rel}.Z");\n'
    # A home folder made earlier can have its own copy, and that one wins over the one in the root.
    # (Its HomeSys.HC can hold the owner's changes and still works, so it is left alone.)
    for name in ('HomeKeyPlugIns.HC',):
        stage += f'if (FileFind("%C:/Home/{name}.Z"))\n  Copy("T:/{name}","%C:/Home/{name}.Z");\n'
    for rel in GONE_FILES:
        stage += f'Del("%C:/{rel}*");\n'
    stage += f'DelTree("%C:/{GONE_DIR}");\n'
    # The folder layout (docs/FILE-LAYOUT.md, decided 28 Dec 2026): the 26 MB word list for the
    # editor's word completion goes (ACInit.HC checks for it, and TempleOS's own distribution
    # left it out too); a leftover text and an empty folder go.
    stage += 'Del("%C:/Adam/AutoComplete/ACDefs.DATA*");\n'
    stage += 'DelTree("%C:/Downloads/TemplarLetters");\nDelTree("%C:/Downloads/Songs");\n'
    for d in 'CD':
        (OUT / f'Remove{d}.HC').write_bytes(stage.replace('%C', d).encode('latin1'))
print(f'{len(changed)} files changed, {len(list((UP / GONE_DIR).iterdir())) + len(GONE_FILES)} removed, '
      f'{len(names)} removed names checked')
