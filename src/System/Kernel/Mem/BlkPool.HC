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

U0 BlkPoolAddFree(CMemE820 *m20,I64 n,I64 lo,I64 hi,I64 j=0)
{//Add lo to hi of usable range n, without what another range has: a reserved one anywhere, or a
//usable one before n. Some firmware lists the same memory twice.
  I64 l,h;
  for (;m20[j].type;j++)
    if (j!=n && (j<n || m20[j].type!=1)) {
      l=m20[j].base;
      h=l+m20[j].len;
      if (l<hi && lo<h) {
	if (lo<l) BlkPoolAddFree(m20,n,lo,l,j+1);
	if (h<hi) BlkPoolAddFree(m20,n,h,hi,j+1);
	return;
      }
    }
  lo=(lo+MEM_PAG_SIZE-1)&~(MEM_PAG_SIZE-1);
  hi&=~(MEM_PAG_SIZE-1);
  if (lo<hi)
    BlkPoolAdd(sys_code_bp,lo,(hi-lo)>>MEM_PAG_BITS);
}

U0 BlkPoolsInit()
{
  I64 i,total,lo,hi,code_heap_limit,max=0x80000000;
  CMemE820 *m20=MEM_E820;
  Bool first=TRUE;

  total=BIOSTotalMem;
  //All memory below 2 GB: code has to be there, and every driver can reach it. Memory above
  //isn't used yet: older controllers take 32-bit addresses, so each driver has to say what it
  //needs first. Safe mode: 128 MB. Real PCs have holes (the HP's firmware keeps 40 KB at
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
	  BlkPoolAddFree(m20,i,lo,hi);
      }

  if (code_heap_limit<total) {
    while (m20->type) {
      if (m20->type==1) {
	lo=m20->base;
	hi=m20->base+m20->len;
	if (lo<code_heap_limit) {
	  if (hi>code_heap_limit)
	    lo=code_heap_limit;
	  else
	    hi=lo; //cancel
	}
	if (code_heap_limit<=lo<hi) {
	  if (first) {
	    BlkPoolInit(lo,(hi-lo)>>MEM_PAG_BITS);
	    sys_data_bp=lo;
	    Fs->data_heap=HeapCtrlInit(,Fs,sys_data_bp);
	    first=FALSE;
	  } else
	    BlkPoolAdd(sys_data_bp,lo,(hi-lo)>>MEM_PAG_BITS);
	}
      }
      m20++;
    }
  }
  LBts(&sys_run_level,RLf_FULL_HEAPS);
}
