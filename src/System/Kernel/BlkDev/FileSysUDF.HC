//UDF 1.02-2.01, read-only, 2048-byte sectors (ECMA-167 and the OSTA UDF profile).
//FileSysISO.HC owns the drive: a UDF volume is fs_type FSt_ISO9660 with iso_mode 3,
//so its mounting, directory walking and write refusals are shared.
//A file or directory is named by the absolute sector of its ICB (CDirEntry.clus).
//Every length and offset here comes from the disc and is checked before use: a damaged
//disc must give errors, never a crash or a loop.
#define UDF_TAG_AVDP	2
#define UDF_TAG_VDP	3
#define UDF_TAG_PD	5
#define UDF_TAG_LVD	6
#define UDF_TAG_TD	8
#define UDF_TAG_FSD	256
#define UDF_TAG_FID	257
#define UDF_TAG_AED	258
#define UDF_TAG_FE	261
#define UDF_TAG_EFE	266

#define UDF_VDS_MAX	64		//Sectors read from one volume descriptor sequence
#define UDF_PDS_MAX	8		//Partition descriptors remembered
#define UDF_AED_MAX	256		//Chained allocation extent descriptors of one file
#define UDF_DIR_MAX	0x400000	//Bytes of one directory

class CUDFNode
{//One file or extended file entry.
  I64 size,kind,alloc,ad_off,ad_len;
  CDate time;
  U8 buf[DVD_BLK_SIZE];
};

class CUDFScan
{//A directory read into memory and a cursor in it.
  I64 size,pos;
  U8 *dir;
  CUDFNode node;
};

class CUDFVol
{//What the volume descriptor sequence says.
  I64 pds,num[UDF_PDS_MAX],seq[UDF_PDS_MAX],start[UDF_PDS_MAX],len[UDF_PDS_MAX],
	lvd_seq;
  Bool has_lvd;
  U8 lvd[DVD_BLK_SIZE];
};

U16 UDFCrc(U8 *p,I64 n)
{//CRC-ITU-T: polynomial 0x1021, starting at 0.
  I64 c=0,i;
  while (n-->0) {
    c^=(*p++)<<8;
    for (i=0;i<8;i++)
      if (c&0x8000)
	c=(c<<1)^0x1021;
      else
	c<<=1;
    c&=0xFFFF;
  }
  return c;
}

Bool UDFTagChk(U8 *p,I64 max,I64 id,I64 loc)
{//Descriptor tag: identifier, checksum, version, CRC and (loc>=0) its own block number.
  I64 i,n,sum=0;
  if (max<16 || p[0](U16)!=id) return FALSE;
  for (i=0;i<16;i++)
    if (i!=4) sum+=p[i];
  if ((sum&0xFF)!=p[4] || p[2](U16)<2 || p[2](U16)>3) return FALSE;
  n=p[10](U16);
  if (n>max-16 || UDFCrc(p+16,n)!=p[8](U16)) return FALSE;
  return loc<0 || p[12](U32)==loc;
}

Bool UDFSector(CDrv *dv,U8 *buf,I64 sector)
{
  if (sector<0 || sector>=dv->size/4) return FALSE;
  return BlkRead(dv,buf,sector*4,4);
}

Bool UDFLoad(CDrv *dv,I64 sector,CUDFNode *nd)
{//Read and check the ICB at an absolute sector. Sector 0 ("not found") fails quietly.
  I64 lbn=sector-dv->udf_start,id,base,lea;
  U8 *b=nd->buf,*t;
  CDateStruct ds;
  if (lbn<0 || lbn>=dv->udf_len || !UDFSector(dv,b,sector)) return FALSE;
  id=b[0](U16);
  if (id!=UDF_TAG_FE && id!=UDF_TAG_EFE) return FALSE;
  //Strategy 4 only: one entry per ICB, so there is no chain of entries to follow.
  if (!UDFTagChk(b,DVD_BLK_SIZE,id,lbn) || b[20](U16)!=4) return FALSE;
  nd->kind=b[27];
  nd->alloc=b[34]&7; //0 short, 1 long, 2 extended (unsupported), 3 embedded
  nd->size=b[56](I64);
  if (id==UDF_TAG_FE) {
    lea=b[168](U32);
    nd->ad_len=b[172](U32);
    base=176;
    t=b+84;
  } else {
    lea=b[208](U32);
    nd->ad_len=b[212](U32);
    base=216;
    t=b+92;
  }
  if (lea>DVD_BLK_SIZE-base || nd->ad_len>DVD_BLK_SIZE-base-lea) return FALSE;
  nd->ad_off=base+lea;
  if (nd->alloc==2 || nd->alloc>3) return FALSE;
  //Also bounds what FileRead will try to allocate.
  if (nd->size<0 || nd->size>dv->udf_len*DVD_BLK_SIZE) return FALSE;
  if (nd->alloc==3 && nd->size>nd->ad_len) return FALSE;
  nd->time=0;
  if (1<=t[4]<=12 && 1<=t[5]<=31) {
    MemSet(&ds,0,sizeof(CDateStruct));
    ds.year=t[2](U16);
    ds.mon=t[4];
    ds.day_of_mon=t[5];
    ds.hour=t[6];
    ds.min=t[7];
    ds.sec=t[8];
    nd->time=Struct2Date(&ds);
  }
  return TRUE;
}

Bool UDFRead(CDrv *dv,CUDFNode *nd,U8 *dst,I64 pos,I64 bytes)
{//Fill dst with [pos,pos+bytes) of a file, zeros past its end and in unrecorded extents.
 //pos and bytes must be multiples of BLK_SIZE and dst must hold bytes.
  I64 end,off=0,len,step,l,kind,lbn,hops=0,a,b;
  U8 *area,*aed=NULL;
  Bool res=TRUE;
  if (pos<0 || bytes<0 || pos&(BLK_SIZE-1) || bytes&(BLK_SIZE-1)) return FALSE;
  MemSet(dst,0,bytes);
  if (pos>=nd->size) return TRUE;
  end=MinI64(pos+bytes,nd->size);
  if (nd->alloc==3) {//The data is inside the ICB itself
    MemCpy(dst,nd->buf+nd->ad_off+pos,end-pos);
    return TRUE;
  }
  area=nd->buf+nd->ad_off;
  len=nd->ad_len;
  if (nd->alloc==1)
    step=16;
  else
    step=8;
  //Each round consumes file bytes or one of UDF_AED_MAX hops, so it ends.
  while (res && off<end) {
    l=0;
    if (len>=step) l=area[0](U32);
    kind=l>>30;
    l&=0x3FFFFFFF;
    if (!l)
      res=FALSE; //The list ends before the file does
    else {
      lbn=area[4](U32);
      if (lbn>=dv->udf_len || (step==16 && area[8](U16)))
	res=FALSE;
      else if (kind==3) {//The list continues in another block
	if (!aed) aed=MAlloc(DVD_BLK_SIZE);
	if (++hops>UDF_AED_MAX || !UDFSector(dv,aed,dv->udf_start+lbn) ||
	      !UDFTagChk(aed,DVD_BLK_SIZE,UDF_TAG_AED,lbn) ||
	      aed[20](U32)>DVD_BLK_SIZE-24)
	  res=FALSE;
	else {
	  area=aed+24;
	  len=aed[20](U32);
	}
      } else {
	//Only the last extent may end inside a block.
	if (off&(DVD_BLK_SIZE-1))
	  res=FALSE;
	else if (!kind) {
	  if (lbn+(l+DVD_BLK_SIZE-1)/DVD_BLK_SIZE>dv->udf_len)
	    res=FALSE;
	  else {
	    a=MaxI64(off,pos);
	    b=MinI64(off+l,end);
	    if (a<b && !BlkRead(dv,dst+(a-pos),
		  (dv->udf_start+lbn)*4+(a-off)/BLK_SIZE,(b-a+BLK_SIZE-1)/BLK_SIZE))
	      res=FALSE;
	  }
	}
	off+=l;
	area+=step;
	len-=step;
      }
    }
  }
  Free(aed);
  if (res) //The last block read may reach past the end of the file.
    MemSet(dst+(end-pos),0,bytes-(end-pos));
  else
    PrintErr("UDF: damaged allocation descriptors.\n");
  return res;
}

Bool UDFFileBlks(CDrv *dv,I64 sector,U8 *dst,I64 pos,I64 bytes)
{//For FBlkRead: the file whose ICB is at sector.
  CUDFNode *nd=MAlloc(sizeof(CUDFNode));
  Bool res=UDFLoad(dv,sector,nd) && TRUE;
  if (res && nd->kind==5)
    res=UDFRead(dv,nd,dst,pos,bytes);
  else
    res=FALSE;
  Free(nd);
  return res;
}

Bool OpticalNameChk(U8 *dst,I64 j)
{//Refuse names that paths, masks or documents can't carry. Also used for ISO 9660.
  I64 i;
  if (!j || *dst==' ' || dst[j-1]==' ' || *dst=='~' ||
	!StrCmp(dst,".") || !StrCmp(dst,".."))
    return FALSE;
  for (i=0;i<j;i++)
    if (dst[i]<32 || dst[i]==92 || StrOcc("/:;*?\"$$",dst[i]))
      return FALSE;
  return TRUE;
}

Bool UDFName(U8 *dst,U8 *src,I64 n)
{//OSTA compressed Unicode (8 or 16 bits a character) to UTF-8. dst holds 256 bytes.
  I64 i=1,j=0,c,wide;
  if (n<2 || (src[0]!=8 && src[0]!=16)) return FALSE;
  wide=src[0]==16;
  if (wide && !(n&1)) return FALSE;
  while (i<n) {
    c=src[i++];
    if (wide)
      c=c*256+src[i++];
    if (j>252 || 0xD800<=c<=0xDFFF) return FALSE;
    if (c<128)
      dst[j++]=c;
    else {
      if (c>=2048) {
	dst[j++]=0xE0|(c>>12);
	dst[j++]=0x80|((c>>6)&63);
      } else
	dst[j++]=0xC0|(c>>6);
      dst[j++]=0x80|(c&63);
    }
  }
  dst[j]=0;
  return OpticalNameChk(dst,j);
}

CUDFScan *UDFScanNew(CDrv *dv,I64 sector)
{//Read a whole directory. On any fault the scan is empty.
  CUDFScan *s=CAlloc(sizeof(CUDFScan));
  I64 bytes;
  if (UDFLoad(dv,sector,&s->node) && s->node.kind==4 && s->node.size<=UDF_DIR_MAX) {
    bytes=(s->node.size+BLK_SIZE-1)&~(BLK_SIZE-1);
    s->dir=MAlloc(bytes+1);
    if (UDFRead(dv,&s->node,s->dir,0,bytes))
      s->size=s->node.size;
  } else if (sector)
    PrintErr("UDF: damaged directory entry.\n");
  return s;
}

U0 UDFScanDel(CUDFScan *s)
{
  if (s) {
    Free(s->dir);
    Free(s);
  }
}

Bool UDFNext(CDrv *dv,CUDFScan *s,U8 *name,CDirEntry *de,U8 *want=NULL)
{//Next file identifier that is a readable file or directory. With want, only that name:
 //a lookup then reads one file entry, not one for every name before it.
  U8 *p;
  I64 n,lfi,liu,sector;
  while (s->pos+38<=s->size) {
    p=s->dir+s->pos;
    lfi=p[19];
    liu=p[36](U16);
    n=(38+liu+lfi+3)&~3;
    //The tag location of identifiers is not checked: they may straddle blocks.
    if (s->pos+n>s->size || !UDFTagChk(p,n,UDF_TAG_FID,-1)) {
      PrintErr("UDF: damaged directory.\n");
      s->pos=s->size;
      return FALSE;
    }
    s->pos+=n;
    //Skip deleted (4) and parent (8) identifiers.
    if (!(p[18]&0x0C) && !p[28](U16) && p[24](U32)<dv->udf_len &&
	  UDFName(name,p+38+liu,lfi) && (!want || !StrCmp(want,name))) {
      sector=dv->udf_start+p[24](U32);
      if (!UDFLoad(dv,sector,&s->node))
	PrintErr("UDF: damaged entry omitted: %Q\n",name);
      else if (s->node.kind==4 || s->node.kind==5) {//Symlinks and devices are omitted
	MemSet(de,0,sizeof(CDirEntry));
	de->clus=sector;
	de->size=s->node.size;
	de->datetime=s->node.time;
	MemCpy(de->name,name,MinI64(StrLen(name),CDIR_FILENAME_LEN-1));
	de->attr=RS_ATTR_READ_ONLY;
	if (s->node.kind==4) de->attr|=RS_ATTR_DIR;
	return TRUE;
      }
    }
  }
  return FALSE;
}

Bool UDFVds(CDrv *dv,U8 *buf,I64 loc,I64 bytes,CUDFVol *v)
{//Read one volume descriptor sequence, keeping the newest descriptors.
  I64 i=0,cnt,id,total=0,hops=0;
  Bool done=FALSE;
  MemSet(v,0,sizeof(CUDFVol));
  cnt=bytes/DVD_BLK_SIZE;
  while (!done && i<cnt && total++<UDF_VDS_MAX) {
    if (!UDFSector(dv,buf,loc+i)) return FALSE;
    id=buf[0](U16);
    if (!id)
      done=TRUE;
    else {
      if (!UDFTagChk(buf,DVD_BLK_SIZE,id,loc+i)) return FALSE;
      i++;
      if (id==UDF_TAG_TD)
	done=TRUE;
      else if (id==UDF_TAG_VDP) {
	if (++hops>4) return FALSE;
	cnt=buf[20](U32)/DVD_BLK_SIZE;
	loc=buf[24](U32);
	i=0;
      } else if (id==UDF_TAG_PD && v->pds<UDF_PDS_MAX &&
	    !MemCmp(buf+25,"+NSR0",5)) {
	v->seq[v->pds]=buf[16](U32);
	v->num[v->pds]=buf[22](U16);
	v->start[v->pds]=buf[188](U32);
	v->len[v->pds]=buf[192](U32);
	v->pds++;
      } else if (id==UDF_TAG_LVD && (!v->has_lvd || buf[16](U32)>=v->lvd_seq)) {
	v->has_lvd=TRUE;
	v->lvd_seq=buf[16](U32);
	MemCpy(v->lvd,buf,DVD_BLK_SIZE);
      }
    }
  }
  return v->has_lvd && v->pds;
}

Bool UDFVolume(CDrv *dv,U8 *buf,CUDFVol *v)
{//Partition, file set and root directory from a parsed sequence.
  U8 *l=v->lvd,*m=l+440;
  I64 i,best=-1,rev,lbn,table,maps,n=dv->size/4;
  CUDFNode *nd;
  Bool res;
  if (l[212](U32)!=DVD_BLK_SIZE || MemCmp(l+217,"*OSTA UDF Compliant",19)) {
    PrintErr("UDF: only OSTA UDF with 2048-byte blocks is supported.\n");
    return FALSE;
  }
  rev=l[240](U16);
  if (rev<0x102 || rev>0x201) {
    PrintErr("UDF: revision %X.%02X is not supported (1.02 to 2.01 are).\n",
	  rev>>8,rev&0xFF);
    return FALSE;
  }
  table=l[264](U32);
  maps=l[268](U32);
  if (table>DVD_BLK_SIZE-440 || table<6 || !maps) return FALSE;
  if (m[0]==2 || (maps>1 && table>=12 && m[m[1]]==2)) {
    PrintErr("UDF: sparable, virtual and metadata partitions are not supported.\n");
    return FALSE;
  }
  if (maps!=1 || m[0]!=1 || m[1]!=6) {
    PrintErr("UDF: only one physical partition is supported.\n");
    return FALSE;
  }
  for (i=0;i<v->pds;i++)
    if (v->num[i]==m[4](U16) && (best<0 || v->seq[i]>=v->seq[best]))
      best=i;
  if (best<0 || !v->len[best] || v->start[best]>=n) return FALSE;
  dv->udf_start=v->start[best];
  dv->udf_len=MinI64(v->len[best],n-v->start[best]);
  //File set descriptor: a long_ad at 248 of the logical volume descriptor.
  lbn=l[252](U32);
  if (l[256](U16) || lbn>=dv->udf_len || !UDFSector(dv,buf,dv->udf_start+lbn) ||
	!UDFTagChk(buf,DVD_BLK_SIZE,UDF_TAG_FSD,lbn) || buf[408](U16) ||
	buf[404](U32)>=dv->udf_len)
    return FALSE;
  dv->root_clus=dv->udf_start+buf[404](U32);
  nd=MAlloc(sizeof(CUDFNode));
  res=UDFLoad(dv,dv->root_clus,nd) && TRUE;
  if (res) res=nd->kind==4;
  Free(nd);
  return res;
}

Bool UDFProbe(CDrv *dv,U8 *buf)
{//Mount a volume with no ISO 9660 tree. Silent unless there is a UDF anchor.
  CBlkDev *bd=dv->bd;
  CUDFVol *v;
  I64 i,j,n,at[3],limit=bd->max_blk+1,len,loc;
  Bool res=FALSE,found=FALSE,known=TRUE;
  //An ATAPI drive whose size was never read holds a huge placeholder.
  if (limit>=0xEFFFFFFF) known=FALSE;
  n=limit/4;
  dv->fs_type=FSt_ISO9660;
  dv->iso_mode=3;
  dv->spc=4;
  dv->data_area=dv->root_clus=dv->drv_offset=bd->drv_offset=0;
  dv->size=n*4;
  //Anchors sit at sector 256, the last sector and 256 before it.
  at[0]=256;
  at[1]=-1;
  at[2]=-1;
  if (known) {
    at[1]=n-1;
    at[2]=n-257;
  }
  v=MAlloc(sizeof(CUDFVol));
  for (i=0;i<3 && !res;i++)
    if (at[i]>=16 && UDFSector(dv,buf,at[i]) &&
	  UDFTagChk(buf,DVD_BLK_SIZE,UDF_TAG_AVDP,at[i])) {
      found=TRUE;
      //Main sequence first, then the reserve copy.
      for (j=0;j<2 && !res;j++)
	if (UDFSector(dv,buf,at[i])) {
	  len=buf[16+j*8](U32);
	  loc=buf[20+j*8](U32);
	  if (UDFVds(dv,buf,loc,len,v))
	    res=UDFVolume(dv,buf,v);
	}
    }
  if (found && !res)
    PrintErr("UDF: this volume is damaged or unsupported.\n");
  Free(v);
  return res;
}
