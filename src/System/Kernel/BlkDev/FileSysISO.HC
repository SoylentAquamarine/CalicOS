//One sector per cursor. The first (self) record gives the directory size.
//Keep long names outside CDirEntry.name, which is part of the RedSea disk ABI.
class CISOScan
{
  I64 sector,left,pos,end;
  Bool multi;
  CUDFScan *udf; //iso_mode 3 only, see FileSysUDF.HC
  U8 *want; //UDF: the one name being looked up
  U8 name[256],buf[DVD_BLK_SIZE],extra[DVD_BLK_SIZE];
};

I64 ISONM(CDrv *dv,CISOScan *s,U8 *p,I64 len)
{//SUSP NM fragments, including a bounded chain of continuation areas.
  I64 n=0,i,sector,off,bytes,hops=0;
  while (len>=4) {
    i=p[2];
    if (i<4 || i>len || p[3]!=1 || !MemCmp(p,"ST",2))
      break;
    if (!MemCmp(p,"NM",2)) {
      if (i<5 || p[4]&0xFE || n+i-5>255)
        return 0;
      MemCpy(s->name+n,p+5,i-5);
      n+=i-5;
      if (!p[4]) return n;
    }
    if (i==28 && !MemCmp(p,"CE",2)) {
      sector=p[4](U32);
      off=p[12](U32);
      bytes=p[20](U32);
      if (++hops>4 || sector>=dv->size/4 || off+bytes>DVD_BLK_SIZE ||
            !BlkRead(dv,s->extra,sector*4,4))
        return 0;
      p=s->extra+off;
      len=bytes;
    } else {
      p+=i;
      len-=i;
    }
  }
  return 0;
}

Bool ISOName(CDrv *dv,CISOScan *s,U8 *r)
{
  I64 i,j=0,n=r[32],c,start=33+n+1-(n&1);
  U8 *p=r+33,*dst=s->name;
  if (!n || 33+n>r[0] || (n==1 && *p<2))
    return FALSE;
  if (dv->iso_mode==2 && start<r[0])
    j=ISONM(dv,s,r+start,r[0]-start);
  if (!j) {
    if (dv->iso_mode==1 && n&1) return FALSE;
    for (i=0;i<n;) {
      c=p[i++];
      if (dv->iso_mode==1)
        c=c*256+p[i++];
      if (c==';') break;
      if (c<128 || dv->iso_mode!=1)
        dst[j++]=c;
      else {//Joliet UCS-2BE to UTF-8
        if (j>252 || 0xD800<=c<=0xDFFF) return FALSE;
        if (c>=2048) {
          dst[j++]=0xE0|(c>>12);
          dst[j++]=0x80|((c>>6)&63);
        } else
          dst[j++]=0xC0|(c>>6);
        dst[j++]=0x80|(c&63);
      }
    }
    if (j && dst[j-1]=='.') j--;
  }
  dst[j]=0;
  return OpticalNameChk(dst,j);
}

Bool ISONext(CDrv *dv,CISOScan *s,CDirEntry *de)
{
  U8 *r;
  CDateStruct ds;
  if (dv->iso_mode==3) {
    if (!s->udf) s->udf=UDFScanNew(dv,s->sector);
    return UDFNext(dv,s->udf,s->name,de,s->want);
  }
  while (TRUE) {
    if (s->pos>=s->end) {
      if (!s->left || !s->sector || s->sector>=dv->size/4 ||
            !BlkRead(dv,s->buf,s->sector*4,4))
        return FALSE;
      r=s->buf;
      if (s->left<0) {
        if (*r<34 || r[32]!=1 || r[33] || !(r[25]&2) ||
              r[2](U32)+r[1]!=s->sector)
          return FALSE;
        s->left=r[10](U32);
        if (s->left<34 || s->left>(dv->size/4-s->sector)*DVD_BLK_SIZE)
          return FALSE;
      }
      s->sector++;
      s->pos=0;
      s->end=MinI64(s->left,DVD_BLK_SIZE);
      s->left-=s->end;
    }
    r=s->buf+s->pos;
    if (!*r)
      s->pos=s->end;
    else {
      s->pos+=*r;
      if (*r<34 || s->pos>s->end) return FALSE;
      //Skip the whole sequence, including its unmarked last extent.
      if (s->multi || r[25]&0x80)
        s->multi=r[25]&0x80;
      else if (!r[26] && !r[27] && ISOName(dv,s,r)) {
        MemSet(de,0,sizeof(CDirEntry));
        de->clus=r[2](U32)+r[1];
        de->size=r[10](U32);
        if (de->clus*4+(de->size+511)/512>dv->size) return FALSE;
        MemCpy(de->name,s->name,MinI64(StrLen(s->name),CDIR_FILENAME_LEN-1));
        de->attr=RS_ATTR_READ_ONLY;
        if (r[25]&2) de->attr|=RS_ATTR_DIR;
        if (1<=r[19]<=12 && 1<=r[20]<=31) {
          MemSet(&ds,0,sizeof(CDateStruct));
          ds.year=1900+r[18];
          ds.mon=r[19];
          ds.day_of_mon=r[20];
          ds.hour=r[21];
          ds.min=r[22];
          ds.sec=r[23];
          de->datetime=Struct2Date(&ds);
        }
        return TRUE;
      }
    }
  }
}

CISOScan *ISOScanNew(I64 sector)
{
  CISOScan *s=CAlloc(sizeof(CISOScan));
  s->sector=sector;
  s->left=-1;
  return s;
}

U0 ISOScanDel(CISOScan *s)
{
  UDFScanDel(s->udf);
  Free(s);
}

Bool ISOFileFind(CDrv *dv,I64 sector,U8 *name,CDirEntry *de,I64 flags)
{
  CISOScan *s=ISOScanNew(sector);
  Bool res=FALSE;
  s->want=name;
  while (ISONext(dv,s,de))
    if (!StrCmp(name,s->name) &&
          !(flags&FUF_JUST_DIRS && !(de->attr&RS_ATTR_DIR)) &&
          !(flags&FUF_JUST_FILES && de->attr&RS_ATTR_DIR)) {
      res=TRUE;
      break;
    }
  ISOScanDel(s);
  return res;
}

U8 *ISOFileRead(CDrv *dv,U8 *dir,U8 *name,I64 *size,I64 *attr)
{
  CDirEntry de;
  U8 *buf;
  I64 cnt;
  if (!ISOFileFind(dv,Name2DirClus(dv,dir),name,&de,FUF_JUST_FILES))
    return NULL;
  cnt=(de.size+511)/512;
  buf=MAlloc(cnt*512+1);
  if (dv->iso_mode==3) {//UDF files may be in several extents or inside their ICB
    if (!UDFFileBlks(dv,de.clus,buf,0,cnt*512)) {
      Free(buf);
      return NULL;
    }
  } else if (!BlkRead(dv,buf,de.clus*4,cnt)) {
    Free(buf);
    return NULL;
  }
  buf[de.size]=0;
  *size=de.size;
  *attr=de.attr;
  return buf;
}

#define UDF_SEEN_MAX	16384 //Directories entered by one recursive find

Bool UDFSeen(I64 *seen,I64 clus)
{//seen[0] counts the list. Add clus, TRUE if it was there or the list is full.
  I64 i;
  for (i=1;i<=seen[0];i++)
    if (seen[i]==clus) return TRUE;
  if (seen[0]>=UDF_SEEN_MAX) return TRUE;
  seen[++seen[0]]=clus;
  return FALSE;
}

CDirEntry *ISOFilesFind(U8 *mask,I64 flags,CDirEntry *parent=NULL,I64 depth=0,
      I64 *seen=NULL)
{
  CDrv *dv=Fs->cur_dv;
  CISOScan *s=ISOScanNew(Name2DirClus(dv,Fs->cur_dir));
  CDirEntry *res=NULL,*de=MAlloc(sizeof(CDirEntry)),*a;
  Bool recurse;
  I64 *own=NULL;
  //A UDF disc could link one directory from many places: enter each only once, or a
  //small damaged disc would take for ever.
  if (dv->iso_mode==3 && !seen && Bt(&flags,FUf_RECURSE))
    seen=own=CAlloc((UDF_SEEN_MAX+1)*sizeof(I64));
  while (ISONext(dv,s,de)) {
    de->parent=parent;
    de->full_name=FileNameAbs(s->name);
    recurse=Bt(&flags,FUf_RECURSE) && de->attr&RS_ATTR_DIR;
    if (recurse || ((de->attr&RS_ATTR_DIR || !(flags&FUF_JUST_DIRS)) &&
          FilesFindMatch(de->full_name,mask,flags))) {
      de->next=res;
      res=de;
      if (recurse && depth<32 && de->clus!=dv->root_clus) {
        for (a=parent;a && a->clus!=de->clus;a=a->parent);
        if (!a && (!seen || !UDFSeen(seen,de->clus)) && Cd(s->name)) {
          de->sub=ISOFilesFind(mask,flags,de,depth+1,seen);
          Cd("..");
        }
      }
      de=MAlloc(sizeof(CDirEntry));
    } else
      Free(de->full_name);
  }
  Free(de);
  ISOScanDel(s);
  Free(own);
  return res;
}
