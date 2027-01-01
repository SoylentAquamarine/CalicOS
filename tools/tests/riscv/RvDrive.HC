/*RvDrive.HC - test driver for the RISC-V code generator. tools/tests/riscv_vm.py
includes it in a running CalicOS, after RiscV.HC and RiscVGen.HC.

RvFun (Compiler/RiscVFun.HC) is not called by the compiler yet: the switch in
the parser waits until the repairs of the shared compiler files are done. So
this file stands in for it. RvCompile reads a project as the compiler would,
and where a function begins it does what PrsFun of Compiler/PrsStmt.HC does,
with RvFun in place of the x86-64 passes. Everything else (classes, global
variables, extern, _intern, asm with DU32) goes to the compiler as it is.
RvJoin and RvCompile follow CmpJoin of Compiler/CMain.HC and A64Compile of the
ARM64 port. All of this goes away when the parser has its switch.

The compiler's own PrsStmt can't be used outside a function: it goes on from
one declaration to the next by itself and would hand every function to the
x86-64 passes. So RvDrvStmt does what PrsStmt and PrsEfiDecl do there, one
statement at a time.

Limits of the stand-in: outside a function it knows class, union, extern,
_intern, asm, variables and functions. A function must begin with its type (no
public, static or interrupt in front), and a variable that is a pointer to a
function can't be global. Everything else is refused, not compiled wrong.

The compiler's own functions are reached through their addresses in the
system's table: one extern each, once per start of the computer.*/
extern CIntermediateCode *OptPass012(CCmpCtrl *cc);
extern U0 COCHeaderPut(CCmpCtrl *cc,I64 pass,Bool put);
extern CIntermediateCode *OptLag2(CIntermediateCode *tmpi);
extern CCodeMisc *OptLabelFwd(CCodeMisc *lb);
extern I64 CmpRawType(CHashClass *tmpc);
extern U0 COCDel(CCmpCtrl *cc,CCodeCtrl *coc);
extern U0 COCPush(CCmpCtrl *cc);
extern U0 COCPop(CCmpCtrl *cc);
extern U0 COCInit(CCmpCtrl *cc);
extern CCodeMisc *COCMiscNew(CCmpCtrl *cc,I64 ty);
extern CIntermediateCode *ICAdd(CCmpCtrl *cc,
	I64 opcode_and_precedence,I64 arg,CHashClass *c,I64 flags=0);
extern U0 AOTStoreCodeU8(CCmpCtrl *cc,U8 b);
extern U0 AOTStoreCodeU32(CCmpCtrl *cc,U32 d);
extern U0 AOTStoreCodeU8At(CCmpCtrl *cc,I64 rip,...);
extern U0 AOTGlblsResolve(CCmpCtrl *cc,CAOT *tmpaot);
extern CHashFun *PrsFunJoin(
	CCmpCtrl *cc,CHashClass *tmp_return,U8 *name,I64 fsp_flags);
extern Bool PrsStmt(CCmpCtrl *cc,I64 try_cnt=0,
	CCodeMisc *lb_break=NULL,I64 cmp_flags=CMPF_PRS_SEMICOLON);
extern CHashClass *PrsType(CCmpCtrl *cc,CHashClass **_tmpc1,
	I64 *_mode,CMemberLst *tmpm,U8 **_ident,CHashFun **_fun_ptr,
	CHashExport **_tmpex,CArrayDim *tmpad,I64 fsp_flags,I64 *_decl_flags=NULL);
extern U0 PrsGlblVarLst(CCmpCtrl *cc,I64 saved_mode,CHashClass *saved_tmpc,
	I64 saved_val,I64 fsp_flags);
extern CIntermediateStruct intermediate_code_table[IC_ICS_NUM];

#include "C:/Temp/RiscVFun.HC"

Bool RvIsFunDef(CCmpCtrl *cc)
{/*Does a function begin here? Yes if the statement starts with a type and
its first ( comes before any = ; [ , or {. "I64 F(I64 a)" does,
"I64 a=F(1);" and "U16i union U16 {" don't.*/
  U8 *s;
  if (cc->token!=TK_IDENT || !cc->hash_entry)
    return FALSE;
  if (!(cc->hash_entry->type&(HTT_CLASS|HTT_INTERNAL_TYPE)))
    return FALSE;
  s=cc->lex_include_stk->buf_ptr;
  while (*s) {
    switch (*s) {
      case '(':
	return TRUE;
      case '=':
      case ';':
      case '[':
      case ',':
      case '{':
	return FALSE;
    }
    s++;
  }
  return FALSE;
}

U0 RvDrvFun(CCmpCtrl *cc)
{//PrsFun of Compiler/PrsStmt.HC, with RvFun as the back end
  CHashClass *tmpc,*saved=cc->hash_entry;
  I64 mode=PRS0_NULL|PRS1_NULL,fsp_flags=0;
  U8 *st;
  CHashFun *fun_ptr;
  CHashExport *tmpex;
  CArrayDim tmpad;
  CCodeMisc *saved_leave_label;
  Lex(cc);
  tmpc=PrsType(cc,&saved,&mode,NULL,&st,&fun_ptr,&tmpex,&tmpad,0,&fsp_flags);
  if (!st || cc->token!='(' || fun_ptr)
    LexExcept(cc,"RISC-V test driver: expected a function at ");

  cc->fun_lex_file=cc->lex_include_stk;
  cc->min_line=cc->max_line=cc->lex_include_stk->line_num;
  cc->flags&=~CCF_NO_REG_OPT;
  cc->htc.local_var_lst=cc->htc.fun=PrsFunJoin(cc,tmpc,st,fsp_flags);
  COCPush(cc);
  Btr(&cc->flags,CCf_PASS_TRACE_PRESENT);
  COCInit(cc);
  ICAdd(cc,IC_ENTER,0,0);
  saved_leave_label=cc->lb_leave;
  cc->lb_leave=COCMiscNew(cc,CMT_LABEL);
  cc->flags&=~CCF_HAS_RETURN;
  PrsStmt(cc,,,0);
  if (cc->max_line<cc->min_line)
    cc->max_line=cc->min_line;
  ICAdd(cc,IC_LABEL,cc->lb_leave,0);
  cc->lb_leave=saved_leave_label;
  ICAdd(cc,IC_LEAVE,0,cc->htc.fun->return_class);
  cc->htc.fun->size&=~7;
  RvFun(cc);
  LBtr(&cc->htc.fun->flags,Cf_EXTERN);
  RvCallFill(cc,cc->htc.fun);
  COCPop(cc);
  cc->htc.local_var_lst=cc->htc.fun=cc->fun_lex_file=NULL;
}

Bool RvDrvIsType(CCmpCtrl *cc)
{
  CHashClass *c=cc->hash_entry;
  if (cc->token!=TK_IDENT || !c)
    return FALSE;
  return ToBool(c->type&(HTT_CLASS|HTT_INTERNAL_TYPE));
}

I64 RvDrvStmt(CCmpCtrl *cc)
{//One statement outside a function. Returns 1 if it was a function.
  I64 i,type;
  CHashClass *c;
  if (cc->token==';') {
    Lex(cc);
    return 0;
  }
  switch (PrsKeyWord(cc)) {
    case KW_EXTERN:
      Lex(cc);
      if (!RvDrvIsType(cc))
	LexExcept(cc,"RISC-V test driver: extern needs a type at ");
      c=cc->hash_entry;
      Lex(cc);
      PrsGlblVarLst(cc,PRS0_EXTERN|PRS1_NULL,c,0,0);
      return 0;
    case KW__INTERN:
      Lex(cc);
      i=LexExpressionI64(cc);
      if (!RvDrvIsType(cc))
	LexExcept(cc,"RISC-V test driver: _intern needs a type at ");
      c=cc->hash_entry;
      Lex(cc);
      PrsGlblVarLst(cc,PRS0__INTERN|PRS1_NULL,c,i,0);
      return 0;
    case KW_CLASS:
    case KW_UNION:
    case KW_ASM:	//These leave the compiler's loop by themselves.
      if (LexStmt2Bin(cc,&type,CMPF_PRS_SEMICOLON)!=INVALID_PTR)
	LexExcept(cc,"RISC-V test driver: code outside a function at ");
      return 0;
  }
  if (!RvDrvIsType(cc))
    LexExcept(cc,"RISC-V test driver: it doesn't know this statement at ");
  if (RvIsFunDef(cc)) {
    RvDrvFun(cc);
    return 1;
  }
  c=cc->hash_entry;
  Lex(cc);
  PrsGlblVarLst(cc,PRS0_NULL|PRS1_NULL,c,0,0);
  return 0;
}

I64 RvDrvFuns(CCmpCtrl *cc)
{//How many functions with a body the project has
  I64 i,res=0;
  CHashFun *f;
  for (i=0;i<=cc->htc.glbl_hash_table->mask;i++) {
    f=cc->htc.glbl_hash_table->body[i];
    while (f) {
      if (f->type&HTT_FUN && !Bt(&f->flags,Cf_EXTERN) &&
	    !Bt(&f->flags,Ff_INTERNAL) && !Bt(&f->flags,Ff__EXTERN))
	res++;
      f=f->next;
    }
  }
  return res;
}

CAOT *RvJoin(CCmpCtrl *cc)
{//CmpJoin of Compiler/CMain.HC for one whole project
  CAOTCtrl *aotc,*old_aot=cc->aotc;
  I64 i,j,l,funs=0;
  CAOTBinBlk *tmpbin;
  Bool okay=TRUE;
  CLexHashTableContext *htc=MAlloc(sizeof(CLexHashTableContext));
  CAOT *res=CAlloc(sizeof(CAOT));
  QueInit(res);
  cc->aot=res;
  res->next_ie=res->last_ie=&res->next_ie;
  cc->aotc=aotc=CAlloc(sizeof(CAOTCtrl));
  cc->aot_depth++;
  aotc->bin=CAlloc(sizeof(CAOTBinBlk));
  aotc->max_align_bits=0;
  aotc->org=INVALID_PTR;
  MemCpy(htc,&cc->htc,sizeof(CLexHashTableContext));
  cc->htc.glbl_hash_table=HashTableNew(1024);
  cc->htc.define_hash_table=cc->htc.glbl_hash_table;
  cc->htc.glbl_hash_table->next=cmp.asm_hash;
  cc->htc.hash_table_lst=cc->htc.local_hash_table=HashTableNew(16);
  cc->htc.local_hash_table->next=cc->htc.glbl_hash_table;
  cc->htc.local_var_lst=cc->htc.fun;
  cc->htc.fun=NULL;
  try {
    Lex(cc);
    COCInit(cc);
    while (cc->token!=TK_EOF)
      funs+=RvDrvStmt(cc);
    if (RvDrvFuns(cc)!=funs) {
      PrintErr("RISC-V test driver: %d functions, %d of them for RISC-V\n",
	    RvDrvFuns(cc),funs);
      LexExcept(cc,"RISC-V test driver: a function went to x86-64 at ");
    }
    AOTGlblsResolve(cc,res);
  } catch {
    if (Fs->except_ch=='Compiler') {
      LexPutPos(cc);
      Fs->catch_except=TRUE;
    }
    okay=FALSE;
  }
  if (!okay) {
    if (cc->error_cnt<1)
      cc->error_cnt=1;
    cc->aot=res->parent_aot;
    Free(res);
    LinkedLstDel(aotc->bin);
    res=NULL;
  } else {
    HashTableDel(cc->htc.local_hash_table);
    HashTableDel(cc->htc.glbl_hash_table);
    if (!aotc->num_bin_U8s)
      res->buf=NULL;
    else {
      res->buf=MAlloc(aotc->num_bin_U8s);
      res->aot_U8s=aotc->num_bin_U8s;
      tmpbin=aotc->bin;
      j=0;
      l=aotc->num_bin_U8s;
      while (tmpbin) {
	i=l;
	if (i>AOT_BIN_BLK_SIZE)
	  i=AOT_BIN_BLK_SIZE;
	MemCpy(res->buf+j,tmpbin->body,i);
	j+=i;
	l-=i;
	tmpbin=tmpbin->next;
      }
    }
    LinkedLstDel(aotc->bin);
    res->abss=aotc->abss;
    res->heap_glbls=aotc->heap_glbls;
    res->max_align_bits=aotc->max_align_bits;
    res->org=aotc->org;
  }
  cc->aot=NULL;
  MemCpy(&cc->htc,htc,sizeof(CLexHashTableContext));
  Free(htc);
  Free(aotc);
  cc->aotc=old_aot;
  cc->aot_depth--;
  return res;
}

I64 RvCompile(U8 *project,U8 *output,I64 base=0x80200000)
{/*Compile a project to a plain memory image for RISC-V. Its first bytes must
be the asm header, see ::/System/Arch/RiscV/Boot.HC. base is the address it is
loaded at: only pointers in data depend on it. Returns zero on success.*/
  CCmpCtrl *cc=CmpCtrlNew(MStrPrint("#include \"%s\"",project),CCF_AOT_COMPILE);
  CAOT *a;
  CAOTImportExport *e,*next;
  CAOTAbsAddr *f;
  I64 res=1;
  QueIns(cc,Fs->last_cc);
  a=RvJoin(cc);
  QueRem(cc);
  if (a) {
    if (!cc->error_cnt) {
      res=0;
      if (a->org!=INVALID_PTR || a->heap_glbls)
	res=1;
      for (e=a->next_ie;e!=&a->next_ie;e=e->next)
	if (e->type==IET_MAIN) {
	  PrintErr("RISC-V: code outside a function at %X\n",e->rip);
	  res=1;
	} else if (e->type!=IET_REL32_EXPORT) {
	  PrintErr("RISC-V: undefined %s\n",e->str);
	  res=1;
	}
      for (f=a->abss;f;f=f->next)
	if (f->type==AAT_ADD_U64)
	  *(a->buf+f->rip)(I64 *)+=base;
	else {
	  PrintErr("RISC-V: 32-bit address at %X\n",f->rip);
	  res=1;
	}
      if (!res && !FileWrite(output,a->buf,a->aot_U8s))
	res=1;
    }
    for (e=a->next_ie;e!=&a->next_ie;e=next) {
      next=e->next;
      Free(e->src_link);
      Free(e->str);
      Free(e);
    }
    LinkedLstDel(a->abss);
    Free(a->buf);
    Free(a);
  }
  CmpCtrlDel(cc);
  if (res)
    PrintErr("RISC-V compile or write failed: %s\n",project);
  return res;
}
