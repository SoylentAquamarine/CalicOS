// CalicOS loader: files on the volume the loader was started from.
#define EFI_FILE_RW             3
#define EFI_FILE_CREATE         0x8000000000000003 //Create, read and write

U0 LdrLogSave()
{//Write the log to Boot or the root. Errors don't matter: it is only a help.
  CLdr *l=LDR;
  CEfiFile *root=l->root,*f;
  U64i n=l->log_len;
  if (l->boot_dir)
    root=l->boot_dir;
  if (root) {
    if (!(*root->Open)(root,&f,L"TOSLOAD.TXT",EFI_FILE_RW,0))
      (*f->Delete)(f); //Closes it too. A longer old log must not show through
    if (!(*root->Open)(root,&f,L"TOSLOAD.TXT",EFI_FILE_CREATE,0)) {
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

U0 LdrFallback(CHAR16 *name)
{
  LdrPuts(L"\nBoot\\");
  LdrPuts(name);
  LdrPuts(L" unavailable, trying root\n");
}

U0 LdrOpenRoot()
{
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CEfiFileSystem *fs;
  CEfiFile *root,*dir;
  U64i info[64],n=sizeof(info);
  CEfiFileInfo *fi=info;
  U64i s;
  if (s=(*l->bs->HandleProtocol)(l->image,EFI_GUID_LOADED_IMAGE,&self))
    LdrFail(L"no loaded image",s);
  if (s=(*l->bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_SIMPLE_FS,&fs))
    LdrFail(L"no file system",s);
  if (s=(*fs->OpenVolume)(fs,&root))
    LdrFail(L"cannot open volume",s);
  l->root=root;
  l->volume=self->DeviceHandle;
  s=(*root->Open)(root,&dir,L"\\Boot",EFI_FILE_READ,0);
  if (!s) {
    if (!(*dir->GetInfo)(dir,EFI_GUID_FILE_INFO,&n,info) && fi->Attribute&16) {
      l->boot_dir=dir;
      return;
    }
    (*dir->Close)(dir);
  }
  if (s!=EFI_NOT_FOUND)
    LdrPuts(L"\nCannot open Boot directory, using root\n");
}

U64i LdrSmall(CHAR16 *name,U8 *b,U64i once)
{//Read up to 31 bytes. A null buffer asks only for the TRYNEW marker.
 //Consume BOTH copies before acting, even when Boot supplied the value.
  CLdr *l=LDR;
  CEfiFile *dir=l->boot_dir,*f;
  U64i mode=EFI_FILE_READ,n=31,s,ok=0,info[64],len;
  CEfiFileInfo *fi=info;
  if (once)
    mode=EFI_FILE_RW;
  if (!dir)
    dir=l->root;
  while (dir) {
    s=(*dir->Open)(dir,&f,name,mode,0);
    if (!s) {
      len=sizeof(info);
      if ((*f->GetInfo)(f,EFI_GUID_FILE_INFO,&len,info) || fi->Attribute&16) {
        (*f->Close)(f);
        if (ok)
          return 0;
      } else {
        if (!ok) {
          if (b) {
            n=31;
            if (!(*f->Read)(f,&n,b) && n) {
              b[n]=0;
              ok=1;
            }
          } else if (fi->FileSize || dir==l->root)
            ok=1; //An empty marker in the root is the original protocol
        }
        if (once) {
          if ((*f->Delete)(f))
            return 0; //Never act on a request that could survive a restart
        } else
          (*f->Close)(f);
      }
    } else if (ok && s!=EFI_NOT_FOUND)
      return 0; //Cannot rule out a second copy
    if (dir==l->root || (ok && !once))
      return ok;
    if (!ok)
      LdrFallback(name);
    dir=l->root;
  }
  return 0;
}

CEfiFile *LdrKernelOpen(CEfiFile *root,CHAR16 *name,U64i optional)
{//Open the kernel and check that it fits. LdrKernelRead reads it.
  CLdr *l=LDR;
  CEfiFile *f;
  U64i info[64],n=sizeof(info),s;
  CEfiFileInfo *fi=info;
  if (s=(*root->Open)(root,&f,name,EFI_FILE_READ,0)) {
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
