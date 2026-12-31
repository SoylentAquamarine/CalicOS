// CalicOS loader: files on the volume the loader was started from.
#define EFI_FILE_RW             3
#define EFI_FILE_CREATE         0x8000000000000003 //Create, read and write

U0 LdrLogSave()
{//Write the log to \TOSLOAD.TXT. Errors don't matter: it is only a help.
  CLdr *l=LDR;
  CEfiFile *root=l->root,*f;
  U64i n=l->log_len;
  if (root) {
    if (!(*root->Open)(root,&f,L"\\TOSLOAD.TXT",EFI_FILE_RW,0))
      (*f->Delete)(f); //Closes it too. A longer old log must not show through
    if (!(*root->Open)(root,&f,L"\\TOSLOAD.TXT",EFI_FILE_CREATE,0)) {
      (*f->Write)(f,&n,l->log);
      (*f->Close)(f);
    }
  }
}

U0 LdrFail(CHAR16 *msg,U64i v)
{//Say what went wrong, save the log and stop. Never returns.
  CLdrCalls *calls=LDR->calls;
  if (LDR->quiet) {
    LDR->quiet=0;
    LDR->covered=1; //So that LdrReveal shows what was only logged
  }
  LdrReveal;
  LdrPuts(L"\nCalicOS UEFI loader: ");
  LdrPuts(msg);
  LdrPuts(L" ");
  LdrPutHex(v);
  LdrPuts(L"\nHalted.\n");
  LdrLogSave;
  (*calls->halt)();
}

U0 LdrOpenRoot()
{
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CEfiFileSystem *fs;
  CEfiFile *root;
  U64i s;
  if (s=(*l->bs->HandleProtocol)(l->image,EFI_GUID_LOADED_IMAGE,&self))
    LdrFail(L"no loaded image",s);
  if (s=(*l->bs->HandleProtocol)(self->DeviceHandle,EFI_GUID_SIMPLE_FS,&fs))
    LdrFail(L"no file system",s);
  if (s=(*fs->OpenVolume)(fs,&root))
    LdrFail(L"cannot open volume",s);
  l->root=root;
  l->volume=self->DeviceHandle;
}

U64i LdrTryNew()
{//Try once: 1 if \TRYNEW was there and is now gone, and there is a new kernel.
 //If it can't be deleted don't try, or a kernel that hangs would do so forever.
  CEfiFile *root=LDR->root,*f;
  if ((*root->Open)(root,&f,L"\\TRYNEW",EFI_FILE_RW,0))
    return 0;
  if ((*f->Delete)(f)) //Nonzero also for the warning "not deleted"
    return 0;
  if ((*root->Open)(root,&f,L"\\KernelNew.BIN.C",EFI_FILE_READ,0)) {
    LdrPuts(L"\nTRYNEW but no \\KernelNew.BIN.C\n");
    return 0;
  }
  (*f->Close)(f);
  LdrPuts(L"\nTRYNEW: booting \\KernelNew.BIN.C once, watchdog armed\n");
  return 1;
}

CEfiFile *LdrKernelOpen(U64i trying,U64i slot_b,U64i optional)
{//Open the kernel and check that it fits. LdrKernelRead reads it.
  CLdr *l=LDR;
  CEfiFile *root=l->root,*f;
  CHAR16 *name=L"\\Kernel.BIN.C";
  U64i info[64],n=sizeof(info),s;
  CEfiFileInfo *fi=info;
  if (trying)
    name=L"\\KernelNew.BIN.C";
  if (slot_b)
    name=L"\\KernelB.BIN.C";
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
