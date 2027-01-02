U0 BlkPoolAdd(CBlkPool *bp,CMemBlk *m,I64 pags)
{//Add mem to BlkPool.
  if (sys_mem_init_flag)
    MemSet(m,sys_mem_init_val,pags*MEM_PAG_SIZE);
  PUSHFD
  CLI
  while (LBts(&bp->locked_flags,BPlf_LOCKED))
    PAUSE
  m->next=bp->mem_free_lst;
  m->pags=pags;
  m->mb_signature=MBS_UNUSED_SIGNATURE_VAL;
  bp->alloced_u8s+=pags<<MEM_PAG_BITS;
  bp->mem_free_lst=m;
  LBtr(&bp->locked_flags,BPlf_LOCKED);
  POPFD
}

U0 BlkPoolInit(CBlkPool *bp,I64 pags)
{//Make mem chunk into a BlkPool.
  I64 num;
  CMemBlk *m;
  MemSet(bp,0,sizeof(CBlkPool));
  m=(bp(U8 *)+sizeof(CBlkPool)+MEM_PAG_SIZE-1)&~(MEM_PAG_SIZE-1);
  num=(bp(U8 *)+pags<<MEM_PAG_BITS-m(U8 *))>>MEM_PAG_BITS;
  bp->alloced_u8s=(pags-num)<<MEM_PAG_BITS; //Compensate before num added.
  BlkPoolAdd(bp,m,num);
}

//Two places for the record of a crash (Kernel/Log.HC), below 2 GB and above 4 GB. No pool gets them: a pool is cleared at
//each start, before anybody could look for a record. They follow from the firmware's list alone, so each start on the
//same computer, also of the other system, finds them at the same address. 0: there is none.
#define MEM_CRASH_RANGE	0x4000000	//Only in a usable range of 64 MB or more
I64 mem_crash_places[2]={0,0},mem_crash_ranges[2]={0,0};

U0 MemCrashLook(I64 lo,I64 hi)
{//In the largest range, a quarter from its beginning: firmware and loader mostly take memory from the ends.
//A multiple of 16 MB, as the list isn't always the same to the last page
  I64 k=0,n=hi-lo,i,at;
  if (lo>=0x100000000) k=1;
  if (n>=MEM_CRASH_RANGE && n>mem_crash_ranges[k]) {
    mem_crash_ranges[k]=n;
    at=mem_crash_places[k]=(lo+n>>2+0xFFFFFF)&~0xFFFFFF;
    //One page more or less in the list can move it by 16 MB. If the start before left a record there, it is there again
    for (i=at-0x1000000;i<=at+0x1000000;i+=0x2000000)
      if (*at(I64 *)!=LOG_CRASH_MARK && lo<=i && i+LOG_CRASH_SIZE<=hi && *i(I64 *)==LOG_CRASH_MARK)
	mem_crash_places[k]=i;
  }
}

U0 BlkPoolAddRange(CBlkPool *bp,I64 lo,I64 hi)
{//All of it is free. Without a pool: only look for the places
  I64 i,at;
  if (!bp) {
    MemCrashLook(lo,hi);
    return;
  }
  for (i=0;i<2;i++) {
    at=mem_crash_places[i];
    if (at && lo<at+LOG_CRASH_SIZE && at<hi) {
      if (lo<=at && at+LOG_CRASH_SIZE<=hi) {
	if (lo<at) BlkPoolAdd(bp,lo,(at-lo)>>MEM_PAG_BITS);
	lo=at+LOG_CRASH_SIZE;
      } else
	mem_crash_places[i]=0;	//Cut in two by the end of what is used (safe mode)
    }
  }
  if (lo<hi) BlkPoolAdd(bp,lo,(hi-lo)>>MEM_PAG_BITS);
}

U0 BlkPoolAddFree(CBlkPool *bp,CMemE820 *m20,I64 n,I64 lo,I64 hi,I64 j=0)
{//Add lo to hi of usable range n to a pool, without what another range has: a reserved one anywhere, or a
//usable one before n. Some firmware lists the same memory twice.
  I64 l,h;
  for (;m20[j].type;j++)
    if (j!=n && (j<n || m20[j].type!=1)) {
      l=m20[j].base;
      h=l+m20[j].len;
      if (l<h && l<hi && lo<h) {
	if (lo<l) BlkPoolAddFree(bp,m20,n,lo,l,j+1);
	if (h<hi) BlkPoolAddFree(bp,m20,n,h,hi,j+1);
	return;
      }
    }
  lo=(lo+MEM_PAG_SIZE-1)&~(MEM_PAG_SIZE-1);
  hi&=~(MEM_PAG_SIZE-1);
  if (lo<hi)
    BlkPoolAddRange(bp,lo,hi);
}

I64 MemMapIs(I64 lo,I64 hi)
{//What the firmware's list says of lo to hi: 1 all usable, 0 nothing of it, 2 some
  CMemE820 *m20;
  I64 l,h,at=lo,was=-1;
  Bool some=FALSE,other=FALSE;
  for (m20=MEM_E820;m20->type;m20++) {
    l=m20->base;
    h=l+m20->len;
    if (l<h && l<hi && lo<h) {//Some firmware lists ranges of no length
      if (m20->type==1)
	some=TRUE;
      else {
	if (l<=lo && hi<=h) return 0;
	other=TRUE;
      }
    }
  }
  if (!some) return 0;
  if (other) return 2;
  while (at<hi && at!=was) {//Several usable ranges side by side can cover it together
    was=at;
    for (m20=MEM_E820;m20->type;m20++) {
      l=m20->base;
      h=l+m20->len;
      if (m20->type==1 && l<=at && at<h) at=h;
    }
  }
  if (at<hi) return 2;
  return 1;
}

U0 MemMapSay()
{//For the start log: what of the firmware's list we couldn't use
  CMemE820 *m20;
  I64 n=0,end=0;
  for (m20=MEM_E820;m20->type;m20++) {
    n++;
    if (m20->type==1) end=MaxI64(end,m20->base(I64)+m20->len);
  }
  if (n>=MEM_E820_ENTRIES_NUM-1)
    "Memory: the BIOS lists %d ranges or more. We read no further, so some memory may be missing or reserved\n",n;
  if (end>mem_physical_space(I64))
    "Memory: it ends at %X, we use it up to %X. The page tables have no room for more\n",end,mem_physical_space;
}

U0 MemMapFit()
{//Only usable memory stays cached. The processor may read ahead, by itself, from any cached address, also
//from what the firmware keeps for itself, and there AMD's computers can answer with a reset. It never
//does from uncached ones, and drivers and ACPI can still read them. The first 2 MB stay as they are.
  I64 a,i,k,*pte,*t;
  CMemBlk *m;
  CMemE820 *m20=MEM_E820;
  if (!m20->type || mem_page_size!=0x200000) return;
  for (a=0x200000;a<mem_mapped_space(I64);a+=0x200000) {
    k=MemMapIs(a,a+0x200000);
    if (k!=1) {
      pte=MemPageTable(a);
      t=NULL;
      if (k==2 && (m=MemPagAlloc(0x2000>>MEM_PAG_BITS))) {//Both in one: a table of 4 KB pages
	t=(m(I64)+sizeof(CMemBlk)+0xFFF)&~0xFFF;
	for (i=0;i<512;i++) {
	  t[i]=a+i<<12+3;
	  if (MemMapIs(a+i<<12,a+(i+1)<<12)!=1) t[i]|=0x10;
	}
	*pte=t(I64)+3;
      } else	//Nothing usable, or no memory for the table: rather some of it slow than the other part cached
	*pte|=0x10;
      InvlPg(a);
    }
  }
  WBINVD
}

U0 BlkPoolsInit()
{
  I64 i,total,lo,hi,code_heap_limit,max=0x80000000;
  CMemE820 *m20=MEM_E820;

  total=BIOSTotalMem;
  //All memory below 2 GB: code has to be there, and every driver can reach it. What lies
  //above comes further down. Safe mode: 128 MB. Real PCs have holes (the HP's firmware keeps 40 KB at
  //162 MB). The loops below take the usable ranges and leave the holes.
  if (sys_boot_blk==3) max=0x8000000;
  if (m20->type) {
    total=0;		//Not the sum: with holes the last address is higher than that
    for (i=0;m20[i].type;i++)
      if (m20[i].type==1 && m20[i].base<max)
	total=MaxI64(total,MinI64(m20[i].base+m20[i].len,max));
  } else if (total>max)
    total=max;
  code_heap_limit=total;

  for (i=0;m20[i].type;i++)
    if (m20[i].type==1) {
      lo=MaxI64(m20[i].base,SYS_16MEG_AREA_LIMIT);
      hi=MinI64(m20[i].base+m20[i].len,0x80000000);
      if (lo<hi) BlkPoolAddFree(NULL,m20,i,lo,hi);
      lo=MaxI64(m20[i].base,0x100000000);
      hi=MinI64(m20[i].base+m20[i].len,mem_physical_space(I64));
      if (lo<hi) BlkPoolAddFree(NULL,m20,i,lo,hi);
    }

  mem_heap_limit=code_heap_limit-1;
  if (!m20->type)
    BlkPoolAdd(sys_code_bp,SYS_16MEG_AREA_LIMIT,
	  (code_heap_limit-SYS_16MEG_AREA_LIMIT)>>MEM_PAG_BITS);
  else
    for (i=0;m20[i].type;i++)
      if (m20[i].type==1) {//E820 usable only
	lo=m20[i].base;
	hi=m20[i].base+m20[i].len;
	if (lo<SYS_16MEG_AREA_LIMIT) lo=SYS_16MEG_AREA_LIMIT;
	if (hi>code_heap_limit) hi=code_heap_limit;
	if (lo<hi)
	  BlkPoolAddFree(sys_code_bp,m20,i,lo,hi);
      }

  //Memory from 2 GB up is a pool of its own, only for who asks for it (MAllocHigh): code, stacks and
  //what a controller reads itself have to stay below. Not in safe mode, nor without the firmware's list.
  if (sys_boot_blk!=3 && m20->type) {
    MemSet(&sys_high_pool,0,sizeof(CBlkPool));
    for (i=0;m20[i].type;i++)
      if (m20[i].type==1) {
	lo=MaxI64(m20[i].base,0x80000000);
	hi=MinI64(m20[i].base+m20[i].len,mem_physical_space(I64));
	if (lo<hi)
	  BlkPoolAddFree(&sys_high_pool,m20,i,lo,hi);
      }
    if (sys_high_pool.alloced_u8s) {
      sys_high_heap=HeapCtrlInit(,Fs,&sys_high_pool);	//Adam's, so it stays
      sys_high_bp=&sys_high_pool;
    }
  }
  LBts(&sys_run_level,RLf_FULL_HEAPS);
  MemMapFit;
}
