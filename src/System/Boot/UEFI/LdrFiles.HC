// CalicOS loader: files on the volume the loader was started from.
#define EFI_FILE_RW             3
#define EFI_FILE_CREATE         0x8000000000000003 //Create, read and write

U64i LdrOpen(CEfiFile **f,CHAR16 *name,U64i mode)
{//All callers supply absolute names. Strip the leading slash only in Boot.
  CEfiFile *dir=LDR->boot_dir;
  if (dir)
    name++;
  else
    dir=LDR->root;
  return (*dir->Open)(dir,f,name,mode,0);
}

U0 LdrLogSave()
{//Write TOSLOAD.TXT in the selected directory. Errors don't matter: it is only a help.
  CLdr *l=LDR;
  CEfiFile *f;
  U64i n=l->log_len,s;
  if (l->root) {
    s=LdrOpen(&f,L"\\TOSLOAD.TXT",EFI_FILE_RW);
    if (!s) {
      if ((*f->Delete)(f)) return;
    } else if (s!=EFI_NOT_FOUND)
      return;
    if (!LdrOpen(&f,L"\\TOSLOAD.TXT",EFI_FILE_CREATE)) {
      (*f->Write)(f,&n,l->log);
      (*f->Close)(f);
    }
  }
}

U0 LdrFail(CHAR16 *msg,U64i v)
{//Say what went wrong, save the log and stop. Never returns.
  CLdrCalls *calls=LDR->calls;
  LdrLoud;
  LdrReveal;
  LdrPuts(L"\nCalicOS UEFI loader: ");
  LdrPuts(msg);
  LdrPuts(L" ");
  LdrPutHex(v);
  LdrPuts(L"\nHalted.\n");
  LdrLogSave;
  (*calls->halt)();
}

U64i LdrLayout(CEfiFile *f)
{//Exactly the first line, terminated by EOF, LF or CRLF.
  CHAR16 *line=L"CalicOS boot layout 1";
  U8 b[23];
  U64i info[64],n=sizeof(info),i;
  CEfiFileInfo *fi=info;
  if ((*f->GetInfo)(f,EFI_GUID_FILE_INFO,&n,info) || fi->Attribute&16 ||
        fi->FileSize<21)
    return 0;
  n=sizeof(b);
  if ((*f->Read)(f,&n,b) || n<21 || (n<sizeof(b) && n!=fi->FileSize))
    return 0;
  for (i=0;i<21;i++)
    if (b[i]!=line[i]) return 0;
  if (n==21 || b[21]==10) return 1;
  if (n==23 && b[21]==13 && b[22]==10) return 1;
  return 0;
}

U0 LdrOpenRoot()
{
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CEfiFileSystem *fs;
  CEfiFile *root,*dir,*f;
  U64i s,info[64],n=sizeof(info),ok;
  CEfiFileInfo *fi=info;
  if (s=(*l->bs->HandleProtocol)(l->image,EFI_GUID_LOADED_IMAGE,&self))
    LdrFail(L"no loaded image",s);
  if (s=(*l->bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_SIMPLE_FS,&fs))
    LdrFail(L"no file system",s);
  if (s=(*fs->OpenVolume)(fs,&root))
    LdrFail(L"cannot open volume",s);
  l->root=root;
  l->volume=self->DeviceHandle;
  s=(*root->Open)(root,&dir,L"\\Boot",EFI_FILE_READ,0);
  if (s==EFI_NOT_FOUND) return;
  if (!s) {
    if (!(*dir->GetInfo)(dir,EFI_GUID_FILE_INFO,&n,info)) {
      if (!(fi->Attribute&16)) {
        (*dir->Close)(dir); //An ordinary file cannot hold a marker
        return;
      }
      s=(*dir->Open)(dir,&f,L"LAYOUT.TXT",EFI_FILE_READ,0);
      if (s==EFI_NOT_FOUND) {
        (*dir->Close)(dir);
        return;
      }
      if (!s) {
        ok=LdrLayout(f);
        (*f->Close)(f);
        if (ok) {
          l->boot_dir=dir;
          return;
        }
      }
    }
    (*dir->Close)(dir);
  }
  l->no_trials=1;
  LdrPuts(L"\nBoot layout invalid or unreadable, using root without trials\n");
}

U64i LdrLine(U8 *b,CHAR16 *word)
{//Is WORD one of the lines of B? B ends with a zero.
  U64i i;
  while (*b) {
    for (i=0;word[i] && b[i]==word[i];i++);
    if (!word[i] && b[i]<=32)
      return 1;
    while (*b && *b!=10)
      b++;
    if (*b)
      b++;
  }
  return 0;
}

U0 LdrStartRead()
{//\STARTUP.TXT (optional), a word on each line, for a CalicOS beside another system:
 //  keep-boot-list  don't change the computer's boot list
 //  watchdog        restart after 5 minutes unless the desktop comes up
 //  show-text       the start-up text instead of the picture
 //The installer on the other system writes it (tools/install_beside_linux.py).
  CLdr *l=LDR;
  CEfiFile *f;
  U8 b[256];
  U64i n=255,s;
  s=LdrOpen(&f,L"\\STARTUP.TXT",EFI_FILE_READ);
  if (s==EFI_NOT_FOUND)
    return;
  if (!s) {
    s=(*f->Read)(f,&n,b);
    (*f->Close)(f);
  }
  if (s) { //It is there, so somebody wanted something: change nothing
    l->start_keep=1;
    return;
  }
  b[n]=0;
  l->start_keep=LdrLine(b,L"keep-boot-list");
  l->start_dog=LdrLine(b,L"watchdog");
  l->start_text=LdrLine(b,L"show-text");
}

U64i LdrTryNew()
{//Try once: 1 if \TRYNEW was there and is now gone, and there is a new kernel.
 //If it can't be deleted don't try, or a kernel that hangs would do so forever.
  CEfiFile *f;
  if (LdrOpen(&f,L"\\TRYNEW",EFI_FILE_RW))
    return 0;
  if ((*f->Delete)(f)) //Nonzero also for the warning "not deleted"
    return 0;
  if (LdrOpen(&f,L"\\KernelNew.BIN.C",EFI_FILE_READ)) {
    if (LDR->boot_dir)
      LdrPuts(L"\nTRYNEW but no \\Boot\\KernelNew.BIN.C\n");
    else
      LdrPuts(L"\nTRYNEW but no \\KernelNew.BIN.C\n");
    return 0;
  }
  (*f->Close)(f);
  if (LDR->boot_dir)
    LdrPuts(L"\nTRYNEW: booting \\Boot\\KernelNew.BIN.C once, watchdog armed\n");
  else
    LdrPuts(L"\nTRYNEW: booting \\KernelNew.BIN.C once, watchdog armed\n");
  return 1;
}

CEfiFile *LdrKernelOpen(U64i trying,U64i slot_b,U64i optional)
{//Open the kernel and check that it fits. LdrKernelRead reads it.
  CLdr *l=LDR;
  CEfiFile *f;
  CHAR16 *name=L"\\Kernel.BIN.C";
  U64i info[64],n=sizeof(info),s;
  CEfiFileInfo *fi=info;
  if (trying)
    name=L"\\KernelNew.BIN.C";
  if (slot_b)
    name=L"\\KernelB.BIN.C";
  if (s=LdrOpen(&f,name,EFI_FILE_READ)) {
    if (optional)
      return 0;
    LdrFail(L"no kernel file",s);
  }
  if (s=(*f->GetInfo)(f,EFI_GUID_FILE_INFO,&n,info)) {
    if (optional) {
      (*f->Close)(f);
      return 0;
    }
    LdrFail(L"file info",s);
  }
  l->kernel_size=fi->FileSize;
  if (optional && (fi->Attribute&16 || !l->kernel_size ||
        l->kernel_size>LDR_KERNEL_END-LDR_KERNEL_AT)) {
    (*f->Close)(f);
    return 0;
  }
  // Compared this way round, a huge size can't wrap.
  if (l->kernel_size>LDR_KERNEL_END-LDR_KERNEL_AT)
    LdrFail(L"kernel too big",l->kernel_size);
  return f;
}
