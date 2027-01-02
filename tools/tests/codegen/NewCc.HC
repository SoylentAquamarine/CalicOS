//NewCc.HC - runs test programs with another compiler than the installed one, loaded for this task only. For the
//test worker: see worker_jobs.py --compiler. The compiler is Cc.BIN in the current folder, unpacked.
CCmpCtrl *(*cc_new)(U8 *buf,I64 flags,U8 *filename)=NULL;
U0 (*cc_del)(CCmpCtrl *cc)=NULL;
I64 (*cc_lex)(CCmpCtrl *cc)=NULL;
U8 *(*cc_stmt)(CCmpCtrl *cc,I64 *_type,I64 cmp_flags)=NULL;

I64 CcSym(CHashTable *h,U8 *name)
{
  CHashExport *e=HashSingleTableFind(name,h,HTT_EXPORT_SYS_SYM);
  if (!e) throw('NoSym');
  return e->val;
}

Bool CcExe(U8 *buf,U8 *name)
{//ExePutS, but the kernel's ExeCmdLine would call the installed compiler.
  CCmpCtrl *cc=(*cc_new)(buf,CCF_DONT_FREE_BUF,name);
  I64 type;
  U8 *mc;
  Bool ok=FALSE;
  QueIns(cc,Fs->last_cc);
  try {
    (*cc_lex)(cc);
    while (cc->token) {
      cc->flags&=~CCF_HAS_MISC_DATA;
      mc=(*cc_stmt)(cc,&type,CMPF_PRS_SEMICOLON);
      if (mc!=INVALID_PTR) {
	Call(mc);
	if (!(cc->flags&CCF_HAS_MISC_DATA)) Free(mc);
      }
    }
    ok=TRUE;
  } catch
    Fs->catch_except=TRUE;
  QueRem(cc);
  if (ok) (*cc_del)(cc);
  return ok;
}

Bool CcLoad(U8 *bin,CHashTable *h)
{//h is Fs's own hash table now. The new compiler's types go behind it, adam's chain gets its old end back.
  CHashTable *a=adam_task->hash_table,*old=a->next,*n;
  U8 *dir=DirCur;
  Cd("C:/System/Compiler");	//It reads OpCodes.DD from there
  bin=Load(bin);
  Cd(dir);
  Free(dir);
  if (!bin) {
    a->next=old;
    return FALSE;
  }
  n=a->next;
  a->next=old;
  if (n==old) return FALSE;
  n->next=h->next;
  h->next=n;
  cc_new=CcSym(h,"CmpCtrlNew");
  cc_del=CcSym(h,"CmpCtrlDel");
  cc_lex=CcSym(h,"Lex");
  cc_stmt=CcSym(h,"LexStmt2Bin");
  return TRUE;
}

I64 CcJoin(CHashTable *h,CHashTable *was)
{//The headers, compiled again, found the older declarations and not the kernel's exports. Take the addresses from there.
  I64 i,n=0;
  CHash *e;
  CHashFun *f,*g;
  CHashGlblVar *v,*w;
  for (i=0;i<=h->mask;i++)
    for (e=h->body[i];e;e=e->next) {
      if (e->type&HTT_FUN) {
	f=e;
	if (Bt(&f->flags,Cf_EXTERN)) {
	  g=HashFind(e->str,was,HTT_FUN);
	  if (g && !Bt(&g->flags,Cf_EXTERN)) {
	    f->exe_addr=g->exe_addr;
	    LBtr(&f->flags,Cf_EXTERN);
	  } else n++;
	}
      } else if (e->type&HTT_GLBL_VAR) {
	v=e;
	if (v->flags&GVF_EXTERN) {
	  w=HashFind(e->str,was,HTT_GLBL_VAR);
	  if (w && !(w->flags&GVF_EXTERN)) {
	    v->data_addr=w->data_addr;
	    v->flags&=~GVF_EXTERN;
	  } else n++;
	}
      }
    }
  return n;
}

U0 CcRun(U8 *name)
{//Everything compiled here is in a table of its own
  CHashTable *h=HashTableNew(0x400),*was=Fs->hash_table;
  U8 *buf,*bin=FileNameAbs("Cc.BIN");	//CcLoad goes to another folder
  h->next=was;
  Fs->hash_table=h;
  try {
    if (!CcLoad(bin,h)) "FAILED: the compiler can't be loaded\n";
    else {
      CcExe("public extern I8i Option(I64i num,I8i val);\n"
	    "#include \"/System/Kernel/KernelA.HH\"\n#include \"/System/Compiler/CompilerA.HH\"\n"
	    "#include \"/System/Kernel/KernelB.HH\"\n#include \"/System/Kernel/KernelC.HH\"\n"
	    "#include \"/System/Compiler/CompilerB.HH\"\n","H.HC");
      CcJoin(h,was);
      buf=FileRead(name);
      if (!CcExe(buf,name)) "FAILED: %c\n",Fs->except_ch;
      Free(buf);
    }
  } catch {
    Fs->hash_table=was;
    throw(Fs->except_ch);
  }
  Fs->hash_table=was;
}
