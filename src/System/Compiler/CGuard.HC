//CGuard.HC - limits of the compiler. It runs in ring 0, also on a source for ring 3 that may be
//anyone's: what doesn't fit is an error in the source, never a write past the end of something.
#define CMP_STK_LEFT	0x4000	//What an error message still needs
#define CMP_R3_MAX	0x4000000	//The largest thing in a source for ring 3
#define CMP_R3_DEFINES	100000

U0 CmpDeep(CCmpCtrl *cc)
{//Called wherever the parser calls itself. Is there room on the stack for more?
  I64 sp=GetRSP,base=&Fs->stk->stk_base,size=Fs->stk->stk_size;
  if (Fs->cmp_keep>TRUE) {//The ring 3 command line: it compiles on that program's kernel stack
    base=Fs->cmp_keep;
    size=R3_KSTK;
  }
  if (base<=sp<base+size && sp-base<CMP_STK_LEFT)
    LexExcept(cc,"Nested too deeply at ");
}

U0 CmpSizeOk(CCmpCtrl *cc,I64 n)
{//Sizes and their products stay far from where they would wrap around
  if (Bt(&cc->opts,OPTf_NO_EXE) && !(-CMP_R3_MAX<=n<=CMP_R3_MAX))
    LexExcept(cc,"Too large for a program in ring 3 at ");
}

U0 CmpInitFits(CCmpCtrl *cc,U8 *base,U8 *dst,I64 n)
{//Starting values are written to a block of memory that begins at base
  if (n<0 || dst<base || dst+n>base+MSize(base))
    LexExcept(cc,"Too many starting values at ");
}
