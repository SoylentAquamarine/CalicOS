// Native HFS+ and HFSX. All metadata is big endian.
// Directory clus is a CNID. File clus is the even catalog record offset,
// with bit zero set for a resource fork.
I64 Hfs16(U8 *p) {return p[0]*256+p[1];}
I64 Hfs32(U8 *p) {return (Hfs16(p)<<16)+Hfs16(p+2);}
I64 Hfs64(U8 *p) {return (Hfs32(p)<<32)+Hfs32(p+4);}

class CHfsTree
{
  U8 *buf;
  I64 size,next,total,left,num,count,index,end;
};

extern Bool HfsOverflow(CDrv *dv,U8 *vh,I64 id,I64 kind,I64 start,U8 *out);

Bool HfsFork(CDrv *dv,U8 *vh,U8 *fork,I64 id,I64 kind,U8 *dst,I64 pos,I64 cnt)
{//Consume runs in order, including partial sectors at either end.
  I64 bs=dv->spc*512,size=Hfs64(fork),base=0,i,b,n,off,len,sector;
  U8 *runs=fork+16,extra[64],tmp[512];
  if (pos<0 || cnt<0 || size<pos || cnt>size-pos ||
        size>Hfs32(fork+12)*bs || Hfs32(fork+12)>dv->hfs_blocks) return FALSE;
  while (cnt) {
    for (i=0;i<8 && cnt;i++) {
      b=Hfs32(runs+i*8);
      n=Hfs32(runs+i*8+4);
      if (!n || b+n>dv->hfs_blocks || base+n>Hfs32(fork+12)) return FALSE;
      while (cnt && pos<(base+n)*bs) {
        off=pos-base*bs;
        sector=dv->drv_offset+b*dv->spc+off/512;
        len=MinI64(cnt,n*bs-off);
        if (off%512 || len<512) {
          len=MinI64(len,512-off%512);
          if (!BlkRead(dv,tmp,sector,1)) return FALSE;
          MemCpy(dst,tmp+off%512,len);
        } else {
          len=MinI64(len/512,32)*512;
          if (!BlkRead(dv,dst,sector,len/512)) return FALSE;
        }
        dst+=len;
        cnt-=len;
        pos+=len;
      }
      base+=n;
    }
    // The extents file must be readable from the volume header alone.
    if (cnt) {
      if (id==3 || !HfsOverflow(dv,vh,id,kind,base,extra)) return FALSE;
      runs=extra;
    }
  }
  return TRUE;
}

Bool HfsTreeOpen(CDrv *dv,U8 *vh,I64 id,CHfsTree *t)
{//BTHeaderRec follows the 14-byte node descriptor.
  U8 h[64],*fork=vh+192;
  if (id==4) fork=vh+272;
  MemSet(t,0,sizeof(CHfsTree));
  if (!HfsFork(dv,vh,fork,id,0,h,0,64) || h[8]!=1) return FALSE;
  t->size=Hfs16(h+32);
  t->next=Hfs32(h+24);
  t->total=Hfs32(h+36);
  t->left=t->total-1;
  if (t->size<512 || t->size>32768 || t->size&(t->size-1) ||
        !t->next || t->next>=t->total || t->total*t->size>Hfs64(fork)) return FALSE;
  t->buf=MAlloc(t->size);
  return TRUE;
}

U8 *HfsRecord(CDrv *dv,U8 *vh,I64 id,CHfsTree *t)
{//Walk linked leaves. Bound both the chain and the reverse offset table.
  I64 a,b;
  U8 *p=t->buf,*fork=vh+192;
  if (id==4) fork=vh+272;
  if (t->index==t->count) {
    if (!t->next || !t->left || t->next>=t->total ||
          !HfsFork(dv,vh,fork,id,0,p,t->next*t->size,t->size) ||
          p[8]!=255 || p[9]!=1 || Hfs32(p+4)!=t->num) return NULL;
    t->left--;
    t->num=t->next;
    t->next=Hfs32(p);
    t->count=Hfs16(p+10);
    t->index=0;
    if (!t->count || 16+t->count*2>t->size) return NULL;
  }
  t->index++;
  a=Hfs16(p+t->size-t->index*2);
  b=Hfs16(p+t->size-t->index*2-2);
  if (a<14 || a&1 || b<a+4 || b>t->size-2*(t->count+1)) return NULL;
  t->end=b;
  return p+a;
}

Bool HfsOverflow(CDrv *dv,U8 *vh,I64 id,I64 kind,I64 start,U8 *out)
{
  CHfsTree t;
  U8 *p;
  Bool ok=FALSE;
  if (!HfsTreeOpen(dv,vh,3,&t)) return FALSE;
  while (p=HfsRecord(dv,vh,3,&t)) {
    if (p+76>t.buf+t.end || Hfs16(p)!=10) break;
    if (p[2]==kind && Hfs32(p+4)==id && Hfs32(p+8)==start) {
      MemCpy(out,p+12,64);
      ok=TRUE;
      break;
    }
  }
  Free(t.buf);
  return ok;
}

Bool HfsInit(CDrv *dv)
{
  U8 vh[512],*p;
  I64 bs,n,key;
  Bool root=FALSE;
  CHfsTree t;
  if (dv->size<4 || !BlkRead(dv,vh,dv->drv_offset+2,1) ||
        Hfs32(vh)!=0x482B0004 && Hfs32(vh)!=0x48580005) return FALSE;
  if ((Hfs32(vh+4)&0x900)!=0x100) {
    "Dirty HFS+ volume refused. Cleanly unmount on macOS first. No journal replay.\n";
    return FALSE;
  }
  bs=Hfs32(vh+40);
  n=Hfs32(vh+44);
  if (bs<512 || bs>0x100000 || bs&(bs-1) || !n || n>dv->size/(bs/512))
    return FALSE;
  dv->spc=bs/512;
  dv->hfs_blocks=n;
  if (!HfsTreeOpen(dv,vh,4,&t)) return FALSE;
  p=HfsRecord(dv,vh,4,&t);
  if (p) {
    key=Hfs16(p);
    if (6<=key<=516 && p+key+90<=t.buf+t.end && Hfs32(p+2)==1 &&
          key==6+2*Hfs16(p+6) && Hfs16(p+key+2)==1 && Hfs32(p+key+10)==2)
      root=TRUE;
  }
  Free(t.buf);
  if (!root) return FALSE;
  dv->root_clus=2;
  dv->fs_type=FSt_HFS;
  return TRUE;
}

Bool HfsRead(CDrv *dv,I64 c,U8 *dst,I64 pos,I64 cnt)
{
  U8 vh[512],rec[248],*fork=rec+88;
  I64 size,kind=0;
  if (!BlkRead(dv,vh,dv->drv_offset+2,1) ||
        !HfsFork(dv,vh,vh+272,4,0,rec,c&~1,248) || Hfs16(rec)!=2) return FALSE;
  if (c&1) {
    kind=255;
    fork+=80;
  }
  size=Hfs64(fork);
  if (pos<0 || pos>size || cnt<0) return FALSE;
  if (cnt>size-pos) {
    MemSet(dst+(size-pos),0,cnt-(size-pos));
    cnt=size-pos;
  }
  return HfsFork(dv,vh,fork,Hfs32(rec+8),kind,dst,pos,cnt);
}

I64 HfsName(U8 *dst,U8 *p,I64 units)
{//Preserve decomposed spelling. Escape shell delimiters and reserve #rsrc.
  I64 c,d,i,n=0;
  U8 *hex="0123456789ABCDEF";
  for (i=0;i<units;i++) {
    c=Hfs16(p+2*i);
    if (0xD800<=c<=0xDBFF) {
      i++;
      if (i>=units) return 0;
      d=Hfs16(p+2*i);
      if (d<0xDC00 || d>0xDFFF) return 0;
      c=65536+(c-0xD800)*1024+d-0xDC00;
    } else if (0xDC00<=c<=0xDFFF) return 0;
    if (c<128) {
      if (c<32 || c==127 || c==34 || c==35 || c==36 || c==37 || c==92 ||
            c=='/' || c==':' || c==';' || c=='*' || c=='?' || c=='~' ||
            c==32 && (!i || i==units-1)) {
        dst[n++]='%';
        dst[n++]=hex[c>>4];
        dst[n++]=hex[c&15];
      } else dst[n++]=c;
    } else {
      if (c<2048) dst[n++]=192+(c>>6);
      else {
        if (c<65536) dst[n++]=224+(c>>12);
        else {
          dst[n++]=240+(c>>18);
          dst[n++]=128+((c>>12)&63);
        }
        dst[n++]=128+((c>>6)&63);
      }
      dst[n++]=128+(c&63);
    }
  }
  dst[n]=0;
  if (!StrCmp(dst,".") || !StrCmp(dst,"..")) return 0;
  return n;
}

CDirEntry *HfsScan(CDrv *dv,I64 dir,U8 *mask,I64 flags,U8 *prefix,
                   CDirEntry *parent,I64 depth)
{
  CHfsTree t;
  U8 vh[512],*p,*r,*name,*path;
  I64 key,units,len,kind,id,k,size;
  CDirEntry *head=NULL,*de,*ancestor;
  Bool is_dir,recurse;
  CDate epoch=Str2Date("1/1/1904")+local_time_offset;
  if (depth>48 || dir<2 || !BlkRead(dv,vh,dv->drv_offset+2,1) ||
        !HfsTreeOpen(dv,vh,4,&t)) return NULL;
  name=MAlloc(780);
  while (p=HfsRecord(dv,vh,4,&t)) {
    key=Hfs16(p);
    if (key<6 || key>516 || p+key+4>t.buf+t.end) break;
    if (Hfs32(p+2)>dir) break;
    units=Hfs16(p+6);
    r=p+key+2;
    kind=Hfs16(r);
    if (Hfs32(p+2)==dir && key==6+2*units && (kind==1 || kind==2) &&
          (len=HfsName(name,p+8,units))) {
      is_dir=kind==1;
      if (r+88>t.buf+t.end || !is_dir && r+248>t.buf+t.end) break;
      id=Hfs32(r+8);
      recurse=prefix && is_dir && flags&FUF_RECURSE;
      for (k=0;k<=1;k++) {
        if (k) {
          if (is_dir || !Hfs64(r+168)) break;
          StrCpy(name+len,"#rsrc");
          len+=5;
        }
        size=0;
        if (!is_dir) size=Hfs64(r+88+k*80);
        if (id>=16 && size>=0 && size<=dv->hfs_blocks*dv->spc*512 &&
              (prefix || !StrCmp(mask,name)) &&
              (is_dir || !(flags&FUF_JUST_DIRS)) &&
              (!is_dir || recurse || !(flags&FUF_JUST_FILES))) {
          de=CAlloc(sizeof(CDirEntry));
          de->attr=RS_ATTR_READ_ONLY;
          if (is_dir) {
            de->attr|=RS_ATTR_DIR;
            de->clus=id;
          } else {
            de->clus=t.num*t.size+(r-t.buf)+k;
            // Finder alias flag, hard link stubs and POSIX symlinks.
            if (Hfs16(r+56)&0x8000 || !MemCmp(r+48,"hlnkhfs+",8) ||
                  !MemCmp(r+48,"fdrpMACS",8) || (Hfs16(r+42)&0xF000)==0xA000)
              de->attr|=RS_ATTR_SYMLINK;
          }
          de->size=size;
          de->datetime=epoch+Hfs32(r+16)*CDATE_FREQ;
          MemCpy(de->name,name,MinI64(len,CDIR_FILENAME_LEN-1));
          if (!prefix) {
            Free(name);
            Free(t.buf);
            return de;
          }
          de->full_name=MStrPrint("%s%s",prefix,name);
          if (recurse || FilesFindMatch(de->full_name,mask,flags)) {
            de->next=head;
            head=de;
            de->parent=parent;
            if (recurse && id!=dir) {
              ancestor=parent;
              while (ancestor && ancestor->clus!=id) ancestor=ancestor->parent;
              if (!ancestor) {
                path=MStrPrint("%s/",de->full_name);
                de->sub=HfsScan(dv,id,mask,flags,path,de,depth+1);
                Free(path);
              }
            }
          } else DirEntryDel(de);
        }
      }
    }
  }
  Free(name);
  Free(t.buf);
  return head;
}

Bool HfsFileFind(CDrv *dv,I64 dir,U8 *name,CDirEntry *_de,I64 flags)
{
  CDirEntry *de=HfsScan(dv,dir,name,flags,NULL,NULL,0);
  if (!de) return FALSE;
  if (_de) MemCpy(_de,de,sizeof(CDirEntry));
  Free(de);
  return TRUE;
}

CDirEntry *HfsFilesFind(CDrv *dv,U8 *mask,I64 flags)
{
  U8 *prefix=MStrPrint("%C:%s",Drv2Let(dv),Fs->cur_dir),*path;
  CDirEntry *res;
  if (StrCmp(Fs->cur_dir,"/")) {
    path=MStrPrint("%s/",prefix);
    Free(prefix);
    prefix=path;
  }
  res=HfsScan(dv,Name2DirClus(dv,Fs->cur_dir),mask,flags,prefix,NULL,0);
  Free(prefix);
  return res;
}

U8 *HfsFileRead(CDrv *dv,U8 *name,I64 *size,I64 *attr)
{
  CDirEntry de;
  U8 *buf;
  if (!HfsFileFind(dv,Name2DirClus(dv,Fs->cur_dir),name,&de,FUF_JUST_FILES))
    return NULL;
  if (de.size>=0x80000000) return NULL; //Use FBlkRead for large files.
  buf=MAlloc(de.size+1);
  if (!HfsRead(dv,de.clus,buf,0,de.size)) {
    Free(buf);
    return NULL;
  }
  buf[de.size]=0;
  *size=de.size;
  *attr=de.attr;
  return buf;
}
