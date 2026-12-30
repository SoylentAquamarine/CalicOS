// CalicOS loader: startup settings in the firmware's NVRAM.
//
// First the decisions, which only work on memory, then reading and writing.
//
// Apple: the firmware's default boot uses BootOrder and Boot#### too. After
// macOS is erased, Boot0080 still names its old partition: the Mac searches
// for it for 30 s, then tries BIOS mode ("No bootable device"). So BootOrder
// names only this loader. Keep any foreign Boot0080. Apple's own startup disk
// variables are deleted. A Mac with other stale settings needs one NVRAM
// reset (Cmd-Option-P-R at power-on).
//
// Any other PC keeps its owner's list: started from a removable disk nothing
// is changed, else our entry goes first and all others stay behind it in order.
#define BOOT_OUR_NUM    0x80
#define BOOT_OPT_MAX    600
#define BOOT_ORDER_MAX  64
#define VAR_ATTR        7 //Kept in NVRAM, for boot services and later

U64i PathLen(U8 *p,U64i with_end)
{//Bytes of a device path up to, or with, its end node. 0 if it is broken or
 //longer than 1024. Each node: type, subtype, U16 length.
  U64i n=0,len;
  while (n<1024) {
    len=p[n+2]|(p[n+3]<<8);
    if (p[n]==0x7F && p[n+1]==0xFF) {
      if (with_end)
        return n+4;
      return n;
    }
    if (len<4)
      return 0;
    n+=len;
  }
  return 0;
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

U64i BootOption(U8 *opt,U8 *part,U8 *file,U64i file_len)
{//Make the CalicOS load option: attributes, length of the path, name, path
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
{//Take our number out of the list, if it is there, and put it first. Returns the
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
{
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

U64i LdrBootNumber(U8 *opt,U64i n)
{//Find our description and complete partition/file path, even if saving
 //BootOrder failed last time. Only EFI_NOT_FOUND proves a slot is free.
  CHAR16 name[512],*digits=L"0123456789ABCDEF";
  CEfiGuid vendor;
  U8 old[BOOT_OPT_MAX];
  U64i len,status,i,j,num,k;
  if (!LDR->rt->GetNextVariableName)
    return 65536;
  name[0]=0;
  for (k=0;k<65536;k++) {
    len=sizeof(name);
    status=(*LDR->rt->GetNextVariableName)(&len,name,&vendor);
    if (status==EFI_NOT_FOUND)
      break;
    if (status)
      return 65536;
    if (len==18 && BytesSame(&vendor,EFI_GUID_GLOBAL_VARIABLE,16) &&
          BytesSame(name,L"Boot",8)) {
      num=0;
      for (i=4;i<8;i++) {
        j=0;
        while (j<16 && digits[j]!=name[i])
          j++;
        if (j==16)
          break;
        num=(num<<4)+j;
      }
      if (i==8) {
        len=BOOT_OPT_MAX;
        status=LdrVarGet(name,&len,old);
        if (!status && len==n && BytesSame(old+4,opt+4,n-4))
          return num;
        if (status && status!=EFI_BUFFER_TOO_SMALL)
          return 65536;
      }
    }
  }
  if (k==65536)
    return 65536;
  for (i=0;i<65536;i++) {
    num=(BOOT_OUR_NUM+i)&0xFFFF;
    BootName(name,num);
    len=BOOT_OPT_MAX;
    status=LdrVarGet(name,&len,old);
    if (status==EFI_NOT_FOUND)
      return num;
    if (status && status!=EFI_BUFFER_TOO_SMALL)
      return 65536;
  }
  return 65536;
}

U0 LdrBootList()
{//Register this loader and put it in BootOrder, by the rules above.
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CHAR16 nm[9];
  U16i ord[BOOT_ORDER_MAX+1];
  U8 opt[BOOT_OPT_MAX],old[BOOT_OPT_MAX],*dev,*part;
  U64i n,len,cnt=0,got,apple=LdrIsApple,num,i,same=0,changed=0;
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
    if (n&1) return; //Do not rewrite a malformed list.
    cnt=n/2;
    LdrBootShow(ord,cnt);
  }
  if ((*l->bs->HandleProtocol)(l->image,EFI_GUID_LOADED_IMAGE,&self))
    return;
  if (!self || !self->FilePath)
    return;
  //Missing Block I/O information is no permission to change startup settings.
  if (!LdrIsFixed(self->DeviceHandle)) {
    LdrPuts(L"\nRemovable or unknown disk: boot list left alone");
    return;
  }
  if (got && got!=EFI_NOT_FOUND) {
    LdrPuts(L"\nBootOrder not readable: left alone");
    return;
  }
  if ((*l->bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_DEVICE_PATH,&dev))
    return;
  part=PathPartition(dev);
  len=PathLen(self->FilePath,1);
  if (!part || !len) {
    LdrPuts(L"\nBoot option: no partition path");
    return;
  }
  n=BootOption(opt,part,self->FilePath,len);
  if (!n)
    return;
  num=LdrBootNumber(opt,n);
  if (num>=65536)
    return;
  BootName(nm,num);
  len=BOOT_OPT_MAX;
  got=LdrVarGet(nm,&len,old);
  if (!got) {
    //Recheck the description and path before changing attributes.
    if (len!=n || !BytesSame(old+4,opt+4,n-4))
      return;
    same=BytesSame(opt,old,n);
  } else if (got!=EFI_NOT_FOUND)
    return;
  LdrPuts(L"\n");
  LdrPuts(nm);
  if (same)
    LdrPuts(L": already CalicOS");
  else {
    len=BOOT_OPT_MAX;
    if (LdrVarSet(nm,n,opt) || LdrVarGet(nm,&len,old) ||
          len!=n || !BytesSame(old,opt,n)) {
      LdrPuts(L": not saved");
      return;
    }
    LdrPuts(L": saved CalicOS");
  }
  if (apple) {
    LdrAppleClear;
    if (cnt==1 && ord[0]==num)
      return;
    cnt=0;
  } else {
    //Collapse older copies of this exact option in the list, leaving
    //unrelated paths and the firmware variables themselves intact.
    for (i=0;i<cnt;i++)
      if (ord[i]!=num) {
        BootName(nm,ord[i]);
        len=BOOT_OPT_MAX;
        if (!LdrVarGet(nm,&len,old) && len==n && BytesSame(old+4,opt+4,n-4)) {
          ord[i]=num;
          changed=1;
        }
      }
    BootName(nm,num);
    if (!changed && cnt && ord[0]==num) {
      for (i=1;i<cnt;i++)
        if (ord[i]==num)
          break;
      if (i==cnt)
        return;
    }
  }
  n=BootFirst(ord,cnt,num);
  if (LdrVarSet(L"BootOrder",2*(n+1),ord))
    LdrPuts(L"\nBootOrder: not saved");
  else {
    LdrPuts(L"\nBootOrder: ");
    LdrPuts(nm+4);
    if (n)
      LdrPuts(L" first, the others kept");
  }
}
