U8 *MAllocHigh(I64 size)
{//Alloc in Adam's heap, above 2 GB if there is room. For large data that only programs and the
//processor touch: no code, no stack, and nothing a controller reads or writes itself.
  U8 *res=NULL;
  if (sys_high_heap)
    try
      res=MAlloc(size,sys_high_heap);
    catch
      Fs->catch_except=TRUE;
  if (!res)
    res=AMAlloc(size);
  return res;
}

I64 DskCacheDft(I64 size_in_U8s)
{//Size at start-up: memory above 2 GB lies idle otherwise, so a quarter of it, 256 MB at most.
  if (size_in_U8s && sys_high_bp)
    size_in_U8s=MaxI64(size_in_U8s,MinI64(sys_high_bp->alloced_u8s/4,0x10000000));
  return size_in_U8s;
}

//SEMA_DSK_CACHE is held with interrupts off, and only for a few blocks at a time. A timer tick in there
//could end the task (Ctrl-Alt-X) or throw Break in it, and no disk with a cache could be used again.
#define DSK_CACHE_GROUP	16	//Blocks copied at a time
#define DSK_CACHE_LOOK	64	//Blocks only looked at

U0 DskCacheInit(I64 size_in_U8s)
{
  CCacheBlk *tmpc,*ctrl=NULL,*base=NULL,**table=NULL,*old_ctrl,*old_base,**old_table;
  I64 i,cnt=0;

//Allocation can throw. Leave the old cache live and the semaphore free.
  if (size_in_U8s>=0x2000)
    try {
      ctrl=ACAlloc(offset(CCacheBlk.body));
      base=MAllocHigh(size_in_U8s);	//Drivers copy: none gives a controller this address
      table=AMAlloc(DSK_CACHE_HASH_SIZE*sizeof(U8 *)*2);
    } catch {
      Free(base);
      Free(ctrl);
    }
  if (base) {	//All of it is made before anybody sees it
    QueInit(ctrl);

    cnt=MSize(base)/sizeof(CCacheBlk);
    for (i=0;i<cnt;i++) {
      tmpc=base+i;
      QueIns(tmpc,ctrl->last_lru);
      tmpc->next_hash=tmpc->last_hash=tmpc;
      tmpc->dv=NULL;
      tmpc->blk=0;
    }

    for (i=0;i<DSK_CACHE_HASH_SIZE;i++) {
      tmpc=table(U8 *)+i*sizeof(U8 *)*2
	    -offset(CCacheBlk.next_hash);
      tmpc->next_hash=tmpc->last_hash=tmpc;
    }
  }
  PUSHFD
  CLI
  while (LBts(&sys_semas[SEMA_DSK_CACHE],0))
    Yield;
  old_ctrl=blkdev.cache_ctrl;
  old_base=blkdev.cache_base;
  old_table=blkdev.cache_hash_table;
  blkdev.cache_ctrl=ctrl;
  blkdev.cache_base=base;
  blkdev.cache_hash_table=table;
  blkdev.cache_size=cnt*BLK_SIZE;
  LBtr(&sys_semas[SEMA_DSK_CACHE],0);
  POPFD
  Free(old_ctrl);
  Free(old_base);
  Free(old_table);
}

I64 DskCacheHash(I64 blk)
{
  I64 i=blk & (DSK_CACHE_HASH_SIZE-1);
  return blkdev.cache_hash_table(U8 *)+i<<4-offset(CCacheBlk.next_hash);
}

U0 DskCacheQueRem(CCacheBlk *tmpc)
{
  QueRem(tmpc);
  tmpc->next_hash->last_hash=tmpc->last_hash;
  tmpc->last_hash->next_hash=tmpc->next_hash;
}

U0 DskCacheQueIns(CCacheBlk *tmpc)
{
  CCacheBlk *tmp_n,*tmp_l;
  QueIns(tmpc,blkdev.cache_ctrl->last_lru);
  tmp_l=DskCacheHash(tmpc->blk);
  tmp_n=tmp_l->next_hash;
  tmpc->last_hash=tmp_l;
  tmpc->next_hash=tmp_n;
  tmp_l->next_hash=tmp_n->last_hash=tmpc;
}

CCacheBlk *DskCacheFind(CDrv *dv,I64 blk)
{
  CCacheBlk *tmpc,*tmpc1=DskCacheHash(blk);
  tmpc=tmpc1->next_hash;
  while (tmpc!=tmpc1) {
    if (tmpc->dv==dv && tmpc->blk==blk)
      return tmpc;
    tmpc=tmpc->next_hash;
  }
  return NULL;
}

U0 DskCacheAdd(CDrv *dv,U8 *buf, I64 blk, I64 cnt)
{
  CCacheBlk *tmpc;
  I64 n;
  while (cnt>0) {
    n=MinI64(cnt,DSK_CACHE_GROUP);
    cnt-=n;
    PUSHFD
    CLI
    while (LBts(&sys_semas[SEMA_DSK_CACHE],0))
      Yield;
    if (!blkdev.cache_base) cnt=n=0;	//Asked each time: DskCacheInit can change it in between
    while (n-->0) {
      if (!(tmpc=DskCacheFind(dv,blk)))
	tmpc=blkdev.cache_ctrl->next_lru;
      DskCacheQueRem(tmpc);
      MemCpy(&tmpc->body,buf,BLK_SIZE);
      tmpc->dv=dv;
      tmpc->blk=blk;
      DskCacheQueIns(tmpc);
      blk++;
      buf+=BLK_SIZE;
    }
    LBtr(&sys_semas[SEMA_DSK_CACHE],0);
    POPFD
  }
}

U0 DskCacheInvalidate2(CDrv *dv)
{
//In the order of memory, not of use: that one can change between two groups
  CCacheBlk *tmpc,*base=blkdev.cache_base;
  I64 i=0,n,cnt=1;
  while (base && i<cnt) {
    PUSHFD
    CLI
    while (LBts(&sys_semas[SEMA_DSK_CACHE],0))
      Yield;
    cnt=blkdev.cache_size>>BLK_SIZE_BITS;
    if (blkdev.cache_base!=base) cnt=0;	//A new one: nothing of this drive is in it
    for (n=0;n<DSK_CACHE_LOOK && i<cnt;n++,i++) {
      tmpc=base+i;
      if (tmpc->dv==dv) {
	DskCacheQueRem(tmpc);
	tmpc->dv=NULL;
	tmpc->blk=0;
	tmpc->next_hash=tmpc->last_hash=tmpc;
	QueIns(tmpc,blkdev.cache_ctrl->last_lru);
      }
    }
    LBtr(&sys_semas[SEMA_DSK_CACHE],0);
    POPFD
  }
}

U0 DskCacheForget(CDrv *dv,I64 blk,I64 cnt)
{//A write failed: some of these blocks may be new on the disk and some old. Ask it next time.
  CCacheBlk *tmpc;
  I64 n;
  if (cnt>blkdev.cache_size>>BLK_SIZE_BITS) {
    DskCacheInvalidate2(dv);
    cnt=0;
  }
  while (cnt>0) {
    n=MinI64(cnt,DSK_CACHE_LOOK);
    cnt-=n;
    PUSHFD
    CLI
    while (LBts(&sys_semas[SEMA_DSK_CACHE],0))
      Yield;
    if (!blkdev.cache_base) cnt=n=0;
    while (n-->0) {
      if (tmpc=DskCacheFind(dv,blk)) {
	DskCacheQueRem(tmpc);
	tmpc->dv=NULL;
	tmpc->blk=0;
	tmpc->next_hash=tmpc->last_hash=tmpc;
	QueIns(tmpc,blkdev.cache_ctrl);	//First to be used again
      }
      blk++;
    }
    LBtr(&sys_semas[SEMA_DSK_CACHE],0);
    POPFD
  }
}

U0 RCache(CDrv *dv,U8 **_buf, I64 *_blk, I64 *_cnt)
{
  CCacheBlk *tmpc;
  I64 n,step=0;	//0: the leading blks, 1: the trailing ones, 2: done
  while (step<2 && *_cnt>0) {
    n=DSK_CACHE_GROUP;
    PUSHFD
    CLI
    while (LBts(&sys_semas[SEMA_DSK_CACHE],0))
      Yield;
    if (!blkdev.cache_base) step=2;
//fetch leading blks from cache
    while (!step && *_cnt>0 && n-->0) {
      if (tmpc=DskCacheFind(dv,*_blk)) {
	MemCpy(*_buf,&tmpc->body,BLK_SIZE);
	*_cnt-=1;
	*_buf+=BLK_SIZE;
	*_blk+=1;
      } else
	step=1;
    }
//fetch trailing blks from cache
    while (step==1 && *_cnt>0 && n-->0) {
      if (tmpc=DskCacheFind(dv,*_blk+*_cnt-1)) {
	MemCpy(*_buf+(*_cnt-1)<<BLK_SIZE_BITS,&tmpc->body,BLK_SIZE);
	*_cnt-=1;
      } else
	step=2;
    }
    LBtr(&sys_semas[SEMA_DSK_CACHE],0);
    POPFD
  }
}
