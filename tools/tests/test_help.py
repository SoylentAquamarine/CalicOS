#!/usr/bin/env python3
"""Is the help current? Checks every page in src/System/Help against the source. A few seconds, no
virtual machine:

    python3 -I tools/tests/test_help.py            all pages
    python3 -I tools/tests/test_help.py Tips Boot  only these

What it checks
  1. The document commands: dollar signs in pairs, commands, flags and colours that exist.
  2. Links open something: files, places in files (FF: searches, FA: anchors, FL: line numbers),
     names of functions, classes and constants (MN:), index subjects (HI:), and the folders, files and
     help pages that a button opens.
  3. Paths written in the text exist, as :: C: or / paths, and none has the place it had before
     December 2026.
  4. Functions named in the text exist: Name() and, at the start of an example line, Name;
  5. "Start > ...", "Control Panel > ..." and "Settings > ..." name entries that are there.
  6. Keys written as <CTRL-x>, Ctrl-X, <ALT-x> and so on are handled somewhere in the source.
  7. Old names, from the list OLD_NAMES.
  8. Every page can be reached from the help index or from another page or the source.

What it cannot see
  - Whether a sentence is true. It finds a missing function, not a wrong description of one. After a
    change that a person notices, somebody has to read the page.
  - Whether a key does what the page says, or works in the window the page is about. Only that the
    source handles the key somewhere. Single letters (d for a new folder in Files) aren't checked.
  - Whether a function takes the arguments an example gives it, or an example compiles.
  - Names made while the system runs. "As far as the source can tell" means: found by searching the
    text of the files that the start-up includes, with simple patterns, not with the compiler.
  - Menu entries in windows of programs ("File > Save"), except those in the lists named in 5.
  - How a page looks. A paragraph can still be too wide or have the wrong colour.
  - Links to web pages. They are not opened.
The system has its own check too: LinkChk("::/System/Help/*"); in a terminal looks up every link in the
running system. It needs a started machine, and does not know paths, keys or names in the text.
"""
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'src'
HELP = SRC / 'System/Help'

# Pages that other work owns at the moment. They are checked all the same, but what is wrong in them is
# printed and doesn't fail the test. Take a name out when its page has been repaired.
REPORT_ONLY = {
    'Welcome.DD': 'the main session works on it',
    'Start.DD': 'the main session works on it',
}

# TempleOS may stay where a page says what CalicOS is based on or credits its author. One reason each.
TEMPLEOS_OK = {
    'AboutCalicOS.DD': 'says what CalicOS is based on, with the author and his website',
    'ChgLog.DD': "Terry's change log: names TempleOS versions",
    'Credits.DD': 'credits TempleOS and its author',
    'FAQ.DD': "Terry's answers about TempleOS and how he wrote it",
    'Guide.DD': 'says what CalicOS is based on',
    'HelpIndex.DD': "names Terry's change log",
    'MemOverview.DD': 'says that Terry wrote its history part about TempleOS',
    'HolyC.DD': 'says what Calico C is based on',
    'Start.DD': 'says what CalicOS is based on',
    'Welcome.DD': 'says what CalicOS is based on',
}

# HolyC is called Calico C (docs/TERMS_AUDIT.md). REBRAND.md: historical texts keep the word.
HOLYC_OK = {
    'ChgLog.DD': "Terry's change log",
    'HolyC.DD': 'the language guide says what Calico C is based on',
    'Welcome.DD': 'says what Calico C is based on',
}

# Pages that Terry Davis wrote about his own plans and opinions. None is left: nine were removed on
# 31 December 2026 and Credits.DD was rewritten. A page named here must carry the note, and what it
# says about hardware or keys is not checked against CalicOS.
ESSAYS = set()
ESSAY_NOTE = 'Terry A. Davis wrote this page for TempleOS'

# (pattern, what it is called now, pages where it may stay)
OLD_NAMES = [
    (r'(?<!Terry\'s )\bHolyC\b', 'Calico C', set(HOLYC_OK) | ESSAYS),
    (r'TempleOS|TOS\b', 'CalicOS', set(TEMPLEOS_OK) | ESSAYS),
    (r'Tabby', 'Calico', set()),
    (r'Psalmody|PSalmody', 'Calico Music', set()),
    (r'Downloads\b', 'C:/Tools', set()),
    (r'::/(Demo|Doc|Kernel|Compiler|Adam|Apps|Misc|Tmp)\b(?!\.BIN)', 'the folders under ::/System, ::/Programs and ::/Games', set()),
    (r'(?<![\w/:.])/(Demo|Doc|Kernel|Compiler|Adam|Apps|Misc|Tmp)\b(?![/\w]*\.)',
     'the folders under /System, /Programs and /Games', ESSAYS | {'ChgLog.DD'}),
    (r'\b(FwRules|NetCfg)\.TXT', '/etc/Firewall.TXT, /etc/Network.TXT', set()),
]

# Paths that are not in src/ and are right all the same.
MADE = {
    'Kernel.BIN.C': 'made by the build',
    'System/Compiler/Compiler.BIN': 'made by the build',
    'Home/Registry.HC': 'made at the first start',
    'Temp': 'made at start-up (StartOS.HC)',
    'Temp/CDDVD.ISO.C': 'made when you make a disc image',
    'Temp/CDDVD.ISO': 'made when you make a disc image',
    'Temp/Hello.EFI': 'made by the example on the page',
    'Logs/BootLog.TXT': 'made at start-up (BootLog.HC)',
    'Logs': 'made at start-up (BootLog.HC)',
    'Documents': 'made when files are copied from an old disk (OldDisks.HC)',
    'Home/Ring3': 'made when a program in ring 3 saves something (Host.HC)',
    'etc': 'made at the first start',
    'etc/Settings.TXT': 'made when a setting changes',
    'etc/Network.TXT': 'made when a setting changes',
    'etc/Firewall.TXT': 'made at the first start',
    'etc/Worker.TXT': 'written by hand, to set up the test worker',
    'Logs/Updates.log': 'made by the log (LogFiles.HC)',
    'Logs/Programs.log': 'made by the log (LogFiles.HC)',
    'etc/IDS.TXT': 'made by IDS',
    'etc/IDSEvents.TXT': 'made by IDS',
    'VIDEO.TXT': 'made by Control Panel > Display',
    'TOSLOAD.TXT': 'made by the loader',
    '0000Boot': 'made when the boot loader is installed',
    '0000Boot/OldMBR.BIN.C': 'made when the boot loader is installed',
    '0000Boot/BootMHD2.BIN.C': 'made when the boot loader is installed',
    '0000Boot/0000Kernel.BIN.C': 'made when a disc is made',
}

# Files that examples on a page make, open or invent: "page: path" as written there.
EXAMPLE = re.compile(r'^(C:/Home/(lab|capture|my|New).*|C:/DATA\.ISO|[D-Z]:/.*|B:/Temp|C:/\*|/)$')

# Functions and examples that a page invents on purpose, or that belong to something else.
OWN_WORDS = {
    'DbgOverview.DD': {'FunName'},
    'Drivers.DD': {'MyProbe'},
    'EfiApi.DD': {'Twice'},
    'GraphicsOverview.DD': {'DrawIt'},
    'HolyC.DD': {'AddNums', 'DemoC', 'DemoHolyC', 'SPrintF', 'printf', 'putchar', 'main', 'offset', 'throw',
                 'sizeof', 'this'},
    'Menus.DD': {'Open', 'Save', 'Cut', 'Paste', 'Opt1', 'Opt2', 'About'},
    'Print.DD': {'fprintf'},
    'ScopingLinkage.DD': {'DrawIt', 'GoTo'},
    'Sqlite.DD': {'DrawIt', 'Count'},
}
WORDS = set('main printf putchar if while for switch return sizeof offset defined throw try catch asm '
            'PUSH POP MOV CALL RET1 ADD SUB'.split())

# Loaded when first used, or only if the computer has keys for SSH.
LATER = re.compile(r'^(sqlite3_|Sq|Csqlite3|Ssh(Stop|Rep)$)')

# Not functions: the prompt knows these commands when a person types them (RecycleBin.HC).
TYPED = {'DelGood', 'DelTreeGood'}

# A list of names of devices. Only its commands and links are checked.
TABLES = {'PCIDevices.DD'}

read_cache = {}


def text_of(path):
    """A file as Latin-1 text, without the pictures stored behind the text."""
    if path not in read_cache:
        read_cache[path] = path.read_bytes().split(b'\0')[0].decode('latin-1').replace('\r', '')
    return read_cache[path]


# ---- Documents ----

DOC = HELP.parent / 'Adam/DolDoc/DocInit.HC'


def lst(name):
    body = re.search(r'DefineLstLoad\("%s",((?:\s*"[^"]*")+)\)' % name, text_of(DOC)).group(1)
    return [w for w in ''.join(re.findall(r'"([^"]*)"', body)).split('\\0') if w]


CMDS, FLAGS, LINKS = lst('ST_DOC_CMDS'), lst('ST_DOC_FLAGS'), lst('ST_LINK_TYPES')
COLOURS = set('BLACK BLUE GREEN CYAN RED PURPLE BROWN LTGRAY DKGRAY LTBLUE LTGREEN LTCYAN LTRED LTPURPLE '
              'YELLOW WHITE TRANSPARENT'.split())


class Entry:
    def __init__(self, cmd, line):
        self.cmd, self.line, self.tag, self.args, self.flags = cmd, line, None, {}, []


def split_args(s):
    """Split at commas outside quotes. Raises ValueError when a quote doesn't end."""
    out, cur, i, quote = [], '', 0, False
    while i < len(s):
        c = s[i]
        if c == '\\' and quote:
            cur += s[i:i+2]
            i += 2
            continue
        if c == '"':
            quote = not quote
        if c == ',' and not quote:
            out.append(cur)
            cur = ''
        else:
            cur += c
        i += 1
    if quote:
        raise ValueError('a quote is not closed')
    return out + [cur]


def unquote(s):
    s = s.strip()
    if len(s) > 1 and s[0] == s[-1] == '"':
        return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t', 'd': '$'}.get(m[1], m[1]), s[1:-1])
    return None


def parse(text, wrong):
    """[(line, text)] and [Entry] of a document. wrong(line, what) takes the mistakes."""
    plain, entries, i, line = [], [], 0, 1
    while i < len(text):
        j = text.find('$', i)
        if j < 0:
            j = len(text)
        plain.append((line, text[i:j]))
        line += text.count('\n', i, j)
        if j == len(text):
            break
        if text[j+1:j+2] == '$':
            plain.append((line, '\x01'))      # A real dollar sign
            i = j + 2
            continue
        k, quote = j + 1, False
        while k < len(text) and (quote or text[k] != '$'):
            if text[k] == '\\' and quote:
                k += 1
            elif text[k] == '"':
                quote = not quote
            k += 1
        body = text[j+1:k]
        if k >= len(text) or (body.count('\n') and not re.match(r'(TX|HC|LK|MA)\b', body)):
            wrong(line, 'a dollar sign without its partner: %r' % body[:40])
            i = j + 1
            continue
        i = k + 1
        m = re.match(r'[A-Za-z]+', body)
        cmd = m[0] if m else ''
        if body in COLOURS:
            continue
        if cmd not in CMDS:
            wrong(line, 'no such document command: $%s$' % body[:40])
            continue
        e = Entry(cmd, line)
        try:
            args = split_args(body)
        except ValueError as x:
            wrong(line, '%s: $%s$' % (x, body[:40]))
            continue
        for f in re.findall(r'[+-]([A-Z]+)', args[0]):
            e.flags.append(f)
            if f not in FLAGS:
                wrong(line, 'no such flag %s: $%s$' % (f, body[:40]))
        for n, a in enumerate(args[1:]):
            m = re.match(r'\s*([A-Z]+)=(.*)$', a, re.S)
            if m and m[1] in FLAGS:
                e.args[m[1]] = unquote(m[2]) if m[2].strip()[:1] == '"' else m[2]
            elif n == 0 and unquote(a) is not None:
                e.tag = unquote(a)
            elif a.strip()[:1] == '"':
                wrong(line, 'an argument without its name: $%s$' % body[:40])
            elif m:
                wrong(line, 'no such argument %s: $%s$' % (m[1], body[:40]))
            elif re.fullmatch(r'-?\w+', a.strip()):
                v = a.strip()
                if cmd in ('FG', 'BG', 'FD', 'BD') and not v.isdigit() and v not in COLOURS:
                    wrong(line, 'no such colour: %s' % v)
            else:
                wrong(line, "can't read $%s$" % body[:40])
        entries.append(e)
        if e.tag:
            plain.append((line, e.tag))
        elif cmd == 'LK' and 'A' in e.args:
            plain.append((line, e.args['A']))
        line += body.count('\n')
    return plain, entries


# ---- The source ----

def sources(*tops):
    for top in tops:
        for p in sorted((SRC / top).rglob('*') if (SRC / top).is_dir() else [SRC / top]):
            if p.suffix in ('.HC', '.HH', '.PRJ', '.IN') and 'Sqlite' not in p.parts:
                yield p


def loaded():
    """Files that the kernel, the compiler and the start-up include, by following #include."""
    todo = [SRC / 'System/Kernel/Kernel.PRJ', SRC / 'System/Compiler/Compiler.PRJ', SRC / 'StartOS.HC',
            SRC / 'System/StartUp/Once.HC', SRC / 'Once.HC']
    done = set()
    while todo:
        p = todo.pop()
        if p in done:
            continue
        done.add(p)
        for name in re.findall(r'(?:#include\s*|ExeFile\(|AdamFile\()\\*"([^"\\]+)', re.sub(r'//.*', '', text_of(p))):
            todo += [q for q in [find(name, p.parent)] if q and q.is_file()]
    return done


def find(name, base=SRC):
    """The file or folder that a path in the help means, or None. As the system does it: with or without
    .Z, and in the parent folders when it isn't found."""
    name = re.sub(r'^(::|[CD]:)', '', name.strip())
    if name.startswith('~'):
        base, name = SRC / 'Home', name[1:].lstrip('/')
    elif name.startswith('/'):
        base, name = SRC, name.lstrip('/')
    if name.endswith('.Z'):
        name = name[:-2]
    name = name.rstrip('/')
    tries = [name] + [name + e for e in ('.HC', '.HH', '.IN', '.DD', '.PRJ')]
    start = base / name if name else base
    leaf, folder = start.name, start.parent
    if not name:
        return base
    for t in tries:
        if (base / t).exists():
            return base / t
    if not folder.is_dir():
        return None
    while SRC in folder.parents or folder == SRC:
        for e in ('', '.HC', '.HH', '.IN', '.DD', '.PRJ'):
            if (folder / (leaf + e)).is_file():
                return folder / (leaf + e)
        folder = folder.parent
    return None


def exists(name, base=SRC):
    bare = re.sub(r'\.Z$', '', re.sub(r'^(::|[CD]:)?/', '', name)).rstrip('/')
    bare = re.sub(r'^~/?', 'Home/', bare).rstrip('/')
    return bare in MADE or find(name, base) is not None


TYPE = r'(?:[UI](?:0|8|16|32|64)i?|F64|Bool|C[A-Z]\w*|class|union)'


def symbols(files):
    """Names a document can link to with MN:"""
    out = set()
    for p in files:
        t = re.sub(r'//.*', '', text_of(p))
        out |= set(re.findall(r'^\s*#define\s+(\w+)', t, re.M))
        out |= set(re.findall(r'^\s*(?:[A-Z]\w*\s+)*(\w+)::(?!/)', t, re.M))
        out |= set(re.findall(r'(?:DefineLstLoad|DefineLoad|DefinePrint|HashDefineLstAdd)\(\s*"(\w+)"', t))
        out |= set(re.findall(r'\b(?:class|union)\s+(\w+)', t))
        out |= set(re.findall(r'^(?:\w+[ \t]+)*?%s[ \t]+\**(\w+)[ \t]*\(' % TYPE, t, re.M))
        for m in re.finditer(r'^(?:\w+[ \t]+)*?%s[ \t]+(?:[ \t]*\**[ \t]*)(\w+[^;{]*?)[;{]' % TYPE, t, re.M | re.S):
            decl = m[1]
            head = re.match(r'\w+', decl)[0]
            out.add(head)
            if '(' not in decl:
                for part in re.sub(r'\[[^\]]*\]|=[^,]*', '', decl).split(','):
                    n = re.match(r'[\s*]*(\w+)', part)
                    if n:
                        out.add(n[1])
        out |= set(re.findall(r'\b%s\s*\(\*+\s*(\w+)\)' % TYPE, t))
        out |= set(re.findall(r'^\s*(?:public\s+)?_?(?:extern|import)\s+(?:\w+\s+)*?\**(\w+)\s*\(', t, re.M))
        out |= set(re.findall(r'\b_(?:extern|import)\s+\w+\s+(?:\w+\s+)*?\**(\w+)\s*\(', t))
        # Declarations of several names over several lines, and variables after a class
        for m in re.finditer(r'^}\s*([\w, *\[\]]+);', t, re.M):
            out |= set(re.findall(r'\w+', m[1]))
    return out


def topics(files):
    """All index subjects, with their upper levels"""
    out = set()
    for p in files:
        for body in re.findall(r'#help_index\s+"([^"]*)"', text_of(p)):
            for t in body.split(';'):
                parts = t.split('/')
                out |= {'/'.join(parts[:n+1]).lower() for n in range(len(parts))}
    return out


def key_names():
    """Keys the source handles: ('CTRL', 'A') and so on. Not tied to one window."""
    out = set()
    everything = [text_of(p) for p in sources('System', 'Games', 'Programs', 'StartOS.HC', 'HomeKeyPlugIns.HC', 'HomeSys.HC')
                  if 'Compiler' not in p.parts]
    everything += [text_of(p) for p in HELP.glob('*PullDown.DD')]
    joined = '\n'.join(everything)
    out |= {('CTRL', c) for c in re.findall(r'CH_CTRL([A-Z])\b', joined)}
    out |= {('CTRL-ALT', c) for c in re.findall(r"CtrlAltCBSet\('(.)'", joined)}
    alt = text_of(SRC / 'HomeKeyPlugIns.HC')
    for c in re.findall(r"case '(.)':", alt):
        out.add(('ALT-SHIFT' if c.isupper() else 'ALT', c.upper()))
    out |= {('ALT', 'F%s' % n) for n in re.findall(r'case SC_F(\d+)', alt)}
    out |= {('ALT', 'BACKSPACE'), ('CTRL', 'SPACE'), ('CTRL-ALT', 'DEL')}
    for n, name in (('INS', 'INS'), ('DELETE', 'DEL'), ('CURSOR_LEFT', 'LEFT'), ('CURSOR_UP', 'UP')):
        if 'SC_' + n in joined:
            out |= {(m, name) for m in ('CTRL', 'SHIFT', 'ALT')}
    out |= {(m, 'F%d' % n) for m in ('', 'SHIFT', 'CTRL', 'CTRL-SHIFT') for n in range(1, 13)
            if re.search(r'SC_F%d\b' % n, joined) or m.startswith('CTRL') and n <= 10}
    out |= {(m, str(n)) for m in ('CTRL', 'CTRL-SHIFT') for n in range(10)}
    return out


def menu_entries():
    desk = text_of(SRC / 'System/Desktop/Classic.HC')
    def names(var):
        return [e.rstrip('.') for e in re.findall(r'"([^"]*)"', re.search(r'U8 \*%s\[\w+\]={([^}]*)}' % var, desk)[1])]
    icons = set()
    for p in sources('System'):
        icons |= set(re.findall(r'^\s*SettingAdd\("([^"]+)"', text_of(p), re.M))
    icons |= {'All settings'}
    return {'Start': set(names('smNames')) | {'the start menu'}, 'Programs': set(names('smProg')),
            'Development': set(names('smDev')), 'System': set(names('smSys')), 'Control Panel': icons,
            'Settings': icons}


KEY = re.compile(r'<((?:(?:CTRL|ALT|SHIFT)[- ])+)([^>\s-]+)>|'
                 r'(?<![\w<-])((?:(?:Ctrl|Alt|Shift|CTRL|ALT|SHIFT)-)+)([A-Za-z][\w]*|\d)(?![\w-])')
KEY_ALIAS = {'DELETE': 'DEL', 'INSERT': 'INS', 'RIGHT': 'LEFT', 'DOWN': 'UP', 'CURSOR': 'LEFT'}
KEY_GENERAL = {'KEY', 'KEYS', 'LETTER', 'FUNCTION', 'DIGIT', 'FN', 'N', 'FUN', 'ESC', 'SPACE', 'ENTER', 'LEFTDRAG', 'DRAG',
               'LEFT-MOUSE-DRAG', 'MOUSE', 'SHIFT', 'TAB', 'CLICK', 'CURSOR'}


class Source:
    """Read once, for all pages"""
    def __init__(self):
        self.loaded = loaded()
        self.now = symbols(self.loaded)
        self.all = symbols(list(sources('System', 'Programs', 'Games', 'StartOS.HC', 'HomeSys.HC', 'HomeWrappers.HC',
                                        'HomeKeyPlugIns.HC', 'HomeLocalize.HC', 'Once.HC')))
        self.now |= {t for t in TYPED if '"%s"' % t in text_of(SRC / 'System/Adam/ABlkDev/RecycleBin.HC')}
        for word in re.findall(r'\b(?:OPCODE|KEYWORD|ASM_KEYWORD)\s+(\w+)', text_of(SRC / 'System/Compiler/OpCodes.DD')):
            self.now.add(word)
        self.topics = topics(self.loaded)
        self.keys = key_names()
        self.menus = menu_entries()


def strip(path):
    """The searchable words of a document or source file, one string for each entry"""
    out = []
    plain, _ = parse(text_of(path), lambda *a: None)
    return ''.join(t for _, t in plain).replace('\x01', '$')


def check_link(src, link, page, wrong, line):
    kind, rest = 'FI', link
    if len(link) > 3 and link[2] == ':' and link[:2] in LINKS:
        kind, rest = link[:2], link[3:]
    if kind == 'MN':
        if rest not in src.now:
            wrong(line, 'link to %s: %s' % (rest, 'not loaded at start-up' if rest in src.all else 'no such name'))
        return
    if kind == 'HI':
        if rest.lower() not in src.topics:
            wrong(line, 'link to the index subject %s: there is none' % rest)
        return
    if kind in ('AD', 'DN'):
        return
    name, needle = rest, None
    if kind in ('FF', 'FA', 'FL', 'PF', 'PL'):
        if ',' not in rest:
            return wrong(line, 'link %s: what to look for is missing' % link)
        name, needle = rest.rsplit(',', 1)
    path = find(name, HELP)
    if not path or path.is_dir():
        if not exists(name, HELP):
            wrong(line, 'link to %s: no such file' % name)
        return
    if kind in ('FF', 'PF'):
        count = 1
        m = re.match(r'(.*):(\d+)$', needle, re.S)
        if m:
            needle, count = m[1], int(m[2])
        if strip(path).lower().count(needle.lower()) < count:
            wrong(line, 'link into %s: "%s" is not there' % (name, needle))
    elif kind == 'FA':
        if not any(e.cmd == 'AN' and e.args.get('A') == needle for e in parse(text_of(path), lambda *a: None)[1]):
            wrong(line, 'link into %s: no anchor %s' % (name, needle))
    elif kind in ('FL', 'PL') and int(needle) > text_of(path).count('\n') + 1:
        wrong(line, 'link into %s: it has no line %s' % (name, needle))


def check_macro(src, macro, wrong, line):
    for path in re.findall(r'(?:Cd|Type|Ed|Dir|InFile)\(\\*"((?:::|~|/)[^"\\]*)', macro) + \
            re.findall(r'#include \\*"([^"\\]*)', macro):
        if not exists(path):
            wrong(line, 'a button opens %s: not there' % path)
    for page in re.findall(r'Guide\("(\w+)"\)', macro):
        if not (HELP / (page + '.DD')).is_file():
            wrong(line, 'a button opens the help page %s: not there' % page)
    for name in re.findall(r'(?:^|;)\s*([A-Z]\w+)', macro):
        if name not in src.now:
            wrong(line, 'a button runs %s: no such name' % name)


def check_text(src, page, plain, own, wrong):
    whole = ''.join(t for _, t in plain)
    starts, n = [], 0
    for line, t in plain:
        starts.append((n, line))
        n += len(t)

    def line_at(pos):
        best = 1
        for s, line in starts:
            if s > pos:
                break
            best = line + whole.count('\n', s, pos)
        return best

    for pattern, new, ok in OLD_NAMES:
        if page in ok:
            continue
        for m in re.finditer(pattern, whole):
            wrong(line_at(m.start()), 'old name %s, now %s' % (m[0], new))
    if page in ESSAYS:
        if ESSAY_NOTE not in whole.replace('\n', ' '):
            wrong(1, 'the note that Terry wrote this page for TempleOS is missing')
        return
    if page == 'ChgLog.DD' or page in TABLES:
        return
    for m in re.finditer(r'(?<![\w"/.:])((?:::|[A-Z]:)/|~/|/)([A-Za-z0-9][\w/.*\-]*|\*)?', whole):
        path = m[0].rstrip('.,')
        if m[1] == '/' and not re.match(r'/(System|Programs|Games|Home|Temp|etc|Logs|0000Boot|Tools|Kernel)\b', path):
            continue
        if '*' in path:
            path = path[:path.index('*')].rsplit('/', 1)[0]
        if not EXAMPLE.match(path) and not exists(path):
            wrong(line_at(m.start()), 'names %s: not there' % path)
    for m in re.finditer(r'(?<![\w&.>])([A-Za-z_]\w*)\(', whole):
        name = m[1]
        if name in WORDS or name in own or name in src.now or LATER.match(name) or not re.search(r'[a-z]', name) or \
                name in OWN_WORDS.get(page, ()) or not name[0].isupper():
            continue
        wrong(line_at(m.start()), 'names %s(): %s' % (name, 'not loaded at start-up' if name in src.all else 'no such function'))
    for m in re.finditer(r'(?:^|(?<=; )|(?<=[a-z] ))([A-Z][A-Za-z0-9]*[a-z][A-Za-z0-9]*);', whole, re.M):
        if m[1] not in src.now and m[1] not in own and not LATER.match(m[1]) and m[1] not in src.menus and m[1] not in OWN_WORDS.get(page, ()) \
                and page not in ('MemOverview.DD',):
            wrong(line_at(m.start()), 'names %s; : no such function' % m[1])
    for m in re.finditer(r'\b(Start|Control Panel|Settings) > ([^\n.,;:)]*)', whole):
        where, rest = m[1], m[2].replace('\x01', '$')
        menu = src.menus[where]
        for _ in range(4):
            hit = [e for e in sorted(menu, key=len, reverse=True) if rest.lower().startswith(e.lower())]
            if not hit:
                wrong(line_at(m.start()), '"%s > %s": no such entry' % (where, rest[:30]))
                break
            rest = rest[len(hit[0]):].lstrip()
            if not rest.startswith('> ') or hit[0] not in src.menus:
                break
            where, rest = hit[0], rest[2:]
            menu = src.menus[where]
    for m in KEY.finditer(whole):
        mods = re.findall(r'CTRL|ALT|SHIFT', (m[1] or m[3]).upper())
        key = (m[2] or m[4])
        shifted = len(key) == 1 and key.isupper() and m[1] and 'SHIFT' not in mods and 'ALT' in mods
        key = KEY_ALIAS.get(key.upper(), key.upper())
        if key in KEY_GENERAL or key.lower() in ('key', 'keys', 'letter'):
            continue
        order = [k for k in ('CTRL', 'ALT', 'SHIFT') if k in mods]
        tries = ['-'.join(order), '-'.join(k for k in order if k != 'SHIFT')]
        if order == ['CTRL', 'SHIFT']:
            tries.append('CTRL-SHIFT')
        if order == ['ALT', 'SHIFT'] or shifted and order == ['ALT']:
            tries = ['ALT-SHIFT']
        if not any((t, key) in src.keys for t in tries):
            wrong(line_at(m.start()), 'key %s: nothing in the source handles it' % m[0])


def check(names=()):
    """{page: [(line, what)]}"""
    src, out, linked = Source(), {}, set()
    for path in sorted(HELP.glob('*.DD')):
        page = path.name
        found = []
        wrong = lambda line, what, found=found: found.append((line, what))
        plain, entries = parse(text_of(path), wrong)
        if page.endswith('PullDown.DD'):
            entries, plain = [], []         # Tables for the program, not text for people
        whole = ''.join(t for _, t in plain)
        own = set(re.findall(r'\b%s\s+\**(\w+)\(' % TYPE, whole)) | set(re.findall(r'\(\*(\w+)\)', whole))
        for e in entries:
            if e.cmd == 'LK' or 'L' in e.flags:
                link = e.args.get('A', e.tag)
                if link:
                    check_link(src, link, page, wrong, e.line)
                    name = re.sub(r'^(FI|FF|FA|FL):', '', link).split(',')[0]
                    hit = find(name, HELP)
                    if hit and hit.parent == HELP and hit != path:
                        linked.add(hit.name)
            for a in ('LM', 'RM'):
                if a in e.args:
                    check_macro(src, e.args[a], wrong, e.line)
                    linked |= {n + '.DD' for n in re.findall(r'Guide\("(\w+)"\)', e.args[a])}
            if 'D' in e.args and e.args['D'] not in src.now:
                wrong(e.line, 'shows the value %s: no such name' % e.args['D'])
        check_text(src, page, plain, own, wrong)
        out[page] = sorted(set(found))
    code = '\n'.join(text_of(p) for p in sources('System', 'Programs', 'Games'))
    code += '\n' + text_of(SRC / 'Once.HC')     # The first terminal shows Customize.DD
    for page in out:
        stem = page[:-3]
        if page not in linked and not re.search(r'(Help/%s\b|#help_file "[^"]*\b%s")' % (stem, stem), code):
            out[page].append((1, 'no page links to this one, and nothing in the source opens it'))
    if names:
        out = {p: f for p, f in out.items() if p[:-3] in names or p in names}
    return out


class HelpTest(unittest.TestCase):
    def test_help(self):
        bad = 0
        for page, found in check().items():
            for line, what in found:
                note = '  (known: %s)' % REPORT_ONLY[page] if page in REPORT_ONLY else ''
                print('%s:%d: %s%s' % (page, line, what, note))
                bad += page not in REPORT_ONLY
        self.assertEqual(bad, 0, '%d mistakes in the help, listed above' % bad)

    def test_the_test(self):
        """The checks notice what they are for"""
        src, page = Source(), 'Menus.DD'
        def look(text):
            found = []
            wrong = lambda line, what: found.append(what)
            plain, entries = parse(text, wrong)
            for e in entries:
                if e.cmd == 'LK':
                    check_link(src, e.args.get('A', e.tag), page, wrong, e.line)
                if 'LM' in e.args:
                    check_macro(src, e.args['LM'], wrong, e.line)
            check_text(src, page, plain, set(), wrong)
            return found
        good = ['$LK,"x",A="MN:Print"$', '$LK,"FAT",A="FI:::/System/Help/FAT.DD"$', 'Press <CTRL-ALT-t>. It costs $$5.',
                '$LK,"x",A="FF:::/StartOS.HC,WallPaperInit"$', 'Start > System > Messages', 'Dir("*");', '$MA,"x",LM="Dir;\\n"$',
                'Settings > Firewall', '::/System/Kernel and C:/Games', '$TX+CX,"Title"$', '$LK,"x",A="HI:Memory"$']
        bad = ['$LK,"x",A="MN:PrintNot"$', '$LK,"x",A="FI:::/System/Help/Gone.DD"$', 'Press <CTRL-ALT-q>.', 'It costs $5.\n',
               '$LK,"x",A="FF:::/StartOS.HC,WallPaperGone"$', 'Start > System > Nothing', 'DirGone("*");',
               '$MA,"x",LM="Cd(\\"::/Gone\\");"$', 'Settings > Gone', '::/System/Gone', '$TX+QQ,"Title"$', '$LK,"x",A="HI:Gone"$',
               '$ZZ,1$', '$TX,"open$', 'C:/Downloads', 'the TempleOS way', 'HolyC', '::/Demo', '/Apps']
        for text in good:
            self.assertEqual(look(text), [], text)
        for text in bad:
            self.assertTrue(look(text), text)


if __name__ == '__main__':
    if len(sys.argv) > 1 and not sys.argv[1].startswith('-'):
        for p, f in check(sys.argv[1:]).items():
            for at, what in f:
                print('%s:%d: %s' % (p, at, what))
    else:
        unittest.main()
