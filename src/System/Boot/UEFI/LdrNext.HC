// CalicOS loader: start another system once, and the list of what there is.
//
// CalicOS can't ask the firmware itself: it runs on its own page tables, and
// the firmware's code is made for the time before that. So it leaves a note,
// C:/etc/NEXTBOOT.TXT (StartUp/NextBoot.HC), and restarts. We delete the note,
// look that it is gone, and start the other system's file ourselves: not every
// firmware follows BootNext. Only an entry without a file goes that way. A note
// that can't be deleted is never followed, or the computer would go round and
// round. Whatever goes wrong, or comes back: CalicOS starts as ever.
//
// The note is one line, "00A0 Arch Linux": number and name of an entry in the
// firmware's list. Both must fit. Nothing else in it is used.
//
// For the choice we write the whole list to C:/etc/BOOTLIST.TXT, if it has
// changed: "*" for an entry that is in the boot order, "-" for another one.
// Programs in ring 3 never get at C:/etc.
#define NEXT_MAX        64   //Entries in the list
#define NEXT_VARS       1500 //Firmware variables to look at, and
#define NEXT_MS         250  //how long that may take
#define NEXT_LINE       80
#define NEXT_OPT        4096 //An entry, with its arguments

U64i LdrEtc(CEfiFile **f,CHAR16 *name,U64i mode)
{//C's own folder etc, also with Boot layout 1.
  CEfiFile *root=LDR->root;
  return (*root->Open)(root,f,name,mode,0);
}

U64i NextLine(U8 *t,U64i num,U8 *opt,U64i n)
{//"00A0 Arch Linux" and a zero. Other characters than ASCII become '?'.
 //Returns its length, 0 for an entry that isn't active or has no name.
  U8 *digits="0123456789ABCDEF";
  U64i i=6,j=5;
  if (n<10 || !(opt[0]&1))
    return 0;
  t[0]=digits[(num>>12)&15];
  t[1]=digits[(num>>8)&15];
  t[2]=digits[(num>>4)&15];
  t[3]=digits[num&15];
  t[4]=' ';
  while (i+1<n && j<NEXT_LINE-1 && (opt[i] || opt[i+1])) {
    if (32<=opt[i] && opt[i]<127 && !opt[i+1])
      t[j]=opt[i];
    else
      t[j]='?';
    j++;
    i+=2;
  }
  while (j>5 && t[j-1]==' ')
    j--;
  t[j]=0;
  if (j==5)
    return 0;
  return j;
}

U64i NextHex(U8 *b,U64i *num)
{//Four digits.
  U64i i,d;
  *num=0;
  for (i=0;i<4;i++) {
    d=b[i];
    if ('0'<=d && d<='9')
      d-='0';
    else if ('A'<=d && d<='F')
      d-='A'-10;
    else
      return 0;
    *num=*num*16+d;
  }
  return 1;
}

U0 NextFirmware(U64i num,U8 *line)
{//An entry without a file, such as the network: only the firmware can start it.
  CLdr *l=LDR;
  U16i next=num;
  U64i len=2;
  if (LdrVarSet(L"BootNext",2,&next)) {
    LdrPuts(L"\nNEXTBOOT.TXT: the firmware didn't take it");
    return;
  }
  next=0xFFFF;
  if (!LdrVarGet(L"BootNext",&len,&next) && len==2 && next==num) {
    LdrPuts(L"\nNEXTBOOT.TXT: restarting for ");
    LdrPutAscii(line);
    LdrLogSave;
    (*l->rt->ResetSystem)(0,0,0,0);
  }
  LdrVarSet(L"BootNext",0,&next); //It mustn't come later, when nobody expects it
  LdrPuts(L"\nNEXTBOOT.TXT: no restart");
}

EFI_HANDLE NextVolume(U8 *part)
{//The volume with this start and this disk's number. Two, as with a copied disk:
 //none. Firmwares don't agree on the partition's number, so that doesn't count.
  CLdr *l=LDR;
  EFI_HANDLE *list;
  EFI_HANDLE res=0; //On its own line: EFI_HANDLE is a macro, "U8 *"
  U64i n=0,i,found=0;
  U8 *path,*p;
  if ((*l->bs->LocateHandleBuffer)(2,EFI_GUID_SIMPLE_FS,0,&n,&list)) { //2: by protocol
    LdrPuts(L" - no volumes");
    return 0;
  }
  for (i=0;i<n;i++)
    if (!(*l->bs->HandleProtocol)(list[i],EFI_GUID_DEVICE_PATH,&path) && path) {
      p=PathPartition(path);
      if (p && BytesSame(p+8,part+8,8) && BytesSame(p+24,part+24,16) &&
            p[41]==part[41]) {
        res=list[i];
        found++;
      }
    }
  (*l->bs->FreePool)(list);
  if (found==1)
    return res;
  LdrPuts(L" - volumes that fit: ");
  LdrPutHex(found);
  return 0;
}

U0 NextStart(U8 *part,U8 *file,U8 *args,U64i args_len)
{//Start the file with the entry's own arguments. Comes back only if that failed, or if the file gave up.
  CLdr *l=LDR;
  EFI_HANDLE volume=NextVolume(part);
  EFI_HANDLE image=0;
  CEfiLoadedImage *self;
  U8 *path,full[1100];
  U64i n,k,s;
  if (!volume)
    return;
  if ((*l->bs->HandleProtocol)(volume,EFI_GUID_DEVICE_PATH,&path) || !path) {
    LdrPuts(L" - no path");
    return;
  }
  n=PathLen(path,0);
  k=PathLen(file,1);
  if (!n || !k || n+k>sizeof(full)) {
    LdrPuts(L" - path too long");
    return;
  }
  LdrCopy(full,path,n);
  LdrCopy(full+n,file,k);
  s=(*l->bs->LoadImage)(0,l->image,full,0,0,&image);
  if (s) {
    LdrPuts(L" - not loaded ");
    LdrPutHex(s);
    if (image)
      (*l->bs->UnloadImage)(image);
    return;
  }
  if (args_len) {
    if ((*l->bs->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self)) {
      LdrPuts(L" - it can't get its arguments");
      (*l->bs->UnloadImage)(image);
      return;
    }
    self->LoadOptions=args;
    self->LoadOptionsSize=args_len;
  }
  LdrPuts(L" - starting it");
  LdrLogSave;
  (*l->bs->SetWatchdogTimer)(300,0x10000,0,0); //As the firmware does: a file that hangs ends in a restart
  s=(*l->bs->StartImage)(image,0,0);
  (*l->bs->SetWatchdogTimer)(0,0,0,0);
  LdrPuts(L" - it came back ");
  LdrPutHex(s);
}

U0 NextGo(U8 *b,U64i n)
{//The note is gone from the disk. Restart into what it names.
  CLdr *l=LDR;
  U8 opt[NEXT_OPT],line[NEXT_LINE];
  CHAR16 nm[9];
  U8 *part,*file;
  U64i num,len=NEXT_OPT,k,i;
  while (n && b[n-1]<=32)
    n--;
  b[n]=0;
  if (n<6 || !NextHex(b,&num)) {
    LdrPuts(L"\nNEXTBOOT.TXT: not understood");
    return;
  }
  BootName(nm,num);
  if (LdrVarGet(nm,&len,opt)) {
    LdrPuts(L"\nNEXTBOOT.TXT: there is no ");
    LdrPuts(nm);
    return;
  }
  k=NextLine(line,num,opt,len);
  if (k!=n || !BytesSame(line,b,n)) {
    LdrPuts(L"\nNEXTBOOT.TXT: another name, or not active: ");
    LdrPuts(nm);
    return;
  }
  i=6;
  while (i+1<len && (opt[i] || opt[i+1]))
    i+=2;
  i+=2;
  k=opt[4]|(opt[5]<<8);
  if (i+k>len || !PathLenIn(opt+i,k,1)) {
    LdrPuts(L"\nNEXTBOOT.TXT: its entry is damaged: ");
    LdrPuts(nm);
    return;
  }
  part=PathPartition(opt+i);
  if (part) {
    file=part+(part[2]|(part[3]<<8));
    if (file[0]==4 && file[1]==4) {
      LdrPuts(L"\nNEXTBOOT.TXT: ");
      LdrPutAscii(line);
      NextStart(part,file,opt+i+k,len-i-k);
      return;
    }
  }
  NextFirmware(num,line);
}

U0 NextNote()
{
  CEfiFile *f;
  U8 b[NEXT_LINE+2];
  U64i n=NEXT_LINE,s;
  s=LdrEtc(&f,L"\\etc\\NEXTBOOT.TXT",EFI_FILE_RW);
  if (s==EFI_NOT_FOUND)
    return;
  if (s) { //A disk that is read-only may say so before it has looked
    if (LdrEtc(&f,L"\\etc\\NEXTBOOT.TXT",EFI_FILE_READ))
      return;
    (*f->Close)(f);
    LdrPuts(L"\nNEXTBOOT.TXT can't be opened for deleting: not followed");
    return;
  }
  if ((*f->Read)(f,&n,b))
    n=0;
  s=(*f->Delete)(f); //Nonzero also for the warning "not deleted"
  if (s || LdrEtc(&f,L"\\etc\\NEXTBOOT.TXT",EFI_FILE_READ)!=EFI_NOT_FOUND) {
    LdrPuts(L"\nNEXTBOOT.TXT can't be deleted: not followed");
    return;
  }
  NextGo(b,n);
}

U64i NextIsBoot(CHAR16 *nm,CEfiGuid *g,U64i *num)
{//Is it "Boot" and four digits, and the firmware's own?
  CHAR16 *boot=L"Boot";
  U8 t[4];
  U64i i;
  if (!BytesSame(g,EFI_GUID_GLOBAL_VARIABLE,16) || nm[8])
    return 0;
  for (i=0;i<4;i++) {
    if (nm[i]!=boot[i] || nm[i+4]>127)
      return 0;
    t[i]=nm[i+4];
  }
  return NextHex(t,num);
}

U0 NextList()
{//Write down what there is.
  CLdr *l=LDR;
  CLdrCalls *c=l->calls;
  CEfiFile *f;
  CEfiGuid g;
  CHAR16 nm[512],one[9];
  U16i ord[BOOT_ORDER_MAX],nums[NEXT_MAX];
  U8 opt[NEXT_OPT],*b=l->slot_buf,*old=l->slot_buf+8192; //Free until LdrSlotLoad
  U64i size,num,cnt=0,ords=0,i,j,k,n=0,len,t0,t1,ms,vars=0,got=0;
  if (!l->rt || LdrIsApple)
    return;
  if (LdrEtc(&f,L"\\etc",EFI_FILE_READ)) //Not the volume with CalicOS's settings
    return;
  (*f->Close)(f);
  t0=(*c->ticks)();
  (*l->bs->Stall)(1000);
  t1=(*c->ticks)();
  ms=t1-t0;
  if (!ms)
    return;
  t0=t1;
  t1+=ms*NEXT_MS;
  nm[0]=0;
  size=sizeof(nm);
  while (vars<NEXT_VARS && cnt<NEXT_MAX && (*c->ticks)()<t1 && !got) {
    got=(*l->rt->GetNextVariableName)(&size,nm,&g);
    if (got)
      size=0;
    vars++;
    if (size==18 && NextIsBoot(nm,&g,&num)) {
      for (i=cnt;i && nums[i-1]>num;i--)
        nums[i]=nums[i-1];
      nums[i]=num;
      cnt++;
    }
    size=sizeof(nm);
  }
  if (cnt==NEXT_MAX || vars==NEXT_VARS) //No room for more, and that's the same at every start
    got=EFI_NOT_FOUND;
  LdrPuts(L"\nBoot entries: ");
  LdrPutDec(cnt);
  LdrPuts(L", variables looked at: ");
  LdrPutDec(vars);
  LdrPuts(L", ms: ");
  LdrPutDec(((*c->ticks)()-t0)/ms);
  if (!cnt)
    return;
  len=2*BOOT_ORDER_MAX;
  if (!LdrVarGet(L"BootOrder",&len,ord))
    ords=len/2;
  for (i=0;i<cnt && got==EFI_NOT_FOUND;i++) {
    if ((*c->ticks)()>=t1)
      got=0;
    BootName(one,nums[i]);
    len=NEXT_OPT;
    if (!LdrVarGet(one,&len,opt)) {
      b[n]='-';
      for (j=0;j<ords;j++)
        if (ord[j]==nums[i])
          b[n]='*';
      b[n+1]=' ';
      k=NextLine(b+n+2,nums[i],opt,len);
      if (k) {
        n+=k+2;
        b[n]=10;
        n++;
      }
    }
  }
  if (got!=EFI_NOT_FOUND) { //Not to its end: an older list is better than half a one
    LdrPuts(L", not all: the list stays as it was");
    return;
  }
  len=8192;
  if (!LdrEtc(&f,L"\\etc\\BOOTLIST.TXT",EFI_FILE_RW)) {
    if (!(*f->Read)(f,&len,old) && len==n && BytesSame(b,old,n)) {
      (*f->Close)(f);
      return;
    }
    if ((*f->Delete)(f))
      return;
  }
  if (!LdrEtc(&f,L"\\etc\\BOOTLIST.TXT",EFI_FILE_CREATE)) {
    (*f->Write)(f,&n,b);
    (*f->Close)(f);
  }
  LdrPuts(L", list written at ms: ");
  LdrPutDec(((*c->ticks)()-t0)/ms);
}

U0 LdrNextBoot()
{
  if (!LDR->root || !LDR->rt)
    return;
  NextNote;
  NextList;
}
