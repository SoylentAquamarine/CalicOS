// EXPERIMENTAL read-only exFAT. Set EXFAT_ENABLE to 0 in KernelA.HH to disable.
// One immutable ASCII folding map per physical drive slot. No CDrv ABI change.
class CExVolume
{
  I64 bitmap;
  U16 upper[128];
};
CExVolume ex_volumes[DRVS_NUM];

CExVolume *ExVolume(CDrv *dv)
{
  return &ex_volumes[dv->drv_let-'A'];
}

I64 ExSum(I64 sum,I64 byte,I64 bits)
{
  return (((sum>>1)+((sum&1)<<(bits-1)))+byte)&((1<<bits)-1);
}

Bool ExCluster(CDrv *dv,I64 c)
{
  return 2<=c<dv->fat_limit;
}

I64 ExNext(CDrv *dv,I64 c)
{
  U8 b[512];
  if (!ExCluster(dv,c) || !BlkRead(dv,b,dv->fat1+c/128,1)) return 0;
  return Ext32(b+(c%128)*4);
}

Bool ExSector(CDrv *dv,I64 c,I64 n,U8 *b)
{
  if (!ExCluster(dv,c) || n<0 || n>=dv->spc) return FALSE;
  return BlkRead(dv,b,dv->data_area+(c-2)*dv->spc+n,1);
}

Bool ExUsed(CDrv *dv,I64 c)
{//The bitmap itself is FAT chained. Bit zero describes cluster two.
  U8 b[512];
  I64 map=ExVolume(dv)->bitmap,n,i;
  if (!ExCluster(dv,c)) return FALSE;
  c-=2;
  n=c/4096;
  for (i=0;i<n/dv->spc;i++) {
    map=ExNext(dv,map);
    if (!ExCluster(dv,map)) return FALSE;
  }
  return ExSector(dv,map,n%dv->spc,b) && b[(c/8)%512]&(1<<(c%8));
}

Bool ExUpper(CDrv *dv,I64 c,I64 len,I64 check)
{//Decode the entire compressed table, retaining the representable subset.
  U8 b[512];
  I64 n=0,i,j,v,sum=0;
  Bool run=FALSE;
  CExVolume *vol=ExVolume(dv);
  if (len<=0 || len>131072 || len&1) return FALSE;
  for (i=0;i<len;i+=512) {
    if (i && !(i/512%dv->spc)) c=ExNext(dv,c);
    if (!ExUsed(dv,c) || !ExSector(dv,c,i/512%dv->spc,b)) return FALSE;
    for (j=0;j<512 && i+j<len;j+=2) {
      sum=ExSum(ExSum(sum,b[j],32),b[j+1],32);
      v=Ext16(b+j);
      if (run) {
        if (!v || n+v>65536) return FALSE;
        while (v--) {
          if (n<128) vol->upper[n]=n;
          n++;
        }
        run=FALSE;
      } else if (v==65535 && n!=65535)
        run=TRUE;
      else {
        if (n<128) vol->upper[n]=v;
        n++;
      }
    }
  }
  return n==65536 && !run && sum==check;
}

//Directory token: low 32 bits first cluster, bits 32..61 cluster count
//(zero for the root), bit 62 NoFatChain. Keep a cursor across entry sets.
#define EX_LINEAR 0x4000000000000000
class CExCursor
{
  I64 c,left,off,steps,anchor;
  Bool linear,bootstrap;
  U8 b[512];
};

U0 ExStart(CDrv *dv,CExCursor *s,I64 dir,Bool bootstrap)
{
  MemSet(s,0,sizeof(CExCursor));
  s->bootstrap=bootstrap;
  s->linear=ToBool(dir&EX_LINEAR);
  s->c=s->anchor=dir&0xFFFFFFFF;
  s->left=(dir&~EX_LINEAR)>>32;
  if (!s->left) s->left=MinI64(dv->fat_limit-2,0x10000000/(512*dv->spc));
}

U8 *ExEntry(CDrv *dv,CExCursor *s)
{
  U8 *p;
  if (s->off==512*dv->spc) {
    if (--s->left<=0) return NULL;
    if (s->linear) s->c++;
    else s->c=ExNext(dv,s->c);
    if (s->c==s->anchor) return NULL;
    s->steps++;
    if (!(s->steps&(s->steps-1))) s->anchor=s->c;
    s->off=0;
  }
  if (!s->off && !s->bootstrap && !ExUsed(dv,s->c)) return NULL;
  if (!(s->off%512) && !ExSector(dv,s->c,s->off/512,s->b)) return NULL;
  p=s->b+s->off%512;
  s->off+=32;
  if (!*p) return NULL;
  return p;
}

Bool ExFatInit(CDrv *dv)
{
  U8 b[512],*p;
  I64 i,j,sum=0,total,fat,len,heap,count,upper=0,bytes=0,check=0;
  CExCursor s;
  CExVolume *vol=ExVolume(dv);
  if (dv->size<24 || !BlkRead(dv,b,dv->drv_offset,1) ||
        MemCmp(b+3,"EXFAT   ",8) || Ext16(b+510)!=0xAA55 ||
        b[108]!=9 || b[109]>16 || b[110]!=1 || Ext16(b+104)!=0x100)
    return FALSE;
  for (i=11;i<64;i++) if (b[i]) return FALSE;
  total=*(b+72)(I64 *);
  fat=Ext32(b+80);
  len=Ext32(b+84);
  heap=Ext32(b+88);
  count=Ext32(b+92);
  dv->spc=1<<b[109];
  dv->fat_limit=count+2;
  dv->root_clus=Ext32(b+96);
  if (total<=0 || total>dv->size || fat<24 || fat+len>heap ||
        !count || count>0xFFFFFFF5 || len*128<count+2 ||
        heap+count*dv->spc>total || !ExCluster(dv,dv->root_clus)) return FALSE;
  dv->fat1=dv->drv_offset+fat;
  dv->data_area=dv->drv_offset+heap;
  for (i=0;i<11;i++) {
    if (i && !BlkRead(dv,b,dv->drv_offset+i,1)) return FALSE;
    for (j=0;j<512;j++)
      if (i || j!=106 && j!=107 && j!=112) sum=ExSum(sum,b[j],32);
  }
  if (!BlkRead(dv,b,dv->drv_offset+11,1)) return FALSE;
  for (j=0;j<512;j+=4) if (Ext32(b+j)!=sum) return FALSE;

  vol->bitmap=0;
  ExStart(dv,&s,dv->root_clus,TRUE);
  while (p=ExEntry(dv,&s)) {
    if (*p==0x81 && !p[1]) {
      if (vol->bitmap || *(p+24)(I64 *)!=(count+7)/8) return FALSE;
      vol->bitmap=Ext32(p+20);
    }
    if (*p==0x82) {
      if (upper) return FALSE;
      upper=Ext32(p+20);
      bytes=*(p+24)(I64 *);
      check=Ext32(p+4);
    }
    if (upper && vol->bitmap) break;
  }
  if (!ExUsed(dv,vol->bitmap) || !ExUsed(dv,dv->root_clus) ||
        !ExUpper(dv,upper,bytes,check)) return FALSE;
  dv->fs_type=FSt_EXFAT;
  "Experimental exFAT mounted read-only.\n";
  return TRUE;
}

Bool ExFatRead(CDrv *dv,CDirEntry *de,U8 *dst,I64 pos,I64 cnt)
{//Only exact lookups carry ValidDataLength in user_data2.
  I64 c=de->clus&0xFFFFFFFF,bs=dv->spc*512,valid=de->user_data2;
  I64 skip=pos/bs,i=0,n,anchor=c;
  U8 b[512];
  if (pos<0 || pos>de->size || cnt<0 || valid<0 || valid>de->size) return FALSE;
  if (pos>=valid) {
    MemSet(dst,0,cnt);
    return TRUE;
  }
  if (cnt>valid-pos) {
    MemSet(dst+(valid-pos),0,cnt-(valid-pos));
    cnt=valid-pos;
  }
  if (de->clus&EX_LINEAR) {
    c+=skip;
    skip=0;
  }
  while (cnt) {
    if (!ExUsed(dv,c)) return FALSE;
    if (skip) skip--;
    else {
      do {
        if (!ExSector(dv,c,(pos%bs)/512,b)) return FALSE;
        n=MinI64(cnt,512-pos%512);
        MemCpy(dst,b+pos%512,n);
        dst+=n;
        cnt-=n;
        pos+=n;
      } while (cnt && pos%bs);
    }
    if (cnt) {
      if (de->clus&EX_LINEAR) c++;
      else c=ExNext(dv,c);
      if (c==anchor) return FALSE;
      i++;
      if (!(i&(i-1))) anchor=c;
    }
  }
  // If we reached the last allocated cluster, a further link is invalid.
  if (!(de->clus&EX_LINEAR) && pos && (pos-1)/bs==(de->size-1)/bs)
    return ExNext(dv,c)==0xFFFFFFFF;
  return TRUE;
}

Bool ExSet(CDrv *dv,U8 *set,U8 *name,CDirEntry *de,U8 *exact)
{//One stream extension followed by 1..17 file name entries.
  U8 *p=set+32;
  I64 i,n=p[3],v,hash=0,sum=0,c=Ext32(p+20),bs=dv->spc*512,clusters;
  CExVolume *vol=ExVolume(dv);
  if (*p!=0xC0 || !(p[1]&1) || !n || set[1]!=1+(n+14)/15) return FALSE;
  for (i=0;i<(set[1]+1)*32;i++)
    if (i!=2 && i!=3) sum=ExSum(sum,set[i],16);
  if (sum!=Ext16(set+2)) return FALSE;
  for (i=0;i<n;i++) {
    if (set[64+i/15*32]!=0xC1) return FALSE;
    v=Ext16(set+66+i/15*32+(i%15)*2);
    if (v>=127 || v==':' || v=='*' || v=='?') return FALSE;
    name[i]=v;
    v=vol->upper[v];
    if (exact && (!exact[i] || exact[i]>=128 || vol->upper[exact[i]]!=v))
      return FALSE;
    hash=ExSum(ExSum(hash,v&255,16),v>>8,16);
  }
  name[n]=0;
  if (exact && exact[n] || hash!=Ext16(p+4) || !ExtNameOK(name,n)) return FALSE;
  de->size=*(p+24)(I64 *);
  de->user_data2=*(p+8)(I64 *);
  if (de->user_data2<0 || de->user_data2>de->size ||
        de->size>(dv->fat_limit-2)*bs) return FALSE;
  clusters=(de->size+bs-1)/bs;
  if (clusters && !ExUsed(dv,c) || !clusters && c) return FALSE;
  de->clus=c;
  if (p[1]&2) {
    if (c+clusters>dv->fat_limit) return FALSE;
    de->clus|=EX_LINEAR;
  }
  de->attr=RS_ATTR_READ_ONLY;
  if (set[4]&16) {
    if (!clusters || de->size%bs || de->size>0x10000000 ||
          de->user_data2!=de->size) return FALSE;
    de->attr|=RS_ATTR_DIR;
    de->clus|=clusters<<32;
  }
  if (Ext16(set+14)) de->datetime=Dos2CDate(Ext16(set+12),Ext16(set+14));
  MemCpy(de->name,name,MinI64(n,CDIR_FILENAME_LEN-1));
  return TRUE;
}

CDirEntry *ExScan(CDrv *dv,I64 dir,U8 *mask,I64 flags,U8 *prefix,
                   CDirEntry *parent,I64 depth)
{
  CExCursor *s;
  U8 *set,*p,*name,*path,*exact=NULL;
  CDirEntry *head=NULL,*de,*ancestor;
  Bool is_dir,recurse;
  I64 i,c;
  if (!dir || depth>48) return NULL;
  if (!prefix) exact=mask;
  s=MAlloc(sizeof(CExCursor));
  set=MAlloc(19*32+256);
  name=set+19*32;
  ExStart(dv,s,dir,FALSE);
  while (p=ExEntry(dv,s)) {
    if (*p==0x85 && 2<=p[1]<=18) {
      MemCpy(set,p,32);
      for (i=1;i<=set[1];i++) {
        if (!(p=ExEntry(dv,s))) break;
        MemCpy(set+i*32,p,32);
      }
      if (!p) break;
      de=CAlloc(sizeof(CDirEntry));
      if (ExSet(dv,set,name,de,exact)) {
        is_dir=ToBool(de->attr&RS_ATTR_DIR);
        recurse=prefix && is_dir && flags&FUF_RECURSE;
        if ((is_dir || !(flags&FUF_JUST_DIRS)) &&
              (!is_dir || recurse || !(flags&FUF_JUST_FILES))) {
          if (!prefix) {
            head=de;
            break;
          }
          de->user_data2=0;
          de->full_name=MStrPrint("%s%s",prefix,name);
          if (recurse || FilesFindMatch(de->full_name,mask,flags)) {
            de->next=head;
            head=de;
            de->parent=parent;
            c=de->clus&0xFFFFFFFF;
            if (recurse && c!=(dir&0xFFFFFFFF) && c!=dv->root_clus) {
              ancestor=parent;
              while (ancestor && (ancestor->clus&0xFFFFFFFF)!=c)
                ancestor=ancestor->parent;
              if (!ancestor) {
                path=MStrPrint("%s/",de->full_name);
                de->sub=ExScan(dv,de->clus,mask,flags,path,de,depth+1);
                Free(path);
              }
            }
            de=NULL;
          }
        }
      }
      if (de) DirEntryDel(de);
    }
  }
  Free(set);
  Free(s);
  return head;
}

Bool ExFatFileFind(CDrv *dv,I64 dir,U8 *name,CDirEntry *_de,I64 flags)
{
  CDirEntry *de=ExScan(dv,dir,name,flags,NULL,NULL,0);
  if (!de) return FALSE;
  if (_de) MemCpy(_de,de,sizeof(CDirEntry));
  Free(de);
  return TRUE;
}

CDirEntry *ExFatFilesFind(CDrv *dv,U8 *mask,I64 flags)
{
  U8 *prefix=MStrPrint("%C:%s",Drv2Let(dv),Fs->cur_dir),*path;
  CDirEntry *res;
  if (StrCmp(Fs->cur_dir,"/")) {
    path=MStrPrint("%s/",prefix);
    Free(prefix);
    prefix=path;
  }
  res=ExScan(dv,Name2DirClus(dv,Fs->cur_dir),mask,flags,prefix,NULL,0);
  Free(prefix);
  return res;
}

U8 *ExFatFileRead(CDrv *dv,U8 *name,I64 *size,I64 *attr)
{
  CDirEntry de;
  U8 *buf;
  if (!ExFatFileFind(dv,Name2DirClus(dv,Fs->cur_dir),name,&de,FUF_JUST_FILES))
    return NULL;
  if (de.size>=0x80000000) return NULL; //Use FBlkRead for large files.
  buf=MAlloc(de.size+1);
  if (!ExFatRead(dv,&de,buf,0,de.size)) {
    Free(buf);
    return NULL;
  }
  buf[de.size]=0;
  *size=de.size;
  *attr=de.attr;
  return buf;
}
