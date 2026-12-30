//pcache1.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CPCacheGlobal pcache1_g;
Csqlite3_pcache_methods2 sqlite3PCacheSetDefault_defaultMethods;

//This function is called during initialization if a static buffer is
//supplied to use for the page-cache by passing the SQLITE_CONFIG_PAGECACHE
//verb to sqlite3_config(). Parameter pBuf points to an allocation large
//enough to contain 'n' buffers of 'sz' bytes each.
//This routine is called from sqlite3_initialize() and so it is guaranteed
//to be serialized already.  There is no need for further mutexing.
U0 sqlite3PCacheBufferSetup(U8 *pBuf, I32 sz, I32 n)
{
  if (pcache1_g.isInit) {
    CPgFreeslot *p;
    if (pBuf == 0) {
      n = 0;
      sz = n;
    }
    if (n == 0) {
      sz = 0;
    }
    sz = sz & -8;
    pcache1_g.szSlot = sz;
    pcache1_g.nFreeSlot = n;
    pcache1_g.nSlot = pcache1_g.nFreeSlot;
    if (n > 90) {
      pcache1_g.nReserve = 10;
    } else {
      pcache1_g.nReserve = n/10 + 1;
    }
    pcache1_g.pStart = pBuf;
    pcache1_g.pFree = 0;
    pcache1_g.bUnderPressure = 0;
    while (n--) {
      p = pBuf(CPgFreeslot *);
      p->pNext = pcache1_g.pFree;
      pcache1_g.pFree = p;
      pBuf = &pBuf[sz];
    }
    pcache1_g.pEnd = pBuf;
  }
}

//Try to initialize the pCache->pFree and pCache->pBulk fields.  Return
//true if pCache->pFree ends up containing one or more free pages.
I32 pcache1InitBulk(CPCache1 *pCache)
{
  I64 szBulk;
  U8 *zBulk;
  if (pcache1_g.nInitPage == 0) {
    return 0;
  }
  // Do not bother with a bulk allocation if the cache size very small
  if (pCache->nMax < 3) {
    return 0;
  }
  sqlite3BeginBenignMalloc();
  if (pcache1_g.nInitPage > 0) {
    szBulk = pCache->szAlloc*pcache1_g.nInitPage;
  } else {
    szBulk = -1024*pcache1_g.nInitPage;
  }
  if (szBulk > ((pCache->szAlloc*pCache->nMax) | 0)) {
    szBulk = pCache->szAlloc*pCache->nMax;
  }
  if (szBulk >= pCache->szAlloc) {
    zBulk = pCache->pBulk = sqlite3Malloc(szBulk);
    sqlite3EndBenignMalloc();
    if (zBulk) {
      I64 nBulk = sqlite3MallocSize(zBulk)/pCache->szAlloc;
      do {
        CPgHdr1 *pX = (&zBulk[pCache->szPage])(CPgHdr1 *);
        pX->page.pBuf = zBulk;
        pX->page.pExtra = pX(U8 *) + ((sizeof(CPgHdr1) + 7) & 0xFFFFFFFFFFFFFFF8);
        //assert( EIGHT_BYTE_ALIGNMENT( pX->page.pExtra ) );
        pX->isBulkLocal = 1;
        pX->isAnchor = 0;
        pX->pNext = pCache->pFree;
        pX->pLruPrev = 0;  //Initializing this saves a valgrind error
        pCache->pFree = pX;
        zBulk += pCache->szAlloc;
      } while (--nBulk);
    }
  }
  return pCache->pFree != 0;
}

//Malloc function used within this file to allocate space from the buffer
//configured using sqlite3_config(SQLITE_CONFIG_PAGECACHE) option. If no
//such buffer exists or there is no space left in it, this function falls
//back to sqlite3Malloc().
//Multiple threads can run this routine at the same time.  Global variables
//in pcache1 need to be protected via mutex.
U8 *pcache1Alloc(I32 nByte)
{
  U8 *p = 0;
  //assert( sqlite3_mutex_notheld(pcache1.grp.mutex) );
  if (nByte <= pcache1_g.szSlot) {
    p = pcache1_g.pFree(CPgHdr1 *);
    if (p) {
      pcache1_g.pFree = pcache1_g.pFree->pNext;
      pcache1_g.nFreeSlot--;
      pcache1_g.bUnderPressure = pcache1_g.nFreeSlot < pcache1_g.nReserve;
      //assert( pcache1.nFreeSlot>=0 );
      sqlite3StatusHighwater(SQLITE_STATUS_PAGECACHE_SIZE,nByte);
      sqlite3StatusUp(SQLITE_STATUS_PAGECACHE_USED,1);
    }
  }
  if (p == 0) {
    // Memory is not available in the SQLITE_CONFIG_PAGECACHE pool.  Get
    //it from sqlite3Malloc instead.
    p = sqlite3Malloc(nByte);
    if (p) {
      I64 sz = sqlite3MallocSize(p);
      sqlite3StatusHighwater(SQLITE_STATUS_PAGECACHE_SIZE,nByte);
      sqlite3StatusUp(SQLITE_STATUS_PAGECACHE_OVERFLOW,sz);
    }
  }
  return p;
}

//Free an allocated buffer obtained from pcache1Alloc().
U0 pcache1Free(U8 *p)
{
  if (p == 0) {
    return;
  }
  if (SqU64(SqPtrInt(p)) >= SqPtrInt(pcache1_g.pStart) &&
      SqU64(SqPtrInt(p)) < SqPtrInt(pcache1_g.pEnd)) {
    CPgFreeslot *pSlot;
    sqlite3StatusDown(SQLITE_STATUS_PAGECACHE_USED,1);
    pSlot = p(CPgFreeslot *);
    pSlot->pNext = pcache1_g.pFree;
    pcache1_g.pFree = pSlot;
    pcache1_g.nFreeSlot++;
    pcache1_g.bUnderPressure = pcache1_g.nFreeSlot < pcache1_g.nReserve;
    //assert( pcache1.nFreeSlot<=pcache1.nSlot );
  } else {
    //assert( sqlite3MemdebugHasType(p, MEMTYPE_PCACHE) );
    {
      I64 nFreed = 0;
      nFreed = sqlite3MallocSize(p);
      sqlite3StatusDown(SQLITE_STATUS_PAGECACHE_OVERFLOW,nFreed);
    }
    sqlite3_free(p);
  }
}

//Allocate a new page object initially associated with cache pCache.
CPgHdr1 *pcache1AllocPage(CPCache1 *pCache, I32 benignMalloc)
{
  CPgHdr1 *p = 0;
  U8 *pPg;

  //assert( sqlite3_mutex_held(pCache->pGroup->mutex) );
  if (pCache->pFree || (pCache->nPage == 0 && pcache1InitBulk(pCache))) {
    //assert( pCache->pFree!=0 );
    p = pCache->pFree;
    pCache->pFree = p->pNext;
    p->pNext = 0;
  } else {
    if (benignMalloc) {
      sqlite3BeginBenignMalloc();
    }
    pPg = pcache1Alloc(pCache->szAlloc);
    if (benignMalloc) {
      sqlite3EndBenignMalloc();
    }

    if (pPg == 0) {
      return 0;
    }
    p = (&pPg[pCache->szPage])(CPgHdr1 *);
    p->page.pBuf = pPg;
    p->page.pExtra = p(U8 *) + ((sizeof(CPgHdr1) + 7) & 0xFFFFFFFFFFFFFFF8);
    //assert( EIGHT_BYTE_ALIGNMENT( p->page.pExtra ) );
    p->isBulkLocal = 0;
    p->isAnchor = 0;
    p->pLruPrev = 0;  //Initializing this saves a valgrind error
  }
  (*pCache->pnPurgeable)++;
  return p;
}

//Free a page object allocated by pcache1AllocPage().
U0 pcache1FreePage(CPgHdr1 *p)
{
  CPCache1 *pCache;
  //assert( p!=0 );
  pCache = p->pCache;
  //assert( sqlite3_mutex_held(p->pCache->pGroup->mutex) );
  if (p->isBulkLocal) {
    p->pNext = pCache->pFree;
    pCache->pFree = p;
  } else {
    pcache1Free(p->page.pBuf);
  }
  (*pCache->pnPurgeable)--;
}

//Malloc function used by SQLite to obtain space from the buffer configured
//using sqlite3_config(SQLITE_CONFIG_PAGECACHE) option. If no such buffer
//exists, this function falls back to sqlite3Malloc().
U8 *sqlite3PageMalloc(I32 sz)
{
  //assert( sz<=65536+8 );  //These allocations are never very large
  return pcache1Alloc(sz);
}

//Free an allocated buffer obtained from sqlite3PageMalloc().
U0 sqlite3PageFree(U8 *p)
{
  pcache1Free(p);
}

//Return true if it desirable to avoid allocating a new page cache
//entry.
//If memory was allocated specifically to the page cache using
//SQLITE_CONFIG_PAGECACHE but that memory has all been used, then
//it is desirable to avoid allocating a new page cache entry because
//presumably SQLITE_CONFIG_PAGECACHE was suppose to be sufficient
//for all page cache needs and we should not need to spill the
//allocation onto the heap.
//Or, the heap is used for all page cache memory but the heap is
//under memory pressure, then again it is desirable to avoid
//allocating a new page cache entry in order to avoid stressing
//the heap even further.
I32 pcache1UnderMemoryPressure(CPCache1 *pCache)
{
  if (pcache1_g.nSlot && pCache->szPage + pCache->szExtra <= pcache1_g.szSlot) {
    return pcache1_g.bUnderPressure;
  } else {
    return sqlite3HeapNearlyFull();
  }
}

//This function is used to resize the hash table used by the cache passed
//as the first argument.
//The PCache mutex must be held when this function is called.
U0 pcache1ResizeHash(CPCache1 *p)
{
  CPgHdr1 **apNew;
  U64 nNew;
  U32 noreg i;

  //assert( sqlite3_mutex_held(p->pGroup->mutex) );

  nNew = 2*p->nHash;
  if (nNew < 256) {
    nNew = 256;
  }
  //assert( (nNew & (nNew-1))==0 );  //nNew is always a power of two

  if (p->nHash) {
    sqlite3BeginBenignMalloc();
  }
  apNew = sqlite3MallocZero(sizeof(U8 *)*nNew)(CPgHdr1 **);
  if (p->nHash) {
    sqlite3EndBenignMalloc();
  }
  if (apNew) {
    for (i = 0; i < p->nHash; i++) {
      CPgHdr1 *pPage;
      CPgHdr1 *pNext = p->apHash[i];
      while ((pPage = pNext) != 0) {
        I64 h = pPage->iKey & (nNew - 1);
        pNext = pPage->pNext;
        pPage->pNext = apNew[h];
        apNew[h] = pPage;
      }
    }
    sqlite3_free(p->apHash);
    p->apHash = apNew;
    p->nHash = nNew;
  }
}

//This function is used internally to remove the page pPage from the
//PGroup LRU list, if is part of it. If pPage is not part of the PGroup
//LRU list, then this function is a no-op.
//The PGroup mutex must be held when this function is called.
Csqlite3_pcache_page *pcache1PinPage(CPgHdr1 *pPage)
{
  //assert( pPage!=0 );
  //assert( PAGE_IS_UNPINNED(pPage) );
  //assert( pPage->pLruNext );
  //assert( pPage->pLruPrev );
  //assert( sqlite3_mutex_held(pPage->pCache->pGroup->mutex) );
  pPage->pLruPrev->pLruNext = pPage->pLruNext;
  pPage->pLruNext->pLruPrev = pPage->pLruPrev;
  pPage->pLruNext = 0;
  // pPage->pLruPrev = 0;
  //No need to clear pLruPrev as it is never accessed if pLruNext is 0
  //assert( pPage->isAnchor==0 );
  //assert( pPage->pCache->pGroup->lru.isAnchor==1 );
  pPage->pCache->nRecyclable--;
  return &pPage->page;
}

//Remove the page supplied as an argument from the hash table
//(PCache1.apHash structure) that it is currently stored in.
//Also free the page if freePage is true.
//The PGroup mutex must be held when this function is called.
U0 pcache1RemoveFromHash(CPgHdr1 *pPage, I32 freeFlag)
{
  I64 h;
  CPCache1 *pCache = pPage->pCache;
  CPgHdr1 **pp;

  //assert( sqlite3_mutex_held(pCache->pGroup->mutex) );
  //assert( pCache->nHash>0 && (pCache->nHash & (pCache->nHash-1))==0 );
  h = pPage->iKey & ((pCache->nHash - 1) & 0xFFFFFFFF);
  for (pp = &pCache->apHash[h]; *pp != pPage; pp = &(*pp)->pNext) {
  }
  *pp = (*pp)->pNext;

  pCache->nPage--;
  if (freeFlag) {
    pcache1FreePage(pPage);
  }
}

//If there are currently more than nMaxPage pages allocated, try
//to recycle pages to reduce the number allocated to nMaxPage.
U0 pcache1EnforceMaxPage(CPCache1 *pCache)
{
  CPGroup *pGroup = pCache->pGroup;
  CPgHdr1 *p;
  //assert( sqlite3_mutex_held(pGroup->mutex) );
  while (pGroup->nPurgeable > pGroup->nMaxPage && (p = pGroup->lru.pLruPrev)->isAnchor == 0) {
    //assert( p->pCache->pGroup==pGroup );
    //assert( PAGE_IS_UNPINNED(p) );
    pcache1PinPage(p);
    pcache1RemoveFromHash(p,1);
  }
  if (pCache->nPage == 0 && pCache->pBulk) {
    sqlite3_free(pCache->pBulk);
    pCache->pBulk = pCache->pFree = 0;
  }
}

//Discard all pages from cache pCache with a page number (key value)
//greater than or equal to iLimit. Any pinned pages that meet this
//criteria are unpinned before they are discarded.
//The PCache mutex must be held when this function is called.
U0 pcache1TruncateUnsafe(CPCache1 *pCache, U32 iLimit)
{
  // To assert pCache->nPage is correct
  I64 h;
  I64 iStop;
  //assert( sqlite3_mutex_held(pCache->pGroup->mutex) );
  //assert( pCache->iMaxKey >= iLimit );
  //assert( pCache->nHash>0 && (pCache->nHash & (pCache->nHash-1))==0 );
  if (((pCache->iMaxKey - iLimit) & 0xFFFFFFFF) < pCache->nHash) {
    // If we are just shaving the last few pages off the end of the
    //cache, then there is no point in scanning the entire hash table.
    //Only scan those hash slots that might contain pages that need to
    //be removed.
    h = iLimit & ((pCache->nHash - 1) & 0xFFFFFFFF);
    iStop = pCache->iMaxKey & ((pCache->nHash - 1) & 0xFFFFFFFF);
    // Disable the pCache->nPage validity check
  } else {
    // This is the general case where many pages are being removed.
    //It is necessary to scan the entire hash table
    h = pCache->nHash/2;
    iStop = (h - 1) & 0xFFFFFFFF;
  }
  for (; TRUE; ) {
    CPgHdr1 **pp;
    CPgHdr1 *pPage;
    //assert( h<pCache->nHash );
    pp = &pCache->apHash[h];
    while ((pPage = *pp) != 0) {
      if (pPage->iKey >= iLimit) {
        pCache->nPage--;
        *pp = pPage->pNext;
        if (pPage->pLruNext != 0) {
          pcache1PinPage(pPage);
        }
        pcache1FreePage(pPage);
      } else {
        pp = &pPage->pNext;
      }
    }
    if (h == iStop) {
      break;
    }
    h = (h + 1) & 0xFFFFFFFF & ((pCache->nHash - 1) & 0xFFFFFFFF);
  }
  //assert( nPage<0 || pCache->nPage==(unsigned)nPage );
}

//Implementation of the sqlite3_pcache.xInit method.
I32 pcache1Init(U8 *NotUsed)
{
  //assert( pcache1.isInit==0 );
  MemSet(&pcache1_g,0,sizeof(CPCacheGlobal));

  //The pcache1.separateCache variable is true if each PCache has its own
  //private PGroup (mode-1).  pcache1.separateCache is false if the single
  //PGroup in pcache1.grp is used for all page caches (mode-2).

  //  *  Always use a unified cache (mode-2) if ENABLE_MEMORY_MANAGEMENT

  //  *  Use a unified cache in single-threaded applications that have
  //     configured a start-time buffer for use as page-cache memory using
  //     sqlite3_config(SQLITE_CONFIG_PAGECACHE, pBuf, sz, N) with non-NULL
  //     pBuf argument.

  //  *  Otherwise use separate caches (mode-1)

  pcache1_g.separateCache = sqlite3Config.pPage == 0;

  if (pcache1_g.separateCache && sqlite3Config.nPage != 0 && sqlite3Config.pPage == 0) {
    pcache1_g.nInitPage = sqlite3Config.nPage;
  } else {
    pcache1_g.nInitPage = 0;
  }
  pcache1_g.grp.mxPinned = 10;
  pcache1_g.isInit = 1;
  no_warn NotUsed;
  return SQLITE_OK;
}

//Implementation of the sqlite3_pcache.xShutdown method.
//Note that the static mutex allocated in xInit does
//not need to be freed.
U0 pcache1Shutdown(U8 *NotUsed)
{
  //assert( pcache1.isInit!=0 );
  MemSet(&pcache1_g,0,sizeof(CPCacheGlobal));
  no_warn NotUsed;
}

//Implementation of the sqlite3_pcache.xCreate method.
//Allocate a new cache.
Csqlite3_pcache *pcache1Create(I32 szPage, I32 szExtra, I32 bPurgeable)
{
  CPCache1 *pCache;  //The newly created page cache
  CPGroup *pGroup;  //The group the new page cache will belong to
  I64 sz;  //Bytes of memory required to allocate the new cache

  //assert( (szPage & (szPage-1))==0 && szPage>=512 && szPage<=65536 );
  //assert( szExtra < 300 );

  sz = sizeof(CPCache1) + sizeof(CPGroup)*pcache1_g.separateCache;
  pCache = sqlite3MallocZero(sz)(CPCache1 *);
  if (pCache) {
    if (pcache1_g.separateCache) {
      pGroup = (&pCache[1])(CPGroup *);
      pGroup->mxPinned = 10;
    } else {
      pGroup = &pcache1_g.grp;
    }
    if (pGroup->lru.isAnchor == 0) {
      pGroup->lru.isAnchor = 1;
      pGroup->lru.pLruPrev = pGroup->lru.pLruNext = &pGroup->lru;
    }
    pCache->pGroup = pGroup;
    pCache->szPage = szPage;
    pCache->szExtra = szExtra;
    pCache->szAlloc = szPage + szExtra + ((sizeof(CPgHdr1) + 7) & 0xFFFFFFFFFFFFFFF8);
    if (bPurgeable) {
      pCache->bPurgeable = 1;
    } else {
      pCache->bPurgeable = 0;
    }
    pcache1ResizeHash(pCache);
    if (bPurgeable) {
      pCache->nMin = 10;
      pGroup->nMinPage += pCache->nMin;
      pGroup->mxPinned = (((pGroup->nMaxPage + 10) & 0xFFFFFFFF) - pGroup->nMinPage) & 0xFFFFFFFF;
      pCache->pnPurgeable = &pGroup->nPurgeable;
    } else {
      pCache->pnPurgeable = &pCache->nPurgeableDummy;
    }
    if (pCache->nHash == 0) {
      pcache1Destroy(pCache(Csqlite3_pcache *));
      pCache = 0;
    }
  }
  return pCache(Csqlite3_pcache *);
}

//Implementation of the sqlite3_pcache.xCachesize method.
//Configure the cache_size limit for a cache.
U0 pcache1Cachesize(Csqlite3_pcache *p, I32 nMax)
{
  CPCache1 *pCache = p(CPCache1 *);
  I64 n;
  //assert( nMax>=0 );
  if (pCache->bPurgeable) {
    CPGroup *pGroup = pCache->pGroup;
    n = nMax & 0xFFFFFFFF;
    if (n > ((((0x7fff0000 - pGroup->nMaxPage) & 0xFFFFFFFF) + pCache->nMax) & 0xFFFFFFFF)) {
      n = (((0x7fff0000 - pGroup->nMaxPage) & 0xFFFFFFFF) + pCache->nMax) & 0xFFFFFFFF;
    }
    pGroup->nMaxPage += (n - pCache->nMax) & 0xFFFFFFFF;
    pGroup->mxPinned = (((pGroup->nMaxPage + 10) & 0xFFFFFFFF) - pGroup->nMinPage) & 0xFFFFFFFF;
    pCache->nMax = n;
    pCache->n90pct = ((pCache->nMax*9) & 0xFFFFFFFF)/10;
    pcache1EnforceMaxPage(pCache);
  }
}

//Implementation of the sqlite3_pcache.xShrink method.
//Free up as much memory as possible.
U0 pcache1Shrink(Csqlite3_pcache *p)
{
  CPCache1 *pCache = p(CPCache1 *);
  if (pCache->bPurgeable) {
    CPGroup *pGroup = pCache->pGroup;
    I64 savedMaxPage;
    savedMaxPage = pGroup->nMaxPage;
    pGroup->nMaxPage = 0;
    pcache1EnforceMaxPage(pCache);
    pGroup->nMaxPage = savedMaxPage;
  }
}

//Implementation of the sqlite3_pcache.xPagecount method.
I32 pcache1Pagecount(Csqlite3_pcache *p)
{
  I64 n;
  CPCache1 *pCache = p(CPCache1 *);
  n = SqI32(pCache->nPage);
  return n;
}

//Implement steps 3, 4, and 5 of the pcache1Fetch() algorithm described
//in the header of the pcache1Fetch() procedure.
//This steps are broken out into a separate procedure because they are
//usually not needed, and by avoiding the stack initialization required
//for these steps, the main pcache1Fetch() procedure can run faster.
Csqlite3_pcache_page *pcache1FetchStage2(CPCache1 *pCache, U32 iKey, I32 createFlag)
{
  I64 nPinned;
  CPGroup *pGroup = pCache->pGroup;
  CPgHdr1 *pPage = 0;

  // Step 3: Abort if createFlag is 1 but the cache is nearly full
  //assert( pCache->nPage >= pCache->nRecyclable );
  nPinned = (pCache->nPage - pCache->nRecyclable) & 0xFFFFFFFF;
  //assert( pGroup->mxPinned == pGroup->nMaxPage + 10 - pGroup->nMinPage );
  //assert( pCache->n90pct == pCache->nMax*9/10 );
  if (createFlag == 1 && (nPinned >= pGroup->mxPinned || nPinned >= pCache->n90pct ||
      (pcache1UnderMemoryPressure(pCache) && pCache->nRecyclable < nPinned))) {
    return 0;
  }

  if (pCache->nPage >= pCache->nHash) {
    pcache1ResizeHash(pCache);
  }
  //assert( pCache->nHash>0 && pCache->apHash );
  //assert( (pCache->nHash & (pCache->nHash-1))==0 );

  // Step 4. Try to recycle a page.
  if (pCache->bPurgeable && !pGroup->lru.pLruPrev->isAnchor &&
      (((pCache->nPage + 1) & 0xFFFFFFFF) >= pCache->nMax || pcache1UnderMemoryPressure(pCache))) {
    CPCache1 *pOther;
    pPage = pGroup->lru.pLruPrev;
    //assert( PAGE_IS_UNPINNED(pPage) );
    pcache1RemoveFromHash(pPage,0);
    pcache1PinPage(pPage);
    pOther = pPage->pCache;
    if (pOther->szAlloc != pCache->szAlloc) {
      pcache1FreePage(pPage);
      pPage = 0;
    } else {
      pGroup->nPurgeable -= pOther->bPurgeable - pCache->bPurgeable;
    }
  }

  // Step 5. If a usable page buffer has still not been found,
  //attempt to allocate a new one.
  if (!pPage) {
    pPage = pcache1AllocPage(pCache,createFlag == 1);
  }

  if (pPage) {
    I64 h = iKey & ((pCache->nHash - 1) & 0xFFFFFFFF);
    pCache->nPage++;
    pPage->iKey = iKey;
    pPage->pNext = pCache->apHash[h];
    pPage->pCache = pCache;
    pPage->pLruNext = 0;
    // pPage->pLruPrev = 0;
    //No need to clear pLruPrev since it is not accessed when pLruNext==0
    *pPage->page.pExtra(U8 **) = 0;
    pCache->apHash[h] = pPage;
    if (iKey > pCache->iMaxKey) {
      pCache->iMaxKey = iKey;
    }
    return &pPage->page;
  }
  return 0;
}

//Implementation of the sqlite3_pcache.xFetch method.
//Fetch a page by key value.
//Whether or not a new page may be allocated by this function depends on
//the value of the createFlag argument.  0 means do not allocate a new
//page.  1 means allocate a new page if space is easily available.  2
//means to try really hard to allocate a new page.
//For a non-purgeable cache (a cache used as the storage for an in-memory
//database) there is really no difference between createFlag 1 and 2.  So
//the calling function (pcache.c) will never have a createFlag of 1 on
//a non-purgeable cache.
//There are three different approaches to obtaining space for a page,
//depending on the value of parameter createFlag (which may be 0, 1 or 2).
//  1. Regardless of the value of createFlag, the cache is searched for a
//     copy of the requested page. If one is found, it is returned.
//  2. If createFlag==0 and the page is not already in the cache, NULL is
//     returned.
//  3. If createFlag is 1, and the page is not already in the cache, then
//     return NULL (do not allocate a new page) if any of the following
//     conditions are true:
//      (a) the number of pages pinned by the cache is greater than
//          PCache1.nMax, or
//      (b) the number of pages pinned by the cache is greater than
//          the sum of nMax for all purgeable caches, less the sum of
//          nMin for all other purgeable caches, or
//  4. If none of the first three conditions apply and the cache is marked
//     as purgeable, and if one of the following is true:
//      (a) The number of pages allocated for the cache is already
//          PCache1.nMax, or
//      (b) The number of pages allocated for all purgeable caches is
//          already equal to or greater than the sum of nMax for all
//          purgeable caches,
//      (c) The system is under memory pressure and wants to avoid
//          unnecessary pages cache entry allocations
//     then attempt to recycle a page from the LRU list. If it is the right
//     size, return the recycled buffer. Otherwise, free the buffer and
//     proceed to step 5.
//  5. Otherwise, allocate and return a new page buffer.
//There are two versions of this routine.  pcache1FetchWithMutex() is
//the general case.  pcache1FetchNoMutex() is a faster implementation for
//the common case where pGroup->mutex is NULL.  The pcache1Fetch() wrapper
//invokes the appropriate routine.
Csqlite3_pcache_page *pcache1FetchNoMutex(Csqlite3_pcache *p, U32 iKey, I32 createFlag)
{
  CPCache1 *pCache = p(CPCache1 *);
  CPgHdr1 *pPage = 0;

  // Step 1: Search the hash table for an existing entry.  nHash is always
  //a power of two when the cache is in use (see pcache1ResizeHash()), so
  //the modulo reduces to a mask, avoiding a hardware divide.
  //assert( pCache->nHash>0 && (pCache->nHash & (pCache->nHash-1))==0 );
  pPage = pCache->apHash[iKey & ((pCache->nHash - 1) & 0xFFFFFFFF)];
  while (pPage && pPage->iKey != iKey) {
    pPage = pPage->pNext;
  }

  // Step 2: If the page was found in the hash table, then return it.
  //If the page was not in the hash table and createFlag is 0, abort.
  //Otherwise (page not in hash and createFlag!=0) continue with
  //subsequent steps to try to create the page.
  if (pPage) {
    if (pPage->pLruNext != 0) {
      return pcache1PinPage(pPage);
    } else {
      return &pPage->page;
    }
  } else if (createFlag) {
    // Steps 3, 4, and 5 implemented by this subroutine
    return pcache1FetchStage2(pCache,iKey,createFlag);
  } else {
    return 0;
  }
}

Csqlite3_pcache_page *pcache1Fetch(Csqlite3_pcache *p, U32 iKey, I32 createFlag)
{
  //assert( pCache->bPurgeable || createFlag!=1 );
  //assert( pCache->bPurgeable || pCache->nMin==0 );
  //assert( pCache->bPurgeable==0 || pCache->nMin==10 );
  //assert( pCache->nMin==0 || pCache->bPurgeable );
  //assert( pCache->nHash>0 );

  {
    return pcache1FetchNoMutex(p,iKey,createFlag);
  }
}

//Implementation of the sqlite3_pcache.xUnpin method.
//Mark a page as unpinned (eligible for asynchronous recycling).
U0 pcache1Unpin(Csqlite3_pcache *p, Csqlite3_pcache_page *pPg, I32 reuseUnlikely)
{
  CPCache1 *pCache = p(CPCache1 *);
  CPgHdr1 *pPage = (pPg(U8 *) - offset(CPgHdr1.page))(CPgHdr1 *);
  CPGroup *pGroup = pCache->pGroup;

  //assert( pPage->pCache==pCache );

  // It is an error to call this function if the page is already
  //part of the PGroup LRU list.
  //assert( pPage->pLruNext==0 );
  //assert( PAGE_IS_PINNED(pPage) );

  if (reuseUnlikely || pGroup->nPurgeable > pGroup->nMaxPage) {
    pcache1RemoveFromHash(pPage,1);
  } else {
    // Add the page to the PGroup LRU list.
    CPgHdr1 **ppFirst = &pGroup->lru.pLruNext;
    pPage->pLruPrev = &pGroup->lru;
    (pPage->pLruNext = *ppFirst)->pLruPrev = pPage;
    *ppFirst = pPage;
    pCache->nRecyclable++;
  }

}

//Implementation of the sqlite3_pcache.xRekey method.
U0 pcache1Rekey(Csqlite3_pcache *p, Csqlite3_pcache_page *pPg, U32 iOld, U32 iNew)
{
  CPCache1 *pCache = p(CPCache1 *);
  CPgHdr1 *pPage = (pPg(U8 *) - offset(CPgHdr1.page))(CPgHdr1 *);
  CPgHdr1 **pp;
  I64 hOld;
  I64 hNew;
  //assert( pPage->iKey==iOld );
  //assert( pPage->pCache==pCache );
  //assert( iOld!=iNew );  //The page number really is changing

  //assert( pcache1FetchNoMutex(p, iOld, 0)==&pPage->page );  //pPg really iOld
  //assert( pCache->nHash>0 && (pCache->nHash & (pCache->nHash-1))==0 );
  hOld = iOld & ((pCache->nHash - 1) & 0xFFFFFFFF);
  pp = &pCache->apHash[hOld];
  while (*pp != pPage) {
    pp = &(*pp)->pNext;
  }
  *pp = pPage->pNext;

  //assert( pcache1FetchNoMutex(p, iNew, 0)==0 );  //iNew not in cache
  hNew = iNew & ((pCache->nHash - 1) & 0xFFFFFFFF);
  pPage->iKey = iNew;
  pPage->pNext = pCache->apHash[hNew];
  pCache->apHash[hNew] = pPage;
  if (iNew > pCache->iMaxKey) {
    pCache->iMaxKey = iNew;
  }

}

//Implementation of the sqlite3_pcache.xTruncate method.
//Discard all unpinned pages in the cache with a page number equal to
//or greater than parameter iLimit. Any pinned pages with a page number
//equal to or greater than iLimit are implicitly unpinned.
U0 pcache1Truncate(Csqlite3_pcache *p, U32 iLimit)
{
  CPCache1 *pCache = p(CPCache1 *);
  if (iLimit <= pCache->iMaxKey) {
    pcache1TruncateUnsafe(pCache,iLimit);
    pCache->iMaxKey = (iLimit - 1) & 0xFFFFFFFF;
  }
}

//Implementation of the sqlite3_pcache.xDestroy method.
//Destroy a cache allocated using pcache1Create().
U0 pcache1Destroy(Csqlite3_pcache *p)
{
  CPCache1 *pCache = p(CPCache1 *);
  CPGroup *pGroup = pCache->pGroup;
  //assert( pCache->bPurgeable || (pCache->nMax==0 && pCache->nMin==0) );
  if (pCache->nPage) {
    pcache1TruncateUnsafe(pCache,0);
  }
  //assert( pGroup->nMaxPage >= pCache->nMax );
  pGroup->nMaxPage -= pCache->nMax;
  //assert( pGroup->nMinPage >= pCache->nMin );
  pGroup->nMinPage -= pCache->nMin;
  pGroup->mxPinned = (((pGroup->nMaxPage + 10) & 0xFFFFFFFF) - pGroup->nMinPage) & 0xFFFFFFFF;
  pcache1EnforceMaxPage(pCache);
  sqlite3_free(pCache->pBulk);
  sqlite3_free(pCache->apHash);
  sqlite3_free(pCache);
}

//This function is called during initialization (sqlite3_initialize()) to
//install the default pluggable cache module, assuming the user has not
//already provided an alternative.
U0 sqlite3PCacheSetDefault()
{
  sqlite3_config(SQLITE_CONFIG_PCACHE2,&sqlite3PCacheSetDefault_defaultMethods);
}

//Return the size of the header on each page of this PCACHE implementation.
I32 sqlite3HeaderSizePcache1()
{
  return SqI32((sizeof(CPgHdr1) + 7) & 0xFFFFFFFFFFFFFFF8);
}

//Return the global mutex used by this PCACHE implementation.  The
//sqlite3_status() routine needs access to this mutex.
Csqlite3_mutex *sqlite3Pcache1Mutex()
{
  return pcache1_g.mutex;
}
;;
