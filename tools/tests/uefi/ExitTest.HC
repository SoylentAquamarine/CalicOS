// Test only: runs the loader's last steps on made-up firmware and devices, with
// nothing of it done for real. See tools/tests/efi_m6.py, which runs the C
// loader's code on the same cases and compares the results.
//
// \CASES.BIN: U64 number of cases, for each a CCase and its CDevices.
// \RESULT.BIN: for each case what OneCase writes, see there.
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/SplashArt.HC"
#include "::/System/Boot/UEFI/LdrKernel.HH"
#include "::/System/Boot/UEFI/LdrState.HC"
#include "::/System/Boot/UEFI/LdrMachine.HC"
#include "::/System/Boot/UEFI/LdrText.HC"
#include "::/System/Boot/UEFI/LdrFiles.HC"
#include "::/System/Boot/UEFI/LdrSplash.HC"
#include "::/System/Boot/UEFI/LdrMap.HC"
#include "::/System/Boot/UEFI/LdrExit.HC"
#define TEST_IN         0x100000
#define TEST_OUT        0x3000000
#define TEST_TABLES     0x4000000 //Both sides put the page tables here
#define TEST_TABLE_PAGES 514
#define TEST_SCREEN     0x80000
#define OP_PAGES        1  //In the trace
#define OP_MAP          2
#define OP_EXIT         3
#define OP_HALT         4
#define OP_OUT          5
#define OP_IN           6
#define OP_READ         7
#define OP_WRITE        8
#define OP_IN16         9
#define OP_OUT16        10

class CDevice
{//As the registers at 0, 4 and 8 read. BDF is as in port CF8.
  U32i bdf,id,command,kind;
};

class CCase
{
  U64i self_lo,self_hi,stack_at,staged,kernel_at,kernel_size;
  U64i map_need,map_at,map_status;   //What GetMemoryMap asks for, and gets
  U64i table_at,table_status;
  U64i covered;
  U64i refuse;          //So many ExitBootServices fail
  U64i map_bad;         //From this GetMemoryMap on they fail, 0: none
  U64i scan;            //Run LdrDmaOff as well
  U64i dog;             //The watchdog's control register
  U64i tco;             //Intel's watchdog: 0 off, 1 as since 2018, 2 its bit 0 is stuck at 0
  U64i devices;
  U8 inf[40];
};

class COp
{
  U32i op,a,b,c;
};

class CTest
{//l->image points here.
  CEfiBoot bs;
  CLdrCalls calls;
  CCase *c;
  CDevice *dev;
  U8 *out,*screen;
  COp *op;
  U64i ops,maps,exits;
  U32i pci,dog,count;   //Port CF8, the watchdog's registers
  U32i smb_base,smb_ctl,tco[16]; //Intel's
};
#define TEST (LDR->image(CTest *))

U0 Trace(U64i op,U64i a,U64i b,U64i c)
{
  CTest *t=TEST;
  COp *o=t->op+t->ops;
  o->op=op;
  o->a=a;
  o->b=b;
  o->c=c;
  t->ops++;
}

U0 Put(U64i v)
{
  CTest *t=TEST;
  *t->out(U64i *)=v;
  t->out+=8;
}

U0 PutBytes(U8 *b,U64i n)
{
  CTest *t=TEST;
  Put(n);
  LdrCopy(t->out,b,n);
  t->out+=(n+7)&~7; //The buffer was zero
}

EFI_STATUS efiapi TestPages(UINTN type,UINTN mem_type,UINTN pages,U64i *addr)
{//First the map's buffer, then the page tables.
  CTest *t=TEST;
  Trace(OP_PAGES,type,pages,*addr);
  if (t->ops==1) {
    *addr=t->c->map_at;
    return t->c->map_status;
  }
  *addr=t->c->table_at;
  return t->c->table_status;
}

EFI_STATUS efiapi TestMap(UINTN *size,CEfiMemory *map,UINTN *key,
        UINTN *stride,U32i *version)
{
  CTest *t=TEST;
  if (!map) {
    *size=t->c->map_need;
    return EFI_BUFFER_TOO_SMALL;
  }
  t->maps++;
  Trace(OP_MAP,*size,map,0);
  *key=100+t->maps;
  *stride=48;
  if (t->c->map_bad && t->maps>=t->c->map_bad)
    return EFI_BUFFER_TOO_SMALL;
  return EFI_SUCCESS;
}

EFI_STATUS efiapi TestExit(EFI_HANDLE image,UINTN key)
{
  CTest *t=TEST;
  Trace(OP_EXIT,key,0,0);
  t->exits++;
  if (t->exits<=t->c->refuse)
    return EFI_ABORTED;
  return EFI_SUCCESS;
}

U0 efiapi TestHalt()
{//Comes back, unlike the real one. What follows doesn't count.
  Trace(OP_HALT,0,0,0);
}

U32i *Register(U32i at)
{//The one that port CFC now leads to, 0 if there is none.
  CTest *t=TEST;
  CDevice *d=t->dev;
  U64i i;
  if (at==0x8000FC50)
    return &t->smb_base;
  if (at==0x8000FC54)
    return &t->smb_ctl;
  for (i=0;i<t->c->devices;i++) {
    if ((at&0xFFFFFF00)==(d->bdf|0x80000000)) {
      if ((at&255)==0)
        return &d->id;
      if ((at&255)==4)
        return &d->command;
      if ((at&255)==8)
        return &d->kind;
    }
    d++;
  }
  return 0;
}

U0 efiapi TestOut(U64i port,U32i v)
{
  CTest *t=TEST;
  U32i *r;
  Trace(OP_OUT,port,v,0);
  if (port==0xCF8)
    t->pci=v;
  else if (port==0xCFC) {
    r=Register(t->pci);
    if (r)
      *r=v;
  }
}

U32i efiapi TestIn(U64i port)
{
  CTest *t=TEST;
  U32i *r,v=0xFFFFFFFF;
  if (port==0xCFC) {
    r=Register(t->pci);
    if (r)
      v=*r;
  }
  Trace(OP_IN,port,v,0);
  return v;
}

U32i efiapi TestIn16(U64i port)
{
  CTest *t=TEST;
  U32i v=0xFFFF;
  if (port>=0x400 && port<0x420)
    v=t->tco[(port-0x400)>>1];
  Trace(OP_IN16,port,v,0);
  return v;
}

U0 efiapi TestOut16(U64i port,U32i v)
{
  CTest *t=TEST;
  Trace(OP_OUT16,port,v,0);
  if (port<0x400 || port>=0x420)
    return;
  if (port==0x408 && t->c->tco==2)
    v=v&0xFFFE;
  t->tco[(port-0x400)>>1]=v;
}

U32i efiapi TestRead(U64i at)
{
  CTest *t=TEST;
  U32i v=t->count;
  if (at==0xFEB00000)
    v=t->dog;
  Trace(OP_READ,at,v,0);
  return v;
}

U0 efiapi TestWrite(U64i at,U32i v)
{//Bit 1 is cleared by writing 1, bit 3 can't be written, bit 7 reads as 0.
 //Bit 8 is the test's: bit 1 stays.
  CTest *t=TEST;
  U32i keep=~v;
  Trace(OP_WRITE,at,v,0);
  if (at!=0xFEB00000)
    t->count=v;
  else if (t->dog!=0xFFFFFFFF) {
    if (t->dog&0x100)
      keep=2;
    t->dog=(t->dog&0x108)|(v&5)|(t->dog&2&keep);
  }
}

U0 PutWide(CHAR16 *s)
{
  U8 text[64];
  U64i n=0;
  if (s)
    while (s[n]) {
      text[n]=s[n];
      n++;
    }
  PutBytes(text,n);
}

U0 PutTrace()
{
  CTest *t=TEST;
  PutBytes(t->op,t->ops*sizeof(COp));
  t->ops=0;
}

U0 PutScreen()
{//The first 64 lines. And a new one for the next step.
  CTest *t=TEST;
  CLdrEfiInfo *f=&LDR->inf;
  U64i n=f->pitch;
  n*=64*4;
  PutBytes(t->screen,n);
  LdrFill(t->screen,0x11,n);
}

U0 OneCase()
{
  CTest *t=TEST;
  CLdr *l=LDR;
  CCase *c=t->c;
  CHAR16 *bad;
  U64i top=0;
  l->log_len=0;
  l->root=0;
  l->covered=1;
  l->self_lo=c->self_lo;
  l->self_hi=c->self_hi;
  l->stack_at=c->stack_at;
  l->staged=c->staged;
  l->kernel_at=c->kernel_at;
  l->kernel_size=c->kernel_size;
  l->tables=0;
  LdrCopy(&l->inf,c->inf,40);
  t->maps=0;
  t->exits=0;
  t->pci=0;
  t->dog=c->dog;
  t->count=0x55;
  LdrFill(t->tco,0,64);
  t->tco[4]=0x1101;     //Bits 12 and 8 set: 8 is cleared by writing 1
  t->tco[9]=0x8004;
  t->smb_base=0x401;
  t->smb_ctl=0;
  if (c->tco)
    t->smb_ctl=0x100;

  // 1. Buffers and checks: message, its number, end of memory, page tables.
  bad=LdrMapAlloc;
  if (!bad)
    bad=LdrPlacesCheck;
  if (!bad) {
    top=LdrTop;
    bad=LdrTablesBuild(top);
  }
  PutWide(bad);
  if (bad)
    Put(l->bad);
  else
    Put(0);
  Put(top);
  Put(l->tables);
  if (l->tables)
    PutBytes(l->tables,(2+((top+0x3FFFFFFF)>>30))*4096); //All of them
  else
    PutBytes(0,0);
  PutTrace;

  // 2. Leaving. The screen shows whether it ended with the red mark.
  l->inf.fb=t->screen;
  LdrFill(t->screen,0x11,TEST_SCREEN);
  l->map=TEST_TABLES;
  l->map_cap=c->map_need+16384;
  LdrExit;
  PutTrace;
  PutScreen;

  // 3. The two marks.
  l->covered=c->covered;
  LdrMarkText(1,LDR_WHITE);
  LdrMarkText(0,LDR_GREEN);
  l->covered=1;
  PutScreen;

  // 4. Devices.
  if (c->scan)
    LdrDmaOff;
  LdrDogArm(300);
  PutTrace;
}

U64i Primitives()
{//The real routines, as far as a program may use them. 0 if all is well.
  CLdrCalls *real=LDR_CALLS;
  U32i b[4];
  U64i i;
  CLdrCpu cpu;
  for (i=0;i<4;i++)
    b[i]=0x11111111*(i+1);
  (*real->write32)(&b[1],0x89ABCDEF);
  if (b[0]!=0x11111111 || b[1]!=0x89ABCDEF || b[2]!=0x33333333)
    return 1;
  if ((*real->read32)(&b[1])!=0x89ABCDEF)
    return 2;
  // Register 0 of 0:0.0 through the ports: every PC has a device there.
  (*real->out32)(0xCF8,0x80000000);
  if ((*real->in32)(0xCF8)!=0x80000000)
    return 3;
  i=(*real->in32)(0xCFC);
  if (!i || i>=0xFFFFFFFF)
    return 4;
  LdrFill(&cpu,0,sizeof(CLdrCpu));
  (*real->cpu_tables)(&cpu);
  if (!cpu.cr3 || !cpu.gdt.base || !cpu.idt.base || cpu.idt.lim!=0xFFF)
    return 5;
  return 0;
}

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CLdr *l=LDR;
  CEfiBoot *bs=st->BootServices;
  CEfiLoadedImage *self;
  CEfiFileSystem *fs;
  CEfiFile *root,*f;
  CTest *t;
  U8 *in,*p,*result;
  U64i i,n,s,size=TEST_IN,tables=TEST_TABLES;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,sizeof(CTest),&t))
    return 1;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,TEST_IN,&in))
    return 2;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,TEST_OUT,&result))
    return 3;
  LdrFill(result,0,TEST_OUT);
  LdrFill(t,0,sizeof(CTest));
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,0x400000,&t->op))
    return 4;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,TEST_SCREEN,&t->screen))
    return 5;
  if ((*bs->AllocatePages)(EFI_ALLOCATE_ADDRESS,EFI_LOADER_DATA,
        TEST_TABLE_PAGES,&tables))
    return 6;
  if ((*bs->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self))
    return 7;
  if ((*bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_SIMPLE_FS,&fs))
    return 8;
  if ((*fs->OpenVolume)(fs,&root))
    return 9;
  if ((*root->Open)(root,&f,L"\\CASES.BIN",EFI_FILE_READ,0))
    return 10;
  if ((*f->Read)(f,&size,in))
    return 11;
  (*f->Close)(f);

  l->st=st;
  l->bs=&t->bs;
  l->image=t;
  l->calls=&t->calls;
  t->bs.AllocatePages=&TestPages;
  t->bs.GetMemoryMap=&TestMap;
  t->bs.ExitBootServices=&TestExit;
  t->calls.halt=&TestHalt;
  t->calls.in32=&TestIn;
  t->calls.out32=&TestOut;
  t->calls.in16=&TestIn16;
  t->calls.out16=&TestOut16;
  t->calls.read32=&TestRead;
  t->calls.write32=&TestWrite;
  t->out=result;
  p=in;
  n=*p(U64i *);
  p+=8;
  Put(Primitives);
  for (i=0;i<n;i++) {
    t->c=p;
    p+=sizeof(CCase);
    t->dev=p;
    p+=t->c->devices*sizeof(CDevice);
    OneCase;
  }

  size=t->out-result;
  if ((*root->Open)(root,&f,L"\\RESULT.BIN",EFI_FILE_CREATE,0))
    return 12;
  s=(*f->Write)(f,&size,result);
  (*f->Close)(f);
  l->covered=0;
  if (s)
    LdrPuts(L"HANDTEST FAIL\n");
  else
    LdrPuts(L"HANDTEST DONE\n");
  return s;
}

#include "::/System/Boot/UEFI/Sections.HC"
