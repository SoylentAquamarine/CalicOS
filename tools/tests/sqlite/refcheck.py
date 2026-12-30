#!/usr/bin/env python3
"""Count in the original the C forms Probe.HC found Calico C can't take as they are.

    refcheck.py --ref ~/sqlite-work/sqlite-ref OUTDIR

Reads sqlite3.c (never copies it) with the first version's options, prints the counts and
writes OUTDIR/Names.HC: a job for vm.sh that looks every name of the original up in the
system's symbol table (result in C:/Temp/Test.TXT). OUTDIR must be outside git's reach.
"""
import argparse, collections, hashlib, os, sys
from clang.cindex import Index, CursorKind as K, TypeKind as T, TranslationUnit

SHA = 'd16663a4682aed21b2e595c68d94758b94c1efba655636093cf18f12b4c1df5a'
OPTS = ['SQLITE_' + o for o in '''OS_OTHER=1 THREADSAFE=0 MAX_MMAP_SIZE=0 OMIT_LOAD_EXTENSION
 DEFAULT_MEMSTATUS=0 TEMP_STORE=3 OMIT_DEPRECATED OMIT_SHARED_CACHE OMIT_AUTOINIT OMIT_WAL
 OMIT_JSON OMIT_VIRTUALTABLE OMIT_UTF16 OMIT_DESERIALIZE OMIT_TRACE OMIT_PROGRESS_CALLBACK
 OMIT_AUTHORIZATION OMIT_LOOKASIDE OMIT_INCRBLOB OMIT_GET_TABLE OMIT_COMPLETE
 OMIT_TCL_VARIABLE OMIT_COMPILEOPTION_DIAGS'''.split()]
DECLS = (K.VAR_DECL, K.PARM_DECL, K.FIELD_DECL, K.FUNCTION_DECL, K.STRUCT_DECL, K.UNION_DECL,
         K.TYPEDEF_DECL)


def is_fnptr(t):
    t = t.get_canonical()
    return t.kind == T.POINTER and t.get_pointee().kind in (T.FUNCTIONPROTO, T.FUNCTIONNOPROTO)


def has_fnptr_value(n, src):
    """does this initialiser name a function?"""
    if n.kind == K.DECL_REF_EXPR and n.referenced and n.referenced.kind == K.FUNCTION_DECL:
        return True
    return any(has_fnptr_value(c, src) for c in n.get_children())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', required=True)
    ap.add_argument('out')
    a = ap.parse_args()
    path = os.path.join(a.ref, 'sqlite-amalgamation-3550000', 'sqlite3.c')
    src = open(path, 'rb').read()
    if hashlib.sha256(src).hexdigest() != SHA:
        sys.exit('refcheck: not the pinned sqlite3.c')
    tu = Index.create().parse(path, ['-D' + o for o in OPTS],
                              options=TranslationUnit.PARSE_DETAILED_PROCESSING_RECORD)
    count = collections.Counter()
    floats, names = set(), {}

    def text(n):
        return src[n.extent.start.offset:n.extent.end.offset]

    def walk(n, parent, in_fn, switch_level):
        k = n.kind
        if k in DECLS and n.spelling and n.spelling.isidentifier():
            names.setdefault(n.spelling, k.name.split('_')[0].lower())
        if k == K.FUNCTION_DECL and n.is_definition():
            count['functions'] += 1
            if n.result_type.get_canonical().kind == T.RECORD:
                count['function returning a structure'] += 1
            count['structure parameter passed by value'] += sum(
                c.type.get_canonical().kind == T.RECORD for c in n.get_arguments())
            in_fn = True
        kids = list(n.get_children())
        if k in (K.CASE_STMT, K.DEFAULT_STMT):
            # Allowed: in the switch's own braces, or under another case there.
            if switch_level != 'body':
                count['case/default inside a block, if or loop'] += 1
        elif k == K.SWITCH_STMT:
            count['switch'] += 1
            for c in kids:
                if c.kind == K.COMPOUND_STMT:
                    for d in c.get_children():
                        walk(d, c, in_fn, 'body')
                else:
                    walk(c, n, in_fn, 'no')
            return
        elif k == K.FOR_STMT:
            t = text(n)
            head = t[t.find(b'('):].split(b';')
            if len(head) > 2 and not head[1].strip():
                count['for without a condition'] += 1
        elif k == K.FLOATING_LITERAL:
            t = text(n).decode(errors='replace')
            if t[:1].isdigit() or t[:1] == '.':
                floats.add(t)
        elif k == K.VAR_DECL:
            init = [c for c in kids if c.kind == K.INIT_LIST_EXPR]
            t = n.type.get_canonical()
            array = t.kind in (T.CONSTANTARRAY, T.INCOMPLETEARRAY)
            static = not in_fn or n.storage_class.name == 'STATIC'
            where = 'static or global' if static else 'local'
            if array and is_fnptr(t.get_array_element_type()):
                count['array of function pointers, ' + where] += 1
            if init and not static:
                count['local array or struct with {initialiser}'] += 1
            if array and b'[]' in text(n).split(b'=')[0]:
                count['array declared with [], ' + where] += 1
            if init and array and t.kind == T.CONSTANTARRAY:
                if len(list(init[0].get_children())) < t.get_array_size():
                    count['array with fewer values than places, ' + where] += 1
            if init and static and has_fnptr_value(init[0], src):
                count['table naming functions, ' + where] += 1
        elif k == K.INIT_LIST_EXPR and n.type.get_canonical().kind == T.RECORD:
            if len(kids) < len(list(n.type.get_canonical().get_fields())):
                count['struct with fewer values than members'] += 1
        if k == K.BINARY_OPERATOR and len(kids) == 2 and \
                n.type.get_canonical().kind == T.RECORD:
            count['struct assignment'] += 1
        if k == K.FIELD_DECL:
            t = n.type.get_canonical()
            if t.kind == T.CONSTANTARRAY and is_fnptr(t.get_array_element_type()):
                count['member array of function pointers'] += 1
        level = switch_level
        if k not in (K.CASE_STMT, K.DEFAULT_STMT):
            level = 'no'
        for c in kids:
            walk(c, n, in_fn, level)

    for c in tu.cursor.get_children():
        if c.kind == K.MACRO_DEFINITION:
            if c.location.file and c.spelling.isupper():
                names.setdefault(c.spelling, 'macro')
        else:
            walk(c, tu.cursor, False, 'no')
    for what, n in sorted(count.items()):
        print('%6d  %s' % (n, what))
    print('floating literals: %d different: %s' % (len(floats), ' '.join(sorted(floats))))
    print('names to look up:', len(names))

    os.makedirs(a.out, exist_ok=True)
    listing = '\n'.join('%s %s' % (kind, name) for name, kind in sorted(names.items())
                        if not name.startswith('__'))
    with open(a.out + '/Names.TXT', 'w') as f:
        f.write(listing + '\n')
    with open(a.out + '/Names.HC', 'w') as f:
        f.write(JOB)


JOB = r'''//Made by refcheck.py. Which names of the original does CalicOS already know?
U8 nm_out[0x40000];

U0 NmRun()
{
  I64 size,n=0,hits=0;
  U8 *list=FileRead("C:/Temp/Names.TXT",&size),*p=list,*kind,*name;
  CHashSrcSym *h;
  while (*p) {
    kind=p;
    while (*p!=' ')
      p++;
    *p++=0;
    name=p;
    while (*p && *p!='\n')
      p++;
    if (*p)
      *p++=0;
    n++;
    if (h=HashFind(name,Fs->hash_table,-1)) {
      hits++;
      CatPrint(nm_out,"%s %s %Z\n",kind,name,HashTypeNum(h),"ST_HTT_TYPES");
    }
  }
  CatPrint(nm_out,"%d names, %d known to the system\nNAMES-END\n",n,hits);
  FileWrite("C:/Temp/Test.TXT",nm_out,StrLen(nm_out));
  Free(list);
}

NmRun;;
'''

if __name__ == '__main__':
    main()
