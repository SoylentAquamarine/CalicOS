//AtariDisk.HC - reads the files on an Atari 8-bit disk image (.ATR, .XFD). Never changes it.
//
//DOS 2.0, 2.5 and MyDOS: names in sectors 361-368, 16 bytes each. A file is a chain: the last 3
//bytes of a sector hold the file's number (6 bits), the next sector (10 bits; MyDOS can use all 16)
//and how many bytes of this sector count.
//
//Images are from old floppies: every number in them can be wrong. Nothing is used before a check.

#define AT_NONE		0	//No files that we can find
#define AT_DOS2		1
#define AT_SPARTA	2
#define AT_FILE_MAX	0x1000000

class CAtFile
{
  CAtFile *next;
  U8	name[16],		//NAME.EXT, made fit for CalicOS
	path[STR_LEN],		//Folder on the disk: "" or "GAMES/"
	err[80];		//Why it isn't whole. "": it is
  I64	size,num,start,flag,count;
  U8	*data;
  Bool	dir,pad[7];
};

class CAtDisk
{
  U8	*buf;
  I64	size,off,		//off: the .ATR's own 16 bytes
	ss,secs,full3,		//Sector size; how many; are the first three as long as the others?
	kind;
  CAtFile *files,*last;
  I64	n,bad,entries,room;	//Bound the list and expansion of sparse files
  U8	*seen,			//One bit a sector, for chains that bite their tail
	*dirs;			//The same for folders
  U8	why[128];		//When it can't be read
};

U8 *AtSec(CAtDisk *d,I64 n,I64 *_len)
{//Sector n, from 1. NULL: not on the disk
  I64 len=d->ss,pos;
  if (n<1 || n>d->secs) return NULL;
  if (d->ss==256 && !d->full3) {
    if (n<=3) {
      len=128;
      pos=(n-1)*128;
    } else
      pos=384+(n-4)*256;
  } else
    pos=(n-1)*d->ss;
  pos+=d->off;
  if (pos+len>d->size) return NULL;
  *_len=len;
  return d->buf+pos;
}

I64 AtW(U8 *p)
{
  return p[0]+p[1]*256;
}

U8 AtNameChar(U8 c)
{//What CalicOS can't have in a name becomes _
  c&=0x7F;
  if ('A'<=c<='Z' || 'a'<=c<='z' || '0'<=c<='9' || c=='-' || c=='@') return c;
  return '_';
}

U0 AtName(U8 *dst,U8 *src)
{//8 letters and 3, filled up with spaces
  I64 i,e=7;
  U8 *start=dst;
  while (e>=0 && src[e]==CH_SPACE) e--;
  for (i=0;i<=e;i++) *dst++=AtNameChar(src[i]);
  if (dst==start) *dst++='_';
  e=10;
  while (e>=8 && src[e]==CH_SPACE) e--;
  if (e>=8) {
    *dst++='.';
    for (i=8;i<=e;i++) *dst++=AtNameChar(src[i]);
    if (e==8 && ToUpper(dst[-1])=='Z') *dst++='_';	//CalicOS would compress a file named .Z
  }
  *dst=0;
}

U0 AtAdd(CAtDisk *d,CAtFile *f)
{//At the end of the list. Two equal names in a folder: the second gets a number.
  CAtFile *g;
  I64 n=1;
  U8 name[16],st[32],*dot;
  Bool again;
  StrCpy(name,f->name);
  do {
    again=FALSE;
    for (g=d->files;g;g=g->next)
      if (!StrICmp(g->name,f->name) && !StrICmp(g->path,f->path)) again=TRUE;
    if (again) {
      n++;
      StrCpy(st,name);
      if (dot=StrFirstOcc(st,".")) *dot=0;
      st[6]=0;
      if (dot=StrFirstOcc(name,".")) StrPrint(f->name,"%s-%d%s",st,n,dot);
      else StrPrint(f->name,"%s-%d",st,n);
    }
  } while (again && n<99);
  if (d->last) d->last->next=f;
  else d->files=f;
  d->last=f;
  if (!f->dir) {
    d->n++;
    if (*f->err) d->bad++;
  }
}

U0 AtReadChain(CAtDisk *d,CAtFile *f)
{//The file's sectors, one after the other. What can be read before a fault is kept
  I64 n=f->start,len,cnt,next,max=0,done=0;
  U8 *s,*grown;
  MemSet(d->seen,0,d->secs/8+1);
  while (n) {
    if (!(s=AtSec(d,n,&len))) {
      StrPrint(f->err,"sector %d isn't on the disk",n);
      break;
    }
    if (Bts(d->seen,n)) {
      StrPrint(f->err,"its sectors go around in a circle at %d",n);
      break;
    }
    cnt=s[len-1];
    if (len==128) cnt&=0x7F;
    if (f->flag&4) next=s[len-3]*256+s[len-2];	//MyDOS: 16 bits, and no file number
    else {
      if (s[len-3]>>2!=f->num) {
	StrPrint(f->err,"sector %d belongs to another file",n);
	break;
      }
      next=(s[len-3]&3)*256+s[len-2];
    }
    if (cnt>len-3) {
      StrPrint(f->err,"sector %d is damaged",n);
      break;
    }
    if (f->size+cnt>max) {
      max=max*2+4096;
      grown=CAlloc(max+1);
      MemCpy(grown,f->data,f->size);
      Free(f->data);
      f->data=grown;
    }
    MemCpy(f->data+f->size,s,cnt);
    f->size+=cnt;
    done++;
    n=next;
  }
  if (!*f->err && done!=f->count)
    StrPrint(f->err,"has %d sectors, the list of names says %d",done,f->count);
}

U0 AtReadDos2(CAtDisk *d,I64 dir,U8 *path,I64 depth)
{
  I64 i,j,len,flag;
  U8 *s,*e,*st;
  CAtFile *f;
  if (depth>8 || dir<1 || dir>d->secs) return;
  if (Bts(d->dirs,dir)) return;
  for (i=0;i<8;i++) {
    if (!(s=AtSec(d,dir+i,&len))) return;
    for (j=0;j<8;j++) {
      e=s+j*16;
      flag=*e;
      if (!flag) return;		//Never used, and so are all after it
      if (!(flag&0x80) && flag&0x53) {	//80: deleted
	f=CAlloc(sizeof(CAtFile));
	f->flag=flag;
	f->num=i*8+j;
	f->count=AtW(e+1);
	f->start=AtW(e+3);
	StrCpy(f->path,path);
	AtName(f->name,e+5);
	if (flag&0x10 && !(flag&0x43)) {	//A MyDOS folder
	  f->dir=TRUE;
	  AtAdd(d,f);
	  if (StrLen(path)+StrLen(f->name)+2<STR_LEN) {
	    st=MStrPrint("%s%s/",path,f->name);
	    AtReadDos2(d,f->start,st,depth+1);
	    Free(st);
	  }
	} else {
	  f->data=CAlloc(1);
	  AtReadChain(d,f);
	  if (flag&0x43==0x43 && !*f->err) StrCpy(f->err,"was never closed: the end may be missing");
	  AtAdd(d,f);
	}
      }
    }
  }
}

I64 AtSpSize(U8 *e)
{//Three bytes, little endian
  return AtW(e+3)+e[5]*65536;
}

U8 *AtSpSec(CAtDisk *d,I64 n)
{//Neither maps nor data can use the boot sectors.
  I64 len;
  if (n<=3) return NULL;
  return AtSec(d,n,&len);
}

U0 AtSpRead(CAtDisk *d,CAtFile *f)
{//SpartaDOS X Reference Manual, Technical Information. Directories are files too.
//Use the directory's own length: the parent can still say 23 after it grows.
  I64 n=f->start,prev=0,i,k,take,size=f->count;
  U8 *map,*s;
  if (f->dir) {
    if (!(map=AtSpSec(d,n)) || !(s=AtSpSec(d,AtW(map+4)))) {
      StrCpy(f->err,"missing directory header");
      return;
    }
    size=AtSpSize(s);
    if (size<23 || size%23 || size>d->secs*d->ss) {
      StrCpy(f->err,"bad directory length");
      return;
    }
  }
  //The list keeps all file data until the window closes. Even one tiny image
  //could claim thousands of 16 MB files. Charge the whole allocation up front.
  if (size>d->room) {
    StrCpy(f->err,"too much data on this disk");
    return;
  }
  d->room-=size;
  f->data=CAlloc(size+1);
  MemSet(d->seen,0,d->secs/8+1);
  while (n || f->size<size) {
    if (!(map=AtSpSec(d,n))) {
      StrPrint(f->err,"missing sector map %d",n);
      return;
    }
    if (Bts(d->seen,n)) {
      StrPrint(f->err,"sector maps go around in a circle at %d",n);
      return;
    }
    if (AtW(map+2)!=prev) {
      StrPrint(f->err,"bad previous link in map %d",n);
      return;
    }
    for (i=4;i<d->ss && f->size<size;i+=2) {
      take=size-f->size;
      if (take>d->ss) take=d->ss;
      k=AtW(map+i);
      if (k) { //Zero is a hole. CAlloc already filled it.
        if (!(s=AtSpSec(d,k))) {
          StrPrint(f->err,"bad data sector %d",k);
          return;
        }
        MemCpy(f->data+f->size,s,take);
      }
      f->size+=take;
    }
    prev=n;
    n=AtW(map);
    if (n && f->size==size) {
      StrCpy(f->err,"sector map continues past the end");
      return;
    }
  }
}

U0 AtSpDir(CAtDisk *d,CAtFile *folder,U8 *path,I64 depth)
{//Finish reading the map before descending: d->seen is shared by all reads.
  I64 i,flag;
  CAtFile *f;
  U8 *e,*st;
  if (depth>8 || StrLen(path)+16>=STR_LEN) {
    StrCpy(folder->err,"folders too deep");
    return;
  }
  if (folder->start<4 || folder->start>d->secs || Bts(d->dirs,folder->start)) {
    StrCpy(folder->err,"bad or repeated directory map");
    return;
  }
  AtSpRead(d,folder);
  for (i=23;i+23<=folder->size;i+=23) {
    e=folder->data+i;
    flag=*e;
    if (!flag) break;
    if (flag&8 && !(flag&0x10)) { //In use and not deleted
      if (d->entries>=4096) {
        StrCpy(folder->err,"too many directory entries");
        break;
      }
      d->entries++;
      f=CAlloc(sizeof(CAtFile));
      f->flag=flag;
      f->start=AtW(e+1);
      f->count=AtSpSize(e);
      StrCpy(f->path,path);
      AtName(f->name,e+6);
      if (flag&0x20) {
        f->dir=TRUE;
        AtAdd(d,f);
        st=MStrPrint("%s%s/",path,f->name);
        AtSpDir(d,f,st,depth+1);
        Free(st);
        if (*f->err) d->bad++;
      } else {
        AtSpRead(d,f);
        if (flag&0x80 && !*f->err) StrCpy(f->err,"was never closed: the end may be missing");
        AtAdd(d,f);
      }
    }
  }
  Free(folder->data);
  folder->data=NULL;
}

U0 AtSpOpen(CAtDisk *d,U8 *s)
{
  CAtFile root;
  I64 total=AtW(s+11);
  if (total<5 || total>d->secs) {
    StrCpy(d->why,"Bad SpartaDOS sector count.");
    return;
  }
  d->secs=total;
  d->room=4*AT_FILE_MAX;
  MemSet(&root,0,sizeof(CAtFile));
  root.dir=TRUE;
  root.start=AtW(s+9);
  AtSpDir(d,&root,"",0);
  if (*root.err) {
    StrPrint(d->why,"SpartaDOS main directory: %s",root.err);
    d->bad++;
    if (!d->files) return;
  }
  d->kind=AT_SPARTA;
}

U0 AtDel(CAtDisk *d)
{
  CAtFile *f,*next;
  if (!d) return;
  for (f=d->files;f;f=next) {
    next=f->next;
    Free(f->data);
    Free(f);
  }
  Free(d->seen);
  Free(d->dirs);
  Free(d->buf);
  Free(d);
}

Bool AtDirLooks(CAtDisk *d)
{//Does sector 361 hold names?
  U8 *s,*e;
  I64 len,i,j,n=0;
  if (!(s=AtSec(d,361,&len))) return FALSE;
  for (i=0;i<8;i++) {
    e=s+i*16;
    if (!*e) {
      if (i) return n<4;
      e=AtSec(d,360,&len);		//Nothing on it: DOS says there which kind of disk it is
      if (*e==2) return TRUE;
      return FALSE;
    }
    if (AtW(e+3)>d->secs) return FALSE;
    for (j=5;j<16;j++)
      if (e[j]<CH_SPACE || e[j]>=0x7F) n++;
  }
  return n<4;
}

CAtDisk *AtOpen(U8 *buf,I64 size)
{//buf: the image, or NULL. It is freed by AtDel. Always gives a disk; kind AT_NONE and why when there is nothing to read. End with AtDel().
  CAtDisk *d=CAlloc(sizeof(CAtDisk));
  I64 body,ss;
  Bool sparta;
  U8 *s;
  d->buf=buf;
  d->size=size;
  if (!d->buf) {
    StrCpy(d->why,"The file can't be read.");
    return d;
  }
  if (d->size>=16 && d->buf[0]==0x96 && d->buf[1]==2) {
    d->off=16;
    d->ss=AtW(d->buf+4);
  } else {
    d->ss=128;
    if (d->size>=183936) d->ss=256;	//.XFD doesn't say
  }
  body=d->size-d->off;
  if (body<384 || d->size>AT_FILE_MAX) {
    StrCpy(d->why,"This isn't an Atari disk image that CalicOS knows.");
    return d;
  }
  s=d->buf+d->off;
  //The jump in a 512-byte boot sector goes to 0440 instead of 3080.
  sparta=s[7]==0x80;
  if (s[7]==0x40 && s[8]==4 && s[31]==1 && s[32]==0x21) sparta=TRUE;
  if (sparta) {
    ss=256;
    if (s[31]==128) ss=128;
    else if (s[31]==1) ss=512;
    else if (s[31]) ss=0;
    if (!ss || (d->off && d->ss!=ss)) {
      StrCpy(d->why,"Bad SpartaDOS sector size.");
      return d;
    }
    d->ss=ss;
  }
  if ((!sparta && d->ss!=128 && d->ss!=256) || body<d->ss*3) {
    StrCpy(d->why,"This isn't an Atari disk image that CalicOS knows.");
    return d;
  }
  if (d->ss==256 && body&255==0) d->full3=TRUE;
  if (d->ss==256 && !d->full3) d->secs=3+(body-384)/256;
  else d->secs=body/d->ss;
  d->seen=CAlloc(d->secs/8+9);
  d->dirs=CAlloc(d->secs/8+9);
  if (sparta) AtSpOpen(d,s);
  else if (AtDirLooks(d)) {
    d->kind=AT_DOS2;
    AtReadDos2(d,361,"",0);
  } else
    StrCpy(d->why,"No list of files on it. Many games start straight from their disk; they need the whole Atari.");
  return d;
}
