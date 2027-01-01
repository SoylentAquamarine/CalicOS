// Test only: changes what the firmware answers, then starts \LOADER.EFI, the
// C or the Calico C loader. Both get exactly the same mock. See efi_m4.py.
//
// \MOCK.BIN: one byte of MOCKm_ flags, one with the number of times the memory
// map changes just before ExitBootServices, then variables: U16 bytes of the name
// with its zero, U16 bytes of data, GUID, name, data. A name of 0 bytes ends it.
// \SCREEN.BIN, for video_vm.py: a monitor. U16: number of monitors, number of
// modes, the mode set now; width and height of each mode; 128 bytes of EDID for
// each monitor. With modes the loader gets a GOP that stands for the real one.
// What the loader asks for goes to I/O port 0xE9, a line for each call.
#include "::/System/Boot/UEFI/EFI.HH"
#define MOCKm_APPLE     1  //FirmwareVendor is "Apple"
#define MOCKm_DENY      2  //SetVariable fails: write protected
#define MOCKm_ORDER_BAD 4  //Reading BootOrder is a device error
#define MOCKm_CONCTL    8  //Apple's ConsoleControl protocol exists
#define MOCKm_GOP       16 //A GOP with the modes below
#define MOCKm_LOW       32 //Memory from 0x1000 up is taken, as on Apple's
#define MOCKm_SLOW      64 //A disk that takes 3 s to read the kernel
#define MOCKm_DIRTY     128 //Old data in the memory from 1 MB to 8 MB
#define MOCK_MODES      4
#define MOCK_MOST       16
#define EFI_WRITE_PROTECTED 0x8000000000000008
#define EFI_DEVICE_ERROR 0x8000000000000007

class CVar
{//SIZE bytes of the name, DATA_SIZE bytes, used if NAME_SIZE isn't 0.
  U64i name_size,data_size;
  CEfiGuid guid;
  U8 name[64],data[2048];
};

class CMockEdid
{
  U32i size,pad;
  U8 *data;
};

class CMock
{
  CEfiSystem *st;
  U64i flags,stale;
  CEfiGop *real;
  CEfiConsoleControl con;
  CEfiGop gop;
  CEfiGopMode mode;
  CEfiGopInfo info[MOCK_MOST];
  EFI_STATUS efiapi (*clear)(CEfiTextOut *self);
  EFI_STATUS efiapi (*locate)(CEfiGuid *guid,U8 *registration,U8 **interface);
  EFI_STATUS efiapi (*pages)(UINTN type,UINTN mem_type,UINTN pages,U64i *addr);
  EFI_STATUS efiapi (*exit)(EFI_HANDLE image,UINTN key);
  U8 path[1024],file[8192];
  CVar var[16];
  U16i screen[512];
  CMockEdid edid[2];
};
#define EFI_BSS_SIZE sizeof(CMock)

asm {
        ALIGN   8,0
MOCK_SLOT::
        DU64    EFI_BSS;
MOCK_EDID_ACTIVE:: //EFI_EDID_ACTIVE_PROTOCOL
        DU32    0xBD8C1056;
        DU16    0x9F36,0x44EC;
        DU8     0x92,0xA8,0xA6,0x33,0x7F,0x81,0x79,0x86;
MOCK_OUT: //RCX: byte for port 0xE9
        MOV     RAX,RCX
        MOV     DX,0xE9
        OUT     DX,AL
        RET
        ALIGN   8,0
MOCK_CALLS::
        DU64    MOCK_OUT;
}
#define MOCK (*MOCK_SLOT(CMock **))

class CMockCalls
{
  U0 efiapi (*out)(U64i c);
};

class CBootLoad
{//Slots of CEfiBoot that the loader itself doesn't use.
  U8 before[128];
  EFI_STATUS efiapi (*Install)(U8 **handle,CEfiGuid *guid,UINTN type,
        U8 *interface);
  U8 between[64];
  EFI_STATUS efiapi (*LoadImage)(U8 policy,EFI_HANDLE parent,U8 *path,U8 *src,
        UINTN size,U8 **handle);
  EFI_STATUS efiapi (*StartImage)(EFI_HANDLE image,UINTN *size,U8 **data);
};

U0 PutByte(U64i c)
{
  CMockCalls *calls=MOCK_CALLS;
  (*calls->out)(c);
}

U0 PutText(CHAR16 *s)
{
  while (*s) {
    PutByte(*s);
    s++;
  }
}

U0 PutHexN(U8 *p,U64i n)
{//Bytes in memory order.
  CHAR16 *digits=L"0123456789ABCDEF";
  while (n) {
    PutByte(digits[*p>>4]);
    PutByte(digits[*p&15]);
    p++;
    n--;
  }
}

U64i Same(U8 *a,U8 *b,U64i n)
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

U0 Copy(U8 *d,U8 *s,U64i n)
{
  while (n) {
    *d=*s;
    d++;
    s++;
    n--;
  }
}

U64i NameSize(CHAR16 *s)
{
  U64i n=0;
  while (s[n])
    n++;
  return 2*(n+1);
}

CVar *Find(CHAR16 *name,CEfiGuid *guid)
{
  U64i i,n=NameSize(name);
  CVar *v=&MOCK->var[0];
  for (i=0;i<16;i++) {
    if (v->name_size==n)
      if (Same(v->name,name,n) && Same(&v->guid,guid,16))
        return v;
    v++;
  }
  return 0;
}

EFI_STATUS efiapi MockGet(CHAR16 *name,CEfiGuid *guid,U32i *attr,UINTN *size,
        U8 *data)
{
  CVar *v;
  if (MOCK->flags&MOCKm_ORDER_BAD)
    if (NameSize(name)==20 && Same(name,L"BootOrder",20))
      return EFI_DEVICE_ERROR;
  v=Find(name,guid);
  if (!v)
    return EFI_NOT_FOUND;
  if (*size<v->data_size) {
    *size=v->data_size;
    return EFI_BUFFER_TOO_SMALL;
  }
  *size=v->data_size;
  *attr=7;
  Copy(data,v->data,v->data_size);
  return EFI_SUCCESS;
}

EFI_STATUS efiapi MockSet(CHAR16 *name,CEfiGuid *guid,U32i attr,UINTN size,
        U8 *data)
{
  CVar *v;
  U64i i;
  PutText(L"SET ");
  PutText(name);
  PutByte(' ');
  PutHexN(guid,16);
  PutByte(' ');
  PutHexN(&attr,4);
  PutByte(' ');
  PutHexN(data,size);
  PutByte('\n');
  if (MOCK->flags&MOCKm_DENY)
    return EFI_WRITE_PROTECTED;
  v=Find(name,guid);
  if (!size) {
    if (!v)
      return EFI_NOT_FOUND;
    v->name_size=0;
    return EFI_SUCCESS;
  }
  if (!v) {
    v=&MOCK->var[0];
    for (i=0;i<15 && v->name_size;i++)
      v++;
    v->name_size=NameSize(name);
    Copy(v->name,name,v->name_size);
    Copy(&v->guid,guid,16);
  }
  v->data_size=size;
  Copy(v->data,data,size);
  return EFI_SUCCESS;
}

EFI_STATUS efiapi MockClear(CEfiTextOut *self)
{
  PutText(L"CLEAR\n");
  return (*MOCK->clear)(self);
}

EFI_STATUS efiapi MockConMode(CEfiConsoleControl *self,UINTN mode)
{
  PutText(L"CONSOLE ");
  PutByte('0'+mode);
  PutByte('\n');
  return EFI_SUCCESS;
}

EFI_STATUS efiapi MockDog(UINTN seconds,U64i code,UINTN size,CHAR16 *text)
{
  PutText(L"WATCHDOG ");
  PutHexN(&seconds,8);
  PutByte('\n');
  return EFI_SUCCESS;
}

EFI_STATUS efiapi MockQuery(CEfiGop *self,U32i mode,UINTN *size,
        CEfiGopInfo **info)
{
  if (mode>=MOCK->mode.MaxMode || (mode==2 && !MOCK->screen[1])) //A hole in the list
    return EFI_DEVICE_ERROR;
  *size=sizeof(CEfiGopInfo);
  *info=&MOCK->info[mode];
  return EFI_SUCCESS;
}

EFI_STATUS efiapi MockMode(CEfiGop *self,U32i mode)
{
  CMock *k=MOCK;
  PutText(L"MODE ");
  PutByte('0'+mode);
  PutByte('\n');
  k->mode.Mode=mode;
  k->mode.Info=&k->info[mode];
  return EFI_SUCCESS;
}

EFI_STATUS efiapi MockLocate(CEfiGuid *guid,U8 *registration,U8 **interface)
{
  CMock *k=MOCK;
  if (k->flags&MOCKm_GOP && Same(guid,EFI_GUID_GOP,16)) {
    *interface=&k->gop;
    return EFI_SUCCESS;
  }
  if (k->flags&MOCKm_CONCTL && Same(guid,EFI_GUID_CONSOLE_CONTROL,16)) {
    *interface=&k->con;
    return EFI_SUCCESS;
  }
  return (*k->locate)(guid,registration,interface);
}

EFI_STATUS efiapi MockPages(UINTN type,UINTN mem_type,UINTN pages,U64i *addr)
{
  if (MOCK->flags&MOCKm_SLOW && type==EFI_ALLOCATE_ADDRESS)
    (*MOCK->st->BootServices->Stall)(3000000);
  if (MOCK->flags&MOCKm_LOW && type==EFI_ALLOCATE_ADDRESS)
    return EFI_NOT_FOUND;
  return (*MOCK->pages)(type,mem_type,pages,addr);
}

EFI_STATUS efiapi MockExit(EFI_HANDLE image,UINTN key)
{//Allocating a page changes the map, so the real firmware refuses the old key.
  CMock *k=MOCK;
  U64i at=0xFFFFFFFF;
  PutText(L"EXIT\n");
  if (k->stale) {
    k->stale--;
    (*k->pages)(EFI_ALLOCATE_MAX,EFI_LOADER_DATA,1,&at);
  }
  return (*k->exit)(image,key);
}

U0 MockDirty()
{//Pages given back keep what was in them, up to the last byte.
  U64i at=0x100000,i;
  U64i *p=at;
  if ((*MOCK->st->BootServices->AllocatePages)(EFI_ALLOCATE_ADDRESS,
        EFI_LOADER_DATA,0x700,&at))
    return;
  for (i=0;i<0x700000/8;i++)
    p[i]=0xAAAAAAAAAAAAAAAA;
  (*MOCK->st->BootServices->FreePages)(at,0x700);
  PutText(L"DIRTY\n");
}

U0 MockSetInfo(U64i n,U64i w,U64i h,U64i format)
{
  CEfiGopInfo *i=&MOCK->info[n];
  i->HorizontalResolution=w;
  i->VerticalResolution=h;
  i->PixelFormat=format;
  i->PixelsPerScanLine=MOCK->real->Mode->Info->PixelsPerScanLine;
}

U0 MockGopInit(CEfiBoot *bs)
{//Drawn in the real framebuffer. Modes: a format the kernel can't use, a big
 //one, none, and the smallest that fits 700x500, with red and blue swapped.
  CMock *k=MOCK;
  if (!(*bs->LocateProtocol)(EFI_GUID_GOP,0,&k->real)) {
    MockSetInfo(0,720,500,2);
    MockSetInfo(1,1024,768,1);
    MockSetInfo(3,800,600,0);
    k->mode.MaxMode=MOCK_MODES;
    k->mode.Info=&k->info[0];
    k->mode.SizeOfInfo=sizeof(CEfiGopInfo);
    k->mode.FrameBufferBase=k->real->Mode->FrameBufferBase;
    k->mode.FrameBufferSize=k->real->Mode->FrameBufferSize;
    k->gop.QueryMode=&MockQuery;
    k->gop.SetMode=&MockMode;
    k->gop.Mode=&k->mode;
  }
}

U0 MockScreen(CEfiBoot *bs)
{//\SCREEN.BIN is in k->screen.
  CMock *k=MOCK;
  CBootLoad *more=bs;
  EFI_HANDLE *list;
  EFI_HANDLE h; //On a line of its own: behind a comma it would be a U8
  CMockEdid *was;
  U16i *p=k->screen+3;
  U64i i,n=0,modes=k->screen[1];
  if ((*bs->LocateProtocol)(EFI_GUID_GOP,0,&k->real))
    return;
  if ((*bs->LocateHandleBuffer)(2,EFI_GUID_GOP,0,&n,&list))
    return;
  if (modes) {
    k->flags|=MOCKm_GOP;
    for (i=0;i<modes;i++) {
      MockSetInfo(i,p[0],p[1],1);
      k->info[i].PixelsPerScanLine=p[0];
      p+=2;
    }
    k->mode.MaxMode=modes;
    k->mode.Mode=k->screen[2];
    k->mode.Info=&k->info[k->screen[2]];
    k->mode.SizeOfInfo=sizeof(CEfiGopInfo);
    k->mode.FrameBufferBase=k->real->Mode->FrameBufferBase;
    k->mode.FrameBufferSize=k->real->Mode->FrameBufferSize;
    k->gop.QueryMode=&MockQuery;
    k->gop.SetMode=&MockMode;
    k->gop.Mode=&k->mode;
  }
  for (i=0;i<k->screen[0];i++) {
    k->edid[i].size=128;
    k->edid[i].data=p+i*64;
    h=list[0];
    if (i) { //Another screen
      h=0;
      (*more->Install)(&h,EFI_GUID_GOP,0,k->real);
    }
    if (!(*bs->HandleProtocol)(h,MOCK_EDID_ACTIVE,&was)) {
      PutText(L"EDID WAS THERE\n"); //The real firmware's: ours in its place
      was->size=128;
      was->data=k->edid[i].data;
    } else if ((*more->Install)(&h,MOCK_EDID_ACTIVE,0,&k->edid[i]))
      PutText(L"NO EDID\n");
  }
}

U64i Config(EFI_HANDLE dev,CEfiBoot *bs)
{
  CMock *k=MOCK;
  CEfiFileSystem *fs;
  CEfiFile *root,*f;
  CVar *v=&k->var[0];
  U8 *p=k->file+2;
  U64i n=8191,s;
  if (s=(*bs->HandleProtocol)(dev,EFI_GUID_SIMPLE_FS,&fs))
    return s;
  if (s=(*fs->OpenVolume)(fs,&root))
    return s;
  if (s=(*root->Open)(root,&f,L"\\MOCK.BIN",EFI_FILE_READ,0))
    return s;
  if (s=(*f->Read)(f,&n,k->file))
    return s;
  (*f->Close)(f);
  n=1023;
  if (!(*root->Open)(root,&f,L"\\SCREEN.BIN",EFI_FILE_READ,0)) {
    (*f->Read)(f,&n,k->screen);
    (*f->Close)(f);
  }
  (*root->Close)(root);
  k->flags=k->file[0];
  k->stale=k->file[1];
  while (p[0]) {
    v->name_size=p[0];
    v->data_size=p[2]|(p[3]<<8);
    Copy(&v->guid,p+4,16);
    p+=20;
    Copy(v->name,p,v->name_size);
    p+=v->name_size;
    Copy(v->data,p,v->data_size);
    p+=v->data_size;
    v++;
  }
  return 0;
}

EFI_STATUS efiapi EFI_MAIN(EFI_HANDLE image,CEfiSystem *st)
{
  CMock *k=MOCK;
  CEfiBoot *bs=st->BootServices;
  CEfiRuntime *rt=st->RuntimeServices;
  CEfiTextOut *out=st->ConOut;
  CEfiLoadedImage *self;
  CHAR16 *name=L"\\LOADER.EFI";
  U8 *dev,*child;
  U64i s,n=0,len;
  CBootLoad *more=bs;
  k->st=st;
  if ((*bs->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self))
    return EFI_ABORTED;
  if ((*bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_DEVICE_PATH,&dev))
    return EFI_ABORTED;
  if (s=Config(self->DeviceHandle,bs))
    return s;
  if (k->flags&MOCKm_GOP)
    MockGopInit(bs);
  if (k->screen[0] || k->screen[1])
    MockScreen(bs);
  if (k->flags&MOCKm_DIRTY)
    MockDirty;
  // The volume's path, then a file node and the end node.
  while (dev[n]!=0x7F)
    n+=dev[n+2]|(dev[n+3]<<8);
  Copy(k->path,dev,n);
  len=NameSize(name);
  k->path[n]=4;
  k->path[n+1]=4;
  k->path[n+2]=len+4;
  Copy(k->path+n+4,name,len);
  n+=4+len;
  k->path[n]=0x7F;
  k->path[n+1]=0xFF;
  k->path[n+2]=4;
  if (s=(*more->LoadImage)(0,image,k->path,0,0,&child)) {
    PutText(L"NO LOADER\n");
    return s;
  }
  k->con.SetMode=&MockConMode;
  k->clear=out->ClearScreen;
  k->locate=bs->LocateProtocol;
  k->pages=bs->AllocatePages;
  k->exit=bs->ExitBootServices;
  if (k->flags&MOCKm_APPLE)
    st->FirmwareVendor=L"Apple";
  out->ClearScreen=&MockClear;
  bs->LocateProtocol=&MockLocate;
  bs->AllocatePages=&MockPages;
  bs->ExitBootServices=&MockExit;
  bs->SetWatchdogTimer=&MockDog;
  rt->GetVariable=&MockGet;
  rt->SetVariable=&MockSet;
  s=(*more->StartImage)(child,0,0);
  // The mock stays: the test stops the computer here.
  PutText(L"RETURNED\n");
  while (1)
    (*bs->Stall)(1000000);
  return s;
}

#include "::/System/Boot/UEFI/Sections.HC"
