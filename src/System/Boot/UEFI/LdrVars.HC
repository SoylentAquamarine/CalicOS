// CalicOS loader: startup settings in the firmware's NVRAM.
//
// First the decisions, which only work on memory, then reading and writing.
//
// Apple: the firmware's default boot uses BootOrder and Boot#### too. After
// macOS is erased, Boot0080 still names its old partition: the Mac searches
// for it for 30 s, then tries BIOS mode ("No bootable device"). So Boot0080
// becomes this loader and BootOrder just {0080}. Apple's own startup disk
// variables are deleted. A Mac with other stale settings needs one NVRAM
// reset (Cmd-Option-P-R at power-on).
//
// Any other PC keeps its owner's list: started from a removable disk nothing
// is changed, else our entry goes first and all others stay behind it in order.
// Ours is the one called "CalicOS", or a new one with a free number from 0080 up:
// 0080 may belong to another system. "keep-boot-list" in \STARTUP.TXT: never.
#define BOOT_OUR_NUM    0x80
#define BOOT_NUM_LAST   0xBF
#define BOOT_NUM_NONE   0x10000
#define BOOT_OPT_MAX    600
#define BOOT_ORDER_MAX  64
#define VAR_ATTR        7 //Kept in NVRAM, for boot services and later

U64i PathLenIn(U8 *p,U64i max,U64i with_end)
{//Bytes of a device path up to, or with, its end node. 0 if it is broken or
 //longer than MAX, and nothing behind MAX is read. Each node: type, subtype, U16 length.
  U64i n=0,len;
  while (n+4<=max) {
    len=p[n+2]|(p[n+3]<<8);
    if (p[n]==0x7F && p[n+1]==0xFF) {
      if (with_end)
        return n+4;
      return n;
    }
    if (len<4 || len>max-n)
      return 0;
    n+=len;
  }
  return 0;
}

U64i PathLen(U8 *p,U64i with_end)
{//One of the firmware's own.
  return PathLenIn(p,1028,with_end);
}

U8 *PathPartition(U8 *p)
{//The last hard drive (partition) node of a device path, or 0.
  U64i at=0,len,end=PathLen(p,0);
  U8 *res=0;
  while (at<end) { //PathLen has checked that each length is at least 4
    len=p[at+2]|(p[at+3]<<8);
    if (p[at]==4 && p[at+1]==1 && len>=42)
      res=p+at;
    at+=len;
  }
  return res;
}

U64i PathPlace(U8 *p)
{//Where the disk is, for the kernel, if a copy of it is there too: 1 SATA with its port, 2 NVMe, then
 //function and device of the last PCI node. 0 if the path says neither.
  U64i at=0,len,end=PathLen(p,0),pci=0,res=0;
  while (at<end) {
    len=p[at+2]|(p[at+3]<<8);
    if (p[at]==1 && p[at+1]==1 && len>=6)
      pci=((p[at+4]&7)<<7)|((p[at+5]&31)<<10);
    if (p[at]==3 && p[at+1]==18 && len>=10 && p[at+4]<32 && !p[at+5])
      res=1|(p[at+4]<<2);
    if (p[at]==3 && p[at+1]==23)
      res=2;
    at+=len;
  }
  if (!res)
    return 0;
  return res|pci;
}

U0 LdrPartNote()
{//Remember which partition we are on, for the kernel: that one is C, whatever other
 //disks and partitions there are. Only a GPT has names for them.
  CLdr *l=LDR;
  U8 *path,*part;
  if ((*l->bs->HandleProtocol)(l->volume,EFI_GUID_DEVICE_PATH,&path) || !path)
    return;
  part=PathPartition(path);
  if (!part || part[40]!=2 || part[41]!=2)
    return;
  LdrCopy(l->part,part+24,16);
  l->part_at=PathPlace(path);
  l->part_ok=1;
}

U64i BootOption(U8 *opt,U8 *part,U8 *file,U64i file_len)
{//Make the Boot0080 load option: attributes, length of the path, name, path
 //(partition and file, the short form). Returns its size, 0 if it won't fit.
  CHAR16 *name=L"CalicOS";
  U64i i,n=0,part_len=part[2]|(part[3]<<8),len=part_len+file_len;
  if (6+sizeof(L"CalicOS")+len>BOOT_OPT_MAX)
    return 0;
  opt[0]=1; //LOAD_OPTION_ACTIVE
  opt[1]=0;
  opt[2]=0;
  opt[3]=0;
  opt[4]=len;
  opt[5]=len>>8;
  n=6;
  for (i=0;i<sizeof(L"CalicOS")/2;i++) { //With the final zero
    opt[n]=name[i];
    opt[n+1]=name[i]>>8;
    n+=2;
  }
  for (i=0;i<part_len;i++) {
    opt[n]=part[i];
    n++;
  }
  for (i=0;i<file_len;i++) {
    opt[n]=file[i];
    n++;
  }
  return n;
}

U64i BootFirst(U16i *ord,U64i cnt,U64i num)
{//Take entry NUM out of the list, if it is there, and put it first. Returns the
 //number of other entries. ORD needs room for one more.
  U64i i,k=0;
  for (i=0;i<cnt;i++)
    if (ord[i]!=num) {
      ord[k]=ord[i];
      k++;
    }
  for (i=k;i;i--)
    ord[i]=ord[i-1];
  ord[0]=num;
  return k;
}

U64i BytesSame(U8 *a,U8 *b,U64i n)
{
  while (n) {
    if (*a!=*b)
      return 0;
    a++;
    b++;
    n--;
  }
  return 1;
}

U0 BootName(CHAR16 *nm,U64i num)
{//"Boot0080" for 0x80. NM has nine units.
  CHAR16 *digits=L"0123456789ABCDEF";
  nm[0]='B';
  nm[1]='o';
  nm[2]='o';
  nm[3]='t';
  nm[4]=digits[(num>>12)&15];
  nm[5]=digits[(num>>8)&15];
  nm[6]=digits[(num>>4)&15];
  nm[7]=digits[num&15];
  nm[8]=0;
}

U64i LdrIsApple()
{
  CHAR16 *v=LDR->st->FirmwareVendor,*a=L"Apple";
  U64i i;
  if (!v)
    return 0;
  for (i=0;i<5;i++)
    if (v[i]!=a[i])
      return 0;
  return 1;
}

U64i LdrIsFixed(EFI_HANDLE dev)
{//Is it surely a built-in disk? If the firmware can't say, no: then its list is left alone.
  CEfiBlockIo *io;
  if ((*LDR->bs->HandleProtocol)(dev,EFI_GUID_BLOCK_IO,&io))
    return 0;
  if (!io || !io->Media)
    return 0;
  return io->Media->RemovableMedia==0;
}

U64i LdrVarGet(CHAR16 *name,U64i *size,U8 *buf)
{
  U32i attr;
  return (*LDR->rt->GetVariable)(name,EFI_GUID_GLOBAL_VARIABLE,&attr,size,buf);
}

U64i LdrVarSet(CHAR16 *name,U64i size,U8 *buf)
{
  return (*LDR->rt->SetVariable)(name,EFI_GUID_GLOBAL_VARIABLE,VAR_ATTR,size,
        buf);
}

U0 LdrPutDesc(U8 *opt,U64i n)
{//A load option's name. Other characters than ASCII become '?'.
  U8 t[64];
  U64i i=6,j=0;
  while (i+1<n && j<63 && (opt[i] || opt[i+1])) {
    if (32<=opt[i] && opt[i]<127)
      t[j]=opt[i];
    else
      t[j]='?';
    j++;
    i+=2;
  }
  t[j]=0;
  LdrPutAscii(t);
}

U0 LdrBootShow(U16i *ord,U64i cnt)
{//Log the list, for computers that later don't start. At most eight.
  CHAR16 nm[9];
  U8 old[BOOT_OPT_MAX];
  U64i k,len;
  LdrPuts(L"\nBootOrder:");
  for (k=0;k<cnt && k<8;k++) {
    BootName(nm,ord[k]);
    LdrPuts(L"\n  ");
    LdrPutHex(ord[k]);
    LdrPuts(L" ");
    len=BOOT_OPT_MAX;
    if (LdrVarGet(nm,&len,old))
      LdrPuts(L"(missing)");
    else
      LdrPutDesc(old,len);
  }
}

U64i LdrBootNumber(U16i *ord,U64i cnt,U8 *opt,U64i n)
{//The number for our entry on a PC: the one that is just right already, else one
 //called "CalicOS" (from an earlier install), else a free one.
  CHAR16 nm[9];
  U8 old[BOOT_OPT_MAX];
  U64i i,num,len,status,ours=BOOT_NUM_NONE,unused=BOOT_NUM_NONE;
  for (i=0;i<cnt+BOOT_NUM_LAST-BOOT_OUR_NUM+1;i++) {
    if (i<cnt)
      num=ord[i];
    else
      num=BOOT_OUR_NUM+i-cnt;
    BootName(nm,num);
    len=BOOT_OPT_MAX;
    status=LdrVarGet(nm,&len,old);
    if (!status) {
      if (len==n)
        if (BytesSame(old,opt,n))
          return num;
      if (ours==BOOT_NUM_NONE && len>22) //Attributes, length, then the name
        if (BytesSame(old+6,L"CalicOS",16))
          ours=num;
    } else if (status==EFI_NOT_FOUND && i>=cnt && unused==BOOT_NUM_NONE)
      unused=num;
  }
  if (ours!=BOOT_NUM_NONE)
    return ours;
  return unused;
}

U0 LdrBootList()
{//Make an entry that starts this loader and put it in BootOrder, by the rules above.
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CHAR16 nm[9];
  U16i ord[BOOT_ORDER_MAX+1];
  U8 opt[BOOT_OPT_MAX],old[BOOT_OPT_MAX],*dev,*part;
  U64i n,len,cnt=0,got,apple=LdrIsApple,same=0,num=BOOT_OUR_NUM;
  if (!l->rt)
    return;
  n=2;
  ord[0]=0xFFFF;
  if (!LdrVarGet(L"BootCurrent",&n,ord)) {
    LdrPuts(L"\nBootCurrent ");
    LdrPutHex(ord[0]);
  }
  n=2*BOOT_ORDER_MAX;
  got=LdrVarGet(L"BootOrder",&n,ord);
  if (got)
    LdrPuts(L"\nBootOrder: none");
  else {
    cnt=n/2;
    LdrBootShow(ord,cnt);
  }
  if (l->start_keep) {
    LdrPuts(L"\nSTARTUP.TXT: boot list left alone");
    return;
  }
  if ((*l->bs->HandleProtocol)(l->image,EFI_GUID_LOADED_IMAGE,&self))
    return;
  if (!self->FilePath)
    return;
  if (!apple) {
    if (!LdrIsFixed(self->DeviceHandle)) {
      LdrPuts(L"\nRemovable disk: boot list left alone");
      return;
    }
    if (got && got!=EFI_NOT_FOUND) { //There is a list, but we can't read it
      LdrPuts(L"\nBootOrder not readable: left alone");
      return;
    }
  }
  if ((*l->bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_DEVICE_PATH,&dev))
    return;
  part=PathPartition(dev);
  len=PathLen(self->FilePath,1);
  if (!part || !len) {
    LdrPuts(L"\nBoot0080: no partition path");
    return;
  }
  n=BootOption(opt,part,self->FilePath,len);
  if (!n)
    return;
  // Write only what differs: NVRAM is flash and wears out.
  if (!apple) {
    num=LdrBootNumber(ord,cnt,opt,n);
    if (num==BOOT_NUM_NONE) {
      LdrPuts(L"\nBoot entry: no free number");
      return;
    }
  }
  BootName(nm,num);
  len=BOOT_OPT_MAX;
  if (!LdrVarGet(nm,&len,old))
    if (len==n)
      same=BytesSame(opt,old,n);
  LdrPuts(L"\n");
  LdrPuts(nm);
  if (same)
    LdrPuts(L": already CalicOS");
  else if (LdrVarSet(nm,n,opt)) {
    LdrPuts(L": not saved");
    if (!apple) //Never put first what isn't there, or is somebody else's
      return;
  } else
    LdrPuts(L": saved CalicOS");
  if (apple)
    cnt=0;
  else if (cnt && ord[0]==num) {
    LdrPuts(L"\nBootOrder: ");
    LdrPuts(nm+4);
    LdrPuts(L" is first already");
    return;
  }
  n=BootFirst(ord,cnt,num);
  if (LdrVarSet(L"BootOrder",2*(n+1),ord)) {
    LdrPuts(L"\nBootOrder: not saved");
    return;
  }
  LdrPuts(L"\nBootOrder: ");
  LdrPuts(nm+4);
  if (n)
    LdrPuts(L" first, the others kept");
}

U0 LdrAppleClearOne(CHAR16 *name)
{//Delete one of Apple's startup disk variables, if it exists.
  CEfiRuntime *rt=LDR->rt;
  U8 old[1024];
  U64i n=1024,s;
  U32i attr;
  s=(*rt->GetVariable)(name,EFI_GUID_APPLE_BOOT,&attr,&n,old);
  if (!s || s==EFI_BUFFER_TOO_SMALL) {
    LdrPuts(L"\nNVRAM: deleting ");
    LdrPuts(name);
    if ((*rt->SetVariable)(name,EFI_GUID_APPLE_BOOT,0,0,0))
      LdrPuts(L" failed");
    else
      LdrPuts(L" ok");
  }
}

U0 LdrAppleClear()
{
  if (LdrIsApple && LDR->rt) {
    LdrAppleClearOne(L"efi-boot-device");
    LdrAppleClearOne(L"efi-boot-device-data");
    LdrAppleClearOne(L"BootCampHD");
    LdrAppleClearOne(L"efi-boot-next");
  }
}
