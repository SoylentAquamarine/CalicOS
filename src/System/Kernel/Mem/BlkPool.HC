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

U0 BlkPoolAddFree(CBlkPool *bp,CMemE820 *m20,I64 n,I64 lo,I64 hi,I64 j=0)
{//Add lo to hi of usable range n to a pool, without what another range has: a reserved one anywhere, or a
//usable one before n. Some firmware lists the same memory twice.
  I64 l,h;
  for (;m20[j].type;j++)
    if (j!=n && (j<n || m20[j].type!=1)) {
      l=m20[j].base;
      h=l+m20[j].len;
      if (l<hi && lo<h) {
	if (lo<l) BlkPoolAddFree(bp,m20,n,lo,l,j+1);
	if (h<hi) BlkPoolAddFree(bp,m20,n,h,hi,j+1);
	return;
      }
    }
  lo=(lo+MEM_PAG_SIZE-1)&~(MEM_PAG_SIZE-1);
  hi&=~(MEM_PAG_SIZE-1);
  if (lo<hi)
    BlkPoolAdd(bp,lo,(hi-lo)>>MEM_PAG_BITS);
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
}
