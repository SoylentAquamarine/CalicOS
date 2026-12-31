U0 SysBadFree(I64 *ptr)
{
  Panic("Bad Free:",ptr);
}

U0 SysBadMAlloc(I64 *ptr)
{
  Panic("Bad MAlloc:",ptr);
}

CMemBlk *MemBlkMerge(CMemBlk *a,CMemBlk *b)
{//Two lists sorted by address become one
  CMemBlk *res=NULL,**tail=&res;
  while (a && b) {
    if (a(I64)<b(I64)) {
      *tail=a;
      tail=&a->next;
      a=a->next;
    } else {
      *tail=b;
      tail=&b->next;
      b=b->next;
    }
  }
  if (a) *tail=a;
  else *tail=b;
  return res;
}

I64 mem_frees[2]={1,1},mem_joins[2]={0,0};	//Below 2 GB and above: blocks given back, and how many at the last join

U0 MemPagJoin(CBlkPool *bp)
{//Free blocks that lie side by side become one. Freed blocks keep their size otherwise, and after a
//day of small ones gigabytes could be free with no room for a large one. The pool must be locked.
  CMemBlk *bins[40],*lst,*m,*next;
  I64 i,j;
  for (i=0;i<40;i++) bins[i]=NULL;
  for (j=-1;j<MEM_FREE_PAG_HASH_SIZE+64-MEM_PAG_BITS;j++) {
    if (j<0) {
      lst=bp->mem_free_lst;
      bp->mem_free_lst=NULL;
    } else if (j<MEM_FREE_PAG_HASH_SIZE) {
      lst=bp->free_pag_hash[j];
      bp->free_pag_hash[j]=NULL;
    } else {
      lst=bp->free_pag_hash2[j-MEM_FREE_PAG_HASH_SIZE];
      bp->free_pag_hash2[j-MEM_FREE_PAG_HASH_SIZE]=NULL;
    }
    while (lst) {
      m=lst;
      lst=m->next;
      m->next=NULL;
      for (i=0;bins[i];i++) {//Bin i: a sorted list of 2^i blocks
	m=MemBlkMerge(bins[i],m);
	bins[i]=NULL;
      }
      bins[i]=m;
    }
  }
  m=NULL;
  for (i=0;i<40;i++)
    m=MemBlkMerge(bins[i],m);
  while (m) {
    next=m->next;
    while (next && m(U8 *)+m->pags<<MEM_PAG_BITS==next(U8 *)) {
      m->pags+=next->pags;
      next=next->next;
    }
    if (m->pags<MEM_FREE_PAG_HASH_SIZE) {
      m->next=bp->free_pag_hash[m->pags];
      bp->free_pag_hash[m->pags]=m;
    } else {
      m->next=bp->mem_free_lst;
      bp->mem_free_lst=m;
    }
    m=next;
  }
}

U8 *MemPagAlloc(I64 pags,CBlkPool *bp=NULL,I64 keep=0)
{/*Alloc pags from BlkPool. Don't link to task.
(Linking to a task means they will be freed when the task dies.)
It might give you more than you asked for.
keep: this many bytes must stay free in the pool, or there is nothing.

Return: NULL if out of memory.
*/
  CMemBlk *res=NULL,*m;
  I64 i,i0,j,room,hi=0;
  Bool joined=FALSE;
  if (!bp) bp=sys_code_bp;
  if (bp==sys_high_bp) hi=1;
  if (pags<0 || pags>bp->alloced_u8s>>MEM_PAG_BITS) return NULL;
  PUSHFD
  CLI
  while (LBts(&bp->locked_flags,BPlf_LOCKED))
    PAUSE
  room=(bp->alloced_u8s-bp->used_u8s-keep)>>MEM_PAG_BITS;	//With the lock: another CPU takes some too
  if (pags<MEM_FREE_PAG_HASH_SIZE) {
    if (keep && pags>room) goto at_none;
    if (res=bp->free_pag_hash[pags]) {
      bp->free_pag_hash[pags]=res->next;
      goto at_done;
    }
    i=Bsr(MEM_FREE_PAG_HASH_SIZE-MEM_EXTRA_HASH2_PAGS)-1; //The first with blocks in it, after ++i
  } else {
//We'll now round-up to a power of two.
    //There is some overhead on allocations and
    //we wouldn't want to round to the next
    //power of two if a power of two was requested.
    //So we use a little more than a power of two.
    pags-=MEM_EXTRA_HASH2_PAGS;
    i=Bsr(pags)+1;
    pags=1<<i+MEM_EXTRA_HASH2_PAGS;
    if (keep && pags>room) goto at_none;	//What is really taken, after rounding up
    if ((res=bp->free_pag_hash2[i]) && (!keep || res->pags<=room)) {
      bp->free_pag_hash2[i]=res->next;
      goto at_done;
    }
  }
  i0=i;
at_again:
  m=&bp->mem_free_lst;
  while (TRUE) {
    if (!(res=m->next)) {
      //A large one: join first. Out of a freed 32 MB block comes one of 16 MB, and what is left
      //of it is a little too small for the next.
      if (pags>=MEM_FREE_PAG_HASH_SIZE && !joined && mem_joins[hi]!=mem_frees[hi] &&
	    bp->alloced_u8s-bp->used_u8s>=pags<<MEM_PAG_BITS) goto at_join;
//We're probably out of luck, but lets search for a
      //freed larger size block. It goes back to the list, and the loop above takes
      //what is needed off its end. The whole block for a small request once left the
      //system without any memory while 48 MB were free.
      do {
	if (res=bp->free_pag_hash2[++i]) {
	  bp->free_pag_hash2[i]=res->next;
	  res->next=NULL;
	  m->next=res;
	  break;
	}
      } while (i<64-MEM_PAG_BITS-1);
      if (res) goto at_again;
//Last, freed small blocks of other sizes. 12 MB could be free in them and a small request
      //still got nothing.
      for (j=pags+1;j<MEM_FREE_PAG_HASH_SIZE;j++)
	if (res=bp->free_pag_hash[j]) {
	  bp->free_pag_hash[j]=res->next;
	  //The rest is a small block again, not one more to pass in the list above
	  i=j-pags;
	  res->pags=i;
	  res->next=bp->free_pag_hash[i];
	  bp->free_pag_hash[i]=res;
	  res(U8 *)+=i<<MEM_PAG_BITS;
	  res->pags=pags;
	  goto at_done;
	}
at_join:
      //Not again until something was given back: it sorts all free blocks, with interrupts off
      if (!joined && mem_joins[hi]!=mem_frees[hi] && bp->alloced_u8s-bp->used_u8s>=pags<<MEM_PAG_BITS) {
	joined=TRUE;
	mem_joins[hi]=mem_frees[hi];
	MemPagJoin(bp);
	if (pags<MEM_FREE_PAG_HASH_SIZE && (res=bp->free_pag_hash[pags])) {//Just the right size
	  bp->free_pag_hash[pags]=res->next;
	  goto at_done;
	}
	i=i0;
	goto at_again;
      }
at_none:
      pags=0;
      res=NULL; //Out of memory
      goto at_done2;
    }
    if (res->pags<pags)
      m=res;
    else {
      if (res->pags==pags) {
	m->next=res->next;
	goto at_done;
      } else {
	res->pags-=pags;
	res(U8 *)+=res->pags<<MEM_PAG_BITS;
	res->pags=pags;
	goto at_done;
      }
    }
  }
at_done:
  bp->used_u8s+=res->pags<<MEM_PAG_BITS;
at_done2:
  LBtr(&bp->locked_flags,BPlf_LOCKED);
  POPFD
  return res;
}

U0 MemPagFree(CMemBlk *m,CBlkPool *bp=NULL)
{//Return non-task pags to BlkPool.
  I64 i,pags;
  if (m) {
    if (!bp) bp=sys_code_bp;
    PUSHFD
    CLI
    while (LBts(&bp->locked_flags,BPlf_LOCKED))
      PAUSE
    pags=m->pags;
    m->mb_signature=MBS_UNUSED_SIGNATURE_VAL;
    bp->used_u8s-=pags<<MEM_PAG_BITS;
    if (bp==sys_high_bp) mem_frees[1]++;
    else mem_frees[0]++;
    if (pags<MEM_FREE_PAG_HASH_SIZE) {
      m->next=bp->free_pag_hash[pags];
      bp->free_pag_hash[pags]=m;
    } else {
//We'll now round-up to a power of two.
      //There is some overhead on allocations and
      //we wouldn't want to round to the next
      //power of two if a power of two was requested.
      //So we use a little more than a power of two.
      pags-=MEM_EXTRA_HASH2_PAGS;
      i=Bsr(pags);
      m->next=bp->free_pag_hash2[i];
      bp->free_pag_hash2[i]=m;
    }
    LBtr(&bp->locked_flags,BPlf_LOCKED);
    POPFD
  }
}

CMemBlk *MemPagTaskAlloc(I64 pags,CHeapCtrl *hc)
{/*hc must be locked.  Don't preempt this routine.
Currently, this is only called from $LK,"MAlloc",A="MN:MAlloc"$().
Return: NULL if out of memory.
*/
  CMemBlk *res;
  I64 threshold,cnt,size;
  CMemUnused *uum,**_uum,**_ptr;
//The last 1/256 is for Adam: once a program had taken every byte, the next thing the system
  //itself needed was an exception nobody caught, and everything stopped.
  cnt=0;
  if (hc->mem_task!=adam_task) cnt=hc->bp->alloced_u8s>>8;
  if (res=MemPagAlloc(pags,hc->bp,cnt)) {
    QueIns(res,hc->last_mem_blk);
    res->mb_signature=MBS_USED_SIGNATURE_VAL;
    hc->alloced_u8s+=res->pags<<MEM_PAG_BITS;

    //Tidy-up free lst (Move into heap hash)
    //because if free lst gets long, delay causes crash.
    threshold=MEM_HEAP_HASH_SIZE>>4;
#assert MEM_HEAP_HASH_SIZE>>4>=sizeof(U8 *)
    do {
      cnt=0;
      _uum=&hc->malloc_free_lst;
      while (uum=*_uum) {
#assert !offset(CMemUnused.next)
	size=uum->size;
	if (size<threshold) {
	  *_uum=uum->next;
	  _ptr=(&hc->heap_hash)(U8 *)+size;
	  uum->next=*_ptr;
	  *_ptr=uum;
	} else {
	  cnt++;
	  _uum=uum;
	}
      }
      threshold<<=1;
    } while (cnt>8 && threshold<=MEM_HEAP_HASH_SIZE);
  }
  return res;
}

U0 MemPagTaskFree(CMemBlk *m,CHeapCtrl *hc)
{//hc must be locked
  if (m) {
    PUSHFD
    CLI
    if (m->mb_signature!=MBS_USED_SIGNATURE_VAL)
      SysBadFree(m);
    else {
      QueRem(m);
      hc->alloced_u8s-=m->pags<<MEM_PAG_BITS;
      MemPagFree(m,hc->bp);
    }
    POPFD
  }
}
