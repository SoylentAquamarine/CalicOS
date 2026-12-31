//pcache.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Manage pPage's participation on the dirty list.  Bits of the addRemove
//argument determines what operation to do.  The 0x01 bit means first
//remove pPage from the dirty list.  The 0x02 means add pPage back to
//the dirty list.  Doing both moves pPage to the front of the dirty list.
U0 pcacheManageDirtyList(CPgHdr *pPage, U8 addRemove)
{
  CPCache *p = pPage->pCache;

  if (addRemove & PCACHE_DIRTYLIST_REMOVE) {
    //assert( pPage->pDirtyNext || pPage==p->pDirtyTail );
    //assert( pPage->pDirtyPrev || pPage==p->pDirty );

    // Update the PCache1.pSynced variable if necessary.
    if (p->pSynced == pPage) {
      p->pSynced = pPage->pDirtyPrev;
    }

    if (pPage->pDirtyNext) {
      pPage->pDirtyNext->pDirtyPrev = pPage->pDirtyPrev;
    } else {
      //assert( pPage==p->pDirtyTail );
      p->pDirtyTail = pPage->pDirtyPrev;
    }
    if (pPage->pDirtyPrev) {
      pPage->pDirtyPrev->pDirtyNext = pPage->pDirtyNext;
    } else {
      // If there are now no dirty pages in the cache, set eCreate to 2.
      //This is an optimization that allows sqlite3PcacheFetch() to skip
      //searching for a dirty page to eject from the cache when it might
      //otherwise have to.
      //assert( pPage==p->pDirty );
      p->pDirty = pPage->pDirtyNext;
      //assert( p->bPurgeable || p->eCreate==2 );
      if (p->pDirty == 0) {
        //OPTIMIZATION-IF-TRUE
        //assert( p->bPurgeable==0 || p->eCreate==1 );
        p->eCreate = 2;
      }
    }
  }
  if (addRemove & PCACHE_DIRTYLIST_ADD) {
    pPage->pDirtyPrev = 0;
    pPage->pDirtyNext = p->pDirty;
    if (pPage->pDirtyNext) {
      //assert( pPage->pDirtyNext->pDirtyPrev==0 );
      pPage->pDirtyNext->pDirtyPrev = pPage;
    } else {
      p->pDirtyTail = pPage;
      if (p->bPurgeable) {
        //assert( p->eCreate==2 );
        p->eCreate = 1;
      }
    }
    p->pDirty = pPage;

    // If pSynced is NULL and this page has a clear NEED_SYNC flag, set
    //pSynced to point to it. Checking the NEED_SYNC flag is an
    //optimization, as if pSynced points to a page with the NEED_SYNC
    //flag set sqlite3PcacheFetchStress() searches through all newer
    //entries of the dirty-list for a page with NEED_SYNC clear anyway.
    if (!p->pSynced && 0 == (pPage->flags & PGHDR_NEED_SYNC)) {
      //OPTIMIZATION-IF-FALSE
      p->pSynced = pPage;
    }
  }
}

//Wrapper around the pluggable caches xUnpin method. If the cache is
//being used for an in-memory database, this function is a no-op.
U0 pcacheUnpin(CPgHdr *p)
{
  if (p->pCache->bPurgeable) {
    sqlite3Config.pcache2.xUnpin(p->pCache->pCache,p->pPage,0);
  }
}

//Compute the number of pages of cache requested.   p->szCache is the
//cache size requested by the "PRAGMA cache_size" statement.
I32 numberOfCachePages(CPCache *p)
{
  if (p->szCache >= 0) {
    // IMPLEMENTATION-OF: R-42059-47211 If the argument N is positive then the
    //suggested cache size is set to N.
    return p->szCache;
  } else {
    I64 n;
    // IMPLEMENTATION-OF: R-59858-46238 If the argument N is negative, then the
    //number of cache pages is adjusted to be a number of pages that would
    //use approximately abs(N*1024) bytes of memory based on the current
    //page size.
    n = -1024*p->szCache/(p->szPage + p->szExtra);
    if (n > 1000000000) {
      n = 1000000000;
    }
    return SqI32(n);
  }
}

I32 sqlite3PcacheInitialize()
{
  if (sqlite3Config.pcache2.xInit == 0) {
    // IMPLEMENTATION-OF: R-26801-64137 If the xInit() method is NULL, then the
    //built-in default page cache is used instead of the application defined
    //page cache.
    sqlite3PCacheSetDefault();
    //assert( sqlite3GlobalConfig.pcache2.xInit!=0 );
  }
  return sqlite3Config.pcache2.xInit(sqlite3Config.pcache2.pArg);
}

U0 sqlite3PcacheShutdown()
{
  if (sqlite3Config.pcache2.xShutdown) {
    // IMPLEMENTATION-OF: R-26000-56589 The xShutdown() method may be NULL.
    sqlite3Config.pcache2.xShutdown(sqlite3Config.pcache2.pArg);
  }
}

//Return the size in bytes of a PCache object.
I32 sqlite3PcacheSize()
{
  return sizeof(CPCache);
}

//Create a new PCache object. Storage space to hold the object
//has already been allocated and is passed in as the p pointer.
//The caller discovers how much space needs to be allocated by
//calling sqlite3PcacheSize().
//szExtra is some extra space allocated for each page.  The first
//8 bytes of the extra space will be zeroed as the page is allocated,
//but remaining content will be uninitialized.  Though it is opaque
//to this module, the extra space really ends up being the MemPage
//structure in the pager.
I32 sqlite3PcacheOpen(I32 szPage, I32 szExtra, I32 bPurgeable, I32 (*xStress)(U8 *p0,CPgHdr *p1),
    U8 *pStress, CPCache *p)
{
  MemSet(p,0,sizeof(CPCache));
  p->szPage = 1;
  p->szExtra = szExtra;
  //assert( szExtra>=8 );  //First 8 bytes will be zeroed
  p->bPurgeable = bPurgeable;
  p->eCreate = 2;
  p->xStress = xStress;
  p->pStress = pStress;
  p->szCache = 100;
  p->szSpill = 1;
  return sqlite3PcacheSetPageSize(p,szPage);
}

//Change the page size for PCache object. The caller must ensure that there
//are no outstanding page references when this function is called.
I32 sqlite3PcacheSetPageSize(CPCache *pCache, I32 szPage)
{
  //assert( pCache->nRefSum==0 && pCache->pDirty==0 );
  if (pCache->szPage) {
    Csqlite3_pcache *pNew;
    pNew = sqlite3Config.pcache2.xCreate(szPage,
        SqI32(pCache->szExtra + ((sizeof(CPgHdr) + 7) & 0xFFFFFFFFFFFFFFF8)),pCache->bPurgeable);
    if (pNew == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    sqlite3Config.pcache2.xCachesize(pNew,numberOfCachePages(pCache));
    if (pCache->pCache) {
      sqlite3Config.pcache2.xDestroy(pCache->pCache);
    }
    pCache->pCache = pNew;
    pCache->szPage = szPage;
  }
  return SQLITE_OK;
}

//Try to obtain a page from the cache.
//This routine returns a pointer to an sqlite3_pcache_page object if
//such an object is already in cache, or if a new one is created.
//This routine returns a NULL pointer if the object was not in cache
//and could not be created.
//The createFlags should be 0 to check for existing pages and should
//be 3 (not 1, but 3) to try to create a new page.
//If the createFlag is 0, then NULL is always returned if the page
//is not already in the cache.  If createFlag is 1, then a new page
//is created only if that can be done without spilling dirty pages
//and without exceeding the cache size limit.
//The caller needs to invoke sqlite3PcacheFetchFinish() to properly
//initialize the sqlite3_pcache_page object and convert it into a
//PgHdr object.  The sqlite3PcacheFetch() and sqlite3PcacheFetchFinish()
//routines are split this way for performance reasons. When separated
//they can both (usually) operate without having to push values to
//the stack on entry and pop them back off on exit, which saves a
//lot of pushing and popping.
Csqlite3_pcache_page *sqlite3PcacheFetch(CPCache *pCache, U32 pgno, I32 createFlag)
{
  I64 eCreate;
  Csqlite3_pcache_page *pRes;

  //assert( pCache!=0 );
  //assert( pCache->pCache!=0 );
  //assert( createFlag==3 || createFlag==0 );
  //assert( pCache->eCreate==((pCache->bPurgeable && pCache->pDirty) ? 1 : 2) );

  // eCreate defines what to do if the page does not exist.
  //   0     Do not allocate a new page.  (createFlag==0)
  //   1     Allocate a new page if doing so is inexpensive.
  //         (createFlag==1 AND bPurgeable AND pDirty)
  //   2     Allocate a new page even it doing so is difficult.
  //         (createFlag==1 AND !(bPurgeable AND pDirty)
  eCreate = createFlag & pCache->eCreate;
  //assert( eCreate==0 || eCreate==1 || eCreate==2 );
  //assert( createFlag==0 || pCache->eCreate==eCreate );
  //assert( createFlag==0 || eCreate==1+(!pCache->bPurgeable||!pCache->pDirty) );
  pRes = sqlite3Config.pcache2.xFetch(pCache->pCache,pgno,eCreate);
  return pRes;
}

//If the sqlite3PcacheFetch() routine is unable to allocate a new
//page because no clean pages are available for reuse and the cache
//size limit has been reached, then this routine can be invoked to
//try harder to allocate a page.  This routine might invoke the stress
//callback to spill dirty pages to the journal.  It will then try to
//allocate the new page and will only fail to allocate a new page on
//an OOM error.
//This routine should be invoked only after sqlite3PcacheFetch() fails.
I32 sqlite3PcacheFetchStress(CPCache *pCache, U32 pgno, Csqlite3_pcache_page **ppPage)
{
  CPgHdr *pPg;
  if (pCache->eCreate == 2) {
    return 0;
  }

  if (sqlite3PcachePagecount(pCache) > pCache->szSpill) {
    // Find a dirty page to write-out and recycle. First try to find a
    //page that does not require a journal-sync (one with PGHDR_NEED_SYNC
    //cleared), but if that is not possible settle for any other
    //unreferenced dirty page.

    //If the LRU page in the dirty list that has a clear PGHDR_NEED_SYNC
    //flag is currently referenced, then the following may leave pSynced
    //set incorrectly (pointing to other than the LRU page with NEED_SYNC
    //cleared). This is Ok, as pSynced is just an optimization.
    for (pPg = pCache->pSynced; pPg && (pPg->nRef ||
        (pPg->flags & PGHDR_NEED_SYNC)); pPg = pPg->pDirtyPrev) {
    }
    pCache->pSynced = pPg;
    if (!pPg) {
      for (pPg = pCache->pDirtyTail; pPg && pPg->nRef; pPg = pPg->pDirtyPrev) {
      }
    }
    if (pPg) {
      I64 rc;

      rc = pCache->xStress(pCache->pStress,pPg);
      if (rc != SQLITE_OK && rc != SQLITE_BUSY) {
        return rc;
      }
    }
  }
  *ppPage = sqlite3Config.pcache2.xFetch(pCache->pCache,pgno,2);
  if (*ppPage == 0) {
    return SQLITE_NOMEM_BKPT;
  }
  return SQLITE_OK;
}

//This is a helper routine for sqlite3PcacheFetchFinish()
//In the uncommon case where the page being fetched has not been
//initialized, this routine is invoked to do the initialization.
//This routine is broken out into a separate function since it
//requires extra stack manipulation that can be avoided in the common
//case.
CPgHdr *pcacheFetchFinishWithInit(CPCache *pCache, U32 pgno, Csqlite3_pcache_page *pPage)
{
  CPgHdr *pPgHdr;
  //assert( pPage!=0 );
  pPgHdr = pPage->pExtra(CPgHdr *);
  //assert( pPgHdr->pPage==0 );
  MemSet(&pPgHdr->pDirty,0,sizeof(CPgHdr) - offset(CPgHdr.pDirty));
  pPgHdr->pPage = pPage;
  pPgHdr->pData = pPage->pBuf;
  pPgHdr->pExtra = (&pPgHdr[1])(U8 *);
  MemSet(pPgHdr->pExtra,0,8);
  //assert( EIGHT_BYTE_ALIGNMENT( pPgHdr->pExtra ) );
  pPgHdr->pCache = pCache;
  pPgHdr->pgno = pgno;
  pPgHdr->flags = PGHDR_CLEAN;
  return sqlite3PcacheFetchFinish(pCache,pgno,pPage);
}

//This routine converts the sqlite3_pcache_page object returned by
//sqlite3PcacheFetch() into an initialized PgHdr object.  This routine
//must be called after sqlite3PcacheFetch() in order to get a usable
//result.
CPgHdr *sqlite3PcacheFetchFinish(CPCache *pCache, U32 pgno, Csqlite3_pcache_page *pPage)
{
  CPgHdr *pPgHdr;

  //assert( pPage!=0 );
  pPgHdr = pPage->pExtra(CPgHdr *);

  if (!pPgHdr->pPage) {
    return pcacheFetchFinishWithInit(pCache,pgno,pPage);
  }
  pCache->nRefSum++;
  pPgHdr->nRef++;
  //assert( sqlite3PcachePageSanity(pPgHdr) );
  return pPgHdr;
}

//Decrement the reference count on a page. If the page is clean and the
//reference count drops to 0, then it is made eligible for recycling.
U0 sqlite3PcacheRelease(CPgHdr *p)
{
  //assert( p->nRef>0 );
  p->pCache->nRefSum--;
  if (--p->nRef == 0) {
    if (p->flags & PGHDR_CLEAN) {
      pcacheUnpin(p);
    } else {
      pcacheManageDirtyList(p,PCACHE_DIRTYLIST_FRONT);
      //assert( sqlite3PcachePageSanity(p) );
    }
  }
}

//Increase the reference count of a supplied page by 1.
U0 sqlite3PcacheRef(CPgHdr *p)
{
  //assert(p->nRef>0);
  //assert( sqlite3PcachePageSanity(p) );
  p->nRef++;
  p->pCache->nRefSum++;
}

//Drop a page from the cache. There must be exactly one reference to the
//page. This function deletes that reference, so after it returns the
//page pointed to by p is invalid.
U0 sqlite3PcacheDrop(CPgHdr *p)
{
  //assert( p->nRef==1 );
  //assert( sqlite3PcachePageSanity(p) );
  if (p->flags & PGHDR_DIRTY) {
    pcacheManageDirtyList(p,PCACHE_DIRTYLIST_REMOVE);
  }
  p->pCache->nRefSum--;
  sqlite3Config.pcache2.xUnpin(p->pCache->pCache,p->pPage,1);
}

//Make sure the page is marked as dirty. If it isn't dirty already,
//make it so.
U0 sqlite3PcacheMakeDirty(CPgHdr *p)
{
  //assert( p->nRef>0 );
  //assert( sqlite3PcachePageSanity(p) );
  if (p->flags & (PGHDR_CLEAN | PGHDR_DONT_WRITE)) {
    //OPTIMIZATION-IF-FALSE
    p->flags &= -17;
    if (p->flags & PGHDR_CLEAN) {
      p->flags ^= PGHDR_DIRTY | PGHDR_CLEAN;
      //assert( (p->flags & (PGHDR_DIRTY|PGHDR_CLEAN))==PGHDR_DIRTY );
      pcacheManageDirtyList(p,PCACHE_DIRTYLIST_ADD);
      //assert( sqlite3PcachePageSanity(p) );
    }
    //assert( sqlite3PcachePageSanity(p) );
  }
}

//Make sure the page is marked as clean. If it isn't clean already,
//make it so.
U0 sqlite3PcacheMakeClean(CPgHdr *p)
{
  //assert( sqlite3PcachePageSanity(p) );
  //assert( (p->flags & PGHDR_DIRTY)!=0 );
  //assert( (p->flags & PGHDR_CLEAN)==0 );
  pcacheManageDirtyList(p,PCACHE_DIRTYLIST_REMOVE);
  p->flags &= ~(PGHDR_DIRTY | PGHDR_NEED_SYNC | PGHDR_WRITEABLE);
  p->flags |= PGHDR_CLEAN;
  //assert( sqlite3PcachePageSanity(p) );
  if (p->nRef == 0) {
    pcacheUnpin(p);
  }
}

//Make every page in the cache clean.
U0 sqlite3PcacheCleanAll(CPCache *pCache)
{
  CPgHdr *p;
  while ((p = pCache->pDirty) != 0) {
    sqlite3PcacheMakeClean(p);
  }
}

//Clear the PGHDR_NEED_SYNC and PGHDR_WRITEABLE flag from all dirty pages.
U0 sqlite3PcacheClearWritable(CPCache *pCache)
{
  CPgHdr *p;
  for (p = pCache->pDirty; p; p = p->pDirtyNext) {
    p->flags &= ~(PGHDR_NEED_SYNC | PGHDR_WRITEABLE);
  }
  pCache->pSynced = pCache->pDirtyTail;
}

//Clear the PGHDR_NEED_SYNC flag from all dirty pages.
U0 sqlite3PcacheClearSyncFlags(CPCache *pCache)
{
  CPgHdr *p;
  for (p = pCache->pDirty; p; p = p->pDirtyNext) {
    p->flags &= -9;
  }
  pCache->pSynced = pCache->pDirtyTail;
}

//Change the page number of page p to newPgno.
U0 sqlite3PcacheMove(CPgHdr *p, U32 newPgno)
{
  CPCache *pCache = p->pCache;
  Csqlite3_pcache_page *pOther;
  //assert( p->nRef>0 );
  //assert( newPgno>0 );
  //assert( sqlite3PcachePageSanity(p) );
  pOther = sqlite3Config.pcache2.xFetch(pCache->pCache,newPgno,0);
  if (pOther) {
    CPgHdr *pXPage = pOther->pExtra(CPgHdr *);
    //assert( pXPage->nRef==0 );
    pXPage->nRef++;
    pCache->nRefSum++;
    sqlite3PcacheDrop(pXPage);
  }
  sqlite3Config.pcache2.xRekey(pCache->pCache,p->pPage,p->pgno,newPgno);
  p->pgno = newPgno;
  if ((p->flags & PGHDR_DIRTY) && (p->flags & PGHDR_NEED_SYNC)) {
    pcacheManageDirtyList(p,PCACHE_DIRTYLIST_FRONT);
    //assert( sqlite3PcachePageSanity(p) );
  }
}

//Drop every cache entry whose page number is greater than "pgno". The
//caller must ensure that there are no outstanding references to any pages
//other than page 1 with a page number greater than pgno.
//If there is a reference to page 1 and the pgno parameter passed to this
//function is 0, then the data area associated with page 1 is zeroed, but
//the page object is not dropped.
U0 sqlite3PcacheTruncate(CPCache *pCache, U32 pgno)
{
  if (pCache->pCache) {
    CPgHdr *p;
    CPgHdr *pNext;
    for (p = pCache->pDirty; p; p = pNext) {
      pNext = p->pDirtyNext;
      // This routine never gets call with a positive pgno except right
      //after sqlite3PcacheCleanAll().  So if there are dirty pages,
      //it must be that pgno==0.
      //assert( p->pgno>0 );
      if (p->pgno > pgno) {
        //assert( p->flags&PGHDR_DIRTY );
        sqlite3PcacheMakeClean(p);
      }
    }
    if (pgno == 0 && pCache->nRefSum) {
      Csqlite3_pcache_page *pPage1;
      pPage1 = sqlite3Config.pcache2.xFetch(pCache->pCache,1,0);
      if (pPage1) {
        // Page 1 is always available in cache, because
        //pCache->nRefSum>0
        MemSet(pPage1->pBuf,0,pCache->szPage);
        pgno = 1;
      }
    }
    sqlite3Config.pcache2.xTruncate(pCache->pCache,(pgno + 1) & 0xFFFFFFFF);
  }
}

//Close a cache.
U0 sqlite3PcacheClose(CPCache *pCache)
{
  //assert( pCache->pCache!=0 );
  sqlite3Config.pcache2.xDestroy(pCache->pCache);
}

//Discard the contents of the cache.
U0 sqlite3PcacheClear(CPCache *pCache)
{
  sqlite3PcacheTruncate(pCache,0);
}

//Merge two lists of pages connected by pDirty and in pgno order.
//Do not bother fixing the pDirtyPrev pointers.
CPgHdr *pcacheMergeDirtyList(CPgHdr *pA, CPgHdr *pB)
{
  CPgHdr result;
  CPgHdr *pTail;
  pTail = &result;
  //assert( pA!=0 && pB!=0 );
  for (; TRUE; ) {
    if (pA->pgno < pB->pgno) {
      pTail->pDirty = pA;
      pTail = pA;
      pA = pA->pDirty;
      if (pA == 0) {
        pTail->pDirty = pB;
        break;
      }
    } else {
      pTail->pDirty = pB;
      pTail = pB;
      pB = pB->pDirty;
      if (pB == 0) {
        pTail->pDirty = pA;
        break;
      }
    }
  }
  return result.pDirty;
}

//Sort the list of pages in ascending order by pgno.  Pages are
//connected by pDirty pointers.  The pDirtyPrev pointers are
//corrupted by this sort.
//Since there cannot be more than 2^31 distinct pages in a database,
//there cannot be more than 31 buckets required by the merge sorter.
//One extra bucket is added to catch overflow in case something
//ever changes to make the previous sentence incorrect.
CPgHdr *pcacheSortDirtyList(CPgHdr *pIn)
{
  CPgHdr *a[32];
  CPgHdr *p;
  I64 i;
  MemSet(a,0,32*sizeof(U8 *));
  while (pIn) {
    p = pIn;
    pIn = p->pDirty;
    p->pDirty = 0;
    for (i = 0; i < 32 - 1; i++) {
      if (a[i] == 0) {
        a[i] = p;
        break;
      } else {
        p = pcacheMergeDirtyList(a[i],p);
        a[i] = 0;
      }
    }
    if (i == 32 - 1) {
      // To get here, there need to be 2^(N_SORT_BUCKET) elements in
      //the input list.  But that is impossible.
      a[i] = pcacheMergeDirtyList(a[i],p);
    }
  }
  p = a[0];
  for (i = 1; i < N_SORT_BUCKET; i++) {
    if (a[i] == 0) {
      continue;
    }
    if (p) {
      p = pcacheMergeDirtyList(p,a[i]);
    } else {
      p = a[i];
    }
  }
  return p;
}

//Return a list of all dirty pages in the cache, sorted by page number.
CPgHdr *sqlite3PcacheDirtyList(CPCache *pCache)
{
  CPgHdr *p;
  for (p = pCache->pDirty; p; p = p->pDirtyNext) {
    p->pDirty = p->pDirtyNext;
  }
  return pcacheSortDirtyList(pCache->pDirty);
}

//Return the total number of references to all pages held by the cache.
//This is not the total number of pages referenced, but the sum of the
//reference count for all pages.
I64 sqlite3PcacheRefCount(CPCache *pCache)
{
  return pCache->nRefSum;
}

//Return the number of references to the page supplied as an argument.
I64 sqlite3PcachePageRefcount(CPgHdr *p)
{
  return p->nRef;
}

//Return the total number of pages in the cache.
I32 sqlite3PcachePagecount(CPCache *pCache)
{
  //assert( pCache->pCache!=0 );
  return sqlite3Config.pcache2.xPagecount(pCache->pCache);
}

//Set the suggested cache-size value.
U0 sqlite3PcacheSetCachesize(CPCache *pCache, I32 mxPage)
{
  //assert( pCache->pCache!=0 );
  pCache->szCache = mxPage;
  sqlite3Config.pcache2.xCachesize(pCache->pCache,numberOfCachePages(pCache));
}

//Set the suggested cache-spill value.  Make no changes if if the
//argument is zero.  Return the effective cache-spill size, which will
//be the larger of the szSpill and szCache.
I32 sqlite3PcacheSetSpillsize(CPCache *p, I32 mxPage)
{
  I64 res;
  //assert( p->pCache!=0 );
  if (mxPage) {
    if (mxPage < 0) {
      mxPage = SqI32(-1024*mxPage/(p->szPage + p->szExtra));
    }
    p->szSpill = mxPage;
  }
  res = numberOfCachePages(p);
  if (res < p->szSpill) {
    res = p->szSpill;
  }
  return res;
}

//Free up as much memory as possible from the page cache.
U0 sqlite3PcacheShrink(CPCache *pCache)
{
  //assert( pCache->pCache!=0 );
  sqlite3Config.pcache2.xShrink(pCache->pCache);
}

//Return the size of the header added by this middleware layer
//in the page-cache hierarchy.
I32 sqlite3HeaderSizePcache()
{
  return SqI32((sizeof(CPgHdr) + 7) & 0xFFFFFFFFFFFFFFF8);
}

//Return the number of dirty pages currently in the cache, as a percentage
//of the configured cache size.
I32 sqlite3PCachePercentDirty(CPCache *pCache)
{
  CPgHdr *pDirty;
  I64 nDirty = 0;
  I64 nCache = numberOfCachePages(pCache);
  for (pDirty = pCache->pDirty; pDirty; pDirty = pDirty->pDirtyNext) {
    nDirty++;
  }
  if (nCache) {
    return SqI32(nDirty*100/nCache);
  }
  return 0;
}

//Return true if there are one or more dirty pages in the cache. Else false.
I32 sqlite3PCacheIsDirty(CPCache *pCache)
{
  return pCache->pDirty != 0;
}
;;
