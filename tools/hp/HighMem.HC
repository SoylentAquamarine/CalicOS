//HighMem.HC - which memory above 2 GB makes the HP restart? (docs/KNOWN-PROBLEMS.md, 89)
//Steps for a person or a program over SSH, one at a time, small ones first. See tools/hp/README.md.
//
//  HmLook;          Only looks: free memory, the disk cache's place, cached or not. Touches nothing.
//  HmTouch(64,4);   Kernel: takes 16 MB blocks from the pool until 64 MB are taken, then writes and reads
//                   only the last 4 MB of those. Gives all back.
//  HmRing3(4);      The same as the test that failed, with 4 MB: a ring 3 program takes, writes and reads it.
//
//Every address is written to C:/Home/HighMem.TXT and read back from the disk BEFORE it is touched. After a
//restart the last line there says what was touched last. The file is only added to: HmNew; empties it.
//Only memory that the pool gave out is touched. No device, no processor register, no other file.
//The watchdog first, in an SSH command of its own.

#define HM_LOG		"C:/Home/HighMem.TXT"
#define HM_MB		0x100000
#define HM_PART		0x1000000	//16 MB, as R3Mem takes it
#define HM_MAX		64		//Parts: 1 GB at most

CMemBlk *hm_blk[HM_MAX];
I64 hm_n=0;

U0 HmSay(U8 *fmt,...)
{//A line in the file, on the disk before we go on. No line there: stop, by an exception
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv),*old=NULL,*all,*back;
  I64 size;
  Bool ok=FALSE;
  if (FileFind(HM_LOG)) old=FileRead(HM_LOG);
  if (old) all=MStrPrint("%s%s\n",old,st);
  else all=MStrPrint("%s\n",st);
  if (FileWrite(HM_LOG,all,StrLen(all))) {
    DskCacheInvalidate(Let2Drv('C'));	//Read it from the disk, not from memory
    if (back=FileRead(HM_LOG,&size)) {
      if (size==StrLen(all) && !StrCmp(back,all)) ok=TRUE;
      Free(back);
    }
  }
  "%s\n",st;
  Free(old);
  Free(all);
  Free(st);
  if (!ok) {
    "The line isn't on the disk. Nothing more is touched.\n";
    throw('HmDisk');
  }
}

U0 HmNew()
{
  FileWrite(HM_LOG,"",0);
}

U8 *HmKind(I64 a)
{//How the kernel's page table describes the 2 MB at a
  I64 e=*MemPageTable(a);
  if (!(e&0x80)) return "part cached, part not";
  if (e&0x10) return "not cached";
  return "cached";
}

U0 HmLook()
{//Only looks
  I64 a;
  if (!sys_high_bp) {
    "No memory above 2 GB\n";
    return;
  }
  "Free above 2 GB: %d MB of %d\n",(sys_high_bp->alloced_u8s-sys_high_bp->used_u8s)/HM_MB,sys_high_bp->alloced_u8s/HM_MB;
  "Disk cache: %X, %d MB. End of memory: %X\n",blkdev.cache_base,blkdev.cache_size/HM_MB,mem_physical_space;
  a=(mem_physical_space(I64)-1)&~0x1FFFFF;
  "The last 2 MB with memory: %s. The 2 MB behind it: %s\n",HmKind(a),HmKind(a+0x200000);
  "(Up to build 8 both say cached. With the repair the second is not cached.)\n";
}

U0 HmFree()
{//Give back what HmTouch took
  while (hm_n>0) MemPagFree(hm_blk[--hm_n],sys_high_bp);
}

U0 HmTouch(I64 depth,I64 mb)
{//depth: this many MB down from the first free address. mb: how much of the end of that is touched, 1 to 16
  I64 i,j,k,bad=0,parts=(depth+15)/16,*p;
  U8 *b;
  if (!sys_high_bp || !(1<=mb<=16) || !(1<=parts<=HM_MAX)) {
    "Depth 1 to 1024 MB, and 1 to 16 MB of it\n";
    return;
  }
  try {
    HmSay("touch %d %d: start",depth,mb);
    for (i=0;i<parts;i++) {//Taking one writes its first few bytes: they say so before the next
      HmSay("part %d of %d: taking it",i+1,parts);
      if (!(hm_blk[hm_n]=MemPagAlloc(0x1000<<(12-MEM_PAG_BITS),sys_high_bp,R3_MEM_KEEP))) {
	HmSay("no more memory");
	throw('HmMem');
      }
      hm_n++;
      HmSay("part %d is at %X",i+1,hm_blk[hm_n-1]);
    }
    b=(hm_blk[hm_n-1](I64)+sizeof(CMemBlk)+0xFFF)&~0xFFF;	//As R3Block does
    if (mb==16) k=15;	//One page of the 16 MB is the block's own
    else k=mb;
    for (i=0;i<k;i++) {
      p=b+i*HM_MB;
      HmSay("writing %X to %X",p,p(U8 *)+HM_MB-1);
      MemSet(p,0,HM_MB);
      for (j=0;j<HM_MB/8;j+=8) p[j]=&p[j];
      HmSay("reading %X",p);
      for (j=0;j<HM_MB/8;j+=8) if (p[j]!=&p[j]) bad++;
    }
    HmSay("touch %d %d: done, %d wrong",depth,mb,bad);
  } catch
    Fs->catch_except=TRUE;
  HmFree;
}

I64 HmHear(CR3Proc *r,I64 last)
{//What the program printed since last time
  I64 len=r->out_len;
  U8 *st;
  if (len>last) {
    st=CAlloc(len-last+1);
    MemCpy(st,r->out+last,len-last);
    HmSay("ring3 says: %s",st);
    Free(st);
  }
  return len;
}

U0 HmRing3(I64 mb)
{//The program of the test that failed, with a size: 1 to 384 MB, in pieces of 128 MB at most.
//The addresses of its memory come into the file only when it has been emptied: HmTouch is finer
  U8 *src;
  CR3Proc *r;
  I64 i,n=0,last=0,code;
  if (!(1<=mb<=384)) {
    "1 to 384 MB\n";
    return;
  }
  src=MStrPrint("I64 *a,i,j,n,left=%d,wrong=0;\n"
	"while (left>0) {\n"
	"  n=left; if (n>128) n=128;\n"
	"  \"taking %%d MB\\n\",n; R3Sys(R3S_SLEEP,1000);\n"
	"  a=MAlloc(n<<20);\n"
	"  \"writing at %%X\\n\",a; R3Sys(R3S_SLEEP,1000);\n"
	"  for (j=0;j<n<<17;j+=64) a[j]=(&a[j])(I64)^0x55;\n"
	"  \"reading\\n\"; R3Sys(R3S_SLEEP,1000);\n"
	"  for (j=0;j<n<<17;j+=64) if (a[j]!=((&a[j])(I64)^0x55)) wrong++;\n"
	"  left-=n;\n"
	"}\n"
	"\"end, wrong=%%d\\n\",wrong; R3Sys(R3S_SLEEP,1000);\n",mb);
  try {
    HmSay("ring3 %d: start, %d MB in use above 2 GB",mb,sys_high_bp->used_u8s/HM_MB);
    FileWrite("C:/Home/HmR3.HC",src,StrLen(src));
    if (R3Make("C:/Home/HmR3.HC","C:/Home/HmR3")) HmSay("it doesn't compile");
    else if (!(r=R3SpawnFile("C:/Home/HmR3.BIN.Z","HmR3"))) HmSay("it can't start");
    else {
      for (i=0;i<12000 && !r->done;i++) {//Two minutes. What it says goes to the disk within its second of waiting
	last=HmHear(r,last);
	if (r->blk_cnt!=n) {
	  n=r->blk_cnt;
	  HmSay("block %d is at %X",n,r->blks[n-1]);
	}
	Sleep(10);
      }
      HmHear(r,last);
      if (!r->done) {
	R3Stop(r);
	HmSay("it didn't end in two minutes");
      }
      code=R3Wait(r,5000,FALSE);
      HmSay("ring3 %d: ended with %d, %d MB in use above 2 GB",mb,code,sys_high_bp->used_u8s/HM_MB);
    }
  } catch
    Fs->catch_except=TRUE;
  Free(src);
}
