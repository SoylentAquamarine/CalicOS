// Test only: runs the loader's kernel and memory map code on made-up firmware
// answers, with nothing of it done for real. See tools/tests/efi_m5.py, which
// runs the C loader's functions on the same cases and compares the results.
//
// \CASES.BIN, all numbers U64: number of kernels, for each its size and bytes;
// number of cases, for each a CCase, then the map. \RESULT.BIN: for each case
// what Result writes. Bytes are filled up with zeros to a multiple of 8.
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/LdrKernel.HH"
#include "::/System/Boot/UEFI/LdrState.HC"
#include "::/System/Boot/UEFI/LdrText.HC"
#include "::/System/Boot/UEFI/LdrKernel.HC"
#include "::/System/Boot/UEFI/LdrMap.HC"
#define TEST_KERNELS    64
#define TEST_WORK       0x100000   //Room for a kernel
#define TEST_IN         0x1000000
#define TEST_OUT        0x1800000
#define TEST_READ       100        //In the trace: a file read

class CCase
{
  U64i kernel,mode;
  U64i low_status;      //What AllocatePages says for 0x1000
  U64i high_at,high_status; //and for "anywhere below"
  U64i read_status,read_size;
  U8 inf[40];
  U64i stride,map_size;
};

class CTest
{//l->root points here: the loader's code under test has no use for it.
  CEfiBoot bs;
  CEfiFile file;
  CCase *c;
  U8 *kernel[TEST_KERNELS];
  U64i kernel_size[TEST_KERNELS];
  U8 *work,*out;
  U64i trace_n,trace[32];
};
#define TEST (LDR->root(CTest *))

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

U0 Trace(U64i a,U64i b,U64i c,U64i d)
{
  CTest *t=TEST;
  U64i *p=&t->trace[t->trace_n*4];
  p[0]=a;
  p[1]=b;
  p[2]=c;
  p[3]=d;
  t->trace_n++;
}

EFI_STATUS efiapi TestPages(UINTN type,UINTN mem_type,UINTN pages,U64i *addr)
{
  CTest *t=TEST;
  Trace(type,mem_type,pages,*addr);
  if (type==EFI_ALLOCATE_ADDRESS)
    return t->c->low_status;
  *addr=t->c->high_at;
  return t->c->high_status;
}

EFI_STATUS efiapi TestRead(CEfiFile *self,UINTN *size,U8 *buf)
{//BUF is only noted. The bytes go to the work buffer.
  CTest *t=TEST;
  Trace(TEST_READ,*size,buf,0);
  *size=t->c->read_size;
  LdrCopy(t->work,t->kernel[t->c->kernel],t->kernel_size[t->c->kernel]);
  return t->c->read_status;
}

U0 Result(CHAR16 *bad,U64i top)
{
  CTest *t=TEST;
  CLdr *l=LDR;
  U8 text[64];
  U64i n=0;
  Put(t->trace_n);
  PutBytes(&t->trace[0],t->trace_n*32);
  if (bad)
    for (n=0;bad[n];n++)
      text[n]=bad[n];
  PutBytes(text,n);
  if (bad) {
    Put(l->bad);
    PutBytes(l->log,l->log_len);
  } else {
    Put(0);
    PutBytes(l->log,l->log_len);
    Put(l->kernel_at);
    Put(l->entry);
    Put(l->ranges);
    Put(l->low_top);
    Put(top);
    Put(l->map_lost);
    Put(l->map_cut);
    PutBytes(t->work,l->kernel_size);
  }
}

U0 OneCase(U8 *map)
{
  CTest *t=TEST;
  CLdr *l=LDR;
  CCase *c=t->c;
  CHAR16 *bad;
  U64i top=0;
  t->trace_n=0;
  l->log_len=0;
  l->kernel_size=t->kernel_size[c->kernel];
  LdrFill(t->work,0,l->kernel_size+4096);
  LdrCopy(&l->inf,c->inf,40);
  bad=LdrKernelRead(&t->file);
  if (!bad)
    bad=LdrKernelCheck(t->work);
  if (!bad) {
    top=LdrMapBuild(map,c->map_size,c->stride,t->work);
    LdrMapLog(t->work,top);
    LdrHandoff(t->work,c->mode,map,c->map_size,c->stride);
  }
  Result(bad,top);
}

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CLdr *l=LDR;
  CEfiBoot *bs=st->BootServices;
  CEfiTextOut *out=st->ConOut;
  CEfiLoadedImage *self;
  CEfiFileSystem *fs;
  CEfiFile *root,*f;
  CTest *t;
  U8 *in,*p,*result;
  U64i i,n,s,size=TEST_IN;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,sizeof(CTest),&t))
    return 1;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,TEST_IN,&in))
    return 2;
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,TEST_OUT,&result))
    return 3;
  LdrFill(result,0,TEST_OUT);
  LdrFill(t,0,sizeof(CTest));
  if ((*bs->AllocatePool)(EFI_LOADER_DATA,TEST_WORK,&t->work))
    return 4;
  if ((*bs->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self))
    return 5;
  if ((*bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_SIMPLE_FS,&fs))
    return 6;
  if ((*fs->OpenVolume)(fs,&root))
    return 7;
  if ((*root->Open)(root,&f,L"\\CASES.BIN",EFI_FILE_READ,0))
    return 8;
  if ((*f->Read)(f,&size,in))
    return 9;
  (*f->Close)(f);

  l->st=st;
  l->bs=&t->bs;
  l->root=t;
  l->covered=1; //The log only, nothing on the screen
  t->bs.AllocatePages=&TestPages;
  t->file.Read=&TestRead;
  t->out=result;
  p=in;
  n=*p(U64i *);
  p+=8;
  for (i=0;i<n;i++) {
    t->kernel_size[i]=*p(U64i *);
    t->kernel[i]=p+8;
    p+=8+((t->kernel_size[i]+7)&~7);
  }
  n=*p(U64i *);
  p+=8;
  for (i=0;i<n;i++) {
    t->c=p;
    p+=sizeof(CCase);
    OneCase(p);
    p+=(t->c->map_size+7)&~7;
  }

  size=t->out-result;
  if ((*root->Open)(root,&f,L"\\RESULT.BIN",0x8000000000000003,0))
    return 10;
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
