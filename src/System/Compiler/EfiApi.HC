// Only EfiCompile recognizes the contextual qualifier. Bit 7 is unused
// between the class flags and Ff_INTERRUPT in CHashFun.flags.
#define FSF_EFIAPI 0x80

U0 EfiScalar(CCmpCtrl *cc,CHashClass *c,Bool allow_void)
{
  c=OptClassFwd(c);
  if (!c->ptr_stars_cnt && (!(c->type&HTT_INTERNAL_TYPE) ||
        !(RT_I8<=c->raw_type<=RT_U64 || allow_void && !c->size)))
    LexExcept(cc,"Expected efiapi integer or pointer at ");
}

U0 EfiSignature(CCmpCtrl *cc,CHashFun *f)
{
  CMemberLst *m;
  if (Bt(&f->flags,Ff_DOT_DOT_DOT) || f->flags&FSG_FUN_FLAGS1 ||
        f->arg_cnt>I16_MAX/8)
    LexExcept(cc,"Expected fixed efiapi signature at ");
  EfiScalar(cc,f->return_class,TRUE);
  for (m=f->member_lst_and_root;m;m=m->next) {
    if (m->flags&MLF_DFT_AVAILABLE)
      LexExcept(cc,"No efiapi defaults at ");
    EfiScalar(cc,m->member_class,FALSE);
  }
}

U0 EfiBytes(CCmpCtrl *cc,...)
{
  I64 i;
  for (i=0;i<argc;i++)
    AOTStoreCodeU8(cc,argv[i]);
}

U0 EfiExtend(CCmpCtrl *cc,CHashClass *c)
{//Canonicalize the low part of RAX. Pointers and 64-bit status pass intact.
  c=OptClassFwd(c);
  if (!c->ptr_stars_cnt)
    switch (c->raw_type) {
      case RT_I8:  EfiBytes(cc,0x48,0x0F,0xBE,0xC0); break;
      case RT_U8:  EfiBytes(cc,0x0F,0xB6,0xC0); break;
      case RT_I16: EfiBytes(cc,0x48,0x0F,0xBF,0xC0); break;
      case RT_U16: EfiBytes(cc,0x0F,0xB7,0xC0); break;
      case RT_I32: EfiBytes(cc,0x48,0x63,0xC0); break;
      case RT_U32: EfiBytes(cc,0x89,0xC0); break;
    }
}

U0 EfiReadSlot(CCmpCtrl *cc,I64 i)
{//Both frames start with saved RBP, return address, then eight-byte slots.
  EfiBytes(cc,0x48,0x8B,0x85); // MOV RAX,[RBP+16+8*i]
  AOTStoreCodeU32(cc,16+8*i);
}

U0 EfiWriteSlot(CCmpCtrl *cc,I64 i)
{
  EfiBytes(cc,0x48,0x89,0x84,0x24); // MOV [RSP+8*i],RAX
  AOTStoreCodeU32(cc,8*i);
}

I64 EfiOutbound(CCmpCtrl *cc,CHashFun *f,Bool indirect)
{//Emit before the containing body. The IC still models one native call.
  I64 adapter_rip=cc->aotc->rip,i,n=f->arg_cnt*8;
  CMemberLst *m=f->member_lst_and_root;
  CExternUsage *u;
  EfiBytes(cc,0x55,0x48,0x89,0xE5,0x41,0x52,0x41,0x53); // RBP,R10,R11
  EfiBytes(cc,0x48,0x83,0xE4,0xF0,0x48,0x81,0xEC); // align, SUB RSP
  AOTStoreCodeU32(cc,MaxI64(32,(n+15)&~15));
  for (i=0;i<f->arg_cnt;i++) {
    EfiReadSlot(cc,i);
    EfiExtend(cc,m->member_class);
    switch (i) {
      case 0: EfiBytes(cc,0x48,0x89,0xC1); break; // RCX
      case 1: EfiBytes(cc,0x48,0x89,0xC2); break; // RDX
      case 2: EfiBytes(cc,0x49,0x89,0xC0); break; // R8
      case 3: EfiBytes(cc,0x49,0x89,0xC1); break; // R9
      default: EfiWriteSlot(cc,i);
    }
    m=m->next;
  }
  AOTStoreCodeU8(cc,0xFC); // CLD
  if (indirect) {
    EfiBytes(cc,0xFF,0x95); // CALL [RBP+16+n], above all arguments
    AOTStoreCodeU32(cc,16+n);
  } else {
    AOTStoreCodeU8(cc,0xE8);
    u=CAlloc(sizeof(CExternUsage));
    u->rip=cc->aotc->rip;
    u->next=f->ext_lst;
    f->ext_lst=u;
    AOTStoreCodeU32(cc,0);
  }
  EfiExtend(cc,f->return_class);
  EfiBytes(cc,0xFC,0x48,0x8D,0x65,0xF0,0x41,0x5B,0x41,0x5A,0x5D);
  // Native callee pops args. PrsFunCall drops the separate target slot.
  if (n)
    EfiBytes(cc,0xC2,n,n>>8);
  else
    AOTStoreCodeU8(cc,0xC3);
  return adapter_rip;
}

U0 EfiInbound(CCmpCtrl *cc,CHashFun *f)
{//Export points here. The native body immediately follows the plain RET.
  I64 i,site,d;
  CMemberLst *m=f->member_lst_and_root;
  EfiBytes(cc,0xFC,0x55,0x48,0x89,0xE5,0x53,0x57,0x56);
  EfiBytes(cc,0x41,0x54,0x41,0x55,0x41,0x56,0x41,0x57);
  // Entry RSP mod 16 = 8. Eight pushes and 520 bytes align FXSAVE64.
  // Save MXCSR, x87 state and all XMM registers outside native slots.
  EfiBytes(cc,0x48,0x81,0xEC,8,2,0,0,0x48,0x0F,0xAE,4,0x24);
  EfiBytes(cc,0x48,0x81,0xEC);
  AOTStoreCodeU32(cc,8*f->arg_cnt);
  for (i=0;i<f->arg_cnt;i++) {
    switch (i) {
      case 0: EfiBytes(cc,0x48,0x89,0xC8); break;
      case 1: EfiBytes(cc,0x48,0x89,0xD0); break;
      case 2: EfiBytes(cc,0x4C,0x89,0xC0); break;
      case 3: EfiBytes(cc,0x4C,0x89,0xC8); break;
      default: EfiReadSlot(cc,i); // fifth at entry RSP+40
    }
    EfiExtend(cc,m->member_class);
    EfiWriteSlot(cc,i);
    m=m->next;
  }
  AOTStoreCodeU8(cc,0xE8);
  site=cc->aotc->rip;
  AOTStoreCodeU32(cc,0);
  EfiExtend(cc,f->return_class);
  // Native RET n leaves RSP at the save area.
  EfiBytes(cc,0x48,0x0F,0xAE,0x0C,0x24,0x48,0x81,0xC4,8,2,0,0);
  EfiBytes(cc,0x41,0x5F,0x41,0x5E,0x41,0x5D,0x41,0x5C);
  EfiBytes(cc,0x5E,0x5F,0x5B,0x5D,0xFC,0xC3);
  d=cc->aotc->rip-site-4;
  AOTStoreCodeU8At(cc,site,d.u8[0],d.u8[1],d.u8[2],d.u8[3]);
}

U0 EfiCheckPointer(CCmpCtrl *cc,CHashFun *dst,CHashFun *src)
{//Compare declared types, ignoring parameter names and body locals.
  CMemberLst *a,*b;
  I64 i;
  if (!dst || !src || !((dst->flags|src->flags)&FSF_EFIAPI))
    return;
  if ((dst->flags^src->flags)&FSF_EFIAPI ||
        dst->arg_cnt!=src->arg_cnt || dst->return_class!=src->return_class)
    LexExcept(cc,"Incompatible efiapi function pointer at ");
  a=dst->member_lst_and_root;
  b=src->member_lst_and_root;
  for (i=0;i<dst->arg_cnt;i++) {
    if (a->member_class!=b->member_class || (a->flags^b->flags)&MLF_FUN)
      LexExcept(cc,"Incompatible efiapi parameter at ");
    if (a->flags&MLF_FUN)
      EfiCheckPointer(cc,a->fun_ptr-a->fun_ptr->ptr_stars_cnt,
            b->fun_ptr-b->fun_ptr->ptr_stars_cnt);
    a=a->next;
    b=b->next;
  }
}
