// M3 test under firmware: L strings, EFI.HH and GUIDs.
// Prints "M3 OK", or "M3 FAIL" and the letter of the first failed check.
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/LayoutCheck.HC"

Bool Same(CHAR16 *a,CHAR16 *b)
{
  while (*a && *a==*b) {
    a++;
    b++;
  }
  return *a==*b;
}

CHAR16 *Pick(U64i n)
{//Literals as return values, from different branches.
  if (n)
    return L"one";
  return L"zero";
}

U64i Second(U64i a,CHAR16 *s,U64i b)
{//A literal pushed as a native stack argument.
  return a+s[1]+b;
}

U64i Strings()
{
  CHAR16 *p,*q;
  CHAR16 copy[]=L"Write me",padded[9]=L"ab",exact[3]=L"xy";
  U64i i;
  p=L"A\u00E9\U0001F600z";
  if (p[0]!='A' || p[1]!=0xE9 || p[2]!=0xD83D || p[3]!=0xDE00 ||
        p[4]!='z' || p[5] || p&1)
    return 'a';
  if (sizeof(L"A\u00E9\U0001F600z")!=12 || sizeof(L"")!=2)
    return 'b';
  p=L"a\0b";
  if (sizeof(L"a\0b")!=8 || p[1] || p[2]!='b' || p[3])
    return 'c';
  p=L"\r\n\t\\\"\'\d$$\x41\uFFFF\U0010FFFF";
  if (p[0]!=13 || p[1]!=10 || p[2]!=9 || p[3]!=92 || p[4]!=34 || p[5]!=39 ||
        p[6]!=36 || p[7]!=36 || p[8]!=65 || p[9]!=0xFFFF || p[10]!=0xDBFF ||
        p[11]!=0xDFFF || p[12])
    return 'd';
  // Arrays are writable copies, zero to the end.
  if (sizeof(copy)!=18 || !Same(copy,L"Write me"))
    return 'e';
  copy[0]='w';
  if (!Same(copy,L"write me") || Same(copy,L"Write me"))
    return 'f';
  if (padded[0]!='a' || padded[1]!='b' || exact[0]!='x' || exact[1]!='y' ||
        exact[2])
    return 'g';
  for (i=2;i<9;i++)
    if (padded[i])
      return 'h';
  if (!Same(Pick(1),L"one") || !Same(Pick(0),L"zero"))
    return 'i';
  if (Second(1000,L"AB",Second(1,L"CD",2))!=1000+66+1+68+2)
    return 'j';
  q=L"next";
  if (q[4] || q[3]!='t')
    return 'k';
  // The LoadedImage GUID as bytes in memory.
  if (*EFI_GUID_LOADED_IMAGE(U64i *)!=0x11D295625B1B31A1 ||
        *(EFI_GUID_LOADED_IMAGE+8)(U64i *)!=0x3B7269C9A0003F8E)
    return 'l';
  return 0;
}

U64i Files(EFI_HANDLE image,CEfiSystem *st)
{//The image finds and opens itself on its own volume.
  CEfiBoot *boot=st->BootServices;
  CEfiLoadedImage *self;
  CEfiFileSystem *fs;
  CEfiFile *root,*file;
  U64i size=2,mz=0;
  if ((*boot->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self) ||
        self->SystemTable!=st || *self->ImageBase(U16i *)!='MZ')
    return 'm';
  if ((*boot->HandleProtocol)(self->DeviceHandle,EFI_GUID_SIMPLE_FS,&fs))
    return 'n';
  if ((*fs->OpenVolume)(fs,&root))
    return 'o';
  if (!(*root->Open)(root,&file,L"\\NOSUCH.TXT",EFI_FILE_READ,0))
    return 'p';
  if ((*root->Open)(root,&file,L"\\EFI\\BOOT\\BOOTX64.EFI",EFI_FILE_READ,0))
    return 'q';
  if ((*file->Read)(file,&size,&mz) || size!=2 || mz!='MZ')
    return 'r';
  if ((*file->Close)(file) || (*root->Close)(root))
    return 's';
  return 0;
}

U64i Memory(CEfiSystem *st)
{//Walk the map with the stride the firmware gives.
  CEfiBoot *boot=st->BootServices;
  U8 *buf,*end;
  CEfiMemory *m;
  U64i size=0,key,stride,pages=0;
  U32i version;
  if ((*boot->GetMemoryMap)(&size,0,&key,&stride,&version)!=
        EFI_BUFFER_TOO_SMALL)
    return 't';
  size+=4096; //AllocatePool can add entries
  if ((*boot->AllocatePool)(EFI_LOADER_DATA,size,&buf))
    return 'u';
  if ((*boot->GetMemoryMap)(&size,buf,&key,&stride,&version) ||
        stride<sizeof(CEfiMemory))
    return 'v';
  end=buf+size;
  for (m=buf;m(U8 *)<end;m=m(U8 *)+stride)
    if (m->Type==EFI_CONVENTIONAL_MEMORY)
      pages+=m->NumberOfPages;
  // The test VM has 256 MB: more than 64 MB is free, never more than all.
  if (!(0x4000<pages<0x10000))
    return 'w';
  if ((*boot->FreePool)(buf))
    return 'x';
  return 0;
}

U64i Variables(CEfiSystem *st)
{
  CEfiRuntime *run=st->RuntimeServices;
  U64i size=2;
  U32i attr;
  U16i current;
  if ((*run->GetVariable)(L"BootCurrent",EFI_GUID_GLOBAL_VARIABLE,&attr,&size,
        &current) || size!=2)
    return 'y';
  return 0;
}

EFI_STATUS efiapi EFI_MAIN(EFI_HANDLE image,CEfiSystem *st)
{
  CEfiTextOut *out=st->ConOut;
  CHAR16 fail[]=L"M3 FAIL ?\r\n";
  U64i bad=Strings();
  if (!bad) bad=Files(image,st);
  if (!bad) bad=Memory(st);
  if (!bad) bad=Variables(st);
  if (bad) {
    fail[8]=bad;
    (*out->OutputString)(out,fail);
    return EFI_ABORTED;
  }
  return (*out->OutputString)(out,L"M3 OK\r\n");
}

#include "::/System/Boot/UEFI/Sections.HC"
