// CalicOS loader: read the kernel and check that it is one we know.
//
// The functions return 0, or what is wrong with the number for it in l->bad.
// The caller stops with LdrFail. So a test can run them on bad kernels.

CHAR16 *LdrKernelRead(CEfiFile *f)
{//Read l->kernel_size bytes to where the kernel runs, or if that isn't free,
 //to a buffer above 16 MB (l->staged). l->kernel_at is the place.
  CLdr *l=LDR;
  U64i at=LDR_LOW_AT,n=l->kernel_size,s;
  U64i pages=(LDR_KERNEL_AT+n-LDR_LOW_AT+0xFFF)>>12;
  l->kernel_pages=0;
  l->staged=0;
  l->kernel_at=LDR_KERNEL_AT;
  // From 0x1000: the code that switches modes and a stack go there too.
  if (s=(*l->bs->AllocatePages)(EFI_ALLOCATE_ADDRESS,EFI_LOADER_DATA,
        pages,&at)) {
    // Apple's firmware keeps data there until ExitBootServices. The kernel is
    // moved down after that.
    LdrPuts(L"Low memory 0x1000.. in use ");
    LdrPutHex(s);
    LdrPuts(L": kernel goes there after exit.\n");
    pages=(n+0xFFF)>>12;
    at=0xFFFFFFFF; //At most: below 4 GB
    if (s=(*l->bs->AllocatePages)(EFI_ALLOCATE_MAX,EFI_LOADER_DATA,
          pages,&at)) {
      l->bad=s;
      return L"kernel buffer";
    }
    l->staged=1;
    l->kernel_at=at;
  }
  l->kernel_base=at;
  l->kernel_pages=pages;
  if (l->staged) {
    // Below 16 MB it would be cleared before it is moved.
    if (at<LDR_LOW_CLEAR_END || at+n>0x100000000) {
      l->bad=at;
      return L"kernel buffer in low 16 MB";
    }
  }
  if ((s=(*f->Read)(f,&n,l->kernel_at)) || n!=l->kernel_size) {
    l->bad=s;
    return L"kernel read";
  }
  return 0;
}

CHAR16 *LdrKernelCheck(U8 *k)
{//Find the 32-bit entry and see that everything the loader is going to write
 //is where it expects it. Then ask the kernel to clear the memory it takes:
 //UEFI leaves old data in RAM, and CalicOS expects zeros as after a BIOS start.
  CLdr *l=LDR;
  U8 *b=k+LDRK_FILE_HDR;
  U64i size=l->kernel_size,n=size-LDRK_FILE_HDR,i,at,off,end=0;
  l->entry=0;
  l->bad=size;
  if (size<LDRK_GDT+LDRK_CS64+16)
    return L"kernel too short";
  // The file knows its own size.
  if (*(k+LDRK_FILE_SIZE)(U64i *)>size)
    return L"kernel cut short";
  l->bad=*(k+LDRK_GDT+LDRK_CS64)(U64i *);
  if (l->bad!=LDRK_CS64_VAL)
    return L"kernel layout (GDT) mismatch";

  // KStart16 ends with a far jump: 66 EA, U32 CORE0_32BIT_INIT, U16 selector.
  // The offset counts from SYS_KERNEL, the base of that segment.
  for (i=32;i+8<n && i<0x10000 && !end;i++)
    if (b[i]==0x66 && b[i+1]==0xEA && b[i+6]==LDRK_BOOT_CS && !b[i+7]) {
      off=*(b+i+2)(U32i *);
      if (off>i && off<n) {
        l->entry=off;
        end=i+8;
      }
    }
  l->bad=0;
  if (!end)
    return L"no 32-bit entry";

  at=(end+7)&~7;
  l->bad=at;
  if (at+LDRK_MEM_INIT_VAL>=n)
    return L"kernel layout (MEM vars) mismatch";
  for (i=0;i<LDRK_MEM_SIZE;i++)
    if (b[at+i])
      return L"kernel layout (MEM vars) mismatch";

  // The kernel adds its own address to each place in this table:
  // U8 type, U32 count, U8 zero, then a U32 for each.
  off=*(k+LDRK_PATCH_OFF)(U64i *);
  l->bad=off;
  if (off<LDRK_GDT || off>size-6)
    return L"kernel layout (patch table) mismatch";
  i=*(k+off+1)(U32i *);
  if (i>(size-off-6)/4)
    return L"kernel layout (patch table) mismatch";

  b[at+LDRK_MEM_INIT_FLAG]=1;
  b[at+LDRK_MEM_INIT_VAL]=0;
  return 0;
}
