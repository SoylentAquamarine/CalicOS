// M1 keeps the assembler's layout. RVA = AOT offset + one header page.
// Thus all rel32 differences survive, including instructions with trailing
// immediates. Absolute operands contain target offset plus addend.
// The firmware puts an image at its preferred address if that is free. Prefer
// none that a small computer has: the loader must not be in the first 16 MB,
// which it clears for the kernel, and relocation gets used and tested.
#define EFI_BASE 0x140000000
#define EFI_PAGE 4096
#define EFI_HDR 512

U0 EfiSection(U32 *s,U8 *name,I64 size,I64 rva,I64 raw,I64 pos,I64 flags)
{
  StrCpy(s,name);
  s[2]=size;
  s[3]=rva;
  s[4]=raw;
  s[5]=pos;
  s[9]=flags;
}

I64 EfiLabel(CAOT *a,U8 *name)
{
  CAOTImportExport *e;
  for (e=a->next_ie;e!=&a->next_ie;e=e->next)
    if (!StrCmp(e->str,name))
      return e->rip;
  return -1;
}

I64 EfiWrite(CAOT *a,U8 *output,U8 *entry)
{
  CAOTImportExport *e;
  CAOTAbsAddr *f;
  I64 ro,rw,bss,entry_off,n=a->aot_U8s,raw,rel,bytes=0,count=0,
        site,page=-1,target,last=n,result;
  U8 *file,*table;
  U32 *opt,*block=NULL,*s;

  if (a->org!=INVALID_PTR || a->heap_glbls || n>I32_MAX-2*EFI_PAGE)
    return 1;
  for (e=a->next_ie;e!=&a->next_ie;e=e->next)
    if (e->type!=IET_REL32_EXPORT)
      return 1;
  ro=EfiLabel(a,"EFI_RO");
  rw=EfiLabel(a,"EFI_RW");
  bss=EfiLabel(a,"EFI_BSS");
  entry_off=EfiLabel(a,entry);
  if (!(0<=entry_off<ro<rw<bss<n) || (ro|rw)&4095 || !a->abss)
    return 1;
  for (site=bss;site<n;site++)
    if (a->buf[site])
      return 1;

  // AsmStoreNum prepends sites in reverse emission order. Reject narrow,
  // overlapping, external and uninitialized references before writing.
  // A pointer may cross a page: its relocation goes in the block of its first
  // byte, and firmware adds the difference to all 8 bytes in one go.
  for (f=a->abss;f;f=f->next) {
    site=f->rip;
    if (f->type!=AAT_ADD_U64)
      PrintErr("An address of less than 64 bits at %08X: a switch makes a table of them\n",site);
    if (f->type!=AAT_ADD_U64 || site<0 || site+8>last || site+8>bss)
      return 1;
    target=*(a->buf+site)(I64 *);
    if (!(0<=target<n))
      return 1;
    last=site;
    count++;
  }
  raw=CeilU64(bss,512);
  rel=EFI_PAGE+CeilU64(n,EFI_PAGE);
  file=CAlloc(EFI_HDR+raw+CeilU64(12*count,512));
  MemCpy(file+EFI_HDR,a->buf,bss);
  table=file+EFI_HDR+raw;
  for (f=a->abss;f;f=f->next) {
    site=f->rip;
    *(file+EFI_HDR+site)(I64 *)+=EFI_BASE+EFI_PAGE;
    if (page!=(site&-4096)) {
      bytes=CeilU64(bytes,4);
      block=table+bytes;
      page=site&-4096;
      block[0]=page+EFI_PAGE;
      bytes+=8;
    }
    *(table+bytes)(U16 *)=0xA000|(site&4095);
    bytes+=2;
    block[1]=CeilU64(table+bytes-block(U8 *),4);
  }
  bytes=CeilU64(bytes,4);

  // 0x40 + signature + COFF + 240 optional + four section headers.
  *file(U16 *)='MZ';
  file(U32 *)[15]=0x40;
  file(U32 *)[16]='PE';
  file(U32 *)[17]=0x00048664;
  file(U32 *)[21]=0x002200F0; //Executable, large addresses
  opt=file+88;
  opt[0]=0x20B;
  opt[1]=ro;
  opt[2]=raw-ro+CeilU64(bytes,512);
  opt[3]=n-bss;
  opt[4]=EFI_PAGE+entry_off;
  opt[5]=EFI_PAGE;
  opt(I64 *)[3]=EFI_BASE; //opt[6] and opt[7]
  opt[8]=EFI_PAGE;
  opt[9]=512;
  opt[14]=rel+CeilU64(bytes,EFI_PAGE);
  opt[15]=EFI_HDR;
  opt[17]=10;
  opt[18]=opt[22]=0x100000;
  opt[20]=opt[24]=EFI_PAGE;
  opt[27]=16;
  opt[38]=rel;
  opt[39]=bytes;
  s=file+328;
  EfiSection(s,".text",ro,EFI_PAGE,ro,EFI_HDR,0x60000020);
  EfiSection(s+10,".rdata",rw-ro,EFI_PAGE+ro,rw-ro,EFI_HDR+ro,0x40000040);
  EfiSection(s+20,".data",n-rw,EFI_PAGE+rw,raw-rw,EFI_HDR+rw,0xC0000040);
  EfiSection(s+30,".reloc",bytes,rel,CeilU64(bytes,512),
        EFI_HDR+raw,0x42000040);
  for (e=a->next_ie;e!=&a->next_ie;e=e->next)
    Print("%08X %s\n",EFI_PAGE+e->rip,e->str);
  result=!FileWrite(output,file,EFI_HDR+raw+CeilU64(bytes,512));
  Free(file);
  return result;
}

I64 EfiCompile(U8 *project,U8 *output,U8 *entry=NULL)
{//Return zero on success. Never invoke the native patch writer.
  CCmpCtrl *cc=CmpCtrlNew(MStrPrint("#include \"%s\"",project),
        CCF_AOT_COMPILE|CCF_EFI);
  CAOT *a;
  CAOTImportExport *e,*next;
  I64 result=1;
  if (!entry) entry="EFI_MAIN";
  QueIns(cc,Fs->last_cc);
  a=CmpJoin(cc,CMPF_LEX_FIRST);
  QueRem(cc);
  if (a) {
    if (!cc->error_cnt)
      result=EfiWrite(a,output,entry);
    for (e=a->next_ie;e!=&a->next_ie;e=next) {
      next=e->next;
      Free(e->src_link);
      Free(e->str);
      Free(e);
    }
    LinkedLstDel(a->abss);
    Free(a->buf);
    QueDel(a);
    Free(a);
  }
  CmpCtrlDel(cc);
  if (result)
    PrintErr("EFI compile or write failed: %s\n",project);
  return result;
}
