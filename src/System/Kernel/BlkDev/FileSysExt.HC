// Read-only ext2/3/4. CDirEntry.clus is an inode number, never a disk address.
// All disk offsets below are little-endian byte offsets within metadata.
I64 Ext16(U8 *p) {return *p(U16 *);}
I64 Ext32(U8 *p) {return *p(U32 *);}

Bool ExtBlock(CDrv *dv,I64 n,U8 *buf)
{
  if (n<0 || n>=dv->ext_blocks) return FALSE;
  return BlkRead(dv,buf,dv->drv_offset+n*dv->spc,dv->spc);
}

Bool ExtInode(CDrv *dv,I64 ino,U8 *node)
{//Only the first 128 bytes are needed, even for extended inodes.
  I64 bs=dv->spc*BLK_SIZE,off,table;
  U8 *buf,*d;
  Bool ok=FALSE;
  if (ino<1 || ino>dv->ext_inodes) return FALSE;
  ino--;
  off=(ino/dv->ext_ipg)*dv->ext_desc;
  buf=MAlloc(bs);
  if (ExtBlock(dv,dv->ext_gdt+off/bs,buf)) {
    d=buf+off%bs;
    table=Ext32(d+8);
    if (dv->ext_desc>=64)
      table+=Ext32(d+40)<<32;
    off=(ino%dv->ext_ipg)*dv->ext_isize;
    if (table>0 && table<dv->ext_blocks && ExtBlock(dv,table+off/bs,buf)) {
      MemCpy(node,buf+off%bs,128);
      ok=TRUE;
    }
  }
  Free(buf);
  return ok;
}

Bool ExtInit(CDrv *dv)
{
  U8 sb[1024],node[128];
  I64 bs,flags,desc=32,isize=128,blocks;
  if (dv->size<4 || !BlkRead(dv,sb,dv->drv_offset+2,2) ||
        Ext16(sb+56)!=0xEF53 || Ext32(sb+24)>2) return FALSE;
  bs=1024<<Ext32(sb+24);
  flags=Ext32(sb+96);
  // FILETYPE, RECOVER, EXTENTS, 64BIT, FLEX_BG, EA_INODE, CSUM_SEED.
  if (flags&~0x32C6) return FALSE;
  if (Ext32(sb+100)&0x200) return FALSE; //bigalloc
  blocks=Ext32(sb+4);
  if (flags&0x80) {
    desc=Ext16(sb+254);
    if (desc<64 || desc>bs || desc&(desc-1)) return FALSE;
    blocks+=Ext32(sb+336)<<32;
  }
  if (Ext32(sb+76)) isize=Ext16(sb+88);
  if (isize<128 || isize>bs || isize&(isize-1) ||
        blocks<=0 || blocks>dv->size/(bs/BLK_SIZE) ||
        !Ext32(sb+40) || !Ext32(sb+32) || Ext32(sb+20)!=(bs==1024))
    return FALSE;
  dv->spc=bs/BLK_SIZE;
  dv->ext_blocks=blocks;
  dv->ext_inodes=Ext32(sb);
  dv->ext_ipg=Ext32(sb+40);
  dv->ext_isize=isize;
  dv->ext_desc=desc;
  dv->ext_gdt=Ext32(sb+20)+1;
  dv->root_clus=2;
  if (!ExtInode(dv,2,node) || (Ext16(node)&0xF000)!=0x4000) return FALSE;
  dv->fs_type=FSt_EXT;
  if (flags&4 || Ext16(sb+58)!=1)
    "Warning: unclean ext filesystem. No journal replay, files may be stale.\n";
  return TRUE;
}

I64 ExtMap(CDrv *dv,U8 *node,I64 n,U8 *work)
{//Return physical block, zero for holes/unwritten ranges, -1 on error.
  I64 bs=dv->spc*BLK_SIZE,fan=bs/4,level,span=1,b,i,len,start,entries,cap=4;
  U8 *p=node+40,*e;
  if (n<0 || n>0xFFFFFFFF) return -1;
  if (Ext32(node+32)&0x80000) {
    level=Ext16(p+6);
    if (level>5) return -1;
    while (TRUE) {
      entries=Ext16(p+2);
      if (Ext16(p)!=0xF30A || Ext16(p+6)!=level || entries>cap) return -1;
      i=entries;
      while (i && Ext32(p+i*12)>n) i--;
      if (!i) return 0;
      e=p+i*12;
      start=Ext32(e);
      if (!level) {
        len=Ext16(e+4);
        if (len>32768 || n-start>=len) return 0;
        b=Ext32(e+8)+(Ext16(e+6)<<32);
        if (!b) return -1;
        return b+n-start;
      }
      b=Ext32(e+4)+(Ext16(e+8)<<32);
      if (!b || !ExtBlock(dv,b,work)) return -1;
      p=work;
      cap=bs/12-1;
      level--;
    }
  }
  if (n<12) return Ext32(p+n*4);
  n-=12;
  for (level=1;level<=3;level++) {
    if (n<span*fan) {
      b=Ext32(p+44+level*4);
      while (level--) {
        if (!b) return 0;
        if (!ExtBlock(dv,b,work)) return -1;
        b=Ext32(work+(n/span)*4);
        n=n%span;
        span/=fan;
      }
      return b;
    }
    span*=fan;
    n-=span;
  }
  return -1;
}

I64 ExtSize(U8 *node)
{
  I64 size=Ext32(node+4)+(Ext32(node+108)<<32);
  if (size<0 || size>0x100000000*4096) return -1;
  return size;
}

Bool ExtRead(CDrv *dv,I64 ino,U8 *dst,I64 pos,I64 cnt)
{//Zero pad the last sector for FBlkRead. Return symlink contents verbatim.
  U8 node[128],*buf;
  I64 bs=dv->spc*BLK_SIZE,b,len,size,kind;
  if (!ExtInode(dv,ino,node)) return FALSE;
  size=ExtSize(node);
  kind=Ext16(node)&0xF000;
  if (pos<0 || pos>size || cnt<0 || kind!=0x8000 && kind!=0xA000) return FALSE;
  if (cnt>size-pos) {
    MemSet(dst+(size-pos),0,cnt-(size-pos));
    cnt=size-pos;
  }
  if (kind==0xA000 && size<60) {
    MemCpy(dst,node+40+pos,cnt);
    return TRUE;
  }
  buf=MAlloc(bs);
  while (cnt) {
    b=ExtMap(dv,node,pos/bs,buf);
    if (b<0 || b && !ExtBlock(dv,b,buf)) break;
    len=bs-pos%bs;
    if (len>cnt) len=cnt;
    if (b) MemCpy(dst,buf+pos%bs,len);
    else MemSet(dst,0,len);
    dst+=len;
    pos+=len;
    cnt-=len;
  }
  Free(buf);
  return !cnt;
}

Bool ExtNameOK(U8 *name,I64 len)
{//Directory links embed the name in a quoted DolDoc command.
  I64 i,ch;
  for (i=0;i<len;i++) {
    ch=name[i];
    if (ch<32 || ch==34 || ch==36 || ch==92 || ch=='/') return FALSE;
  }
  return StrCmp(name,".") && StrCmp(name,"..");
}

CDirEntry *ExtScan(CDrv *dv,I64 dir,U8 *mask,I64 flags,U8 *prefix,
                   CDirEntry *parent,I64 depth)
{//NULL prefix selects one exact name. Htree index blocks look like empty records.
  I64 bs=dv->spc*BLK_SIZE,size,pos,b,off,rec,len,ino,kind;
  U8 node[128],child[128],name[256],*buf,*p,*path;
  CDirEntry *head=NULL,*de,*ancestor;
  Bool is_dir,recurse;
  CDate epoch=Str2Date("1/1/1970")+local_time_offset;
  if (depth>48 || !ExtInode(dv,dir,node) || (Ext16(node)&0xF000)!=0x4000)
    return NULL;
  size=ExtSize(node);
  if (size<0 || size>dv->ext_blocks*bs || size%bs) return NULL;
  buf=MAlloc(bs);
  for (pos=0;pos<size;pos+=bs) {
    b=ExtMap(dv,node,pos/bs,buf);
    if (b<0 || b && !ExtBlock(dv,b,buf)) break;
    off=0;
    while (b && off+8<=bs) {
      p=buf+off;
      rec=Ext16(p+4);
      len=p[6];
      if (rec<8 || rec&3 || off+rec>bs || len>rec-8) break;
      off+=rec;
      ino=Ext32(p);
      if (ino && len) {
        MemCpy(name,p+8,len);
        name[len]=0;
        if (ExtNameOK(name,len) && (prefix || !StrCmp(mask,name)) &&
              ExtInode(dv,ino,child)) {
          kind=Ext16(child)&0xF000;
          is_dir=kind==0x4000;
          recurse=prefix && is_dir && flags&FUF_RECURSE;
          if ((is_dir || kind==0x8000 || kind==0xA000) && ExtSize(child)>=0 &&
                (is_dir || !(flags&FUF_JUST_DIRS)) &&
                (!is_dir || recurse || !(flags&FUF_JUST_FILES))) {
            de=CAlloc(sizeof(CDirEntry));
            de->attr=RS_ATTR_READ_ONLY;
            if (is_dir) de->attr|=RS_ATTR_DIR;
            if (kind==0xA000) de->attr|=RS_ATTR_SYMLINK;
            de->clus=ino;
            de->size=ExtSize(child);
            de->datetime=epoch+Ext32(child+16)*CDATE_FREQ;
            if (len>=CDIR_FILENAME_LEN) len=CDIR_FILENAME_LEN-1;
            MemCpy(de->name,name,len);
            if (!prefix) {
              Free(buf);
              return de;
            }
            de->full_name=MStrPrint("%s%s",prefix,name);
            if (recurse || FilesFindMatch(de->full_name,mask,flags)) {
              de->next=head;
              head=de;
              de->parent=parent;
              if (recurse && ino!=dir && ino!=2) {
                ancestor=parent;
                while (ancestor && ancestor->clus!=ino) ancestor=ancestor->parent;
                if (!ancestor) {
                  path=MStrPrint("%s/",de->full_name);
                  de->sub=ExtScan(dv,ino,mask,flags,path,de,depth+1);
                  Free(path);
                }
              }
            } else DirEntryDel(de);
          }
        }
      }
    }
  }
  Free(buf);
  return head;
}

Bool ExtFileFind(CDrv *dv,I64 dir,U8 *name,CDirEntry *_de,I64 flags)
{
  CDirEntry *de=ExtScan(dv,dir,name,flags,NULL,NULL,0);
  if (!de) return FALSE;
  if (_de) MemCpy(_de,de,sizeof(CDirEntry));
  Free(de);
  return TRUE;
}

CDirEntry *ExtFilesFind(CDrv *dv,U8 *mask,I64 flags)
{
  U8 *prefix=MStrPrint("%C:%s",Drv2Let(dv),Fs->cur_dir),*path;
  CDirEntry *res;
  if (StrCmp(Fs->cur_dir,"/")) {
    path=MStrPrint("%s/",prefix);
    Free(prefix);
    prefix=path;
  }
  res=ExtScan(dv,Name2DirClus(dv,Fs->cur_dir),mask,flags,prefix,NULL,0);
  Free(prefix);
  return res;
}

U8 *ExtFileRead(CDrv *dv,U8 *name,I64 *size,I64 *attr)
{
  CDirEntry de;
  U8 *buf;
  if (!ExtFileFind(dv,Name2DirClus(dv,Fs->cur_dir),name,&de,FUF_JUST_FILES))
    return NULL;
  if (de.size>=0x80000000) return NULL; //Use FBlkRead for large files.
  buf=MAlloc(de.size+1);
  if (!ExtRead(dv,de.clus,buf,0,de.size)) {
    Free(buf);
    return NULL;
  }
  buf[de.size]=0;
  *size=de.size;
  *attr=de.attr;
  return buf;
}
