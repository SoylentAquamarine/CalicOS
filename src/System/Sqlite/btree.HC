//btree.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 sqlite3BtreeFakeValidCursor_fakeCursor;
U8 zMagicHeader[16]=
{
 83,81,76,105,116,101,32,102,111,114,109,97,116,32,51,0};

//Invalidate the overflow page-list cache for all cursors opened
//on the shared btree structure pBt.
U0 invalidateAllOverflowCache(CBtShared *pBt)
{
  CBtCursor *p;
  //assert( sqlite3_mutex_held(pBt->mutex) );
  for (p = pBt->pCursor; p; p = p->pNext) {
    p->curFlags &= -5;
  }
}

//Set bit pgno of the BtShared.pHasContent bitvec. This is called
//when a page that previously contained data becomes a free-list leaf
//page.
//The BtShared.pHasContent bitvec exists to work around an obscure
//bug caused by the interaction of two useful IO optimizations surrounding
//free-list leaf pages:
//  1) When all data is deleted from a page and the page becomes
//     a free-list leaf page, the page is not written to the database
//     (as free-list leaf pages contain no meaningful data). Sometimes
//     such a page is not even journalled (as it will not be modified,
//     why bother journalling it?).
//  2) When a free-list leaf page is reused, its content is not read
//     from the database or written to the journal file (why should it
//     be, if it is not at all meaningful?).
//By themselves, these optimizations work fine and provide a handy
//performance boost to bulk delete or insert operations. However, if
//a page is moved to the free-list and then reused within the same
//transaction, a problem comes up. If the page is not journalled when
//it is moved to the free-list and it is also not journalled when it
//is extracted from the free-list and reused, then the original data
//may be lost. In the event of a rollback, it may not be possible
//to restore the database to its original configuration.
//The solution is the BtShared.pHasContent bitvec. Whenever a page is
//moved to become a free-list leaf page, the corresponding bit is
//set in the bitvec. Whenever a leaf page is extracted from the free-list,
//optimization 2 above is omitted if the corresponding bit is already
//set in BtShared.pHasContent. The contents of the bitvec are cleared
//at the end of every transaction.
I32 btreeSetHasContent(CBtShared *pBt, U32 pgno)
{
  I64 rc = SQLITE_OK;
  if (!pBt->pHasContent) {
    //assert( pgno<=pBt->nPage );
    pBt->pHasContent = sqlite3BitvecCreate(pBt->nPage);
    if (!pBt->pHasContent) {
      rc = SQLITE_NOMEM_BKPT;
    }
  }
  if (rc == SQLITE_OK && pgno <= sqlite3BitvecSize(pBt->pHasContent)) {
    rc = sqlite3BitvecSet(pBt->pHasContent,pgno);
  }
  return rc;
}

//Query the BtShared.pHasContent vector.
//This function is called when a free-list leaf page is removed from the
//free-list for reuse. It returns false if it is safe to retrieve the
//page from the pager layer with the 'no-content' flag set. True otherwise.
I32 btreeGetHasContent(CBtShared *pBt, U32 pgno)
{
  I64 sq_t1;
  CBitvec *p = pBt->pHasContent;
  if (p && (pgno > sqlite3BitvecSize(p) || sqlite3BitvecTestNotNull(p,pgno))) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Clear (destroy) the BtShared.pHasContent bitvec. This should be
//invoked at the conclusion of each write-transaction.
U0 btreeClearHasContent(CBtShared *pBt)
{
  sqlite3BitvecDestroy(pBt->pHasContent);
  pBt->pHasContent = 0;
}

//Release all of the apPage[] pages for a cursor.
U0 btreeReleaseAllCursorPages(CBtCursor *pCur)
{
  I64 i;
  if (pCur->iPage >= 0) {
    for (i = 0; i < pCur->iPage; i++) {
      releasePageNotNull(pCur->apPage[i]);
    }
    releasePageNotNull(pCur->pPage);
    pCur->iPage = -1;
  }
}

//The cursor passed as the only argument must point to a valid entry
//when this function is called (i.e. have eState==CURSOR_VALID). This
//function saves the current cursor key in variables pCur->nKey and
//pCur->pKey. SQLITE_OK is returned if successful or an SQLite error
//code otherwise.
//If the cursor is open on an intkey table, then the integer key
//(the rowid) is stored in pCur->nKey and pCur->pKey is left set to
//NULL. If the cursor is open on a non-intkey table, then pCur->pKey is
//set to point to a malloced buffer pCur->nKey bytes in size containing
//the key.
I32 saveCursorKey(CBtCursor *pCur)
{
  I64 rc = SQLITE_OK;
  //assert( CURSOR_VALID==pCur->eState );
  //assert( 0==pCur->pKey );
  //assert( cursorHoldsMutex(pCur) );

  if (pCur->curIntKey) {
    // Only the rowid is required for a table btree
    pCur->nKey = sqlite3BtreeIntegerKey(pCur);
  } else {
    // For an index btree, save the complete key content. It is possible
    //that the current key is corrupt. In that case, it is possible that
    //the sqlite3VdbeRecordUnpack() function may overread the buffer by
    //up to the size of 1 varint plus 1 8-byte value when the cursor
    //position is restored. Hence the 17 bytes of padding allocated
    //below.
    U8 *pKey;
    pCur->nKey = sqlite3BtreePayloadSize(pCur);
    pKey = sqlite3Malloc(pCur->nKey + 9 + 8);
    if (pKey) {
      rc = sqlite3BtreePayload(pCur,0,SqI32(pCur->nKey) & 0xFFFFFFFF,pKey);
      if (rc == SQLITE_OK) {
        MemSet(pKey + pCur->nKey,0,9 + 8);
        pCur->pKey = pKey;
      } else {
        sqlite3_free(pKey);
      }
    } else {
      rc = SQLITE_NOMEM_BKPT;
    }
  }
  //assert( !pCur->curIntKey || !pCur->pKey );
  return rc;
}

//Save the current cursor position in the variables BtCursor.nKey
//and BtCursor.pKey. The cursor's state is set to CURSOR_REQUIRESEEK.
//The caller must ensure that the cursor is valid (has eState==CURSOR_VALID)
//prior to calling this routine.
I32 saveCursorPosition(CBtCursor *pCur)
{
  I64 rc;

  //assert( CURSOR_VALID==pCur->eState || CURSOR_SKIPNEXT==pCur->eState );
  //assert( 0==pCur->pKey );
  //assert( cursorHoldsMutex(pCur) );

  if (pCur->curFlags & BTCF_Pinned) {
    return SQLITE_CONSTRAINT_PINNED;
  }
  if (pCur->eState == CURSOR_SKIPNEXT) {
    pCur->eState = CURSOR_VALID;
  } else {
    pCur->skipNext = 0;
  }

  rc = saveCursorKey(pCur);
  if (rc == SQLITE_OK) {
    btreeReleaseAllCursorPages(pCur);
    pCur->eState = CURSOR_REQUIRESEEK;
  }

  pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl | BTCF_AtLast);
  return rc;
}

//Save the positions of all cursors (except pExcept) that are open on
//the table with root-page iRoot.  "Saving the cursor position" means that
//the location in the btree is remembered in such a way that it can be
//moved back to the same spot after the btree has been modified.  This
//routine is called just before cursor pExcept is used to modify the
//table, for example in BtreeDelete() or BtreeInsert().
//If there are two or more cursors on the same btree, then all such
//cursors should have their BTCF_Multiple flag set.  The btreeCursor()
//routine enforces that rule.  This routine only needs to be called in
//the uncommon case when pExpect has the BTCF_Multiple flag set.
//If pExpect!=NULL and if no other cursors are found on the same root-page,
//then the BTCF_Multiple flag on pExpect is cleared, to avoid another
//pointless call to this routine.
//Implementation note:  This routine merely checks to see if any cursors
//need to be saved.  It calls out to saveCursorsOnList() in the (unusual)
//event that cursors are in need to being saved.
I32 saveAllCursors(CBtShared *pBt, U32 iRoot, CBtCursor *pExcept)
{
  CBtCursor *p;
  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( pExcept==0 || pExcept->pBt==pBt );
  for (p = pBt->pCursor; p; p = p->pNext) {
    if (p != pExcept && (0 == iRoot || p->pgnoRoot == iRoot)) {
      break;
    }
  }
  if (p) {
    return saveCursorsOnList(p,iRoot,pExcept);
  }
  if (pExcept) {
    pExcept->curFlags &= -33;
  }
  return SQLITE_OK;
}

// This helper routine to saveAllCursors does the actual work of saving
//the cursors if and when a cursor is found that actually requires saving.
//The common case is that no cursors need to be saved, so this routine is
//broken out from its caller to avoid unnecessary stack pointer movement.
I32 saveCursorsOnList(CBtCursor *p, U32 iRoot, CBtCursor *pExcept)
{
  do {
    if (p != pExcept && (0 == iRoot || p->pgnoRoot == iRoot)) {
      if (p->eState == CURSOR_VALID || p->eState == CURSOR_SKIPNEXT) {
        I64 rc = saveCursorPosition(p);
        if (SQLITE_OK != rc) {
          return rc;
        }
      } else {
        btreeReleaseAllCursorPages(p);
      }
    }
    p = p->pNext;
  } while (p);
  return SQLITE_OK;
}

//Clear the current cursor position.
U0 sqlite3BtreeClearCursor(CBtCursor *pCur)
{
  //assert( cursorHoldsMutex(pCur) );
  sqlite3_free(pCur->pKey);
  pCur->pKey = 0;
  pCur->eState = CURSOR_INVALID;
}

//In this version of BtreeMoveto, pKey is a packed index record
//such as is generated by the OP_MakeRecord opcode.  Unpack the
//record and then call sqlite3BtreeIndexMoveto() to do the work.
I32 btreeMoveto(CBtCursor *pCur, U8 *pKey, I64 nKey, I32 bias, I32 *pRes)
{
  I64 rc;  //Status code
  CUnpackedRecord *pIdxKey;  //Unpacked index key

  if (pKey) {
    CKeyInfo *pKeyInfo = pCur->pKeyInfo;
    //assert( nKey==(i64)(int)nKey );
    pIdxKey = sqlite3VdbeAllocUnpackedRecord(pKeyInfo);
    if (pIdxKey == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    sqlite3VdbeRecordUnpack(SqI32(nKey),pKey,pIdxKey);
    if (pIdxKey->nField == 0 || pIdxKey->nField > pKeyInfo->nAllField) {
      rc = sqlite3CorruptError(75034);
    } else {
      rc = sqlite3BtreeIndexMoveto(pCur,pIdxKey,pRes);
    }
    sqlite3DbFree(pCur->pKeyInfo->db,pIdxKey);
  } else {
    pIdxKey = 0;
    rc = sqlite3BtreeTableMoveto(pCur,nKey,bias,pRes);
  }
  return rc;
}

//Restore the cursor to the position it was in (or as close to as possible)
//when saveCursorPosition() was called. Note that this call deletes the
//saved position info stored by saveCursorPosition(), so there can be
//at most one effective restoreCursorPosition() call after each
//saveCursorPosition().
I32 btreeRestoreCursorPosition(CBtCursor *pCur)
{
  I64 rc;
  I32 skipNext = 0;
  //assert( cursorOwnsBtShared(pCur) );
  //assert( pCur->eState>=CURSOR_REQUIRESEEK );
  if (pCur->eState == CURSOR_FAULT) {
    return pCur->skipNext;
  }
  pCur->eState = CURSOR_INVALID;
  if (sqlite3FaultSim(410)) {
    rc = SQLITE_IOERR;
  } else {
    rc = btreeMoveto(pCur,pCur->pKey,pCur->nKey,0,&skipNext);
  }
  if (rc == SQLITE_OK) {
    sqlite3_free(pCur->pKey);
    pCur->pKey = 0;
    //assert( pCur->eState==CURSOR_VALID || pCur->eState==CURSOR_INVALID );
    if (skipNext) {
      pCur->skipNext = skipNext;
    }
    if (pCur->skipNext && pCur->eState == CURSOR_VALID) {
      pCur->eState = CURSOR_SKIPNEXT;
    }
  }
  return rc;
}

//Determine whether or not a cursor has moved from the position where
//it was last placed, or has been invalidated for any other reason.
//Cursors can move when the row they are pointing at is deleted out
//from under them, for example.  Cursor might also move if a btree
//is rebalanced.
//Calling this routine with a NULL cursor pointer returns false.
//Use the separate sqlite3BtreeCursorRestore() routine to restore a cursor
//back to where it ought to be if this routine returns true.
I32 sqlite3BtreeCursorHasMoved(CBtCursor *pCur)
{
  //assert( EIGHT_BYTE_ALIGNMENT(pCur)
  //       || pCur==sqlite3BtreeFakeValidCursor() );
  //assert( offsetof(BtCursor, eState)==0 );
  //assert( sizeof(pCur->eState)==1 );
  return CURSOR_VALID != *pCur(U8 *);
}

//Return a pointer to a fake BtCursor object that will always answer
//false to the sqlite3BtreeCursorHasMoved() routine above.  The fake
//cursor returned must not be used with any other Btree interface.
CBtCursor *sqlite3BtreeFakeValidCursor()
{
  //assert( offsetof(BtCursor, eState)==0 );
  return (&sqlite3BtreeFakeValidCursor_fakeCursor)(CBtCursor *);
}

//This routine restores a cursor back to its original position after it
//has been moved by some outside activity (such as a btree rebalance or
//a row having been deleted out from under the cursor).
//On success, the *pDifferentRow parameter is false if the cursor is left
//pointing at exactly the same row.  *pDifferntRow is the row the cursor
//was pointing to has been deleted, forcing the cursor to point to some
//nearby row.
//This routine should only be called for a cursor that just returned
//TRUE from sqlite3BtreeCursorHasMoved().
I32 sqlite3BtreeCursorRestore(CBtCursor *pCur, I32 *pDifferentRow)
{
  I64 rc;

  //assert( pCur!=0 );
  //assert( pCur->eState!=CURSOR_VALID );
  if (pCur->eState >= 3) {
    rc = btreeRestoreCursorPosition(pCur);
  } else {
    rc = 0;
  }
  if (rc) {
    *pDifferentRow = 1;
    return rc;
  }
  if (pCur->eState != CURSOR_VALID) {
    *pDifferentRow = 1;
  } else {
    *pDifferentRow = 0;
  }
  return SQLITE_OK;
}

//Provide flag hints to the cursor.
U0 sqlite3BtreeCursorHintFlags(CBtCursor *pCur, U32 x)
{
  //assert( x==BTREE_SEEK_EQ || x==BTREE_BULKLOAD || x==0 );
  pCur->hints = x & 0xFF;
}

//Given a page number of a regular database page, return the page
//number for the pointer-map page that contains the entry for the
//input page number.
//Return 0 (not a valid page) for pgno==1 since there is
//no pointer map associated with page 1.  The integrity_check logic
//requires that ptrmapPageno(*,1)!=1.
U32 ptrmapPageno(CBtShared *pBt, U32 pgno)
{
  I64 nPagesPerMapPage;
  I64 iPtrMap;
  U32 noreg ret;
  //assert( sqlite3_mutex_held(pBt->mutex) );
  if (pgno < 2) {
    return 0;
  }
  nPagesPerMapPage = SqI32((pBt->usableSize/5 + 1) & 0xFFFFFFFF);
  iPtrMap = ((pgno - 2) & 0xFFFFFFFF)/(nPagesPerMapPage & 0xFFFFFFFF);
  ret = (((iPtrMap*(nPagesPerMapPage & 0xFFFFFFFF)) & 0xFFFFFFFF) + 2) & 0xFFFFFFFF;
  if (ret == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
    ret++;
  }
  return ret;
}

//Write an entry into the pointer map.
//This routine updates the pointer map entry for page number 'key'
//so that it maps to type 'eType' and parent page number 'pgno'.
//If *pRC is initially non-zero (non-SQLITE_OK) then this routine is
//a no-op.  If an error occurs, the appropriate error code is written
//into *pRC.
U0 ptrmapPut(CBtShared *pBt, U32 key, U8 eType, U32 parent, I32 *pRC)
{
  CPgHdr *pDbPage;  //The pointer map page
  U8 *pPtrmap;  //The pointer map data
  I64 iPtrmap;  //The pointer map page number
  I64 offset_;  //Offset in pointer map page
  I64 rc;  //Return code from subfunctions

  if (*pRC) {
    return;
  }

  //assert( sqlite3_mutex_held(pBt->mutex) );
  // The super-journal page number must never be used as a pointer map page
  //assert( 0==PTRMAP_ISPAGE(pBt, PENDING_BYTE_PAGE(pBt)) );

  //assert( pBt->autoVacuum );
  if (key == 0) {
    *pRC = sqlite3CorruptError(75249);
    return;
  }
  iPtrmap = ptrmapPageno(pBt,key);
  rc = sqlite3PagerGet(pBt->pPager,iPtrmap,&pDbPage,0);
  if (rc != SQLITE_OK) {
    *pRC = rc;
    return;
  }
  if (sqlite3PagerGetExtra(pDbPage)[0] != 0) {
    // The first byte of the extra data is the MemPage.isInit byte.
    //If that byte is set, it means this page is also being used
    //as a btree page.
    *pRC = sqlite3CorruptError(75262);
    goto ptrmap_exit;
  }
  offset_ = SqI32((5*((((key - iPtrmap) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF)) & 0xFFFFFFFF);
  if (offset_ < 0) {
    *pRC = sqlite3CorruptError(75267);
    goto ptrmap_exit;
  }
  //assert( offset <= (int)pBt->usableSize-5 );
  pPtrmap = sqlite3PagerGetData(pDbPage);

  if (eType != pPtrmap[offset_] || sqlite3Get4byte(&pPtrmap[offset_ + 1]) != parent) {
    *pRC = rc = sqlite3PagerWrite(pDbPage);
    if (rc == SQLITE_OK) {
      pPtrmap[offset_] = eType;
      sqlite3Put4byte(&pPtrmap[offset_ + 1],parent);
    }
  }

ptrmap_exit:
  sqlite3PagerUnref(pDbPage);
}

//Read an entry from the pointer map.
//This routine retrieves the pointer map entry for page 'key', writing
//the type and parent page number to *pEType and *pPgno respectively.
//An error code is returned if something goes wrong, otherwise SQLITE_OK.
I32 ptrmapGet(CBtShared *pBt, U32 key, U8 *pEType, U32 *pPgno)
{
  CPgHdr *pDbPage;  //The pointer map page
  I64 iPtrmap;  //Pointer map page index
  U8 *pPtrmap;  //Pointer map page data
  I64 offset_;  //Offset of entry in pointer map
  I64 rc;

  //assert( sqlite3_mutex_held(pBt->mutex) );

  iPtrmap = SqI32(ptrmapPageno(pBt,key));
  rc = sqlite3PagerGet(pBt->pPager,iPtrmap & 0xFFFFFFFF,&pDbPage,0);
  if (rc != 0) {
    return rc;
  }
  pPtrmap = sqlite3PagerGetData(pDbPage);

  offset_ = SqI32((5*((((key - (iPtrmap & 0xFFFFFFFF)) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF)) & 0xFFFFFFFF);
  if (offset_ < 0) {
    sqlite3PagerUnref(pDbPage);
    return sqlite3CorruptError(75312);
  }
  //assert( offset <= (int)pBt->usableSize-5 );
  //assert( pEType!=0 );
  *pEType = pPtrmap[offset_];
  if (pPgno) {
    *pPgno = sqlite3Get4byte(&pPtrmap[offset_ + 1]);
  }

  sqlite3PagerUnref(pDbPage);
  if (*pEType < 1 || *pEType > 5) {
    return sqlite3CorruptError(75320);
  }
  return SQLITE_OK;
}

//This is common tail processing for btreeParseCellPtr() and
//btreeParseCellPtrIndex() for the case when the cell does not fit entirely
//on a single B-tree page.  Make necessary adjustments to the CellInfo
//structure.
U0 btreeParseCellAdjustSizeForOverflow(CMemPage *pPage, U8 *pCell, CCellInfo *pInfo)
{
  // If the payload will not fit completely on the local page, we have
  //to decide how much to store locally and how much to spill onto
  //overflow pages.  The strategy is to minimize the amount of unused
  //space on overflow pages while keeping the amount of local storage
  //in between minLocal and maxLocal.

  //Warning:  changing the way overflow payload is distributed in any
  //way will result in an incompatible file format.
  I64 minLocal;  //Minimum amount of payload held locally
  I64 maxLocal;  //Maximum amount of payload held locally
  I64 surplus;  //Overflow payload available for local storage

  minLocal = pPage->minLocal;
  maxLocal = pPage->maxLocal;
  surplus = SqI32(((minLocal & 0xFFFFFFFF) + ((pInfo->nPayload - (minLocal & 0xFFFFFFFF)) & 0xFFFFFFFF)%((pPage->pBt->usableSize - 4) & 0xFFFFFFFF)) & 0xFFFFFFFF);
  if (surplus <= maxLocal) {
    pInfo->nLocal = surplus & 0xFFFF;
  } else {
    pInfo->nLocal = minLocal & 0xFFFF;
  }
  pInfo->nSize = ((&pInfo->pPayload[pInfo->nLocal] - pCell) & 0xFFFF) + 4;
}

//Given a record with nPayload bytes of payload stored within btree
//page pPage, return the number of bytes of payload stored locally.
I32 btreePayloadToLocal(CMemPage *pPage, I64 nPayload)
{
  I64 maxLocal;  //Maximum amount of payload held locally
  maxLocal = pPage->maxLocal;
  //assert( nPayload>=0 );
  if (nPayload <= maxLocal) {
    return SqI32(nPayload);
  } else {
    I64 minLocal;  //Minimum amount of payload held locally
    I64 surplus;  //Overflow payload available for local storage
    minLocal = pPage->minLocal;
    surplus = SqI32(minLocal + (nPayload - minLocal)%((pPage->pBt->usableSize - 4) & 0xFFFFFFFF));
    if (surplus <= maxLocal) {
      return surplus;
    }
    return minLocal;
  }
}

//The following routines are implementations of the MemPage.xParseCell()
//method.
//Parse a cell content block and fill in the CellInfo structure.
//btreeParseCellPtr()        =>   table btree leaf nodes
//btreeParseCellNoPayload()  =>   table btree internal nodes
//btreeParseCellPtrIndex()   =>   index btree nodes
//There is also a wrapper function btreeParseCell() that works for
//all MemPage types and that references the cell by index rather than
//by pointer.
U0 btreeParseCellPtrNoPayload(CMemPage *pPage, U8 *pCell, CCellInfo *pInfo)
{
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pPage->leaf==0 );
  //assert( pPage->childPtrSize==4 );
  pInfo->nSize = 4 + sqlite3GetVarint(&pCell[4],(&pInfo->nKey)(U64 *));
  pInfo->nPayload = 0;
  pInfo->nLocal = 0;
  pInfo->pPayload = 0;
  no_warn pPage;
  return;
}

U0 btreeParseCellPtr(CMemPage *pPage, U8 *pCell, CCellInfo *pInfo)
{
  U8 *pIter;  //For scanning through pCell
  U64 nPayload;  //Number of bytes of cell payload
  U64 iKey;  //Extracted Key value

  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pPage->leaf==0 || pPage->leaf==1 );
  //assert( pPage->intKeyLeaf );
  //assert( pPage->childPtrSize==0 );
  pIter = pCell;

  // The next block of code is equivalent to:

  //    pIter += getVarint32(pIter, nPayload);

  //The code is inlined to avoid a function call.
  nPayload = *pIter;
  if (nPayload >= 0x80) {
    U8 *pEnd = &pIter[8];
    nPayload &= 0x7f;
    do {
      nPayload = (nPayload << 7) | (*++pIter & 0x7f);
    } while (*pIter >= 0x80 && pIter < pEnd);
    nPayload &= 0xffffffff;
  }
  pIter++;

  // The next block of code is equivalent to:

  //    pIter += sqlite3GetVarint(pIter, (u64*)&pInfo->nKey);

  //The code is inlined and the loop is unrolled for performance.
  //This routine is a high-runner.
  iKey = *pIter;
  if (iKey >= 0x80) {
    I64 x;
    iKey = (iKey << 7) ^ (x = *++pIter);
    if (x >= 0x80) {
      iKey = (iKey << 7) ^ (x = *++pIter);
      if (x >= 0x80) {
        iKey = ((iKey << 7) ^ 0x10204000) ^ (x = *++pIter);
        if (x >= 0x80) {
          iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++pIter);
          if (x >= 0x80) {
            iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++pIter);
            if (x >= 0x80) {
              iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++pIter);
              if (x >= 0x80) {
                iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++pIter);
                if (x >= 0x80) {
                  iKey = ((iKey << 8) ^ 0x8000) ^ *++pIter;
                }
              }
            }
          }
        }
      } else {
        iKey ^= 0x204000;
      }
    } else {
      iKey ^= 0x4000;
    }
  }
  pIter++;

  pInfo->nKey = *(&iKey)(I64 *);
  pInfo->nPayload = nPayload & 0xFFFFFFFF;
  pInfo->pPayload = pIter;
  //assert( pPage->maxLocal <= BT_MAX_LOCAL );
  if (nPayload <= pPage->maxLocal) {
    // This is the (easy) common case where the entire payload fits
    //on the local page.  No overflow is required.
    pInfo->nSize = (nPayload & 0xFFFF) + ((pIter - pCell) & 0xFFFF);
    if (pInfo->nSize < 4) {
      pInfo->nSize = 4;
    }
    pInfo->nLocal = nPayload & 0xFFFF;
  } else {
    btreeParseCellAdjustSizeForOverflow(pPage,pCell,pInfo);
  }
}

U0 btreeParseCellPtrIndex(CMemPage *pPage, U8 *pCell, CCellInfo *pInfo)
{
  U8 *pIter;  //For scanning through pCell
  U32 noreg nPayload;  //Number of bytes of cell payload

  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pPage->leaf==0 || pPage->leaf==1 );
  //assert( pPage->intKeyLeaf==0 );
  pIter = pCell + pPage->childPtrSize;
  nPayload = *pIter;
  if (nPayload >= 0x80) {
    U8 *pEnd = &pIter[8];
    nPayload &= 0x7f;
    do {
      nPayload = ((nPayload << 7) & 0xFFFFFFFF) | (*++pIter & 0x7f);
    } while (*pIter >= 0x80 && pIter < pEnd);
  }
  pIter++;
  pInfo->nKey = nPayload;
  pInfo->nPayload = nPayload;
  pInfo->pPayload = pIter;
  //assert( nPayload>=0 );
  //assert( pPage->maxLocal <= BT_MAX_LOCAL );
  if (nPayload <= pPage->maxLocal) {
    // This is the (easy) common case where the entire payload fits
    //on the local page.  No overflow is required.
    pInfo->nSize = (nPayload & 0xFFFF) + ((pIter - pCell) & 0xFFFF);
    if (pInfo->nSize < 4) {
      pInfo->nSize = 4;
    }
    pInfo->nLocal = nPayload & 0xFFFF;
  } else {
    btreeParseCellAdjustSizeForOverflow(pPage,pCell,pInfo);
  }
}

U0 btreeParseCell(CMemPage *pPage, I32 iCell, CCellInfo *pInfo)
{
  pPage->xParseCell(pPage,pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*iCell])[0] << 8) | (&pPage->aCellIdx[2*iCell])[1])),pInfo);
}

//The following routines are implementations of the MemPage.xCellSize
//method.
//Compute the total number of bytes that a Cell needs in the cell
//data area of the btree-page.  The return number includes the cell
//data header and the local payload, but not any overflow page or
//the space used by the cell pointer.
//cellSizePtrNoPayload()    =>   table internal nodes
//cellSizePtrTableLeaf()    =>   table leaf nodes
//cellSizePtr()             =>   index internal nodes
//cellSizeIdxLeaf()         =>   index leaf nodes
U16 cellSizePtr(CMemPage *pPage, U8 *pCell)
{
  U8 *pIter = pCell + 4;  //For looping over bytes of pCell
  U8 *pEnd;  //End mark for a varint
  U32 noreg nSize;  //Size value to return

  //assert( pPage->childPtrSize==4 );
  nSize = *pIter;
  if (nSize >= 0x80) {
    pEnd = &pIter[8];
    nSize &= 0x7f;
    do {
      nSize = ((nSize << 7) & 0xFFFFFFFF) | (*++pIter & 0x7f);
    } while (*pIter >= 0x80 && pIter < pEnd);
  }
  pIter++;
  if (nSize <= pPage->maxLocal) {
    nSize += (pIter - pCell) & 0xFFFFFFFF;
    //assert( nSize>4 );
  } else {
    I64 minLocal = pPage->minLocal;
    nSize = ((minLocal & 0xFFFFFFFF) + ((nSize - (minLocal & 0xFFFFFFFF)) & 0xFFFFFFFF)%((pPage->pBt->usableSize - 4) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    if (nSize > pPage->maxLocal) {
      nSize = minLocal;
    }
    nSize += 4 + ((pIter - pCell) & 0xFFFF);
  }
  //assert( nSize==debuginfo.nSize || CORRUPT_DB );
  return nSize & 0xFFFF;
}

U16 cellSizePtrIdxLeaf(CMemPage *pPage, U8 *pCell)
{
  U8 *pIter = pCell;  //For looping over bytes of pCell
  U8 *pEnd;  //End mark for a varint
  U32 noreg nSize;  //Size value to return

  //assert( pPage->childPtrSize==0 );
  nSize = *pIter;
  if (nSize >= 0x80) {
    pEnd = &pIter[8];
    nSize &= 0x7f;
    do {
      nSize = ((nSize << 7) & 0xFFFFFFFF) | (*++pIter & 0x7f);
    } while (*pIter >= 0x80 && pIter < pEnd);
  }
  pIter++;
  if (nSize <= pPage->maxLocal) {
    nSize += (pIter - pCell) & 0xFFFFFFFF;
    if (nSize < 4) {
      nSize = 4;
    }
  } else {
    I64 minLocal = pPage->minLocal;
    nSize = ((minLocal & 0xFFFFFFFF) + ((nSize - (minLocal & 0xFFFFFFFF)) & 0xFFFFFFFF)%((pPage->pBt->usableSize - 4) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    if (nSize > pPage->maxLocal) {
      nSize = minLocal;
    }
    nSize += 4 + ((pIter - pCell) & 0xFFFF);
  }
  //assert( nSize==debuginfo.nSize || CORRUPT_DB );
  return nSize & 0xFFFF;
}

U16 cellSizePtrNoPayload(CMemPage *pPage, U8 *pCell)
{
  U8 *pIter = pCell + 4;  //For looping over bytes of pCell
  U8 *pEnd;  //End mark for a varint

  //assert( pPage->childPtrSize==4 );
  pEnd = pIter + 9;
  while ((*pIter++ & 0x80) && pIter < pEnd) {
  }
  //assert( debuginfo.nSize==(u16)(pIter - pCell) || CORRUPT_DB );
  no_warn pPage;
  return (pIter - pCell) & 0xFFFF;
}

U16 cellSizePtrTableLeaf(CMemPage *pPage, U8 *pCell)
{
  U8 *pIter = pCell;  //For looping over bytes of pCell
  U8 *pEnd;  //End mark for a varint
  U32 noreg nSize;  //Size value to return

  nSize = *pIter;
  if (nSize >= 0x80) {
    pEnd = &pIter[8];
    nSize &= 0x7f;
    do {
      nSize = ((nSize << 7) & 0xFFFFFFFF) | (*++pIter & 0x7f);
    } while (*pIter >= 0x80 && pIter < pEnd);
  }
  pIter++;
  // pIter now points at the 64-bit integer key value, a variable length
  //integer. The following block moves pIter to point at the first byte
  //past the end of the key value.
  if ((*pIter++ & 0x80) && (*pIter++ & 0x80) && (*pIter++ & 0x80) && (*pIter++ & 0x80) &&
      (*pIter++ & 0x80) && (*pIter++ & 0x80) && (*pIter++ & 0x80) && (*pIter++ & 0x80)) {
    pIter++;
  }
  if (nSize <= pPage->maxLocal) {
    nSize += (pIter - pCell) & 0xFFFFFFFF;
    if (nSize < 4) {
      nSize = 4;
    }
  } else {
    I64 minLocal = pPage->minLocal;
    nSize = ((minLocal & 0xFFFFFFFF) + ((nSize - (minLocal & 0xFFFFFFFF)) & 0xFFFFFFFF)%((pPage->pBt->usableSize - 4) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    if (nSize > pPage->maxLocal) {
      nSize = minLocal;
    }
    nSize += 4 + ((pIter - pCell) & 0xFFFF);
  }
  //assert( nSize==debuginfo.nSize || CORRUPT_DB );
  return nSize & 0xFFFF;
}

//The cell pCell is currently part of page pSrc but will ultimately be part
//of pPage.  (pSrc and pPage are often the same.)  If pCell contains a
//pointer to an overflow page, insert an entry into the pointer-map for
//the overflow page that will be valid after pCell has been moved to pPage.
U0 ptrmapPutOvflPtr(CMemPage *pPage, CMemPage *pSrc, U8 *pCell, I32 *pRC)
{
  CCellInfo info;
  if (*pRC) {
    return;
  }
  //assert( pCell!=0 );
  pPage->xParseCell(pPage,pCell,&info);
  if (info.nLocal < info.nPayload) {
    I64 ovfl;
    if (SqU64(SqPtrInt(pCell)) < SqPtrInt(pSrc->aDataEnd) &&
        SqU64(SqPtrInt(pCell + info.nLocal)) > SqPtrInt(pSrc->aDataEnd)) {
      *pRC = sqlite3CorruptError(75765);
      return;
    }
    ovfl = sqlite3Get4byte(&pCell[info.nSize - 4]);
    ptrmapPut(pPage->pBt,ovfl,PTRMAP_OVERFLOW1,pPage->pgno,pRC);
  }
}

//Defragment the page given. This routine reorganizes cells within the
//page so that there are no free-blocks on the free-block list.
//Parameter nMaxFrag is the maximum amount of fragmented space that may be
//present in the page after this routine returns.
//EVIDENCE-OF: R-44582-60138 SQLite may from time to time reorganize a
//b-tree page so that there are no freeblocks or fragment bytes, all
//unused bytes are contained in the unallocated space region, and all
//cells are packed tightly at the end of the page.
I32 defragmentPage(CMemPage *pPage, I32 nMaxFrag)
{
  I64 i;  //Loop counter
  I64 pc;  //Address of the i-th cell
  I64 hdr;  //Offset to the page header
  I64 size;  //Size of a cell
  I64 usableSize;  //Number of usable bytes on a page
  I64 cellOffset;  //Offset to the cell pointer array
  I64 cbrk;  //Offset to the cell content area
  I64 nCell;  //Number of cells on the page
  U8 *data;  //The page data
  U8 *temp;  //Temp area for cell content
  U8 *src;  //Source of content
  I64 iCellFirst;  //First allowable cell index
  I64 iCellLast;  //Last possible cell index
  I64 iCellStart;  //First cell offset in input

  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  //assert( pPage->pBt!=0 );
  //assert( pPage->pBt->usableSize <= SQLITE_MAX_PAGE_SIZE );
  //assert( pPage->nOverflow==0 );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  data = pPage->aData;
  hdr = pPage->hdrOffset;
  cellOffset = pPage->cellOffset;
  nCell = pPage->nCell;
  //assert( nCell==get2byte(&data[hdr+3]) || CORRUPT_DB );
  iCellFirst = cellOffset + 2*nCell;
  usableSize = SqI32(pPage->pBt->usableSize);

  // This block handles pages with two or fewer free blocks and nMaxFrag
  //or fewer fragmented bytes. In this case it is faster to move the
  //two (or one) blocks of cells using memmove() and add the required
  //offsets to each pointer in the cell-pointer array than it is to
  //reconstruct the entire page.
  if ((data[hdr + 7] | 0) <= nMaxFrag) {
    I64 iFree = ((&data[hdr + 1])[0] << 8) | (&data[hdr + 1])[1];
    if (iFree > usableSize - 4) {
      return sqlite3CorruptError(75823);
    }
    if (iFree) {
      I64 iFree2 = ((&data[iFree])[0] << 8) | (&data[iFree])[1];
      if (iFree2 > usableSize - 4) {
        return sqlite3CorruptError(75826);
      }
      if (0 == iFree2 || (data[iFree2] == 0 && data[iFree2 + 1] == 0)) {
        U8 *pEnd = &data[cellOffset + nCell*2];
        U8 *pAddr;
        I64 sz2 = 0;
        I64 sz = ((&data[iFree + 2])[0] << 8) | (&data[iFree + 2])[1];
        I64 top = ((&data[hdr + 5])[0] << 8) | (&data[hdr + 5])[1];
        if (top >= iFree) {
          return sqlite3CorruptError(75834);
        }
        if (iFree2) {
          if (iFree + sz > iFree2) {
            return sqlite3CorruptError(75837);
          }
          sz2 = ((&data[iFree2 + 2])[0] << 8) | (&data[iFree2 + 2])[1];
          if (iFree2 + sz2 > usableSize) {
            return sqlite3CorruptError(75839);
          }
          SqMemMove(&data[iFree + sz + sz2],&data[iFree + sz],iFree2 - (iFree + sz));
          sz += sz2;
        } else if (iFree + sz > usableSize) {
          return sqlite3CorruptError(75843);
        }

        cbrk = top + sz;
        //assert( cbrk+(iFree-top) <= usableSize );
        SqMemMove(&data[cbrk],&data[top],iFree - top);
        for (pAddr = &data[cellOffset]; pAddr < pEnd; pAddr += 2) {
          pc = (pAddr[0] << 8) | pAddr[1];
          if (pc < iFree) {
            pAddr[0] = ((pc + sz) >> 8) & 0xFF;
            pAddr[1] = (pc + sz) & 0xFF;
          } else if (pc < iFree2) {
            pAddr[0] = ((pc + sz2) >> 8) & 0xFF;
            pAddr[1] = (pc + sz2) & 0xFF;
          }
        }
        goto defragment_out;
      }
    }
  }

  cbrk = usableSize;
  iCellLast = usableSize - 4;
  iCellStart = ((&data[hdr + 5])[0] << 8) | (&data[hdr + 5])[1];
  if (nCell > 0) {
    temp = sqlite3PagerTempSpace(pPage->pBt->pPager);
    MemCpy(temp,data,usableSize);
    src = temp;
    for (i = 0; i < nCell; i++) {
      // The i-th cell pointer
      pAddr = &data[cellOffset + i*2];
      pc = (pAddr[0] << 8) | pAddr[1];
      // These conditions have already been verified in btreeInitPage()
      //if PRAGMA cell_size_check=ON.
      if (pc > iCellLast) {
        return sqlite3CorruptError(75876);
      }
      //assert( pc>=0 && pc<=iCellLast );
      size = pPage->xCellSize(pPage,&src[pc]);
      cbrk -= size;
      if (cbrk < iCellStart || pc + size > usableSize) {
        return sqlite3CorruptError(75882);
      }
      //assert( cbrk+size<=usableSize && cbrk>=iCellStart );
      pAddr[0] = (cbrk >> 8) & 0xFF;
      pAddr[1] = cbrk & 0xFF;
      MemCpy(&data[cbrk],&src[pc],size);
    }
  }
  data[hdr + 7] = 0;

defragment_out:
  //assert( pPage->nFree>=0 );
  if (data[hdr + 7] + cbrk - iCellFirst != pPage->nFree) {
    return sqlite3CorruptError(75896);
  }
  //assert( cbrk>=iCellFirst );
  (&data[hdr + 5])[0] = (cbrk >> 8) & 0xFF;
  (&data[hdr + 5])[1] = cbrk & 0xFF;
  data[hdr + 1] = 0;
  data[hdr + 2] = 0;
  MemSet(&data[iCellFirst],0,cbrk - iCellFirst);
  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  return SQLITE_OK;
}

//Search the free-list on page pPg for space to store a cell nByte bytes in
//size. If one can be found, return a pointer to the space and remove it
//from the free-list.
//If no suitable space can be found on the free-list, return NULL.
//This function may detect corruption within pPg.  If corruption is
//detected then *pRc is set to SQLITE_CORRUPT and NULL is returned.
//Slots on the free list that are between 1 and 3 bytes larger than nByte
//will be ignored if adding the extra space to the fragmentation count
//causes the fragmentation count to exceed 60.
U8 *pageFindSlot(CMemPage *pPg, I32 nByte, I32 *pRc)
{
  I64 hdr = pPg->hdrOffset;  //Offset to page header
  U8 *aData = pPg->aData;  //Page data
  I64 iAddr = hdr + 1;  //Address of ptr to pc
  U8 *pTmp = &aData[iAddr];  //Temporary ptr into aData[]
  I64 pc = (pTmp[0] << 8) | pTmp[1];  //Address of a free slot
  I64 x;  //Excess size of the slot
  I64 maxPC = SqI32((pPg->pBt->usableSize - (nByte & 0xFFFFFFFF)) & 0xFFFFFFFF);  //Max address for a usable slot
  I64 size;  //Size of the free slot

  //assert( pc>0 );
  while (pc <= maxPC) {
    // EVIDENCE-OF: R-22710-53328 The third and fourth bytes of each
    //freeblock form a big-endian integer which is the size of the freeblock
    //in bytes, including the 4-byte header.
    pTmp = &aData[pc + 2];
    size = (pTmp[0] << 8) | pTmp[1];
    if ((x = size - nByte) >= 0) {
      if (x < 4) {
        // EVIDENCE-OF: R-11498-58022 In a well-formed b-tree page, the total
        //number of bytes in fragments may not exceed 60.
        if (aData[hdr + 7] > 57) {
          return 0;
        }

        // Remove the slot from the free-list. Update the number of
        //fragmented bytes within the page.
        MemCpy(&aData[iAddr],&aData[pc],2);
        aData[hdr + 7] += x & 0xFF;
        return &aData[pc];
      } else if (x + pc > maxPC) {
        // This slot extends off the end of the usable part of the page
        *pRc = sqlite3CorruptError(75953);
        return 0;
      } else {
        // The slot remains on the free-list. Reduce its size to account
        //for the portion used by the new allocation.
        (&aData[pc + 2])[0] = (x >> 8) & 0xFF;
        (&aData[pc + 2])[1] = x & 0xFF;
      }
      return &aData[pc + x];
    }
    iAddr = pc;
    pTmp = &aData[pc];
    pc = (pTmp[0] << 8) | pTmp[1];
    if (pc <= iAddr) {
      if (pc) {
        // The next slot in the chain comes before the current slot
        *pRc = sqlite3CorruptError(75968);
      }
      return 0;
    }
  }
  if (pc > maxPC + nByte - 4) {
    // The free slot chain extends off the end of the page
    *pRc = sqlite3CorruptError(75975);
  }
  return 0;
}

//Allocate nByte bytes of space from within the B-Tree page passed
//as the first argument. Write into *pIdx the index into pPage->aData[]
//of the first byte of allocated space. Return either SQLITE_OK or
//an error code (usually SQLITE_CORRUPT).
//The caller guarantees that there is sufficient space to make the
//allocation.  This routine might need to defragment in order to bring
//all the space together, however.  This routine will avoid using
//the first two bytes past the cell pointer area since presumably this
//allocation is being made in order to insert a new cell, so we will
//also end up needing a new cell pointer.
I32 allocateSpace(CMemPage *pPage, I32 nByte, I32 *pIdx)
{
  I64 sq_t1;
  I64 hdr = pPage->hdrOffset;  //Local cache of pPage->hdrOffset
  U8 *data = pPage->aData;  //Local cache of pPage->aData
  I64 top;  //First byte of cell content area
  I32 rc = SQLITE_OK;  //Integer return code
  U8 *pTmp;  //Temp ptr into data[]
  I64 gap;  //First byte of gap between cell pointers and cell content

  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  //assert( pPage->pBt );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( nByte>=0 );  //Minimum cell size is 4
  //assert( pPage->nFree>=nByte );
  //assert( pPage->nOverflow==0 );
  //assert( nByte < (int)(pPage->pBt->usableSize-8) );

  //assert( pPage->cellOffset == hdr + 12 - 4*pPage->leaf );
  gap = pPage->cellOffset + 2*pPage->nCell;
  //assert( gap<=65536 );
  // EVIDENCE-OF: R-29356-02391 If the database uses a 65536-byte page size
  //and the reserved space is zero (the usual value for reserved space)
  //then the cell content offset of an empty page wants to be 65536.
  //However, that integer is too large to be stored in a 2-byte unsigned
  //integer, so a value of 0 is used in its place.
  pTmp = &data[hdr + 5];
  top = (pTmp[0] << 8) | pTmp[1];
  if (gap > top) {
    if (top == 0 && pPage->pBt->usableSize == 65536) {
      top = 65536;
    } else {
      return sqlite3CorruptError(76023);
    }
  } else if (top > SqI32(pPage->pBt->usableSize)) {
    return sqlite3CorruptError(76026);
  }

  // If there is enough space between gap and top for one more cell pointer,
  //and if the freelist is not empty, then search the
  //freelist looking for a slot big enough to satisfy the request.
  if ((data[hdr + 2] || data[hdr + 1]) && gap + 2 <= top) {
    U8 *pSpace = pageFindSlot(pPage,nByte,&rc);
    if (pSpace) {
      I64 g2;
      //assert( pSpace+nByte<=data+pPage->pBt->usableSize );
      *pIdx = g2 = SqI32(pSpace - data);
      if (g2 <= gap) {
        return sqlite3CorruptError(76043);
      } else {
        return SQLITE_OK;
      }
    } else if (rc) {
      return rc;
    }
  }

  // The request could not be fulfilled using a freelist slot.  Check
  //to see if defragmentation is necessary.
  if (gap + 2 + nByte > top) {
    //assert( pPage->nCell>0 || CORRUPT_DB );
    //assert( pPage->nFree>=0 );
    if (4 < pPage->nFree - (2 + nByte)) {
      sq_t1 = 4;
    } else {
      sq_t1 = pPage->nFree - (2 + nByte);
    }
    rc = defragmentPage(pPage,sq_t1);
    if (rc) {
      return rc;
    }
    top = (((((&data[hdr + 5])[0] << 8) | (&data[hdr + 5])[1]) - 1) & 65535) + 1;
    //assert( gap+2+nByte<=top );
  }

  // Allocate memory from the gap in between the cell pointer array
  //and the cell content area.  The btreeComputeFreeSpace() call has already
  //validated the freelist.  Given that the freelist is valid, there
  //is no way that the allocation can extend off the end of the page.
  //The assert() below verifies the previous sentence.
  top -= nByte;
  (&data[hdr + 5])[0] = (top >> 8) & 0xFF;
  (&data[hdr + 5])[1] = top & 0xFF;
  //assert( top+nByte <= (int)pPage->pBt->usableSize );
  *pIdx = top;
  return SQLITE_OK;
}

//Return a section of the pPage->aData to the freelist.
//The first byte of the new free block is pPage->aData[iStart]
//and the size of the block is iSize bytes.
//Adjacent freeblocks are coalesced.
//Even though the freeblock list was checked by btreeComputeFreeSpace(),
//that routine will not detect overlap between cells or freeblocks.  Nor
//does it detect cells or freeblocks that encroach into the reserved bytes
//at the end of the page.  So do additional corruption checks inside this
//routine and return SQLITE_CORRUPT if any problems are found.
I32 freeSpace(CMemPage *pPage, I32 iStart, I32 iSize)
{
  I64 iPtr;  //Address of ptr to next freeblock
  I64 iFreeBlk;  //Address of the next freeblock
  I64 hdr;  //Page header size.  0 or 100
  I64 nFrag = 0;  //Reduction in fragmentation
  I64 iOrigSize = iSize;  //Original value of iSize
  I64 x;  //Offset to cell content area
  I64 iEnd = iStart + iSize;  //First byte past the iStart buffer
  U8 *data = pPage->aData;  //Page content
  U8 *pTmp;  //Temporary ptr into data[]

  //assert( pPage->pBt!=0 );
  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  //assert( CORRUPT_DB || iStart>=pPage->hdrOffset+6+pPage->childPtrSize );
  //assert( CORRUPT_DB || iEnd <= (int)pPage->pBt->usableSize );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( iSize>=4 );  //Minimum cell size is 4
  //assert( CORRUPT_DB || iStart<=(int)pPage->pBt->usableSize-4 );

  // The list of freeblocks must be in ascending order.  Find the
  //spot on the list where iStart should be inserted.
  hdr = pPage->hdrOffset;
  iPtr = hdr + 1;
  if (data[iPtr + 1] == 0 && data[iPtr] == 0) {
    iFreeBlk = 0;  //Shortcut for the case when the freelist is empty
  } else {
    while ((iFreeBlk = ((&data[iPtr])[0] << 8) | (&data[iPtr])[1]) < iStart) {
      if (iFreeBlk <= iPtr) {
        if (iFreeBlk == 0) {
          break;
        }  //TH3: corrupt082.100
        return sqlite3CorruptError(76122);
      }
      iPtr = iFreeBlk;
    }
    if (iFreeBlk > SqI32(pPage->pBt->usableSize) - 4) {
      // TH3: corrupt081.100
      return sqlite3CorruptError(76127);
    }
    //assert( iFreeBlk>iPtr || iFreeBlk==0 || CORRUPT_DB );

    // At this point:
    //   iFreeBlk:   First freeblock after iStart, or zero if none
    //   iPtr:       The address of a pointer to iFreeBlk

    //Check to see if iFreeBlk should be coalesced onto the end of iStart.
    if (iFreeBlk && iEnd + 3 >= iFreeBlk) {
      nFrag = iFreeBlk - iEnd;
      if (iEnd > iFreeBlk) {
        return sqlite3CorruptError(76139);
      }
      iEnd = iFreeBlk + (((&data[iFreeBlk + 2])[0] << 8) | (&data[iFreeBlk + 2])[1]);
      if (iEnd > SqI32(pPage->pBt->usableSize)) {
        return sqlite3CorruptError(76142);
      }
      iSize = iEnd - iStart;
      iFreeBlk = ((&data[iFreeBlk])[0] << 8) | (&data[iFreeBlk])[1];
    }

    // If iPtr is another freeblock (that is, if iPtr is not the freelist
    //pointer in the page header) then check to see if iStart should be
    //coalesced onto the end of iPtr.
    if (iPtr > hdr + 1) {
      I64 iPtrEnd = iPtr + (((&data[iPtr + 2])[0] << 8) | (&data[iPtr + 2])[1]);
      if (iPtrEnd + 3 >= iStart) {
        if (iPtrEnd > iStart) {
          return sqlite3CorruptError(76155);
        }
        nFrag += iStart - iPtrEnd;
        iSize = iEnd - iPtr;
        iStart = iPtr;
      }
    }
    if (nFrag > (data[hdr + 7] | 0)) {
      return sqlite3CorruptError(76161);
    }
    data[hdr + 7] -= nFrag & 0xFF;
  }
  pTmp = &data[hdr + 5];
  x = (pTmp[0] << 8) | pTmp[1];
  if (pPage->pBt->btsFlags & BTS_FAST_SECURE) {
    // Overwrite deleted information with zeros when the secure_delete
    //option is enabled
    MemSet(&data[iStart],0,iSize);
  }
  if (iStart <= x) {
    // The new freeblock is at the beginning of the cell content area,
    //so just extend the cell content area rather than create another
    //freelist entry
    if (iStart < x) {
      return sqlite3CorruptError(76175);
    }
    if (iPtr != hdr + 1) {
      return sqlite3CorruptError(76176);
    }
    (&data[hdr + 1])[0] = (iFreeBlk >> 8) & 0xFF;
    (&data[hdr + 1])[1] = iFreeBlk & 0xFF;
    (&data[hdr + 5])[0] = (iEnd >> 8) & 0xFF;
    (&data[hdr + 5])[1] = iEnd & 0xFF;
  } else {
    // Insert the new freeblock into the freelist
    (&data[iPtr])[0] = (iStart >> 8) & 0xFF;
    (&data[iPtr])[1] = iStart & 0xFF;
    (&data[iStart])[0] = (iFreeBlk >> 8) & 0xFF;
    (&data[iStart])[1] = iFreeBlk & 0xFF;
    //assert( iSize>=0 && iSize<=0xffff );
    (&data[iStart + 2])[0] = (iSize & 0xFFFF) >> 8;
    (&data[iStart + 2])[1] = iSize & 0xFFFF & 0xFF;
  }
  pPage->nFree += iOrigSize;
  return SQLITE_OK;
}

//Decode the flags byte (the first byte of the header) for a page
//and initialize fields of the MemPage structure accordingly.
//Only the following combinations are supported.  Anything different
//indicates a corrupt database files:
//        PTF_ZERODATA                             (0x02,  2)
//        PTF_LEAFDATA | PTF_INTKEY                (0x05,  5)
//        PTF_ZERODATA | PTF_LEAF                  (0x0a, 10)
//        PTF_LEAFDATA | PTF_INTKEY | PTF_LEAF     (0x0d, 13)
I32 decodeFlags(CMemPage *pPage, I32 flagByte)
{
  CBtShared *pBt;  //A copy of pPage->pBt

  //assert( pPage->hdrOffset==(pPage->pgno==1 ? 100 : 0) );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  pBt = pPage->pBt;
  pPage->max1bytePayload = pBt->max1bytePayload;
  if (flagByte >= (PTF_ZERODATA | PTF_LEAF)) {
    pPage->childPtrSize = 0;
    pPage->leaf = 1;
    if (flagByte == (PTF_LEAFDATA | PTF_INTKEY | PTF_LEAF)) {
      pPage->intKeyLeaf = 1;
      pPage->xCellSize = &cellSizePtrTableLeaf;
      pPage->xParseCell = &btreeParseCellPtr;
      pPage->intKey = 1;
      pPage->maxLocal = pBt->maxLeaf;
      pPage->minLocal = pBt->minLeaf;
    } else if (flagByte == (PTF_ZERODATA | PTF_LEAF)) {
      pPage->intKey = 0;
      pPage->intKeyLeaf = 0;
      pPage->xCellSize = &cellSizePtrIdxLeaf;
      pPage->xParseCell = &btreeParseCellPtrIndex;
      pPage->maxLocal = pBt->maxLocal;
      pPage->minLocal = pBt->minLocal;
    } else {
      pPage->intKey = 0;
      pPage->intKeyLeaf = 0;
      pPage->xCellSize = &cellSizePtrIdxLeaf;
      pPage->xParseCell = &btreeParseCellPtrIndex;
      return sqlite3CorruptError(76231);
    }
  } else {
    pPage->childPtrSize = 4;
    pPage->leaf = 0;
    if (flagByte == PTF_ZERODATA) {
      pPage->intKey = 0;
      pPage->intKeyLeaf = 0;
      pPage->xCellSize = &cellSizePtr;
      pPage->xParseCell = &btreeParseCellPtrIndex;
      pPage->maxLocal = pBt->maxLocal;
      pPage->minLocal = pBt->minLocal;
    } else if (flagByte == (PTF_LEAFDATA | PTF_INTKEY)) {
      pPage->intKeyLeaf = 0;
      pPage->xCellSize = &cellSizePtrNoPayload;
      pPage->xParseCell = &btreeParseCellPtrNoPayload;
      pPage->intKey = 1;
      pPage->maxLocal = pBt->maxLeaf;
      pPage->minLocal = pBt->minLeaf;
    } else {
      pPage->intKey = 0;
      pPage->intKeyLeaf = 0;
      pPage->xCellSize = &cellSizePtr;
      pPage->xParseCell = &btreeParseCellPtrIndex;
      return sqlite3CorruptError(76255);
    }
  }
  return SQLITE_OK;
}

//Compute the amount of freespace on the page.  In other words, fill
//in the pPage->nFree field.
I32 btreeComputeFreeSpace(CMemPage *pPage)
{
  I64 pc;  //Address of a freeblock within pPage->aData[]
  I64 hdr;  //Offset to beginning of page header
  U8 *data;  //Equal to pPage->aData
  I64 usableSize;  //Amount of usable space on each page
  I64 nFree;  //Number of unused bytes on the page
  I64 top;  //First byte of the cell content area
  I64 iCellFirst;  //First allowable cell or freeblock offset
  I64 iCellLast;  //Last possible cell or freeblock offset

  //assert( pPage->pBt!=0 );
  //assert( pPage->pBt->db!=0 );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pPage->pgno==sqlite3PagerPagenumber(pPage->pDbPage) );
  //assert( pPage == sqlite3PagerGetExtra(pPage->pDbPage) );
  //assert( pPage->aData == sqlite3PagerGetData(pPage->pDbPage) );
  //assert( pPage->isInit==1 );
  //assert( pPage->nFree<0 );

  usableSize = SqI32(pPage->pBt->usableSize);
  hdr = pPage->hdrOffset;
  data = pPage->aData;
  // EVIDENCE-OF: R-58015-48175 The two-byte integer at offset 5 designates
  //the start of the cell content area. A zero value for this integer is
  //interpreted as 65536.
  top = (((((&data[hdr + 5])[0] << 8) | (&data[hdr + 5])[1]) - 1) & 65535) + 1;
  iCellFirst = hdr + 8 + pPage->childPtrSize + 2*pPage->nCell;
  iCellLast = usableSize - 4;

  // Compute the total free space on the page
  //EVIDENCE-OF: R-23588-34450 The two-byte integer at offset 1 gives the
  //start of the first freeblock on the page, or is zero if there are no
  //freeblocks.
  pc = ((&data[hdr + 1])[0] << 8) | (&data[hdr + 1])[1];
  nFree = data[hdr + 7] + top;  //Init nFree to non-freeblock free space
  if (pc > 0) {
    I64 next;
    I64 size;
    if (pc < top) {
      // EVIDENCE-OF: R-55530-52930 In a well-formed b-tree page, there will
      //always be at least one cell before the first freeblock.
      return sqlite3CorruptError(76306);
    }
    while (1) {
      if (pc > iCellLast) {
        // Freeblock off the end of the page
        return sqlite3CorruptError(76311);
      }
      next = ((&data[pc])[0] << 8) | (&data[pc])[1];
      size = ((&data[pc + 2])[0] << 8) | (&data[pc + 2])[1];
      if (size < 4 && sqlite3FaultSim(422) == SQLITE_OK) {
        // Minimum freeblock size is 4.  Enable fault-sim 422 to disable this
        //check to reach interesting error states.  However, disabling this
        //check can cause assertion faults due to min-heap overflow.  All
        //fault-sims are for testing use only, but this one especially so.
        return sqlite3CorruptError(76320);
      }
      nFree = SqI32(((nFree & 0xFFFFFFFF) + size) & 0xFFFFFFFF);
      if (next < (((((pc & 0xFFFFFFFF) + size) & 0xFFFFFFFF) + 4) & 0xFFFFFFFF)) {
        break;
      }
      pc = SqI32(next);
    }
    if (next > 0) {
      // Freeblock not in ascending order
      return sqlite3CorruptError(76328);
    }
    if ((((pc & 0xFFFFFFFF) + size) & 0xFFFFFFFF) > (usableSize & 0xFFFFFFFF)) {
      // Last freeblock extends past page end
      return sqlite3CorruptError(76332);
    }
  }

  // At this point, nFree contains the sum of the offset to the start
  //of the cell-content area plus the number of free bytes within
  //the cell-content area. If this is greater than the usable-size
  //of the page, then the page must be corrupted. This check also
  //serves to verify that the offset to the start of the cell-content
  //area, according to the page header, lies within the page.
  if (nFree > usableSize || nFree < iCellFirst) {
    return sqlite3CorruptError(76344);
  }
  pPage->nFree = (nFree - iCellFirst) & 0xFFFF;
  return SQLITE_OK;
}

//Do additional sanity check after btreeInitPage() if
//PRAGMA cell_size_check=ON.  Raise a corruption error and
//leave the page uninitialized if any problems are found.
I32 btreeCellSizeCheck(CMemPage *pPage)
{
  I64 iCellFirst;  //First allowable cell or freeblock offset
  I64 iCellLast;  //Last possible cell or freeblock offset
  I64 i;  //Index into the cell pointer array
  I64 sz;  //Size of a cell
  I64 pc;  //Address of a freeblock within pPage->aData[]
  U8 *data;  //Equal to pPage->aData
  I64 usableSize;  //Maximum usable space on the page
  I64 cellOffset;  //Start of cell content area

  iCellFirst = pPage->cellOffset + 2*pPage->nCell;
  usableSize = SqI32(pPage->pBt->usableSize);
  iCellLast = usableSize - 4;
  data = pPage->aData;
  cellOffset = pPage->cellOffset;
  if (!pPage->leaf) {
    iCellLast--;
  }
  for (i = 0; i < (pPage->nCell | 0); i++) {
    pc = ((&data[cellOffset + i*2])[0] << 8) | (&data[cellOffset + i*2])[1];
    if (pc < iCellFirst || pc > iCellLast) {
      pPage->isInit = 0;
      return sqlite3CorruptError(76377);
    }
    sz = pPage->xCellSize(pPage,&data[pc]);
    if (pc + sz > usableSize) {
      pPage->isInit = 0;
      return sqlite3CorruptError(76383);
    }
  }
  return SQLITE_OK;
}

//Initialize the auxiliary information for a disk block.
//Return SQLITE_OK on success.  If we see that the page does
//not contain a well-formed database page, then return
//SQLITE_CORRUPT.  Note that a return of SQLITE_OK does not
//guarantee that the page is well-formed.  It only shows that
//we failed to detect any corruption.
I32 btreeInitPage(CMemPage *pPage)
{
  U8 *data;  //Equal to pPage->aData
  CBtShared *pBt;  //The main btree structure

  //assert( pPage->pBt!=0 );
  //assert( pPage->pBt->db!=0 );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pPage->pgno==sqlite3PagerPagenumber(pPage->pDbPage) );
  //assert( pPage == sqlite3PagerGetExtra(pPage->pDbPage) );
  //assert( pPage->aData == sqlite3PagerGetData(pPage->pDbPage) );
  //assert( pPage->isInit==0 );

  pBt = pPage->pBt;
  data = pPage->aData + pPage->hdrOffset;
  // EVIDENCE-OF: R-28594-02890 The one-byte flag at offset 0 indicating
  //the b-tree page type.
  if (decodeFlags(pPage,data[0])) {
    return sqlite3CorruptError(76415);
  }
  //assert( pBt->pageSize>=512 && pBt->pageSize<=65536 );
  pPage->maskPage = (pBt->pageSize - 1) & 0xFFFFFFFF & 0xFFFF;
  pPage->nOverflow = 0;
  pPage->cellOffset = pPage->hdrOffset + 8 + pPage->childPtrSize;
  pPage->aCellIdx = data + pPage->childPtrSize + 8;
  pPage->aDataEnd = pPage->aData + pBt->pageSize;
  pPage->aDataOfst = pPage->aData + pPage->childPtrSize;
  // EVIDENCE-OF: R-37002-32774 The two-byte integer at offset 3 gives the
  //number of cells on the page.
  pPage->nCell = ((&data[3])[0] << 8) | (&data[3])[1];
  if (pPage->nCell > ((pBt->pageSize - 8) & 0xFFFFFFFF)/6) {
    // To many cells for a single page.  The page must be corrupt
    return sqlite3CorruptError(76429);
  }
  // EVIDENCE-OF: R-24089-57979 If a page contains no cells (which is only
  //possible for a root page of a table that contains no rows) then the
  //offset to the cell content area will equal the page size minus the
  //bytes of reserved space.
  //assert( pPage->nCell>0
  //       || get2byteNotZero(&data[5])==(int)pBt->usableSize
  //       || CORRUPT_DB );
  pPage->nFree = -1;  //Indicate that this value is yet uncomputed
  pPage->isInit = 1;
  if (pBt->db->flags & SQLITE_CellSizeCk) {
    return btreeCellSizeCheck(pPage);
  }
  return SQLITE_OK;
}

//Set up a raw page so that it looks like a database page holding
//no entries.
U0 zeroPage(CMemPage *pPage, I32 flags)
{
  I64 sq_t1;
  U8 *data = pPage->aData;
  CBtShared *pBt = pPage->pBt;
  I64 hdr = pPage->hdrOffset;
  I64 first;

  //assert( sqlite3PagerPagenumber(pPage->pDbPage)==pPage->pgno || CORRUPT_DB );
  //assert( sqlite3PagerGetExtra(pPage->pDbPage) == (void*)pPage );
  //assert( sqlite3PagerGetData(pPage->pDbPage) == data );
  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  //assert( sqlite3_mutex_held(pBt->mutex) );
  if (pBt->btsFlags & BTS_FAST_SECURE) {
    MemSet(&data[hdr],0,(pBt->usableSize - (hdr & 0xFFFFFFFF)) & 0xFFFFFFFF);
  }
  data[hdr] = flags & 0xFF;
  if ((flags & PTF_LEAF) == 0) {
    sq_t1 = 12;
  } else {
    sq_t1 = 8;
  }
  first = hdr + sq_t1;
  MemSet(&data[hdr + 1],0,4);
  data[hdr + 7] = 0;
  (&data[hdr + 5])[0] = (pBt->usableSize >> 8) & 0xFF;
  (&data[hdr + 5])[1] = pBt->usableSize & 0xFF;
  pPage->nFree = (pBt->usableSize - (first & 0xFFFFFFFF)) & 0xFFFFFFFF & 0xFFFF;
  decodeFlags(pPage,flags);
  pPage->cellOffset = first & 0xFFFF;
  pPage->aDataEnd = &data[pBt->pageSize];
  pPage->aCellIdx = &data[first];
  pPage->aDataOfst = &data[pPage->childPtrSize];
  pPage->nOverflow = 0;
  //assert( pBt->pageSize>=512 && pBt->pageSize<=65536 );
  pPage->maskPage = (pBt->pageSize - 1) & 0xFFFFFFFF & 0xFFFF;
  pPage->nCell = 0;
  pPage->isInit = 1;
}

//Convert a DbPage obtained from the pager into a MemPage used by
//the btree layer.
CMemPage *btreePageFromDbPage(CPgHdr *pDbPage, U32 pgno, CBtShared *pBt)
{
  I64 sq_t1;
  CMemPage *pPage = sqlite3PagerGetExtra(pDbPage)(CMemPage *);
  if (pgno != pPage->pgno) {
    pPage->aData = sqlite3PagerGetData(pDbPage);
    pPage->pDbPage = pDbPage;
    pPage->pBt = pBt;
    pPage->pgno = pgno;
    if (pgno == 1) {
      sq_t1 = 100;
    } else {
      sq_t1 = 0;
    }
    pPage->hdrOffset = sq_t1;
  }
  //assert( pPage->aData==sqlite3PagerGetData(pDbPage) );
  return pPage;
}

//Get a page from the pager.  Initialize the MemPage.pBt and
//MemPage.aData elements if needed.  See also: btreeGetUnusedPage().
//If the PAGER_GET_NOCONTENT flag is set, it means that we do not care
//about the content of the page at this time.  So do not go to the disk
//to fetch the content.  Just fill in the content with zeros for now.
//If in the future we call sqlite3PagerWrite() on this page, that
//means we have started to be concerned about content and the disk
//read should occur at that point.
I32 btreeGetPage(CBtShared *pBt, U32 pgno, CMemPage **ppPage, I32 flags)
{
  I64 rc;
  CPgHdr *pDbPage;

  //assert( flags==0 || flags==PAGER_GET_NOCONTENT || flags==PAGER_GET_READONLY );
  //assert( sqlite3_mutex_held(pBt->mutex) );
  rc = sqlite3PagerGet(pBt->pPager,pgno,&pDbPage,flags);
  if (rc) {
    return rc;
  }
  *ppPage = btreePageFromDbPage(pDbPage,pgno,pBt);
  return SQLITE_OK;
}

//Retrieve a page from the pager cache. If the requested page is not
//already in the pager cache return NULL. Initialize the MemPage.pBt and
//MemPage.aData elements if needed.
CMemPage *btreePageLookup(CBtShared *pBt, U32 pgno)
{
  CPgHdr *pDbPage;
  //assert( sqlite3_mutex_held(pBt->mutex) );
  pDbPage = sqlite3PagerLookup(pBt->pPager,pgno);
  if (pDbPage) {
    return btreePageFromDbPage(pDbPage,pgno,pBt);
  }
  return 0;
}

//Return the size of the database file in pages. If there is any kind of
//error, return ((unsigned int)-1).
U32 btreePagecount(CBtShared *pBt)
{
  return pBt->nPage;
}

U32 sqlite3BtreeLastPage(CBtree *p)
{
  //assert( sqlite3BtreeHoldsMutex(p) );
  return btreePagecount(p->pBt);
}

//Get a page from the pager and initialize it.
I32 getAndInitPage(CBtShared *pBt, U32 pgno, CMemPage **ppPage, I32 bReadOnly)
{
  I64 rc;
  CPgHdr *pDbPage;
  CMemPage *pPage;
  //assert( sqlite3_mutex_held(pBt->mutex) );

  if (pgno > btreePagecount(pBt)) {
    *ppPage = 0;
    return sqlite3CorruptError(76572);
  }
  rc = sqlite3PagerGet(pBt->pPager,pgno,&pDbPage,bReadOnly);
  if (rc) {
    *ppPage = 0;
    return rc;
  }
  pPage = sqlite3PagerGetExtra(pDbPage)(CMemPage *);
  if (pPage->isInit == 0) {
    btreePageFromDbPage(pDbPage,pgno,pBt);
    rc = btreeInitPage(pPage);
    if (rc != SQLITE_OK) {
      releasePage(pPage);
      *ppPage = 0;
      return rc;
    }
  }
  //assert( pPage->pgno==pgno || CORRUPT_DB );
  //assert( pPage->aData==sqlite3PagerGetData(pDbPage) );
  *ppPage = pPage;
  return SQLITE_OK;
}

//Release a MemPage.  This should be called once for each prior
//call to btreeGetPage.
//Page1 is a special case and must be released using releasePageOne().
U0 releasePageNotNull(CMemPage *pPage)
{
  //assert( pPage->aData );
  //assert( pPage->pBt );
  //assert( pPage->pDbPage!=0 );
  //assert( sqlite3PagerGetExtra(pPage->pDbPage) == (void*)pPage );
  //assert( sqlite3PagerGetData(pPage->pDbPage)==pPage->aData );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  sqlite3PagerUnrefNotNull(pPage->pDbPage);
}

U0 releasePage(CMemPage *pPage)
{
  if (pPage) {
    releasePageNotNull(pPage);
  }
}

U0 releasePageOne(CMemPage *pPage)
{
  //assert( pPage!=0 );
  //assert( pPage->aData );
  //assert( pPage->pBt );
  //assert( pPage->pDbPage!=0 );
  //assert( sqlite3PagerGetExtra(pPage->pDbPage) == (void*)pPage );
  //assert( sqlite3PagerGetData(pPage->pDbPage)==pPage->aData );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  sqlite3PagerUnrefPageOne(pPage->pDbPage);
}

//Get an unused page.
//This works just like btreeGetPage() with the addition:
//  *  If the page is already in use for some other purpose, immediately
//     release it and return an SQLITE_CURRUPT error.
//  *  Make sure the isInit flag is clear
I32 btreeGetUnusedPage(CBtShared *pBt, U32 pgno, CMemPage **ppPage, I32 flags)
{
  I64 rc = btreeGetPage(pBt,pgno,ppPage,flags);
  if (rc == SQLITE_OK) {
    if (sqlite3PagerPageRefcount((*ppPage)->pDbPage) > 1) {
      releasePage(*ppPage);
      *ppPage = 0;
      return sqlite3CorruptError(76644);
    }
    (*ppPage)->isInit = 0;
  } else {
    *ppPage = 0;
  }
  return rc;
}

//During a rollback, when the pager reloads information into the cache
//so that the cache is restored to its original state at the start of
//the transaction, for each page restored this routine is called.
//This routine needs to reset the extra data section at the end of the
//page to agree with the restored data.
U0 pageReinit(CPgHdr *pData)
{
  CMemPage *pPage;
  pPage = sqlite3PagerGetExtra(pData)(CMemPage *);
  //assert( sqlite3PagerPageRefcount(pData)>0 );
  if (pPage->isInit) {
    //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
    pPage->isInit = 0;
    if (sqlite3PagerPageRefcount(pData) > 1) {
      // pPage might not be a btree page;  it might be an overflow page
      //or ptrmap page or a free page.  In those cases, the following
      //call to btreeInitPage() will likely return SQLITE_CORRUPT.
      //But no harm is done by this.  And it is very important that
      //btreeInitPage() be called on every btree page so we make
      //the call for every page that comes in for re-initializing.
      btreeInitPage(pPage);
    }
  }
}

//Invoke the busy handler for a btree.
I32 btreeInvokeBusyHandler(U8 *pArg)
{
  CBtShared *pBt = pArg(CBtShared *);
  //assert( pBt->db );
  //assert( sqlite3_mutex_held(pBt->db->mutex) );
  return sqlite3InvokeBusyHandler(&pBt->db->busyHandler);
}

//Open a database file.
//zFilename is the name of the database file.  If zFilename is NULL
//then an ephemeral database is created.  The ephemeral database might
//be exclusively in memory, or it might use a disk-based memory cache.
//Either way, the ephemeral database will be automatically deleted
//when sqlite3BtreeClose() is called.
//If zFilename is ":memory:" then an in-memory database is created
//that is automatically destroyed when it is closed.
//The "flags" parameter is a bitmask that might contain bits like
//BTREE_OMIT_JOURNAL and/or BTREE_MEMORY.
//If the database is already opened in the same database connection
//and we are in shared cache mode, then the open will fail with an
//SQLITE_CONSTRAINT error.  We cannot allow two or more BtShared
//objects in the same database connection since doing so will lead
//to problems with locking.
I32 sqlite3BtreeOpen(Csqlite3_vfs *pVfs, U8 *zFilename, Csqlite3 *db, CBtree **ppBtree, I32 flags,
    I32 vfsFlags)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  I64 sq_t5;
  I64 sq_t6;
  CBtShared *pBt = 0;  //Shared part of btree structure
  CBtree *p;  //Handle to return
  Csqlite3_mutex *mutexOpen = 0;  //Prevents a race condition. Ticket #3537
  I64 rc = SQLITE_OK;  //Result code from this function
  I64 nReserve;  //Byte of unused space on each page
  U8 zDbHeader[100];  //Database header content

  // True if opening an ephemeral, temporary database
  I64 isTempDb;
  if (zFilename == 0 || zFilename[0] == 0) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  isTempDb = sq_t1;

  // Set the variable isMemdb to true for an in-memory database, or
  //false for a file-based database.

  I64 isMemdb;
  if ((zFilename && SqStrCmp(zFilename,":memory:") == 0) || (isTempDb && sqlite3TempInMemory(db)) ||
      (vfsFlags & SQLITE_OPEN_MEMORY) != 0) {
    sq_t2 = 1;
  } else {
    sq_t2 = 0;
  }
  isMemdb = sq_t2;

  //assert( db!=0 );
  //assert( pVfs!=0 );
  //assert( sqlite3_mutex_held(db->mutex) );
  //assert( (flags&0xff)==flags );  //flags fit in 8 bits

  // Only a BTREE_SINGLE database can be BTREE_UNORDERED
  //assert( (flags & BTREE_UNORDERED)==0 || (flags & BTREE_SINGLE)!=0 );

  // A BTREE_SINGLE database is always a temporary and/or ephemeral
  //assert( (flags & BTREE_SINGLE)==0 || isTempDb );

  if (isMemdb) {
    flags |= BTREE_MEMORY;
  }
  if ((vfsFlags & SQLITE_OPEN_MAIN_DB) != 0 && (isMemdb || isTempDb)) {
    vfsFlags = (vfsFlags & -257) | SQLITE_OPEN_TEMP_DB;
  }
  p = sqlite3MallocZero(sizeof(CBtree));
  if (!p) {
    return SQLITE_NOMEM_BKPT;
  }
  p->inTrans = TRANS_NONE;
  p->db = db;

  if (pBt == 0) {
    //The following asserts make sure that structures used by the btree are
    //the right size.  This is to guard against size changes that result
    //when compiling on a different architecture.
    //assert( sizeof(i64)==8 );
    //assert( sizeof(u64)==8 );
    //assert( sizeof(u32)==4 );
    //assert( sizeof(u16)==2 );
    //assert( sizeof(Pgno)==4 );

    // Suppress false-positive compiler warning from PVS-Studio
    MemSet(&zDbHeader[16],0,8);

    pBt = sqlite3MallocZero(sizeof(CBtShared));
    if (pBt == 0) {
      rc = SQLITE_NOMEM_BKPT;
      goto btree_open_out;
    }
    rc = sqlite3PagerOpen(pVfs,&pBt->pPager,zFilename,sizeof(CMemPage),flags,vfsFlags,&pageReinit);
    if (rc == SQLITE_OK) {
      sqlite3PagerSetMmapLimit(pBt->pPager,db->szMmap);
      rc = sqlite3PagerReadFileheader(pBt->pPager,100,zDbHeader);
    }
    if (rc != SQLITE_OK) {
      goto btree_open_out;
    }
    pBt->openFlags = flags & 0xFF;
    pBt->db = db;
    sqlite3PagerSetBusyHandler(pBt->pPager,&btreeInvokeBusyHandler,pBt);
    p->pBt = pBt;

    pBt->pCursor = 0;
    pBt->pPage1 = 0;
    if (sqlite3PagerIsreadonly(pBt->pPager)) {
      pBt->btsFlags |= BTS_READ_ONLY;
    }

    // EVIDENCE-OF: R-51873-39618 The page size for a database file is
    //determined by the 2-byte integer located at an offset of 16 bytes from
    //the beginning of the database file.
    pBt->pageSize = (zDbHeader[16] << 8) | (zDbHeader[17] << 16);
    if (pBt->pageSize < 512 || pBt->pageSize > SQLITE_MAX_PAGE_SIZE ||
        ((pBt->pageSize - 1) & 0xFFFFFFFF & pBt->pageSize) != 0) {
      pBt->pageSize = 0;
      // If the magic name ":memory:" will create an in-memory database, then
      //leave the autoVacuum mode at 0 (do not auto-vacuum), even if
      //SQLITE_DEFAULT_AUTOVACUUM is true. On the other hand, if
      //SQLITE_OMIT_MEMORYDB has been defined, then ":memory:" is just a
      //regular file-name. In this case the auto-vacuum applies as per normal.
      if (zFilename && !isMemdb) {
        if (SQLITE_DEFAULT_AUTOVACUUM) {
          sq_t3 = 1;
        } else {
          sq_t3 = 0;
        }
        pBt->autoVacuum = sq_t3;
        if (SQLITE_DEFAULT_AUTOVACUUM == 2) {
          sq_t4 = 1;
        } else {
          sq_t4 = 0;
        }
        pBt->incrVacuum = sq_t4;
      }
      nReserve = 0;
    } else {
      // EVIDENCE-OF: R-37497-42412 The size of the reserved region is
      //determined by the one-byte unsigned integer found at an offset of 20
      //into the database file header.
      nReserve = zDbHeader[20];
      pBt->btsFlags |= BTS_PAGESIZE_FIXED;
      if (sqlite3Get4byte(&zDbHeader[36 + 4*4])) {
        sq_t5 = 1;
      } else {
        sq_t5 = 0;
      }
      pBt->autoVacuum = sq_t5;
      if (sqlite3Get4byte(&zDbHeader[36 + 7*4])) {
        sq_t6 = 1;
      } else {
        sq_t6 = 0;
      }
      pBt->incrVacuum = sq_t6;
    }
    rc = sqlite3PagerSetPagesize(pBt->pPager,&pBt->pageSize,nReserve);
    if (rc) {
      goto btree_open_out;
    }
    pBt->usableSize = (pBt->pageSize - nReserve) & 0xFFFFFFFF;
    //assert( (pBt->pageSize & 7)==0 );  //8-byte alignment of pageSize

  }

  *ppBtree = p;

btree_open_out:
  if (rc != SQLITE_OK) {
    if (pBt && pBt->pPager) {
      sqlite3PagerClose(pBt->pPager,0);
    }
    sqlite3_free(pBt);
    sqlite3_free(p);
    *ppBtree = 0;
  } else {
    Csqlite3_file *pFile;

    // If the B-Tree was successfully opened, set the pager-cache size to the
    //default value. Except, when opening on an existing shared pager-cache,
    //do not change the pager-cache size.
    if (sqlite3BtreeSchema(p,0,0) == 0) {
      sqlite3BtreeSetCacheSize(p,SQLITE_DEFAULT_CACHE_SIZE);
    }

    pFile = sqlite3PagerFile(pBt->pPager);
    if (pFile->pMethods) {
      sqlite3OsFileControlHint(pFile,SQLITE_FCNTL_PDB,(&pBt->db)(U8 *));
    }
  }
  if (mutexOpen) {
    //assert( sqlite3_mutex_held(mutexOpen) );
  }
  //assert( rc!=SQLITE_OK || sqlite3BtreeConnectionCount(*ppBtree)>0 );
  return rc;
}

//Decrement the BtShared.nRef counter.  When it reaches zero,
//remove the BtShared structure from the sharing list.  Return
//true if the BtShared.nRef counter reaches zero and return
//false if it is still positive.
I32 removeFromSharingList(CBtShared *pBt)
{
  no_warn pBt;
  return 1;
}

//Make sure pBt->pTmpSpace points to an allocation of
//MX_CELL_SIZE(pBt) bytes with a 4-byte prefix for a left-child
//pointer.
I32 allocateTempSpace(CBtShared *pBt)
{
  //assert( pBt!=0 );
  //assert( pBt->pTmpSpace==0 );
  // This routine is called only by btreeCursor() when allocating the
  //first write cursor for the BtShared object
  //assert( pBt->pCursor!=0 && (pBt->pCursor->curFlags & BTCF_WriteFlag)!=0 );
  pBt->pTmpSpace = sqlite3PageMalloc(SqI32(pBt->pageSize));
  if (pBt->pTmpSpace == 0) {
    CBtCursor *pCur = pBt->pCursor;
    pBt->pCursor = pCur->pNext;  //Unlink the cursor
    MemSet(pCur,0,sizeof(CBtCursor));
    return SQLITE_NOMEM_BKPT;
  }

  // One of the uses of pBt->pTmpSpace is to format cells before
  //inserting them into a leaf page (function fillInCell()). If
  //a cell is less than 4 bytes in size, it is rounded up to 4 bytes
  //by the various routines that manipulate binary cells. Which
  //can mean that fillInCell() only initializes the first 2 or 3
  //bytes of pTmpSpace, but that the first 4 bytes are copied from
  //it into a database page. This is not actually a problem, but it
  //does cause a valgrind error when the 1 or 2 bytes of uninitialized
  //data is passed to system call write(). So to avoid this error,
  //zero the first 4 bytes of temp space here.

  //Also:  Provide four bytes of initialized space before the
  //beginning of pTmpSpace as an area available to prepend the
  //left-child pointer to the beginning of a cell.
  MemSet(pBt->pTmpSpace,0,8);
  pBt->pTmpSpace += 4;
  return SQLITE_OK;
}

//Free the pBt->pTmpSpace allocation
U0 freeTempSpace(CBtShared *pBt)
{
  if (pBt->pTmpSpace) {
    pBt->pTmpSpace -= 4;
    sqlite3PageFree(pBt->pTmpSpace);
    pBt->pTmpSpace = 0;
  }
}

//Close an open database and invalidate all cursors.
I32 sqlite3BtreeClose(CBtree *p)
{
  CBtShared *pBt = p->pBt;

  // Close all cursors opened via this handle.
  //assert( sqlite3_mutex_held(p->db->mutex) );

  // Verify that no other cursors have this Btree open

  // Rollback any active transaction and free the handle structure.
  //The call to sqlite3BtreeRollback() drops any table-locks held by
  //this handle.
  sqlite3BtreeRollback(p,SQLITE_OK,0);

  // If there are still other outstanding references to the shared-btree
  //structure, return now. The remainder of this procedure cleans
  //up the shared-btree.
  //assert( p->wantToLock==0 && p->locked==0 );
  if (!p->sharable || removeFromSharingList(pBt)) {
    // The pBt is no longer on the sharing list, so we can access
    //it without having to hold the mutex.

    //Clean out and delete the BtShared object.
    //assert( !pBt->pCursor );
    sqlite3PagerClose(pBt->pPager,p->db);
    if (pBt->xFreeSchema && pBt->pSchema) {
      pBt->xFreeSchema(pBt->pSchema);
    }
    sqlite3DbFree(0,pBt->pSchema);
    freeTempSpace(pBt);
    sqlite3_free(pBt);
  }

  sqlite3_free(p);
  return SQLITE_OK;
}

//Change the "soft" limit on the number of pages in the cache.
//Unused and unmodified pages will be recycled when the number of
//pages in the cache exceeds this soft limit.  But the size of the
//cache is allowed to grow larger than this limit if it contains
//dirty pages or pages still in active use.
I32 sqlite3BtreeSetCacheSize(CBtree *p, I32 mxPage)
{
  CBtShared *pBt = p->pBt;
  //assert( sqlite3_mutex_held(p->db->mutex) );
  sqlite3PagerSetCachesize(pBt->pPager,mxPage);
  return SQLITE_OK;
}

//Change the "spill" limit on the number of pages in the cache.
//If the number of pages exceeds this limit during a write transaction,
//the pager might attempt to "spill" pages to the journal early in
//order to free up memory.
//The value returned is the current spill size.  If zero is passed
//as an argument, no changes are made to the spill size setting, so
//using mxPage of 0 is a way to query the current spill size.
I32 sqlite3BtreeSetSpillSize(CBtree *p, I32 mxPage)
{
  CBtShared *pBt = p->pBt;
  I64 res;
  //assert( sqlite3_mutex_held(p->db->mutex) );
  res = sqlite3PagerSetSpillsize(pBt->pPager,mxPage);
  return res;
}

//Change the way data is synced to disk in order to increase or decrease
//how well the database resists damage due to OS crashes and power
//failures.  Level 1 is the same as asynchronous (no syncs() occur and
//there is a high probability of damage)  Level 2 is the default.  There
//is a very low but non-zero probability of damage.  Level 3 reduces the
//probability of damage to near zero but with a write performance reduction.
I32 sqlite3BtreeSetPagerFlags(CBtree *p, U32 pgFlags)
{
  CBtShared *pBt = p->pBt;
  //assert( sqlite3_mutex_held(p->db->mutex) );
  sqlite3PagerSetFlags(pBt->pPager,pgFlags);
  return SQLITE_OK;
}

//Change the default pages size and the number of reserved bytes per page.
//Or, if the page size has already been fixed, return SQLITE_READONLY
//without changing anything.
//The page size must be a power of 2 between 512 and 65536.  If the page
//size supplied does not meet this constraint then the page size is not
//changed.
//Page sizes are constrained to be a power of two so that the region
//of the database file used for locking (beginning at PENDING_BYTE,
//the first byte past the 1GB boundary, 0x40000000) needs to occur
//at the beginning of a page.
//If parameter nReserve is less than zero, then the number of reserved
//bytes per page is left unchanged.
//If the iFix!=0 then the BTS_PAGESIZE_FIXED flag is set so that the page size
//and autovacuum mode can no longer be changed.
I32 sqlite3BtreeSetPageSize(CBtree *p, I32 pageSize, I32 nReserve, I32 iFix)
{
  I64 rc = SQLITE_OK;
  I64 x;
  CBtShared *pBt = p->pBt;
  //assert( nReserve>=0 && nReserve<=255 );
  pBt->nReserveWanted = nReserve & 0xFF;
  x = SqI32((pBt->pageSize - pBt->usableSize) & 0xFFFFFFFF);
  if (x == nReserve && (pageSize == 0 || (pageSize & 0xFFFFFFFF) == pBt->pageSize)) {
    return SQLITE_OK;
  }
  if (nReserve < x) {
    nReserve = x;
  }
  if (pBt->btsFlags & BTS_PAGESIZE_FIXED) {
    return SQLITE_READONLY;
  }
  //assert( nReserve>=0 && nReserve<=255 );
  if (pageSize >= 512 && pageSize <= SQLITE_MAX_PAGE_SIZE && ((pageSize - 1) & pageSize) == 0) {
    //assert( (pageSize & 7)==0 );
    //assert( !pBt->pCursor );
    if (nReserve > 32 && pageSize == 512) {
      pageSize = 1024;
    }
    pBt->pageSize = pageSize & 0xFFFFFFFF;
    freeTempSpace(pBt);
  }
  rc = sqlite3PagerSetPagesize(pBt->pPager,&pBt->pageSize,nReserve);
  pBt->usableSize = (pBt->pageSize - (nReserve & 0xFFFF)) & 0xFFFFFFFF;
  if (iFix) {
    pBt->btsFlags |= BTS_PAGESIZE_FIXED;
  }
  return rc;
}

//Return the currently defined page size
I32 sqlite3BtreeGetPageSize(CBtree *p)
{
  return SqI32(p->pBt->pageSize);
}

//This function is similar to sqlite3BtreeGetReserve(), except that it
//may only be called if it is guaranteed that the b-tree mutex is already
//held.
//This is useful in one special case in the backup API code where it is
//known that the shared b-tree mutex is held, but the mutex on the
//database handle that owns *p is not. In this case if sqlite3BtreeEnter()
//were to be called, it might collide with some other operation on the
//database handle that owns *p, causing undefined behavior.
I32 sqlite3BtreeGetReserveNoMutex(CBtree *p)
{
  I64 n;
  //assert( sqlite3_mutex_held(p->pBt->mutex) );
  n = SqI32((p->pBt->pageSize - p->pBt->usableSize) & 0xFFFFFFFF);
  return n;
}

//Return the number of bytes of space at the end of every page that
//are intentionally left unused.  This is the "reserved" space that is
//sometimes used by extensions.
//The value returned is the larger of the current reserve size and
//the latest reserve size requested by SQLITE_FILECTRL_RESERVE_BYTES.
//The amount of reserve can only grow - never shrink.
I32 sqlite3BtreeGetRequestedReserve(CBtree *p)
{
  I64 n1;
  I64 n2;
  n1 = p->pBt->nReserveWanted;
  n2 = sqlite3BtreeGetReserveNoMutex(p);
  if (n1 > n2) {
    return n1;
  }
  return n2;
}

//Set the maximum page count for a database if mxPage is positive.
//No changes are made if mxPage is 0 or negative.
//Regardless of the value of mxPage, return the maximum page count.
U32 sqlite3BtreeMaxPageCount(CBtree *p, U32 mxPage)
{
  I64 n;
  n = sqlite3PagerMaxPageCount(p->pBt->pPager,mxPage);
  return n;
}

//Change the values for the BTS_SECURE_DELETE and BTS_OVERWRITE flags:
//   newFlag==0       Both BTS_SECURE_DELETE and BTS_OVERWRITE are cleared
//   newFlag==1       BTS_SECURE_DELETE set and BTS_OVERWRITE is cleared
//   newFlag==2       BTS_SECURE_DELETE cleared and BTS_OVERWRITE is set
//   newFlag==(-1)    No changes
//This routine acts as a query if newFlag is less than zero
//With BTS_OVERWRITE set, deleted content is overwritten by zeros, but
//freelist leaf pages are not written back to the database.  Thus in-page
//deleted content is cleared, but freelist deleted content is not.
//With BTS_SECURE_DELETE, operation is like BTS_OVERWRITE with the addition
//that freelist leaf pages are written back into the database, increasing
//the amount of disk I/O.
I32 sqlite3BtreeSecureDelete(CBtree *p, I32 newFlag)
{
  I64 b;
  if (p == 0) {
    return 0;
  }
  //assert( BTS_OVERWRITE==BTS_SECURE_DELETE*2 );
  //assert( BTS_FAST_SECURE==(BTS_OVERWRITE|BTS_SECURE_DELETE) );
  if (newFlag >= 0) {
    p->pBt->btsFlags &= -13;
    p->pBt->btsFlags |= (BTS_SECURE_DELETE*newFlag) & 0xFFFF;
  }
  b = (p->pBt->btsFlags & BTS_FAST_SECURE)/BTS_SECURE_DELETE;
  return b;
}

//Change the 'auto-vacuum' property of the database. If the 'autoVacuum'
//parameter is non-zero, then auto-vacuum mode is enabled. If zero, it
//is disabled. The default value for the auto-vacuum property is
//determined by the SQLITE_DEFAULT_AUTOVACUUM macro.
I32 sqlite3BtreeSetAutoVacuum(CBtree *p, I32 autoVacuum)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;

  CBtShared *pBt = p->pBt;
  I64 rc = SQLITE_OK;
  I64 av = autoVacuum & 0xFF;

  if ((pBt->btsFlags & BTS_PAGESIZE_FIXED) != 0) {
    if (av) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    if (sq_t1 != pBt->autoVacuum) {
      sq_t2 = 1;
    } else {
      sq_t2 = 0;
    }
  } else {
    sq_t2 = 0;
  }
  if (sq_t2) {
    rc = SQLITE_READONLY;
  } else {
    if (av) {
      sq_t3 = 1;
    } else {
      sq_t3 = 0;
    }
    pBt->autoVacuum = sq_t3;
    if (av == 2) {
      sq_t4 = 1;
    } else {
      sq_t4 = 0;
    }
    pBt->incrVacuum = sq_t4;
  }
  return rc;
}

//Return the value of the 'auto-vacuum' property. If auto-vacuum is
//enabled 1 is returned. Otherwise 0.
I32 sqlite3BtreeGetAutoVacuum(CBtree *p)
{
  I64 sq_t1;

  I64 rc;
  if (!p->pBt->autoVacuum) {
    rc = BTREE_AUTOVACUUM_NONE;
  } else {
    if (!p->pBt->incrVacuum) {
      sq_t1 = BTREE_AUTOVACUUM_FULL;
    } else {
      sq_t1 = BTREE_AUTOVACUUM_INCR;
    }
    rc = sq_t1;
  }
  return rc;
}

//Get a reference to pPage1 of the database file.  This will
//also acquire a readlock on that file.
//SQLITE_OK is returned on success.  If the file is not a
//well-formed database file, then SQLITE_CORRUPT is returned.
//SQLITE_BUSY is returned if the database is locked.  SQLITE_NOMEM
//is returned if we run out of memory.
I32 lockBtree(CBtShared *pBt)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 rc;  //Result code from subfunctions
  CMemPage *pPage1;  //Page 1 of the database file
  I64 nPage;  //Number of pages in the database
  U32 nPageFile = 0;  //Number of pages in the database file

  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( pBt->pPage1==0 );
  rc = sqlite3PagerSharedLock(pBt->pPager);
  if (rc != SQLITE_OK) {
    return rc;
  }
  rc = btreeGetPage(pBt,1,&pPage1,0);
  if (rc != SQLITE_OK) {
    return rc;
  }

  // Do some checking to help insure the file we opened really is
  //a valid database file.
  nPage = sqlite3Get4byte(28 + pPage1->aData);
  sqlite3PagerPagecount(pBt->pPager,(&nPageFile)(I32 *));
  if (nPage == 0 || SqMemCmp(24 + pPage1->aData,92 + pPage1->aData,4) != 0) {
    nPage = nPageFile;
  }
  if ((pBt->db->flags & SQLITE_ResetDatabase) != 0) {
    nPage = 0;
  }
  if (nPage > 0) {
    I64 pageSize;
    I64 usableSize;
    U8 *page1 = pPage1->aData;
    rc = SQLITE_NOTADB;
    // EVIDENCE-OF: R-43737-39999 Every valid SQLite database file begins
    //with the following 16 bytes (in hex): 53 51 4c 69 74 65 20 66 6f 72 6d
    //61 74 20 33 00.
    if (SqMemCmp(page1,zMagicHeader,16) != 0) {
      goto page1_init_failed;
    }

    if (page1[18] > 1) {
      pBt->btsFlags |= BTS_READ_ONLY;
    }
    if (page1[19] > 1) {
      goto page1_init_failed;
    }

    // EVIDENCE-OF: R-15465-20813 The maximum and minimum embedded payload
    //fractions and the leaf payload fraction values must be 64, 32, and 32.

    //The original design allowed these amounts to vary, but as of
    //version 3.6.0, we require them to be fixed.
    if (SqMemCmp(&page1[21],"@  ",3) != 0) {
      goto page1_init_failed;
    }
    // EVIDENCE-OF: R-51873-39618 The page size for a database file is
    //determined by the 2-byte integer located at an offset of 16 bytes from
    //the beginning of the database file.
    pageSize = (page1[16] << 8) | (page1[17] << 16);
    // EVIDENCE-OF: R-25008-21688 The size of a page is a power of two
    //between 512 and 65536 inclusive.
    if (((pageSize - 1) & 0xFFFFFFFF & pageSize) != 0 || pageSize > SQLITE_MAX_PAGE_SIZE ||
        pageSize <= 256) {
      goto page1_init_failed;
    }
    //assert( (pageSize & 7)==0 );
    // EVIDENCE-OF: R-59310-51205 The "reserved space" size in the 1-byte
    //integer at offset 20 is the number of bytes of space at the end of
    //each page to reserve for extensions.

    //EVIDENCE-OF: R-37497-42412 The size of the reserved region is
    //determined by the one-byte unsigned integer found at an offset of 20
    //into the database file header.
    usableSize = (pageSize - page1[20]) & 0xFFFFFFFF;
    if (pageSize != pBt->pageSize) {
      // After reading the first page of the database assuming a page size
      //of BtShared.pageSize, we have discovered that the page-size is
      //actually pageSize. Unlock the database, leave pBt->pPage1 at
      //zero and return SQLITE_OK. The caller will call this function
      //again with the correct page-size.
      releasePageOne(pPage1);
      pBt->usableSize = usableSize;
      pBt->pageSize = pageSize;
      pBt->btsFlags |= BTS_PAGESIZE_FIXED;
      freeTempSpace(pBt);
      rc = sqlite3PagerSetPagesize(pBt->pPager,&pBt->pageSize,
          SqI32((pageSize - usableSize) & 0xFFFFFFFF));
      return rc;
    }
    if (nPage > nPageFile) {
      if (sqlite3WritableSchema(pBt->db) == 0) {
        rc = sqlite3CorruptError(77587);
        goto page1_init_failed;
      } else {
        nPage = nPageFile;
      }
    }
    // EVIDENCE-OF: R-28312-64704 However, the usable size is not allowed to
    //be less than 480. In other words, if the page size is 512, then the
    //reserved space size cannot exceed 32.
    if (usableSize < 480) {
      goto page1_init_failed;
    }
    pBt->btsFlags |= BTS_PAGESIZE_FIXED;
    pBt->pageSize = pageSize;
    pBt->usableSize = usableSize;
    if (sqlite3Get4byte(&page1[36 + 4*4])) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    pBt->autoVacuum = sq_t1;
    if (sqlite3Get4byte(&page1[36 + 7*4])) {
      sq_t2 = 1;
    } else {
      sq_t2 = 0;
    }
    pBt->incrVacuum = sq_t2;
  }

  // maxLocal is the maximum amount of payload to store locally for
  //a cell.  Make sure it is small enough so that at least minFanout
  //cells can will fit on one page.  We assume a 10-byte page header.
  //Besides the payload, the cell must store:
  //    2-byte pointer to the cell
  //    4-byte child pointer
  //    9-byte nKey value
  //    4-byte nData value
  //    4-byte overflow page pointer
  //So a cell consists of a 2-byte pointer, a header which is as much as
  //17 bytes long, 0 to N bytes of payload, and an optional 4 byte overflow
  //page pointer.
  pBt->maxLocal = (((((pBt->usableSize - 12) & 0xFFFFFFFF)*64) & 0xFFFFFFFF)/255 - 23) & 0xFFFFFFFF & 0xFFFF;
  pBt->minLocal = (((((pBt->usableSize - 12) & 0xFFFFFFFF)*32) & 0xFFFFFFFF)/255 - 23) & 0xFFFFFFFF & 0xFFFF;
  pBt->maxLeaf = (pBt->usableSize - 35) & 0xFFFFFFFF & 0xFFFF;
  pBt->minLeaf = (((((pBt->usableSize - 12) & 0xFFFFFFFF)*32) & 0xFFFFFFFF)/255 - 23) & 0xFFFFFFFF & 0xFFFF;
  if (pBt->maxLocal > 127) {
    pBt->max1bytePayload = 127;
  } else {
    pBt->max1bytePayload = pBt->maxLocal & 0xFF;
  }
  //assert( pBt->maxLeaf + 23 <= MX_CELL_SIZE(pBt) );
  pBt->pPage1 = pPage1;
  pBt->nPage = nPage;
  return SQLITE_OK;

page1_init_failed:
  releasePageOne(pPage1);
  pBt->pPage1 = 0;
  return rc;
}

//If there are no outstanding cursors and we are not in the middle
//of a transaction but there is a read lock on the database, then
//this routine unrefs the first page of the database file which
//has the effect of releasing the read lock.
//If there is a transaction in progress, this routine is a no-op.
U0 unlockBtreeIfUnused(CBtShared *pBt)
{
  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( countValidCursors(pBt,0)==0 || pBt->inTransaction>TRANS_NONE );
  if (pBt->inTransaction == TRANS_NONE && pBt->pPage1 != 0) {
    CMemPage *pPage1 = pBt->pPage1;
    //assert( pPage1->aData );
    //assert( sqlite3PagerRefcount(pBt->pPager)==1 );
    pBt->pPage1 = 0;
    releasePageOne(pPage1);
  }
}

//If pBt points to an empty file then convert that empty file
//into a new empty database by initializing the first page of
//the database.
I32 newDatabase(CBtShared *pBt)
{
  CMemPage *pP1;
  U8 *data;
  I64 rc;

  //assert( sqlite3_mutex_held(pBt->mutex) );
  if (pBt->nPage > 0) {
    return SQLITE_OK;
  }
  pP1 = pBt->pPage1;
  //assert( pP1!=0 );
  data = pP1->aData;
  rc = sqlite3PagerWrite(pP1->pDbPage);
  if (rc) {
    return rc;
  }
  MemCpy(data,zMagicHeader,16);
  //assert( sizeof(zMagicHeader)==16 );
  data[16] = (pBt->pageSize >> 8) & 0xff;
  data[17] = (pBt->pageSize >> 16) & 0xff;
  data[18] = 1;
  data[19] = 1;
  //assert( pBt->usableSize<=pBt->pageSize && pBt->usableSize+255>=pBt->pageSize);
  data[20] = (pBt->pageSize - pBt->usableSize) & 0xFFFFFFFF & 0xFF;
  data[21] = 64;
  data[22] = 32;
  data[23] = 32;
  MemSet(&data[24],0,100 - 24);
  zeroPage(pP1,PTF_INTKEY | PTF_LEAF | PTF_LEAFDATA);
  pBt->btsFlags |= BTS_PAGESIZE_FIXED;
  //assert( pBt->autoVacuum==1 || pBt->autoVacuum==0 );
  //assert( pBt->incrVacuum==1 || pBt->incrVacuum==0 );
  sqlite3Put4byte(&data[36 + 4*4],pBt->autoVacuum);
  sqlite3Put4byte(&data[36 + 7*4],pBt->incrVacuum);
  pBt->nPage = 1;
  data[31] = 1;
  return SQLITE_OK;
}

//Initialize the first page of the database file (creating a database
//consisting of a single page and no schema objects). Return SQLITE_OK
//if successful, or an SQLite error code otherwise.
I32 sqlite3BtreeNewDb(CBtree *p)
{
  I64 rc;
  p->pBt->nPage = 0;
  rc = newDatabase(p->pBt);
  return rc;
}

//Attempt to start a new transaction. A write-transaction
//is started if the second argument is nonzero, otherwise a read-
//transaction.  If the second argument is 2 or more and exclusive
//transaction is started, meaning that no other process is allowed
//to access the database.  A preexisting transaction may not be
//upgraded to exclusive by calling this routine a second time - the
//exclusivity flag only works for a new transaction.
//A write-transaction must be started before attempting any
//changes to the database.  None of the following routines
//will work unless a transaction is started first:
//     sqlite3BtreeCreateTable()
//     sqlite3BtreeCreateIndex()
//     sqlite3BtreeClearTable()
//     sqlite3BtreeDropTable()
//     sqlite3BtreeInsert()
//     sqlite3BtreeDelete()
//     sqlite3BtreeUpdateMeta()
//If an initial attempt to acquire the lock fails because of lock contention
//and the database was previously unlocked, then invoke the busy handler
//if there is one.  But if there was previously a read-lock, do not
//invoke the busy handler - just return SQLITE_BUSY.  SQLITE_BUSY is
//returned when there is already a read-lock in order to avoid a deadlock.
//Suppose there are two processes A and B.  A has a read lock and B has
//a reserved lock.  B tries to promote to exclusive but is blocked because
//of A's read lock.  A tries to promote to reserved but is blocked by B.
//One or the other of the two processes must give way or there can be
//no progress.  By returning SQLITE_BUSY and not invoking the busy callback
//when A already has a read lock, we encourage A to give up and let B
//proceed.
I32 btreeBeginTrans(CBtree *p, I32 wrflag, I32 *pSchemaVersion)
{
  I64 sq_t1;
  CBtShared *pBt = p->pBt;
  CPager *pPager = pBt->pPager;
  I64 rc = SQLITE_OK;

  // If the btree is already in a write-transaction, or it
  //is already in a read-transaction and a read-transaction
  //is requested, this is a no-op.
  if (p->inTrans == TRANS_WRITE || (p->inTrans == TRANS_READ && !wrflag)) {
    goto trans_begun;
  }
  //assert( pBt->inTransaction==TRANS_WRITE || IfNotOmitAV(pBt->bDoTruncate)==0 );

  if ((p->db->flags & SQLITE_ResetDatabase) && sqlite3PagerIsreadonly(pPager) == 0) {
    pBt->btsFlags &= -2;
  }

  // Write transactions are not possible on a read-only database
  if ((pBt->btsFlags & BTS_READ_ONLY) != 0 && wrflag) {
    rc = SQLITE_READONLY;
    goto trans_begun;
  }

  // Any read-only or read-write transaction implies a read-lock on
  //page 1. So if some other shared-cache client already has a write-lock
  //on page 1, the transaction cannot be opened.
  rc = 0;
  if (SQLITE_OK != rc) {
    goto trans_begun;
  }

  pBt->btsFlags &= -17;
  if (pBt->nPage == 0) {
    pBt->btsFlags |= BTS_INITIALLY_EMPTY;
  }
  do {
    // Call lockBtree() until either pBt->pPage1 is populated or
    //lockBtree() returns something other than SQLITE_OK. lockBtree()
    //may return SQLITE_OK but leave pBt->pPage1 set to 0 if after
    //reading page 1 it discovers that the page-size of the database
    //file is not pBt->pageSize. In this case lockBtree() will update
    //pBt->pageSize to the page-size of the file on disk.
    while (pBt->pPage1 == 0 && SQLITE_OK == (rc = lockBtree(pBt))) {
    }

    if (rc == SQLITE_OK && wrflag) {
      if ((pBt->btsFlags & BTS_READ_ONLY) != 0) {
        rc = SQLITE_READONLY;
      } else {
        rc = sqlite3PagerBegin(pPager,wrflag > 1,sqlite3TempInMemory(p->db));
        if (rc == SQLITE_OK) {
          rc = newDatabase(pBt);
        } else if (rc == SQLITE_BUSY_SNAPSHOT && pBt->inTransaction == TRANS_NONE) {
          // if there was no transaction opened when this function was
          //called and SQLITE_BUSY_SNAPSHOT is returned, change the error
          //code to SQLITE_BUSY.
          rc = SQLITE_BUSY;
        }
      }
    }

    if (rc != SQLITE_OK) {
      unlockBtreeIfUnused(pBt);
    }

  } while ((rc & 0xFF) == SQLITE_BUSY && pBt->inTransaction == TRANS_NONE &&
      btreeInvokeBusyHandler(pBt));

  if (rc == SQLITE_OK) {
    if (p->inTrans == TRANS_NONE) {
      pBt->nTransaction++;

    }
    if (wrflag) {
      sq_t1 = TRANS_WRITE;
    } else {
      sq_t1 = TRANS_READ;
    }
    p->inTrans = sq_t1;
    if (p->inTrans > pBt->inTransaction) {
      pBt->inTransaction = p->inTrans;
    }
    if (wrflag) {
      CMemPage *pPage1 = pBt->pPage1;

      // If the db-size header field is incorrect (as it may be if an old
      //client has been writing the database file), update it now. Doing
      //this sooner rather than later means the database size can safely
      //re-read the database size from page 1 if a savepoint or transaction
      //rollback occurs within the transaction.
      if (pBt->nPage != sqlite3Get4byte(&pPage1->aData[28])) {
        rc = sqlite3PagerWrite(pPage1->pDbPage);
        if (rc == SQLITE_OK) {
          sqlite3Put4byte(&pPage1->aData[28],pBt->nPage);
        }
      }
    }
  }

trans_begun:
  if (rc == SQLITE_OK) {
    if (pSchemaVersion) {
      *pSchemaVersion = sqlite3Get4byte(&pBt->pPage1->aData[40]);
    }
    if (wrflag) {
      // This call makes sure that the pager has the correct number of
      //open savepoints. If the second parameter is greater than 0 and
      //the sub-journal is not already open, then it will be opened here.
      rc = sqlite3PagerOpenSavepoint(pPager,p->db->nSavepoint);
    }
  }

  return rc;
}

I32 sqlite3BtreeBeginTrans(CBtree *p, I32 wrflag, I32 *pSchemaVersion)
{
  CBtShared *pBt;
  if (p->sharable || p->inTrans == TRANS_NONE || (p->inTrans == TRANS_READ && wrflag != 0)) {
    return btreeBeginTrans(p,wrflag,pSchemaVersion);
  }
  pBt = p->pBt;
  if (pSchemaVersion) {
    *pSchemaVersion = sqlite3Get4byte(&pBt->pPage1->aData[40]);
  }
  if (wrflag) {
    // This call makes sure that the pager has the correct number of
    //open savepoints. If the second parameter is greater than 0 and
    //the sub-journal is not already open, then it will be opened here.
    return sqlite3PagerOpenSavepoint(pBt->pPager,p->db->nSavepoint);
  } else {
    return SQLITE_OK;
  }
}

//Set the pointer-map entries for all children of page pPage. Also, if
//pPage contains cells that point to overflow pages, set the pointer
//map entries for the overflow pages as well.
I32 setChildPtrmaps(CMemPage *pPage)
{
  I64 i;  //Counter variable
  I64 nCell;  //Number of cells in page pPage
  I32 rc;  //Return code
  CBtShared *pBt = pPage->pBt;
  I64 pgno = pPage->pgno;

  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  if (pPage->isInit) {
    rc = SQLITE_OK;
  } else {
    rc = btreeInitPage(pPage);
  }
  if (rc != SQLITE_OK) {
    return rc;
  }
  nCell = pPage->nCell;

  for (i = 0; i < nCell; i++) {
    U8 *pCell = pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*i])[0] << 8) | (&pPage->aCellIdx[2*i])[1]));

    ptrmapPutOvflPtr(pPage,pPage,pCell,&rc);

    if (!pPage->leaf) {
      I64 childPgno = sqlite3Get4byte(pCell);
      ptrmapPut(pBt,childPgno,PTRMAP_BTREE,pgno,&rc);
    }
  }

  if (!pPage->leaf) {
    childPgno = sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]);
    ptrmapPut(pBt,childPgno,PTRMAP_BTREE,pgno,&rc);
  }

  return rc;
}

//Somewhere on pPage is a pointer to page iFrom.  Modify this pointer so
//that it points to iTo. Parameter eType describes the type of pointer to
//be modified, as  follows:
//PTRMAP_BTREE:     pPage is a btree-page. The pointer points at a child
//                  page of pPage.
//PTRMAP_OVERFLOW1: pPage is a btree-page. The pointer points at an overflow
//                  page pointed to by one of the cells on pPage.
//PTRMAP_OVERFLOW2: pPage is an overflow-page. The pointer points at the next
//                  overflow page in the list.
I32 modifyPagePointer(CMemPage *pPage, U32 iFrom, U32 iTo, U8 eType)
{
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  if (eType == PTRMAP_OVERFLOW2) {
    // The pointer is always the first 4 bytes of the page in this case.
    if (sqlite3Get4byte(pPage->aData) != iFrom) {
      return sqlite3CorruptError(78066);
    }
    sqlite3Put4byte(pPage->aData,iTo);
  } else {
    I64 i;
    I64 nCell;
    I64 rc;

    if (pPage->isInit) {
      rc = SQLITE_OK;
    } else {
      rc = btreeInitPage(pPage);
    }
    if (rc) {
      return rc;
    }
    nCell = pPage->nCell;

    for (i = 0; i < nCell; i++) {
      U8 *pCell = pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*i])[0] << 8) | (&pPage->aCellIdx[2*i])[1]));
      if (eType == PTRMAP_OVERFLOW1) {
        CCellInfo info;
        pPage->xParseCell(pPage,pCell,&info);
        if (info.nLocal < info.nPayload) {
          if (pCell + info.nSize > pPage->aData + pPage->pBt->usableSize) {
            return sqlite3CorruptError(78085);
          }
          if (iFrom == sqlite3Get4byte(pCell + info.nSize - 4)) {
            sqlite3Put4byte(pCell + info.nSize - 4,iTo);
            break;
          }
        }
      } else {
        if (pCell + 4 > pPage->aData + pPage->pBt->usableSize) {
          return sqlite3CorruptError(78094);
        }
        if (sqlite3Get4byte(pCell) == iFrom) {
          sqlite3Put4byte(pCell,iTo);
          break;
        }
      }
    }

    if (i == nCell) {
      if (eType != PTRMAP_BTREE || sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]) != iFrom) {
        return sqlite3CorruptError(78106);
      }
      sqlite3Put4byte(&pPage->aData[pPage->hdrOffset + 8],iTo);
    }
  }
  return SQLITE_OK;
}

//Move the open database page pDbPage to location iFreePage in the
//database. The pDbPage reference remains valid.
//The isCommit flag indicates that there is no need to remember that
//the journal needs to be sync()ed before database page pDbPage->pgno
//can be written to. The caller has already promised not to write to that
//page.
I32 relocatePage(CBtShared *pBt, CMemPage *pDbPage, U8 eType, U32 iPtrPage, U32 iFreePage,
    I32 isCommit)
{
  CMemPage *pPtrPage;  //The page that contains a pointer to pDbPage
  I64 iDbPage = pDbPage->pgno;
  CPager *pPager = pBt->pPager;
  I32 rc;

  //assert( eType==PTRMAP_OVERFLOW2 || eType==PTRMAP_OVERFLOW1 ||
  //      eType==PTRMAP_BTREE || eType==PTRMAP_ROOTPAGE );
  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( pDbPage->pBt==pBt );
  if (iDbPage < 3) {
    return sqlite3CorruptError(78141);
  }

  // Move page iDbPage from its current location to page number iFreePage
  rc = sqlite3PagerMovepage(pPager,pDbPage->pDbPage,iFreePage,isCommit);
  if (rc != SQLITE_OK) {
    return rc;
  }
  pDbPage->pgno = iFreePage;

  // If pDbPage was a btree-page, then it may have child pages and/or cells
  //that point to overflow pages. The pointer map entries for all these
  //pages need to be changed.

  //If pDbPage is an overflow page, then the first 4 bytes may store a
  //pointer to a subsequent overflow page. If this is the case, then
  //the pointer map needs to be updated for the subsequent overflow page.
  if (eType == PTRMAP_BTREE || eType == PTRMAP_ROOTPAGE) {
    rc = setChildPtrmaps(pDbPage);
    if (rc != SQLITE_OK) {
      return rc;
    }
  } else {
    I64 nextOvfl = sqlite3Get4byte(pDbPage->aData);
    if (nextOvfl != 0) {
      ptrmapPut(pBt,nextOvfl,PTRMAP_OVERFLOW2,iFreePage,&rc);
      if (rc != SQLITE_OK) {
        return rc;
      }
    }
  }

  // Fix the database pointer on page iPtrPage that pointed at iDbPage so
  //that it points at iFreePage. Also fix the pointer map entry for
  //iPtrPage.
  if (eType != PTRMAP_ROOTPAGE) {
    rc = btreeGetPage(pBt,iPtrPage,&pPtrPage,0);
    if (rc != SQLITE_OK) {
      return rc;
    }
    rc = sqlite3PagerWrite(pPtrPage->pDbPage);
    if (rc != SQLITE_OK) {
      releasePage(pPtrPage);
      return rc;
    }
    rc = modifyPagePointer(pPtrPage,iDbPage,iFreePage,eType);
    releasePage(pPtrPage);
    if (rc == SQLITE_OK) {
      ptrmapPut(pBt,iFreePage,eType,iPtrPage,&rc);
    }
  }
  return rc;
}

//Perform a single step of an incremental-vacuum. If successful, return
//SQLITE_OK. If there is no work to do (and therefore no point in
//calling this function again), return SQLITE_DONE. Or, if an error
//occurs, return some other error code.
//More specifically, this function attempts to re-organize the database so
//that the last page of the file currently in use is no longer in use.
//Parameter nFin is the number of pages that this database would contain
//were this function called until it returns SQLITE_DONE.
//If the bCommit parameter is non-zero, this function assumes that the
//caller will keep calling incrVacuumStep() until it returns SQLITE_DONE
//or an error. bCommit is passed true for an auto-vacuum-on-commit
//operation, or false for an incremental vacuum.
I32 incrVacuumStep(CBtShared *pBt, U32 nFin, U32 noreg iLastPg, I32 bCommit)
{
  I64 nFreeList;  //Number of pages still on the free-list
  I64 rc;

  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( iLastPg>nFin );

  if (!(ptrmapPageno(pBt,iLastPg) == iLastPg) &&
      iLastPg != (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
    U8 eType;
    U32 iPtrPage;

    nFreeList = sqlite3Get4byte(&pBt->pPage1->aData[36]);
    if (nFreeList == 0) {
      return SQLITE_DONE;
    }

    rc = ptrmapGet(pBt,iLastPg,&eType,&iPtrPage);
    if (rc != SQLITE_OK) {
      return rc;
    }
    if (eType == PTRMAP_ROOTPAGE) {
      return sqlite3CorruptError(78239);
    }

    if (eType == PTRMAP_FREEPAGE) {
      if (bCommit == 0) {
        // Remove the page from the files free-list. This is not required
        //if bCommit is non-zero. In that case, the free-list will be
        //truncated to zero after this function returns, so it doesn't
        //matter if it still contains some garbage entries.
        U32 iFreePg;
        CMemPage *pFreePg;
        rc = allocateBtreePage(pBt,&pFreePg,&iFreePg,iLastPg,BTALLOC_EXACT);
        if (rc != SQLITE_OK) {
          return rc;
        }
        //assert( iFreePg==iLastPg );
        releasePage(pFreePg);
      }
    } else {
      // Index of free page to move pLastPg to
      CMemPage *pLastPg;
      I64 eMode = BTALLOC_ANY;  //Mode parameter for allocateBtreePage()
      I64 iNear = 0;  //nearby parameter for allocateBtreePage()

      rc = btreeGetPage(pBt,iLastPg,&pLastPg,0);
      if (rc != SQLITE_OK) {
        return rc;
      }

      // If bCommit is zero, this loop runs exactly once and page pLastPg
      //is swapped with the first free page pulled off the free list.

      //On the other hand, if bCommit is greater than zero, then keep
      //looping until a free-page located within the first nFin pages
      //of the file is found.
      if (bCommit == 0) {
        eMode = BTALLOC_LE;
        iNear = nFin;
      }
      do {
        I64 dbSize = btreePagecount(pBt);
        rc = allocateBtreePage(pBt,&pFreePg,&iFreePg,iNear,eMode);
        if (rc != SQLITE_OK) {
          releasePage(pLastPg);
          return rc;
        }
        releasePage(pFreePg);
        if (iFreePg > dbSize) {
          releasePage(pLastPg);
          return sqlite3CorruptError(78291);
        }
      } while (bCommit && iFreePg > nFin);
      //assert( iFreePg<iLastPg );

      rc = relocatePage(pBt,pLastPg,eType,iPtrPage,iFreePg,bCommit);
      releasePage(pLastPg);
      if (rc != SQLITE_OK) {
        return rc;
      }
    }
  }

  if (bCommit == 0) {
    do {
      iLastPg--;
    } while (iLastPg == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF) ||
        ptrmapPageno(pBt,iLastPg) == iLastPg);
    pBt->bDoTruncate = 1;
    pBt->nPage = iLastPg;
  }
  return SQLITE_OK;
}

//The database opened by the first argument is an auto-vacuum database
//nOrig pages in size containing nFree free pages. Return the expected
//size of the database in pages following an auto-vacuum operation.
U32 finalDbSize(CBtShared *pBt, U32 nOrig, U32 nFree)
{
  I64 nEntry;  //Number of entries on one ptrmap page
  I64 nPtrmap;  //Number of PtrMap pages to be freed
  U32 noreg nFin;  //Return value

  nEntry = SqI32(pBt->usableSize/5);
  nPtrmap = ((((((nFree - nOrig) & 0xFFFFFFFF) + ptrmapPageno(pBt,
      nOrig)) & 0xFFFFFFFF) + (nEntry & 0xFFFFFFFF)) & 0xFFFFFFFF)/(nEntry & 0xFFFFFFFF);
  nFin = (((nOrig - nFree) & 0xFFFFFFFF) - nPtrmap) & 0xFFFFFFFF;
  if (nOrig > (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF) &&
      nFin < (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
    nFin--;
  }
  while (ptrmapPageno(pBt,nFin) == nFin ||
      nFin == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
    nFin--;
  }

  return nFin;
}

//A write-transaction must be opened before calling this function.
//It performs a single unit of work towards an incremental vacuum.
//If the incremental vacuum is finished after this function has run,
//SQLITE_DONE is returned. If it is not finished, but no error occurred,
//SQLITE_OK is returned. Otherwise an SQLite error code.
I32 sqlite3BtreeIncrVacuum(CBtree *p)
{
  I64 rc;
  CBtShared *pBt = p->pBt;

  //assert( pBt->inTransaction==TRANS_WRITE && p->inTrans==TRANS_WRITE );
  if (!pBt->autoVacuum) {
    rc = SQLITE_DONE;
  } else {
    I64 nOrig = btreePagecount(pBt);
    I64 nFree = sqlite3Get4byte(&pBt->pPage1->aData[36]);
    I64 nFin = finalDbSize(pBt,nOrig,nFree);

    if (nOrig < nFin || nFree >= nOrig) {
      rc = sqlite3CorruptError(78359);
    } else if (nFree > 0) {
      rc = saveAllCursors(pBt,0,0);
      if (rc == SQLITE_OK) {
        invalidateAllOverflowCache(pBt);
        rc = incrVacuumStep(pBt,nFin,nOrig,0);
      }
      if (rc == SQLITE_OK) {
        rc = sqlite3PagerWrite(pBt->pPage1->pDbPage);
        sqlite3Put4byte(&pBt->pPage1->aData[28],pBt->nPage);
      }
    } else {
      rc = SQLITE_DONE;
    }
  }
  return rc;
}

//This routine is called prior to sqlite3PagerCommit when a transaction
//is committed for an auto-vacuum database.
I32 autoVacuumCommit(CBtree *p)
{
  I64 rc = SQLITE_OK;
  CPager *pPager;
  CBtShared *pBt;
  Csqlite3 *db;

  //assert( p!=0 );
  pBt = p->pBt;
  pPager = pBt->pPager;

  //assert( sqlite3_mutex_held(pBt->mutex) );
  invalidateAllOverflowCache(pBt);
  //assert(pBt->autoVacuum);
  if (!pBt->incrVacuum) {
    I64 nFin;  //Number of pages in database after autovacuuming
    I64 nFree;  //Number of pages on the freelist initially
    I64 nVac;  //Number of pages to vacuum
    U32 noreg iFree;  //The next page to be freed
    I64 nOrig;  //Database size before freeing

    nOrig = btreePagecount(pBt);
    if (ptrmapPageno(pBt,nOrig) == nOrig ||
        nOrig == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
      // It is not possible to create a database for which the final page
      //is either a pointer-map page or the pending-byte page. If one
      //is encountered, this indicates corruption.
      return sqlite3CorruptError(78410);
    }

    nFree = sqlite3Get4byte(&pBt->pPage1->aData[36]);
    db = p->db;
    if (db->xAutovacPages) {
      I64 iDb;
      for (iDb = 0; iDb < db->nDb; iDb++) {
        if (db->aDb[iDb].pBt == p) {
          break;
        }
      }
      nVac = db->xAutovacPages(db->pAutovacPagesArg,db->aDb[iDb].zDbSName,nOrig,nFree,
          pBt->pageSize);
      if (nVac > nFree) {
        nVac = nFree;
      }
      if (nVac == 0) {
        return SQLITE_OK;
      }
    } else {
      nVac = nFree;
    }
    nFin = finalDbSize(pBt,nOrig,nVac);
    if (nFin > nOrig) {
      return sqlite3CorruptError(78437);
    }
    if (nFin < nOrig) {
      rc = saveAllCursors(pBt,0,0);
    }
    for (iFree = nOrig; iFree > nFin && rc == SQLITE_OK; iFree--) {
      rc = incrVacuumStep(pBt,nFin,iFree,nVac == nFree);
    }
    if ((rc == SQLITE_DONE || rc == SQLITE_OK) && nFree > 0) {
      rc = sqlite3PagerWrite(pBt->pPage1->pDbPage);
      if (nVac == nFree) {
        sqlite3Put4byte(&pBt->pPage1->aData[32],0);
        sqlite3Put4byte(&pBt->pPage1->aData[36],0);
      }
      sqlite3Put4byte(&pBt->pPage1->aData[28],nFin);
      pBt->bDoTruncate = 1;
      pBt->nPage = nFin;
    }
    if (rc != SQLITE_OK) {
      sqlite3PagerRollback(pPager);
    }
  }

  //assert( nRef>=sqlite3PagerRefcount(pPager) );
  return rc;
}

//This routine does the first phase of a two-phase commit.  This routine
//causes a rollback journal to be created (if it does not already exist)
//and populated with enough information so that if a power loss occurs
//the database can be restored to its original state by playing back
//the journal.  Then the contents of the journal are flushed out to
//the disk.  After the journal is safely on oxide, the changes to the
//database are written into the database file and flushed to oxide.
//At the end of this call, the rollback journal still exists on the
//disk and we are still holding all locks, so the transaction has not
//committed.  See sqlite3BtreeCommitPhaseTwo() for the second phase of the
//commit process.
//This call is a no-op if no write-transaction is currently active on pBt.
//Otherwise, sync the database file for the btree pBt. zSuperJrnl points to
//the name of a super-journal file that should be written into the
//individual journal file, or is NULL, indicating no super-journal file
//(single database transaction).
//When this is called, the super-journal should already have been
//created, populated with this journal pointer and synced to disk.
//Once this is routine has returned, the only thing required to commit
//the write-transaction for this database file is to delete the journal.
I32 sqlite3BtreeCommitPhaseOne(CBtree *p, U8 *zSuperJrnl)
{
  I64 rc = SQLITE_OK;
  if (p->inTrans == TRANS_WRITE) {
    CBtShared *pBt = p->pBt;
    if (pBt->autoVacuum) {
      rc = autoVacuumCommit(p);
      if (rc != SQLITE_OK) {
        return rc;
      }
    }
    if (pBt->bDoTruncate) {
      sqlite3PagerTruncateImage(pBt->pPager,pBt->nPage);
    }
    rc = sqlite3PagerCommitPhaseOne(pBt->pPager,zSuperJrnl,0);
  }
  return rc;
}

//This function is called from both BtreeCommitPhaseTwo() and BtreeRollback()
//at the conclusion of a transaction.
U0 btreeEndTransaction(CBtree *p)
{
  CBtShared *pBt = p->pBt;
  Csqlite3 *db = p->db;
  //assert( sqlite3BtreeHoldsMutex(p) );

  pBt->bDoTruncate = 0;
  if (p->inTrans > TRANS_NONE && db->nVdbeRead > 1) {
    // If there are other active statements that belong to this database
    //handle, downgrade to a read-only transaction. The other statements
    //may still be reading from the database.
    p->inTrans = TRANS_READ;
  } else {
    // If the handle had any kind of transaction open, decrement the
    //transaction count of the shared btree. If the transaction count
    //reaches 0, set the shared state to TRANS_NONE. The unlockBtreeIfUnused()
    //call below will unlock the pager.
    if (p->inTrans != TRANS_NONE) {
      pBt->nTransaction--;
      if (0 == pBt->nTransaction) {
        pBt->inTransaction = TRANS_NONE;
      }
    }

    // Set the current transaction state to TRANS_NONE and unlock the
    //pager if this call closed the only read or write transaction.
    p->inTrans = TRANS_NONE;
    unlockBtreeIfUnused(pBt);
  }

}

//Commit the transaction currently in progress.
//This routine implements the second phase of a 2-phase commit.  The
//sqlite3BtreeCommitPhaseOne() routine does the first phase and should
//be invoked prior to calling this routine.  The sqlite3BtreeCommitPhaseOne()
//routine did all the work of writing information out to disk and flushing the
//contents so that they are written onto the disk platter.  All this
//routine has to do is delete or truncate or zero the header in the
//the rollback journal (which causes the transaction to commit) and
//drop locks.
//Normally, if an error occurs while the pager layer is attempting to
//finalize the underlying journal file, this function returns an error and
//the upper layer will attempt a rollback. However, if the second argument
//is non-zero then this b-tree transaction is part of a multi-file
//transaction. In this case, the transaction has already been committed
//(by deleting a super-journal file) and the caller will ignore this
//functions return code. So, even if an error occurs in the pager layer,
//reset the b-tree objects internal state to indicate that the write
//transaction has been closed. This is quite safe, as the pager will have
//transitioned to the error state.
//This will release the write lock on the database file.  If there
//are no active cursors, it also releases the read lock.
I32 sqlite3BtreeCommitPhaseTwo(CBtree *p, I32 bCleanup)
{
  if (p->inTrans == TRANS_NONE) {
    return SQLITE_OK;
  }

  // If the handle has a write-transaction open, commit the shared-btrees
  //transaction and set the shared state to TRANS_READ.
  if (p->inTrans == TRANS_WRITE) {
    I64 rc;
    CBtShared *pBt = p->pBt;
    //assert( pBt->inTransaction==TRANS_WRITE );
    //assert( pBt->nTransaction>0 );
    rc = sqlite3PagerCommitPhaseTwo(pBt->pPager);
    if (rc != SQLITE_OK && bCleanup == 0) {
      return rc;
    }
    p->iBDataVersion--;  //Compensate for pPager->iDataVersion++;
    pBt->inTransaction = TRANS_READ;
    btreeClearHasContent(pBt);
  }

  btreeEndTransaction(p);
  return SQLITE_OK;
}

//Do both phases of a commit.
I32 sqlite3BtreeCommit(CBtree *p)
{
  I64 rc;
  rc = sqlite3BtreeCommitPhaseOne(p,0);
  if (rc == SQLITE_OK) {
    rc = sqlite3BtreeCommitPhaseTwo(p,0);
  }
  return rc;
}

//This routine sets the state to CURSOR_FAULT and the error
//code to errCode for every cursor on any BtShared that pBtree
//references.  Or if the writeOnly flag is set to 1, then only
//trip write cursors and leave read cursors unchanged.
//Every cursor is a candidate to be tripped, including cursors
//that belong to other database connections that happen to be
//sharing the cache with pBtree.
//This routine gets called when a rollback occurs. If the writeOnly
//flag is true, then only write-cursors need be tripped - read-only
//cursors save their current positions so that they may continue
//following the rollback. Or, if writeOnly is false, all cursors are
//tripped. In general, writeOnly is false if the transaction being
//rolled back modified the database schema. In this case b-tree root
//pages may be moved or deleted from the database altogether, making
//it unsafe for read cursors to continue.
//If the writeOnly flag is true and an error is encountered while
//saving the current position of a read-only cursor, all cursors,
//including all read-cursors are tripped.
//SQLITE_OK is returned if successful, or if an error occurs while
//saving a cursor position, an SQLite error code.
I32 sqlite3BtreeTripAllCursors(CBtree *pBtree, I32 errCode, I32 writeOnly)
{
  CBtCursor *p;
  I64 rc = SQLITE_OK;

  //assert( (writeOnly==0 || writeOnly==1) && BTCF_WriteFlag==1 );
  if (pBtree) {
    for (p = pBtree->pBt->pCursor; p; p = p->pNext) {
      if (writeOnly && (p->curFlags & BTCF_WriteFlag) == 0) {
        if (p->eState == CURSOR_VALID || p->eState == CURSOR_SKIPNEXT) {
          rc = saveCursorPosition(p);
          if (rc != SQLITE_OK) {
            sqlite3BtreeTripAllCursors(pBtree,rc,0);
            break;
          }
        }
      } else {
        sqlite3BtreeClearCursor(p);
        p->eState = CURSOR_FAULT;
        p->skipNext = errCode;
      }
      btreeReleaseAllCursorPages(p);
    }
  }
  return rc;
}

//Set the pBt->nPage field correctly, according to the current
//state of the database.  Assume pBt->pPage1 is valid.
U0 btreeSetNPage(CBtShared *pBt, CMemPage *pPage1)
{
  I32 nPage = sqlite3Get4byte(&pPage1->aData[28]);
  if (nPage == 0) {
    sqlite3PagerPagecount(pBt->pPager,&nPage);
  }
  pBt->nPage = nPage;
}

//Rollback the transaction in progress.
//If tripCode is not SQLITE_OK then cursors will be invalidated (tripped).
//Only write cursors are tripped if writeOnly is true but all cursors are
//tripped if writeOnly is false.  Any attempt to use
//a tripped cursor will result in an error.
//This will release the write lock on the database file.  If there
//are no active cursors, it also releases the read lock.
I32 sqlite3BtreeRollback(CBtree *p, I32 tripCode, I32 writeOnly)
{
  I64 rc;
  CBtShared *pBt = p->pBt;
  CMemPage *pPage1;

  //assert( writeOnly==1 || writeOnly==0 );
  //assert( tripCode==SQLITE_ABORT_ROLLBACK || tripCode==SQLITE_OK );
  if (tripCode == SQLITE_OK) {
    tripCode = saveAllCursors(pBt,0,0);
    rc = tripCode;
    if (rc) {
      writeOnly = 0;
    }
  } else {
    rc = SQLITE_OK;
  }
  if (tripCode) {
    I64 rc2 = sqlite3BtreeTripAllCursors(p,tripCode,writeOnly);
    //assert( rc==SQLITE_OK || (writeOnly==0 && rc2==SQLITE_OK) );
    if (rc2 != SQLITE_OK) {
      rc = rc2;
    }
  }

  if (p->inTrans == TRANS_WRITE) {
    //assert( TRANS_WRITE==pBt->inTransaction );
    rc2 = sqlite3PagerRollback(pBt->pPager);
    if (rc2 != SQLITE_OK) {
      rc = rc2;
    }

    // The rollback may have destroyed the pPage1->aData value.  So
    //call btreeGetPage() on page 1 again to make
    //sure pPage1->aData is set correctly.
    if (btreeGetPage(pBt,1,&pPage1,0) == SQLITE_OK) {
      btreeSetNPage(pBt,pPage1);
      releasePageOne(pPage1);
    }
    //assert( countValidCursors(pBt, 1)==0 );
    pBt->inTransaction = TRANS_READ;
    btreeClearHasContent(pBt);
  }

  btreeEndTransaction(p);
  return rc;
}

//Start a statement subtransaction. The subtransaction can be rolled
//back independently of the main transaction. You must start a transaction
//before starting a subtransaction. The subtransaction is ended automatically
//if the main transaction commits or rolls back.
//Statement subtransactions are used around individual SQL statements
//that are contained within a BEGIN...COMMIT block.  If a constraint
//error occurs within the statement, the effect of that one statement
//can be rolled back without having to rollback the entire transaction.
//A statement sub-transaction is implemented as an anonymous savepoint. The
//value passed as the second parameter is the total number of savepoints,
//including the new anonymous savepoint, open on the B-Tree. i.e. if there
//are no active savepoints and no other statement-transactions open,
//iStatement is 1. This anonymous savepoint can be released or rolled back
//using the sqlite3BtreeSavepoint() function.
I32 sqlite3BtreeBeginStmt(CBtree *p, I32 iStatement)
{
  I64 rc;
  CBtShared *pBt = p->pBt;
  //assert( p->inTrans==TRANS_WRITE );
  //assert( (pBt->btsFlags & BTS_READ_ONLY)==0 );
  //assert( iStatement>0 );
  //assert( iStatement>p->db->nSavepoint );
  //assert( pBt->inTransaction==TRANS_WRITE );
  // At the pager level, a statement transaction is a savepoint with
  //an index greater than all savepoints created explicitly using
  //SQL statements. It is illegal to open, release or rollback any
  //such savepoints while the statement transaction savepoint is active.
  rc = sqlite3PagerOpenSavepoint(pBt->pPager,iStatement);
  return rc;
}

//The second argument to this function, op, is always SAVEPOINT_ROLLBACK
//or SAVEPOINT_RELEASE. This function either releases or rolls back the
//savepoint identified by parameter iSavepoint, depending on the value
//of op.
//Normally, iSavepoint is greater than or equal to zero. However, if op is
//SAVEPOINT_ROLLBACK, then iSavepoint may also be -1. In this case the
//contents of the entire transaction are rolled back. This is different
//from a normal transaction rollback, as no locks are released and the
//transaction remains open.
I32 sqlite3BtreeSavepoint(CBtree *p, I32 op, I32 iSavepoint)
{
  I64 rc = SQLITE_OK;
  if (p && p->inTrans == TRANS_WRITE) {
    CBtShared *pBt = p->pBt;
    //assert( op==SAVEPOINT_RELEASE || op==SAVEPOINT_ROLLBACK );
    //assert( iSavepoint>=0 || (iSavepoint==-1 && op==SAVEPOINT_ROLLBACK) );
    if (op == SAVEPOINT_ROLLBACK) {
      rc = saveAllCursors(pBt,0,0);
    }
    if (rc == SQLITE_OK) {
      rc = sqlite3PagerSavepoint(pBt->pPager,op,iSavepoint);
    }
    if (rc == SQLITE_OK) {
      if (iSavepoint < 0 && (pBt->btsFlags & BTS_INITIALLY_EMPTY) != 0) {
        pBt->nPage = 0;
      }
      rc = newDatabase(pBt);
      btreeSetNPage(pBt,pBt->pPage1);

      // pBt->nPage might be zero if the database was corrupt when
      //the transaction was started. Otherwise, it must be at least 1.
      //assert( CORRUPT_DB || pBt->nPage>0 );
    }
  }
  return rc;
}

//Create a new cursor for the BTree whose root is on the page
//iTable. If a read-only cursor is requested, it is assumed that
//the caller already has at least a read-only transaction open
//on the database already. If a write-cursor is requested, then
//the caller is assumed to have an open write transaction.
//If the BTREE_WRCSR bit of wrFlag is clear, then the cursor can only
//be used for reading.  If the BTREE_WRCSR bit is set, then the cursor
//can be used for reading or for writing if other conditions for writing
//are also met.  These are the conditions that must be met in order
//for writing to be allowed:
//1:  The cursor must have been opened with wrFlag containing BTREE_WRCSR
//2:  Other database connections that share the same pager cache
//    but which are not in the READ_UNCOMMITTED state may not have
//    cursors open with wrFlag==0 on the same table.  Otherwise
//    the changes made by this write cursor would be visible to
//    the read cursors in the other database connection.
//3:  The database must be writable (not on read-only media)
//4:  There must be an active transaction.
//The BTREE_FORDELETE bit of wrFlag may optionally be set if BTREE_WRCSR
//is set.  If FORDELETE is set, that is a hint to the implementation that
//this cursor will only be used to seek to and delete entries of an index
//as part of a larger DELETE statement.  The FORDELETE hint is not used by
//this implementation.  But in a hypothetical alternative storage engine
//in which index entries are automatically deleted when corresponding table
//rows are deleted, the FORDELETE flag is a hint that all SEEK and DELETE
//operations on this cursor can be no-ops and all READ operations can
//return a null row (2-bytes: 0x01 0x00).
//No checking is done to make sure that page iTable really is the
//root page of a b-tree.  If it is not, then the cursor acquired
//will not work correctly.
//It is assumed that the sqlite3BtreeCursorZero() has been called
//on pCur to initialize the memory space prior to invoking this routine.
I32 btreeCursor(CBtree *p, U32 iTable, I32 wrFlag, CKeyInfo *pKeyInfo, CBtCursor *pCur)
{
  CBtShared *pBt = p->pBt;  //Shared b-tree handle
  CBtCursor *pX;  //Looping over other all cursors

  //assert( sqlite3BtreeHoldsMutex(p) );
  //assert( wrFlag==0
  //       || wrFlag==BTREE_WRCSR
  //       || wrFlag==(BTREE_WRCSR|BTREE_FORDELETE)
  //  );

  // The following assert statements verify that if this is a sharable
  //b-tree database, the connection is holding the required table locks,
  //and that no other connection has any open cursor that conflicts with
  //this lock.  The iTable<1 term disables the check for corrupt schemas.
  //assert( hasSharedCacheTableLock(p, iTable, pKeyInfo!=0, (wrFlag?2:1))
  //          || iTable<1 );
  //assert( wrFlag==0 || !hasReadConflicts(p, iTable) );

  // Assert that the caller has opened the required transaction.
  //assert( p->inTrans>TRANS_NONE );
  //assert( wrFlag==0 || p->inTrans==TRANS_WRITE );
  //assert( pBt->pPage1 && pBt->pPage1->aData );
  //assert( wrFlag==0 || (pBt->btsFlags & BTS_READ_ONLY)==0 );

  if (iTable <= 1) {
    if (iTable < 1) {
      return sqlite3CorruptError(78901);
    } else if (btreePagecount(pBt) == 0) {
      //assert( wrFlag==0 );
      iTable = 0;
    }
  }

  // Now that no other errors can occur, finish filling in the BtCursor
  //variables and link the cursor into the BtShared list.
  pCur->pgnoRoot = iTable;
  pCur->iPage = -1;
  pCur->pKeyInfo = pKeyInfo;
  pCur->pBtree = p;
  pCur->pBt = pBt;
  pCur->curFlags = 0;
  // If there are two or more cursors on the same btree, then all such
  //cursors *must* have the BTCF_Multiple flag set.
  for (pX = pBt->pCursor; pX; pX = pX->pNext) {
    if (pX->pgnoRoot == iTable) {
      pX->curFlags |= BTCF_Multiple;
      pCur->curFlags = BTCF_Multiple;
    }
  }
  pCur->eState = CURSOR_INVALID;
  pCur->pNext = pBt->pCursor;
  pBt->pCursor = pCur;
  if (wrFlag) {
    pCur->curFlags |= BTCF_WriteFlag;
    pCur->curPagerFlags = 0;
    if (pBt->pTmpSpace == 0) {
      return allocateTempSpace(pBt);
    }
  } else {
    pCur->curPagerFlags = PAGER_GET_READONLY;
  }
  return SQLITE_OK;
}

I32 btreeCursorWithLock(CBtree *p, U32 iTable, I32 wrFlag, CKeyInfo *pKeyInfo, CBtCursor *pCur)
{
  I64 rc;
  rc = btreeCursor(p,iTable,wrFlag,pKeyInfo,pCur);
  return rc;
}

I32 sqlite3BtreeCursor(CBtree *p, U32 iTable, I32 wrFlag, CKeyInfo *pKeyInfo, CBtCursor *pCur)
{
  if (p->sharable) {
    return btreeCursorWithLock(p,iTable,wrFlag,pKeyInfo,pCur);
  } else {
    return btreeCursor(p,iTable,wrFlag,pKeyInfo,pCur);
  }
}

//Return the size of a BtCursor object in bytes.
//This interfaces is needed so that users of cursors can preallocate
//sufficient storage to hold a cursor.  The BtCursor object is opaque
//to users so they cannot do the sizeof() themselves - they must call
//this routine.
I32 sqlite3BtreeCursorSize()
{
  return SqI32((sizeof(CBtCursor) + 7) & 0xFFFFFFFFFFFFFFF8);
}

//Initialize memory that will be converted into a BtCursor object.
//The simple approach here would be to memset() the entire object
//to zero.  But it turns out that the apPage[] and aiIdx[] arrays
//do not need to be zeroed and they are large, so we can save a lot
//of run-time by skipping the initialization of those elements.
U0 sqlite3BtreeCursorZero(CBtCursor *p)
{
  MemSet(p,0,offset(CBtCursor.pBt));
}

//Close a cursor.  The read lock on the database file is released
//when the last cursor is closed.
I32 sqlite3BtreeCloseCursor(CBtCursor *pCur)
{
  CBtree *pBtree = pCur->pBtree;
  if (pBtree) {
    CBtShared *pBt = pCur->pBt;
    //assert( pBt->pCursor!=0 );
    if (pBt->pCursor == pCur) {
      pBt->pCursor = pCur->pNext;
    } else {
      CBtCursor *pPrev = pBt->pCursor;
      do {
        if (pPrev->pNext == pCur) {
          pPrev->pNext = pCur->pNext;
          break;
        }
        pPrev = pPrev->pNext;
      } while (pPrev);
    }
    btreeReleaseAllCursorPages(pCur);
    unlockBtreeIfUnused(pBt);
    sqlite3_free(pCur->aOverflow);
    sqlite3_free(pCur->pKey);
    if ((pBt->openFlags & BTREE_SINGLE) && pBt->pCursor == 0) {
      // Since the BtShared is not sharable, there is no need to
      //worry about the missing sqlite3BtreeLeave() call here.
      //assert( pBtree->sharable==0 );
      sqlite3BtreeClose(pBtree);
    } else {
    }
    pCur->pBtree = 0;
  }
  return SQLITE_OK;
}

U0 getCellInfo(CBtCursor *pCur)
{
  if (pCur->info.nSize == 0) {
    pCur->curFlags |= BTCF_ValidNKey;
    btreeParseCell(pCur->pPage,pCur->ix,&pCur->info);
  } else {
  }
}

I32 sqlite3BtreeCursorIsValidNN(CBtCursor *pCur)
{
  //assert( pCur!=0 );
  return pCur->eState == CURSOR_VALID;
}

//Return the value of the integer key or "rowid" for a table btree.
//This routine is only valid for a cursor that is pointing into a
//ordinary table btree.  If the cursor points to an index btree or
//is invalid, the result of this routine is undefined.
I64 sqlite3BtreeIntegerKey(CBtCursor *pCur)
{
  //assert( cursorHoldsMutex(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  //assert( pCur->curIntKey );
  getCellInfo(pCur);
  return pCur->info.nKey;
}

//Pin or unpin a cursor.
U0 sqlite3BtreeCursorPin(CBtCursor *pCur)
{
  //assert( (pCur->curFlags & BTCF_Pinned)==0 );
  pCur->curFlags |= BTCF_Pinned;
}

U0 sqlite3BtreeCursorUnpin(CBtCursor *pCur)
{
  //assert( (pCur->curFlags & BTCF_Pinned)!=0 );
  pCur->curFlags &= -65;
}

//Return the offset into the database file for the start of the
//payload to which the cursor is pointing.
I64 sqlite3BtreeOffset(CBtCursor *pCur)
{
  //assert( cursorHoldsMutex(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  getCellInfo(pCur);
  return pCur->pBt->pageSize*(pCur->pPage->pgno - 1) + (pCur->info.pPayload - pCur->pPage->aData);
}

//Return the number of bytes of payload for the entry that pCur is
//currently pointing to.  For table btrees, this will be the amount
//of data.  For index btrees, this will be the size of the key.
//The caller must guarantee that the cursor is pointing to a non-NULL
//valid entry.  In other words, the calling procedure must guarantee
//that the cursor has Cursor.eState==CURSOR_VALID.
U32 sqlite3BtreePayloadSize(CBtCursor *pCur)
{
  //assert( cursorHoldsMutex(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  getCellInfo(pCur);
  return pCur->info.nPayload;
}

//Return an upper bound on the size of any record for the table
//that the cursor is pointing into.
//This is an optimization.  Everything will still work if this
//routine always returns 2147483647 (which is the largest record
//that SQLite can handle) or more.  But returning a smaller value might
//prevent large memory allocations when trying to interpret a
//corrupt database.
//The current implementation merely returns the size of the underlying
//database file.
I64 sqlite3BtreeMaxRecordSize(CBtCursor *pCur)
{
  //assert( cursorHoldsMutex(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  return pCur->pBt->pageSize*pCur->pBt->nPage;
}

//Given the page number of an overflow page in the database (parameter
//ovfl), this function finds the page number of the next page in the
//linked list of overflow pages. If possible, it uses the auto-vacuum
//pointer-map data instead of reading the content of page ovfl to do so.
//If an error occurs an SQLite error code is returned. Otherwise:
//The page number of the next overflow page in the linked list is
//written to *pPgnoNext. If page ovfl is the last page in its linked
//list, *pPgnoNext is set to zero.
//If ppPage is not NULL, and a reference to the MemPage object corresponding
//to page number pOvfl was obtained, then *ppPage is set to point to that
//reference. It is the responsibility of the caller to call releasePage()
//on *ppPage to free the reference. In no reference was obtained (because
//the pointer-map was used to obtain the value for *pPgnoNext), then
//*ppPage is set to zero.
I32 getOverflowPage(CBtShared *pBt, U32 ovfl, CMemPage **ppPage, U32 *pPgnoNext)
{
  I64 sq_t1;
  I64 next = 0;
  CMemPage *pPage = 0;
  I64 rc = SQLITE_OK;

  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert(pPgnoNext);

  // Try to find the next page in the overflow list using the
  //autovacuum pointer-map pages. Guess that the next page in
  //the overflow list is page number (ovfl+1). If that guess turns
  //out to be wrong, fall back to loading the data of page
  //number ovfl to determine the next page number.
  if (pBt->autoVacuum) {
    U32 pgno;
    U32 noreg iGuess = (ovfl + 1) & 0xFFFFFFFF;
    U8 eType;

    while (ptrmapPageno(pBt,iGuess) == iGuess ||
        iGuess == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
      iGuess++;
    }

    if (iGuess <= btreePagecount(pBt)) {
      rc = ptrmapGet(pBt,iGuess,&eType,&pgno);
      if (rc == SQLITE_OK && eType == PTRMAP_OVERFLOW2 && pgno == ovfl) {
        next = iGuess;
        rc = SQLITE_DONE;
      }
    }
  }

  //assert( next==0 || rc==SQLITE_DONE );
  if (rc == SQLITE_OK) {
    if (ppPage == 0) {
      sq_t1 = PAGER_GET_READONLY;
    } else {
      sq_t1 = 0;
    }
    rc = btreeGetPage(pBt,ovfl,&pPage,sq_t1);
    //assert( rc==SQLITE_OK || pPage==0 );
    if (rc == SQLITE_OK) {
      next = sqlite3Get4byte(pPage->aData);
    }
  }

  *pPgnoNext = next;
  if (ppPage) {
    *ppPage = pPage;
  } else {
    releasePage(pPage);
  }
  if (rc == SQLITE_DONE) {
    return SQLITE_OK;
  }
  return rc;
}

//Copy data from a buffer to a page, or from a page to a buffer.
//pPayload is a pointer to data stored on database page pDbPage.
//If argument eOp is false, then nByte bytes of data are copied
//from pPayload to the buffer pointed at by pBuf. If eOp is true,
//then sqlite3PagerWrite() is called on pDbPage and nByte bytes
//of data are copied from the buffer pBuf to pPayload.
//SQLITE_OK is returned on success, otherwise an error code.
I32 copyPayload(U8 *pPayload, U8 *pBuf, I32 nByte, I32 eOp, CPgHdr *pDbPage)
{
  if (eOp) {
    // Copy data from buffer to page (a write operation)
    I64 rc = sqlite3PagerWrite(pDbPage);
    if (rc != SQLITE_OK) {
      return rc;
    }
    MemCpy(pPayload,pBuf,nByte);
  } else {
    // Copy data from page to buffer (a read operation)
    MemCpy(pBuf,pPayload,nByte);
  }
  return SQLITE_OK;
}

//This function is used to read or overwrite payload information
//for the entry that the pCur cursor is pointing to. The eOp
//argument is interpreted as follows:
//  0: The operation is a read. Populate the overflow cache.
//  1: The operation is a write. Populate the overflow cache.
//A total of "amt" bytes are read or written beginning at "offset".
//Data is read to or from the buffer pBuf.
//The content being read or written might appear on the main page
//or be scattered out on multiple overflow pages.
//If the current cursor entry uses one or more overflow pages
//this function may allocate space for and lazily populate
//the overflow page-list cache array (BtCursor.aOverflow).
//Subsequent calls use this cache to make seeking to the supplied offset
//more efficient.
//Once an overflow page-list cache has been allocated, it must be
//invalidated if some other cursor writes to the same table, or if
//the cursor is moved to a different row. Additionally, in auto-vacuum
//mode, the following events may invalidate an overflow page-list cache.
//  * An incremental vacuum,
//  * A commit in auto_vacuum="full" mode,
//  * Creating a table (may require moving an overflow page).
I32 accessPayload(CBtCursor *pCur, U32 noreg offset_, U32 noreg amt, U8 *pBuf, I32 eOp)
{
  I64 sq_t1;
  U8 *aPayload;
  I64 rc = SQLITE_OK;
  I64 iIdx = 0;
  CMemPage *pPage = pCur->pPage;  //Btree page of current entry
  CBtShared *pBt = pCur->pBt;  //Btree this cursor belongs to
  U8 *pBufStart = pBuf;  //Start of original out buffer

  //assert( pPage );
  //assert( eOp==0 || eOp==1 );
  //assert( pCur->eState==CURSOR_VALID );
  if (pCur->ix >= pPage->nCell) {
    return sqlite3CorruptError(79325);
  }
  //assert( cursorHoldsMutex(pCur) );

  getCellInfo(pCur);
  aPayload = pCur->info.pPayload;
  //assert( (u64)offset+(u64)amt <= (u64)pCur->info.nPayload );

  //assert( aPayload > pPage->aData );
  if (SqU64(aPayload - pPage->aData) > ((pBt->usableSize - pCur->info.nLocal) & 0xFFFFFFFF)) {
    // Trying to read or write past the end of the data is an error.  The
    //conditional above is really:
    //   &aPayload[pCur->info.nLocal] > &pPage->aData[pBt->usableSize]
    //but is recast into its current form to avoid integer overflow problems
    return sqlite3CorruptError(79340);
  }

  // Check if data must be read/written to/from the btree page itself.
  if (offset_ < pCur->info.nLocal) {
    I64 a = SqI32(amt);
    if ((((a & 0xFFFFFFFF) + offset_) & 0xFFFFFFFF) > pCur->info.nLocal) {
      a = SqI32((pCur->info.nLocal - offset_) & 0xFFFFFFFF);
    }
    rc = copyPayload(&aPayload[offset_],pBuf,a,eOp,pPage->pDbPage);
    offset_ = 0;
    pBuf += a;
    amt -= a;
  } else {
    offset_ -= pCur->info.nLocal;
  }

  if (rc == SQLITE_OK && amt > 0) {
    I64 ovflSize = (pBt->usableSize - 4) & 0xFFFFFFFF;  //Bytes content per ovfl page
    U32 nextPage;

    nextPage = sqlite3Get4byte(&aPayload[pCur->info.nLocal]);

    // If the BtCursor.aOverflow[] has not been allocated, allocate it now.

    //The aOverflow[] array is sized at one entry for each overflow page
    //in the overflow chain. The page number of the first overflow page is
    //stored in aOverflow[0], etc. A value of 0 in the aOverflow[] array
    //means "not yet known" (the cache is lazily populated).
    if ((pCur->curFlags & BTCF_ValidOvfl) == 0) {
      I64 nOvfl = pCur->info.nPayload;
      nOvfl = (nOvfl - pCur->info.nLocal + ovflSize - 1)/ovflSize;
      if (pCur->aOverflow == 0 || nOvfl*4 > sqlite3MallocSize(pCur->aOverflow)) {
        U32 *aNew;
        if (sqlite3FaultSim(413)) {
          aNew = 0;
        } else {
          aNew = sqlite3Realloc(pCur->aOverflow,nOvfl*2*4)(U32 *);
        }
        if (aNew == 0) {
          return SQLITE_NOMEM_BKPT;
        } else {
          pCur->aOverflow = aNew;
        }
      }
      MemSet(pCur->aOverflow,0,nOvfl*4);
      pCur->curFlags |= BTCF_ValidOvfl;
      // Sanity check the validity of the overflow page cache
      //assert( pCur->aOverflow[0]==nextPage
      //           || pCur->aOverflow[0]==0
      //           || CORRUPT_DB );
      //assert( pCur->aOverflow[0]!=0 || pCur->aOverflow[offset/ovflSize]==0 );
      // If the overflow page-list cache has been allocated and the
      //entry for the first required overflow page is valid, skip
      //directly to it.
    } else if (pCur->aOverflow[offset_/ovflSize]) {
      iIdx = SqI32(offset_/ovflSize);
      nextPage = pCur->aOverflow[iIdx];
      offset_ = offset_%ovflSize;
    }

    //assert( rc==SQLITE_OK && amt>0 );
    while (nextPage) {
      // If required, populate the overflow page-list cache.
      if (nextPage > pBt->nPage) {
        return sqlite3CorruptError(79413);
      }
      //assert( pCur->aOverflow[iIdx]==0
      //              || pCur->aOverflow[iIdx]==nextPage
      //              || CORRUPT_DB );
      pCur->aOverflow[iIdx] = nextPage;

      if (offset_ >= ovflSize) {
        // The only reason to read this page is to obtain the page
        //number for the next page in the overflow chain. The page
        //data is not required. So first try to lookup the overflow
        //page-list cache, if any, then fall back to the getOverflowPage()
        //function.
        //assert( pCur->curFlags & BTCF_ValidOvfl );
        //assert( pCur->pBtree->db==pBt->db );
        if (pCur->aOverflow[iIdx + 1]) {
          nextPage = pCur->aOverflow[iIdx + 1];
        } else {
          rc = getOverflowPage(pBt,nextPage,0,&nextPage);
        }
        offset_ -= ovflSize;
      } else {
        // Need to read this page properly. It contains some of the
        //range of data that is being read (eOp==0) or written (eOp!=0).
        a = SqI32(amt);
        if ((((a & 0xFFFFFFFF) + offset_) & 0xFFFFFFFF) > ovflSize) {
          a = SqI32((ovflSize - offset_) & 0xFFFFFFFF);
        }

        // If all the following are true:

        //  1) this is a read operation, and
        //  2) data is required from the start of this overflow page, and
        //  3) there are no dirty pages in the page-cache
        //  4) the database is file-backed, and
        //  5) the page is not in the WAL file
        //  6) at least 4 bytes have already been read into the output buffer

        //then data can be read directly from the database file into the
        //output buffer, bypassing the page-cache altogether. This speeds
        //up loading large records that span many overflow pages.
        if (eOp == 0 && offset_ == 0 && sqlite3PagerDirectReadOk(pBt->pPager,nextPage) &&
            &pBuf[-4] >= pBufStart) {
          // (6)
          Csqlite3_file *fd = sqlite3PagerFile(pBt->pPager);
          U8 aSave[4];
          U8 *aWrite = &pBuf[-4];
          //assert( aWrite>=pBufStart );  //due to (6)
          MemCpy(aSave,aWrite,4);
          rc = sqlite3OsRead(fd,aWrite,a + 4,pBt->pageSize*((nextPage - 1) & 0xFFFFFFFF));
          nextPage = sqlite3Get4byte(aWrite);
          MemCpy(aWrite,aSave,4);
        } else {
          CPgHdr *pDbPage;
          if (eOp == 0) {
            sq_t1 = PAGER_GET_READONLY;
          } else {
            sq_t1 = 0;
          }
          rc = sqlite3PagerGet(pBt->pPager,nextPage,&pDbPage,sq_t1);
          if (rc == SQLITE_OK) {
            if (eOp != 0 && (sqlite3PagerPageRefcount(pDbPage) != 1 ||
                sqlite3PagerGetExtra(pDbPage)(CMemPage *)->isInit) &&
                    sqlite3FaultSim(411) == SQLITE_OK) {
              sqlite3PagerUnref(pDbPage);
              return sqlite3CorruptError(79485);
            }
            aPayload = sqlite3PagerGetData(pDbPage);
            nextPage = sqlite3Get4byte(aPayload);
            rc = copyPayload(&aPayload[(offset_ + 4) & 0xFFFFFFFF],pBuf,a,eOp,pDbPage);
            sqlite3PagerUnref(pDbPage);
            offset_ = 0;
          }
        }
        amt -= a;
        if (amt == 0) {
          return rc;
        }
        pBuf += a;
      }
      if (rc) {
        break;
      }
      iIdx++;
    }
  }

  if (rc == SQLITE_OK && amt > 0) {
    // Overflow chain ends prematurely
    return sqlite3CorruptError(79505);
  }
  return rc;
}

//Read part of the payload for the row at which that cursor pCur is currently
//pointing.  "amt" bytes will be transferred into pBuf[].  The transfer
//begins at "offset".
//pCur can be pointing to either a table or an index b-tree.
//If pointing to a table btree, then the content section is read.  If
//pCur is pointing to an index b-tree then the key section is read.
//For sqlite3BtreePayload(), the caller must ensure that pCur is pointing
//to a valid row in the table.  For sqlite3BtreePayloadChecked(), the
//cursor might be invalid or might need to be restored before being read.
//Return SQLITE_OK on success or an error code if anything goes
//wrong.  An error is returned if "offset+amt" is larger than
//the available payload.
I32 sqlite3BtreePayload(CBtCursor *pCur, U32 offset_, U32 amt, U8 *pBuf)
{
  //assert( cursorHoldsMutex(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  //assert( pCur->iPage>=0 && pCur->pPage );
  return accessPayload(pCur,offset_,amt,pBuf,0);
}

//Return a pointer to payload information from the entry that the
//pCur cursor is pointing to.  The pointer is to the beginning of
//the key if index btrees (pPage->intKey==0) and is the data for
//table btrees (pPage->intKey==1). The number of bytes of available
//key/data is written into *pAmt.  If *pAmt==0, then the value
//returned will not be a valid pointer.
//This routine is an optimization.  It is common for the entire key
//and data to fit on the local page and for there to be no overflow
//pages.  When that is so, this routine can be used to access the
//key and data without making a copy.  If the key and/or data spills
//onto overflow pages, then accessPayload() must be used to reassemble
//the key/data and copy it into a preallocated buffer.
//The pointer returned by this routine looks directly into the cached
//page of the database.  The data might change or move the next time
//any btree routine is called.
U8 *fetchPayload(CBtCursor *pCur, U32 *pAmt)
{
  I64 amt;
  //assert( pCur!=0 && pCur->iPage>=0 && pCur->pPage);
  //assert( pCur->eState==CURSOR_VALID );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );
  //assert( cursorOwnsBtShared(pCur) );
  //assert( pCur->ix<pCur->pPage->nCell || CORRUPT_DB );
  //assert( pCur->info.nSize>0 );
  //assert( pCur->info.pPayload>pCur->pPage->aData || CORRUPT_DB );
  //assert( pCur->info.pPayload<pCur->pPage->aDataEnd ||CORRUPT_DB);
  amt = pCur->info.nLocal;
  if (amt > SqI32(pCur->pPage->aDataEnd - pCur->info.pPayload)) {
    // There is too little space on the page for the expected amount
    //of local content. Database must be corrupt.
    //assert( CORRUPT_DB );
    if (0 > SqI32(pCur->pPage->aDataEnd - pCur->info.pPayload)) {
      amt = 0;
    } else {
      amt = SqI32(pCur->pPage->aDataEnd - pCur->info.pPayload);
    }
  }
  *pAmt = amt & 0xFFFFFFFF;
  return pCur->info.pPayload;
}

//For the entry that cursor pCur is point to, return as
//many bytes of the key or data as are available on the local
//b-tree page.  Write the number of available bytes into *pAmt.
//The pointer returned is ephemeral.  The key/data may move
//or be destroyed on the next call to any Btree routine,
//including calls from other threads against the same cache.
//Hence, a mutex on the BtShared should be held prior to calling
//this routine.
//These routines is used to get quick access to key and data
//in the common case where no overflow pages are used.
U8 *sqlite3BtreePayloadFetch(CBtCursor *pCur, U32 *pAmt)
{
  return fetchPayload(pCur,pAmt);
}

//Move the cursor down to a new child page.  The newPgno argument is the
//page number of the child page to move to.
//This function returns SQLITE_CORRUPT if the page-header flags field of
//the new child page does not match the flags field of the parent (i.e.
//if an intkey page appears to be the parent of a non-intkey page, or
//vice-versa).
I32 moveToChild(CBtCursor *pCur, U32 newPgno)
{
  I64 rc;
  //assert( cursorOwnsBtShared(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  //assert( pCur->iPage<BTCURSOR_MAX_DEPTH );
  //assert( pCur->iPage>=0 );
  if (pCur->iPage >= BTCURSOR_MAX_DEPTH - 1) {
    return sqlite3CorruptError(79649);
  }
  pCur->info.nSize = 0;
  pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl);
  pCur->aiIdx[pCur->iPage] = pCur->ix;
  pCur->apPage[pCur->iPage] = pCur->pPage;
  pCur->ix = 0;
  pCur->iPage++;
  rc = getAndInitPage(pCur->pBt,newPgno,&pCur->pPage,pCur->curPagerFlags);
  //assert( pCur->pPage!=0 || rc!=SQLITE_OK );
  if (rc == SQLITE_OK && (pCur->pPage->nCell < 1 || pCur->pPage->intKey != pCur->curIntKey)) {
    releasePage(pCur->pPage);
    rc = sqlite3CorruptError(79663);
  }
  if (rc) {
    pCur->pPage = pCur->apPage[SqI8(--pCur->iPage)];
  }
  return rc;
}

//Move the cursor up to the parent page.
//pCur->idx is set to the cell index that contains the pointer
//to the page we are coming from.  If we are coming from the
//right-most child page then pCur->idx is set to one more than
//the largest cell index.
U0 moveToParent(CBtCursor *pCur)
{
  CMemPage *pLeaf;
  //assert( cursorOwnsBtShared(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  //assert( pCur->iPage>0 );
  //assert( pCur->pPage );
  pCur->info.nSize = 0;
  pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl);
  pCur->ix = pCur->aiIdx[pCur->iPage - 1];
  pLeaf = pCur->pPage;
  pCur->pPage = pCur->apPage[SqI8(--pCur->iPage)];
  releasePageNotNull(pLeaf);
}

//Move the cursor to point to the root page of its b-tree structure.
//If the table has a virtual root page, then the cursor is moved to point
//to the virtual root page instead of the actual root page. A table has a
//virtual root page when the actual root page contains no cells and a
//single child page. This can only happen with the table rooted at page 1.
//If the b-tree structure is empty, the cursor state is set to
//CURSOR_INVALID and this routine returns SQLITE_EMPTY. Otherwise,
//the cursor is set to point to the first cell located on the root
//(or virtual root) page and the cursor state is set to CURSOR_VALID.
//If this function returns successfully, it may be assumed that the
//page-header flags indicate that the [virtual] root-page is the expected
//kind of b-tree page (i.e. if when opening the cursor the caller did not
//specify a KeyInfo structure the flags byte is set to 0x05 or 0x0D,
//indicating a table b-tree, or if the caller did specify a KeyInfo
//structure the flags byte is set to 0x02 or 0x0A, indicating an index
//b-tree).
I32 moveToRoot(CBtCursor *pCur)
{
  CMemPage *pRoot;
  I64 rc = SQLITE_OK;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( CURSOR_INVALID < CURSOR_REQUIRESEEK );
  //assert( CURSOR_VALID   < CURSOR_REQUIRESEEK );
  //assert( CURSOR_FAULT   > CURSOR_REQUIRESEEK );
  //assert( pCur->eState < CURSOR_REQUIRESEEK || pCur->iPage<0 );
  //assert( pCur->pgnoRoot>0 || pCur->iPage<0 );

  if (pCur->iPage >= 0) {
    if (pCur->iPage) {
      releasePageNotNull(pCur->pPage);
      while (SqI8(--pCur->iPage)) {
        releasePageNotNull(pCur->apPage[pCur->iPage]);
      }
      pRoot = pCur->pPage = pCur->apPage[0];
      goto skip_init;
    }
  } else if (pCur->pgnoRoot == 0) {
    pCur->eState = CURSOR_INVALID;
    return SQLITE_EMPTY;
  } else {
    //assert( pCur->iPage==(-1) );
    if (pCur->eState >= CURSOR_REQUIRESEEK) {
      if (pCur->eState == CURSOR_FAULT) {
        //assert( pCur->skipNext!=SQLITE_OK );
        return pCur->skipNext;
      }
      sqlite3BtreeClearCursor(pCur);
    }
    rc = getAndInitPage(pCur->pBt,pCur->pgnoRoot,&pCur->pPage,pCur->curPagerFlags);
    if (rc != SQLITE_OK) {
      pCur->eState = CURSOR_INVALID;
      return rc;
    }
    pCur->iPage = 0;
    pCur->curIntKey = pCur->pPage->intKey;
  }
  pRoot = pCur->pPage;
  //assert( pRoot->pgno==pCur->pgnoRoot || CORRUPT_DB );

  // If pCur->pKeyInfo is not NULL, then the caller that opened this cursor
  //expected to open it on an index b-tree. Otherwise, if pKeyInfo is
  //NULL, the caller expects a table b-tree. If this is not the case,
  //return an SQLITE_CORRUPT error.

  //Earlier versions of SQLite assumed that this test could not fail
  //if the root page was already loaded when this function was called (i.e.
  //if pCur->iPage>=0). But this is not so if the database is corrupted
  //in such a way that page pRoot is linked into a second b-tree table
  //(or the freelist).
  //assert( pRoot->intKey==1 || pRoot->intKey==0 );
  if (pRoot->isInit == 0 || (pCur->pKeyInfo == 0) != pRoot->intKey) {
    return sqlite3CorruptError(79798);
  }

skip_init:
  pCur->ix = 0;
  pCur->info.nSize = 0;
  pCur->curFlags &= ~(BTCF_AtLast | BTCF_ValidNKey | BTCF_ValidOvfl);

  if (pRoot->nCell > 0) {
    pCur->eState = CURSOR_VALID;
  } else if (!pRoot->leaf) {
    I64 subpage;
    if (pRoot->pgno != 1) {
      return sqlite3CorruptError(79810);
    }
    subpage = sqlite3Get4byte(&pRoot->aData[pRoot->hdrOffset + 8]);
    pCur->eState = CURSOR_VALID;
    rc = moveToChild(pCur,subpage);
  } else {
    pCur->eState = CURSOR_INVALID;
    rc = SQLITE_EMPTY;
  }
  return rc;
}

//Move the cursor down to the left-most leaf entry beneath the
//entry to which it is currently pointing.
//The left-most leaf is the one with the smallest key - the first
//in ascending order.
I32 moveToLeftmost(CBtCursor *pCur)
{
  I64 pgno;
  I64 rc = SQLITE_OK;
  CMemPage *pPage;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  while (rc == SQLITE_OK && !(pPage = pCur->pPage)->leaf) {
    //assert( pCur->ix<pPage->nCell );
    pgno = sqlite3Get4byte(pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*pCur->ix])[0] << 8) | (&pPage->aCellIdx[2*pCur->ix])[1])));
    rc = moveToChild(pCur,pgno);
  }
  return rc;
}

//Move the cursor down to the right-most leaf entry beneath the
//page to which it is currently pointing.  Notice the difference
//between moveToLeftmost() and moveToRightmost().  moveToLeftmost()
//finds the left-most entry beneath the *entry* whereas moveToRightmost()
//finds the right-most entry beneath the *page*.
//The right-most entry is the one with the largest key - the last
//key in ascending order.
I32 moveToRightmost(CBtCursor *pCur)
{
  I64 pgno;
  I64 rc = SQLITE_OK;
  CMemPage *pPage = 0;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( pCur->eState==CURSOR_VALID );
  while (!(pPage = pCur->pPage)->leaf) {
    pgno = sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]);
    pCur->ix = pPage->nCell;
    rc = moveToChild(pCur,pgno);
    if (rc) {
      return rc;
    }
  }
  pCur->ix = pPage->nCell - 1;
  //assert( pCur->info.nSize==0 );
  //assert( (pCur->curFlags & BTCF_ValidNKey)==0 );
  return SQLITE_OK;
}

// Move the cursor to the first entry in the table.  Return SQLITE_OK
//on success.  Set *pRes to 0 if the cursor actually points to something
//or set *pRes to 1 if the table is empty.
I32 sqlite3BtreeFirst(CBtCursor *pCur, I32 *pRes)
{
  I64 rc;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );
  rc = moveToRoot(pCur);
  if (rc == SQLITE_OK) {
    //assert( pCur->pPage->nCell>0 );
    *pRes = 0;
    rc = moveToLeftmost(pCur);
  } else if (rc == SQLITE_EMPTY) {
    //assert( pCur->pgnoRoot==0 || (pCur->pPage!=0 && pCur->pPage->nCell==0) );
    *pRes = 1;
    rc = SQLITE_OK;
  }
  return rc;
}

// Set *pRes to 1 (true) if the BTree pointed to by cursor pCur contains zero
//rows of content.  Set *pRes to 0 (false) if the table contains content.
//Return SQLITE_OK on success or some error code (ex: SQLITE_NOMEM) if
//something goes wrong.
I32 sqlite3BtreeIsEmpty(CBtCursor *pCur, I32 *pRes)
{
  I64 rc;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );
  if (pCur->eState == 0) {
    *pRes = 0;
    return SQLITE_OK;
  }
  rc = moveToRoot(pCur);
  if (rc == SQLITE_EMPTY) {
    *pRes = 1;
    rc = SQLITE_OK;
  } else {
    *pRes = 0;
  }
  return rc;
}

// Move the cursor to the last entry in the table.  Return SQLITE_OK
//on success.  Set *pRes to 0 if the cursor actually points to something
//or set *pRes to 1 if the table is empty.
I32 btreeLast(CBtCursor *pCur, I32 *pRes)
{
  I64 rc = moveToRoot(pCur);
  if (rc == SQLITE_OK) {
    //assert( pCur->eState==CURSOR_VALID );
    *pRes = 0;
    rc = moveToRightmost(pCur);
    if (rc == SQLITE_OK) {
      pCur->curFlags |= BTCF_AtLast;
    } else {
      pCur->curFlags &= -9;
    }
  } else if (rc == SQLITE_EMPTY) {
    //assert( pCur->pgnoRoot==0 || pCur->pPage->nCell==0 );
    *pRes = 1;
    rc = SQLITE_OK;
  }
  return rc;
}

I32 sqlite3BtreeLast(CBtCursor *pCur, I32 *pRes)
{
  //assert( cursorOwnsBtShared(pCur) );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );

  // If the cursor already points to the last entry, this is a no-op.
  if (CURSOR_VALID == pCur->eState && (pCur->curFlags & BTCF_AtLast) != 0) {
    //assert( cursorIsAtLastEntry(pCur) || CORRUPT_DB );
    *pRes = 0;
    return SQLITE_OK;
  }
  return btreeLast(pCur,pRes);
}

// Move the cursor so that it points to an entry in a table (a.k.a INTKEY)
//table near the key intKey.   Return a success code.
//If an exact match is not found, then the cursor is always
//left pointing at a leaf page which would hold the entry if it
//were present.  The cursor might point to an entry that comes
//before or after the key.
//An integer is written into *pRes which is the result of
//comparing the key with the entry to which the cursor is
//pointing.  The meaning of the integer written into
//*pRes is as follows:
//    *pRes<0      The cursor is left pointing at an entry that
//                 is smaller than intKey or if the table is empty
//                 and the cursor is therefore left point to nothing.
//    *pRes==0     The cursor is left pointing at an entry that
//                 exactly matches intKey.
//    *pRes>0      The cursor is left pointing at an entry that
//                 is larger than intKey.
I32 sqlite3BtreeTableMoveto(CBtCursor *pCur, I64 intKey, I32 biasRight, I32 *pRes)
{
  I64 rc;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );
  //assert( pRes );
  //assert( pCur->pKeyInfo==0 );
  //assert( pCur->eState!=CURSOR_VALID || pCur->curIntKey!=0 );

  // If the cursor is already positioned at the point we are trying
  //to move to, then just return without doing any work
  if (pCur->eState == CURSOR_VALID && (pCur->curFlags & BTCF_ValidNKey) != 0) {
    if (pCur->info.nKey == intKey) {
      *pRes = 0;
      return SQLITE_OK;
    }
    if (pCur->info.nKey < intKey) {
      if ((pCur->curFlags & BTCF_AtLast) != 0) {
        //assert( cursorIsAtLastEntry(pCur) || CORRUPT_DB );
        *pRes = -1;
        return SQLITE_OK;
      }
      // If the requested key is one more than the previous key, then
      //try to get there using sqlite3BtreeNext() rather than a full
      //binary search.  This is an optimization only.  The correct answer
      //is still obtained without this case, only a little more slowly.
      if (pCur->info.nKey + 1 == intKey) {
        *pRes = 0;
        rc = sqlite3BtreeNext(pCur,0);
        if (rc == SQLITE_OK) {
          getCellInfo(pCur);
          if (pCur->info.nKey == intKey) {
            return SQLITE_OK;
          }
        } else if (rc != SQLITE_DONE) {
          return rc;
        }
      }
    }
  }

  rc = moveToRoot(pCur);
  if (rc) {
    if (rc == SQLITE_EMPTY) {
      //assert( pCur->pgnoRoot==0 || pCur->pPage->nCell==0 );
      *pRes = -1;
      return SQLITE_OK;
    }
    return rc;
  }
  //assert( pCur->pPage );
  //assert( pCur->pPage->isInit );
  //assert( pCur->eState==CURSOR_VALID );
  //assert( pCur->pPage->nCell > 0 );
  //assert( pCur->iPage==0 || pCur->apPage[0]->intKey==pCur->curIntKey );
  //assert( pCur->curIntKey );

  for (; TRUE; ) {
    I64 lwr;
    I64 upr;
    I64 idx;
    I64 c;
    I64 chldPg;
    CMemPage *pPage = pCur->pPage;
    U8 *pCell;  //Pointer to current cell in pPage

    // pPage->nCell must be greater than zero. If this is the root-page
    //the cursor would have been INVALID above and this for(;;) loop
    //not run. If this is not the root-page, then the moveToChild() routine
    //would have already detected db corruption. Similarly, pPage must
    //be the right kind (index or table) of b-tree page. Otherwise
    //a moveToChild() or moveToRoot() call would have detected corruption.
    //assert( pPage->nCell>0 );
    //assert( pPage->intKey );
    lwr = 0;
    upr = pPage->nCell - 1;
    //assert( biasRight==0 || biasRight==1 );
    idx = upr >> (1 - biasRight);  //idx = biasRight ? upr : (lwr+upr)/2;
    for (; TRUE; ) {
      I64 nCellKey;
      pCell = pPage->aDataOfst + (pPage->maskPage & (((&pPage->aCellIdx[2*idx])[0] << 8) | (&pPage->aCellIdx[2*idx])[1]));
      if (pPage->intKeyLeaf) {
        while (0x80 <= *pCell++) {
          if (pCell >= pPage->aDataEnd) {
            return sqlite3CorruptError(80083);
          }
        }
      }
      nCellKey = sqlite3VarintValue(pCell);
      if (nCellKey < intKey) {
        lwr = idx + 1;
        if (lwr > upr) {
          c = -1;
          break;
        }
      } else if (nCellKey > intKey) {
        upr = idx - 1;
        if (lwr > upr) {
          c = 1;
          break;
        }
      } else {
        //assert( nCellKey==intKey );
        pCur->ix = idx & 0xFFFF;
        if (!pPage->leaf) {
          lwr = idx;
          goto moveto_table_next_layer;
        } else {
          pCur->curFlags |= BTCF_ValidNKey;
          pCur->info.nKey = nCellKey;
          pCur->info.nSize = 0;
          *pRes = 0;
          return SQLITE_OK;
        }
      }
      //assert( lwr+upr>=0 );
      idx = (lwr + upr) >> 1;  //idx = (lwr+upr)/2;
    }
    //assert( lwr==upr+1 || !pPage->leaf );
    //assert( pPage->isInit );
    if (pPage->leaf) {
      //assert( pCur->ix<pCur->pPage->nCell );
      pCur->ix = idx & 0xFFFF;
      *pRes = c;
      rc = SQLITE_OK;
      goto moveto_table_finish;
    }
moveto_table_next_layer:
    if (lwr >= (pPage->nCell | 0)) {
      chldPg = sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]);
    } else {
      chldPg = sqlite3Get4byte(pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*lwr])[0] << 8) | (&pPage->aCellIdx[2*lwr])[1])));
    }
    pCur->ix = lwr & 0xFFFF;
    rc = moveToChild(pCur,chldPg);
    if (rc) {
      break;
    }
  }
moveto_table_finish:
  pCur->info.nSize = 0;
  //assert( (pCur->curFlags & BTCF_ValidOvfl)==0 );
  return rc;
}

//Compare the "idx"-th cell on the page pPage against the key
//pointing to by pIdxKey using xRecordCompare.  Return negative or
//zero if the cell is less than or equal pIdxKey.  Return positive
//if unknown.
//   Return value negative:     Cell at pPage[idx] less than pIdxKey
//   Return value is zero:      Cell at pPage[idx] equals pIdxKey
//   Return value positive:     Nothing is known about the relationship
//                              of the cell at pPage[idx] and pIdxKey.
//This routine is part of an optimization.  It is always safe to return
//a positive value as that will cause the optimization to be skipped.
I32 indexCellCompare(CMemPage *pPage, I32 idx, CUnpackedRecord *pIdxKey,
    I32 (*xRecordCompare)(I32 p0,U8 *p1,CUnpackedRecord *p2))
{
  I64 c;
  I64 nCell;  //Size of the pCell cell in bytes
  U8 *pCell = pPage->aDataOfst + (pPage->maskPage & (((&pPage->aCellIdx[2*idx])[0] << 8) | (&pPage->aCellIdx[2*idx])[1]));

  nCell = pCell[0];
  if (nCell <= (pPage->max1bytePayload | 0)) {
    // This branch runs if the record-size field of the cell is a
    //single byte varint and the record fits entirely on the main
    //b-tree page.
    if (pCell + nCell >= pPage->aDataEnd) {
      return 99;
    }
    c = xRecordCompare(nCell,&pCell[1],pIdxKey);
  } else if (!(pCell[1] & 0x80) && (nCell = ((nCell & 0x7f) << 7) + pCell[1]) <= pPage->maxLocal) {
    // The record-size field is a 2 byte varint and the record
    //fits entirely on the main b-tree page.
    if (pCell + nCell >= pPage->aDataEnd) {
      return 99;
    }
    c = xRecordCompare(nCell,&pCell[2],pIdxKey);
  } else {
    // If the record extends into overflow pages, do not attempt
    //the optimization.
    c = 99;
  }
  return c;
}

//Return true (non-zero) if pCur is current pointing to the last
//page of a table.
I32 cursorOnLastPage(CBtCursor *pCur)
{
  I64 i;
  //assert( pCur->eState==CURSOR_VALID );
  for (i = 0; i < pCur->iPage; i++) {
    CMemPage *pPage = pCur->apPage[i];
    if (pCur->aiIdx[i] < pPage->nCell) {
      return 0;
    }
  }
  return 1;
}

// Move the cursor so that it points to an entry in an index table
//near the key pIdxKey.   Return a success code.
//If an exact match is not found, then the cursor is always
//left pointing at a leaf page which would hold the entry if it
//were present.  The cursor might point to an entry that comes
//before or after the key.
//An integer is written into *pRes which is the result of
//comparing the key with the entry to which the cursor is
//pointing.  The meaning of the integer written into
//*pRes is as follows:
//    *pRes<0      The cursor is left pointing at an entry that
//                 is smaller than pIdxKey or if the table is empty
//                 and the cursor is therefore left point to nothing.
//    *pRes==0     The cursor is left pointing at an entry that
//                 exactly matches pIdxKey.
//    *pRes>0      The cursor is left pointing at an entry that
//                 is larger than pIdxKey.
//The pIdxKey->eqSeen field is set to 1 if there
//exists an entry in the table that exactly matches pIdxKey.
I32 sqlite3BtreeIndexMoveto(CBtCursor *pCur, CUnpackedRecord *pIdxKey, I32 *pRes)
{
  I64 rc;
  I32 (*xRecordCompare)(I32 p0,U8 *p1,CUnpackedRecord *p2);

  //assert( cursorOwnsBtShared(pCur) );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );
  //assert( pRes );
  //assert( pCur->pKeyInfo!=0 );

  xRecordCompare = sqlite3VdbeFindCompare(pIdxKey);
  pIdxKey->errCode = 0;
  //assert( pIdxKey->default_rc==1
  //       || pIdxKey->default_rc==0
  //       || pIdxKey->default_rc==-1
  //  );

  // Check to see if we can skip a lot of work.  Two cases:

  //   (1) If the cursor is already pointing to the very last cell
  //       in the table and the pIdxKey search key is greater than or
  //       equal to that last cell, then no movement is required.

  //   (2) If the cursor is on the last page of the table and the first
  //       cell on that last page is less than or equal to the pIdxKey
  //       search key, then we can start the search on the current page
  //       without needing to go back to root.
  if (pCur->eState == CURSOR_VALID && pCur->pPage->leaf && cursorOnLastPage(pCur)) {
    I64 c;
    if ((pCur->ix | 0) == pCur->pPage->nCell - 1 && (c = indexCellCompare(pCur->pPage,pCur->ix,
        pIdxKey,xRecordCompare)) <= 0 && pIdxKey->errCode == SQLITE_OK) {
      *pRes = c;
      return SQLITE_OK;  //Cursor already pointing at the correct spot
    }
    if (pCur->iPage > 0 && indexCellCompare(pCur->pPage,0,pIdxKey,xRecordCompare) <= 0 &&
        pIdxKey->errCode == SQLITE_OK) {
      pCur->curFlags &= ~(BTCF_ValidOvfl | BTCF_AtLast);
      if (!pCur->pPage->isInit) {
        return sqlite3CorruptError(80278);
      }
      goto bypass_moveto_root;  //Start search on the current page
    }
    pIdxKey->errCode = SQLITE_OK;
  }

  rc = moveToRoot(pCur);
  if (rc) {
    if (rc == SQLITE_EMPTY) {
      //assert( pCur->pgnoRoot==0 || pCur->pPage->nCell==0 );
      *pRes = -1;
      return SQLITE_OK;
    }
    return rc;
  }

bypass_moveto_root:
  //assert( pCur->pPage );
  //assert( pCur->pPage->isInit );
  //assert( pCur->eState==CURSOR_VALID );
  //assert( pCur->pPage->nCell > 0 );
  //assert( pCur->curIntKey==0 );
  //assert( pIdxKey!=0 );
  for (; TRUE; ) {
    I64 lwr;
    I64 upr;
    I64 idx;
    I64 chldPg;
    CMemPage *pPage = pCur->pPage;
    U8 *pCell;  //Pointer to current cell in pPage

    // pPage->nCell must be greater than zero. If this is the root-page
    //the cursor would have been INVALID above and this for(;;) loop
    //not run. If this is not the root-page, then the moveToChild() routine
    //would have already detected db corruption. Similarly, pPage must
    //be the right kind (index or table) of b-tree page. Otherwise
    //a moveToChild() or moveToRoot() call would have detected corruption.
    //assert( pPage->nCell>0 );
    //assert( pPage->intKey==0 );
    lwr = 0;
    upr = pPage->nCell - 1;
    idx = upr >> 1;  //idx = (lwr+upr)/2;
    for (; TRUE; ) {
      I64 nCell;  //Size of the pCell cell in bytes
      pCell = pPage->aDataOfst + (pPage->maskPage & (((&pPage->aCellIdx[2*idx])[0] << 8) | (&pPage->aCellIdx[2*idx])[1]));

      // The maximum supported page-size is 65536 bytes. This means that
      //the maximum number of record bytes stored on an index B-Tree
      //page is less than 16384 bytes and may be stored as a 2-byte
      //varint. This information is used to attempt to avoid parsing
      //the entire cell by checking for the cases where the record is
      //stored entirely within the b-tree page by inspecting the first
      //2 bytes of the cell.
      nCell = pCell[0];
      if (nCell <= (pPage->max1bytePayload | 0)) {
        // This branch runs if the record-size field of the cell is a
        //single byte varint and the record fits entirely on the main
        //b-tree page.
        if (pCell + nCell >= pPage->aDataEnd) {
          rc = sqlite3CorruptError(80337);
          goto moveto_index_finish;
        }
        c = xRecordCompare(nCell,&pCell[1],pIdxKey);
      } else if (!(pCell[1] & 0x80) &&
          (nCell = ((nCell & 0x7f) << 7) + pCell[1]) <= pPage->maxLocal &&
              pCell + nCell < pPage->aDataEnd) {
        // The record-size field is a 2 byte varint and the record
        //fits entirely on the main b-tree page.
        c = xRecordCompare(nCell,&pCell[2],pIdxKey);
      } else {
        // The record flows over onto one or more overflow pages. In
        //this case the whole cell needs to be parsed, a buffer allocated
        //and accessPayload() used to retrieve the record into the
        //buffer before VdbeRecordCompare() can be called.

        //If the record is corrupt, the xRecordCompare routine may read
        //up to two varints past the end of the buffer. An extra 18
        //bytes of padding is allocated at the end of the buffer in
        //case this happens.
        U8 *pCellKey;
        U8 *pCellBody = pCell - pPage->childPtrSize;
        I64 nOverrun = 18;  //Size of the overrun padding
        pPage->xParseCell(pPage,pCellBody,&pCur->info);
        nCell = SqI32(pCur->info.nKey);  //True if key size is 2^32 or more  //Invalid key size:  0x80 0x80 0x00  //Invalid key size:  0x80 0x80 0x01  //Minimum legal index key size
        if (nCell < 2 || (nCell & 0xFFFFFFFF)/pCur->pBt->usableSize > pCur->pBt->nPage) {
          rc = sqlite3CorruptError(80368);
          goto moveto_index_finish;
        }
        pCellKey = sqlite3Malloc(nCell + nOverrun);
        if (pCellKey == 0) {
          rc = SQLITE_NOMEM_BKPT;
          goto moveto_index_finish;
        }
        pCur->ix = idx & 0xFFFF;
        rc = accessPayload(pCur,0,nCell & 0xFFFFFFFF,pCellKey,0);
        MemSet(pCellKey + nCell,0,nOverrun);  //Fix uninit warnings
        pCur->curFlags &= -5;
        if (rc) {
          sqlite3_free(pCellKey);
          goto moveto_index_finish;
        }
        c = sqlite3VdbeRecordCompare(nCell,pCellKey,pIdxKey);
        sqlite3_free(pCellKey);
      }
      //assert(
      //          (pIdxKey->errCode!=SQLITE_CORRUPT || c==0)
      //       && (pIdxKey->errCode!=SQLITE_NOMEM || pCur->pBtree->db->mallocFailed)
      //      );
      if (c < 0) {
        lwr = idx + 1;
      } else if (c > 0) {
        upr = idx - 1;
      } else {
        //assert( c==0 );
        *pRes = 0;
        rc = SQLITE_OK;
        pCur->ix = idx & 0xFFFF;
        if (pIdxKey->errCode) {
          rc = sqlite3CorruptError(80400);
        }
        goto moveto_index_finish;
      }
      if (lwr > upr) {
        break;
      }
      //assert( lwr+upr>=0 );
      idx = (lwr + upr) >> 1;  //idx = (lwr+upr)/2
    }
    //assert( lwr==upr+1 || (pPage->intKey && !pPage->leaf) );
    //assert( pPage->isInit );
    if (pPage->leaf) {
      //assert( pCur->ix<pCur->pPage->nCell || CORRUPT_DB );
      pCur->ix = idx & 0xFFFF;
      *pRes = c;
      rc = SQLITE_OK;
      goto moveto_index_finish;
    }
    if (lwr >= (pPage->nCell | 0)) {
      chldPg = sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]);
    } else {
      chldPg = sqlite3Get4byte(pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*lwr])[0] << 8) | (&pPage->aCellIdx[2*lwr])[1])));
    }

    // This block is similar to an in-lined version of:

    //   pCur->ix = (u16)lwr;
    //   rc = moveToChild(pCur, chldPg);
    //   if( rc ) break;
    pCur->info.nSize = 0;
    pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl);
    if (pCur->iPage >= BTCURSOR_MAX_DEPTH - 1) {
      return sqlite3CorruptError(80431);
    }
    pCur->aiIdx[pCur->iPage] = lwr & 0xFFFF;
    pCur->apPage[pCur->iPage] = pCur->pPage;
    pCur->ix = 0;
    pCur->iPage++;
    rc = getAndInitPage(pCur->pBt,chldPg,&pCur->pPage,pCur->curPagerFlags);
    if (rc == SQLITE_OK && (pCur->pPage->nCell < 1 || pCur->pPage->intKey != pCur->curIntKey)) {
      releasePage(pCur->pPage);
      rc = sqlite3CorruptError(80442);
    }
    if (rc) {
      pCur->pPage = pCur->apPage[SqI8(--pCur->iPage)];
      break;
    }
    //*** End of in-lined moveToChild() call
  }
moveto_index_finish:
  pCur->info.nSize = 0;
  //assert( (pCur->curFlags & BTCF_ValidOvfl)==0 );
  return rc;
}

//Return TRUE if the cursor is not pointing at an entry of the table.
//TRUE will be returned after a call to sqlite3BtreeNext() moves
//past the last entry in the table or sqlite3BtreePrev() moves past
//the first entry.  TRUE is also returned if the table is empty.
I32 sqlite3BtreeEof(CBtCursor *pCur)
{
  // TODO: What if the cursor is in CURSOR_REQUIRESEEK but all table entries
  //have been deleted? This API will need to change to return an error code
  //as well as the boolean result value.
  return CURSOR_VALID != pCur->eState;
}

//Return an estimate for the number of rows in the table that pCur is
//pointing to.  Return a negative number if no estimate is currently
//available.
I64 sqlite3BtreeRowCountEst(CBtCursor *pCur)
{
  I64 n;
  U8 noreg i;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( sqlite3_mutex_held(pCur->pBtree->db->mutex) );

  // Currently this interface is only called by the OP_IfSizeBetween
  //opcode and the OP_Count opcode with P3=1.  In either case,
  //the cursor will always be valid unless the btree is empty.
  if (pCur->eState != CURSOR_VALID) {
    return 0;
  }
  if (pCur->pPage->leaf == 0) {
    return -1;
  }

  n = pCur->pPage->nCell;
  for (i = 0; (i | 0) < pCur->iPage; i++) {
    n *= pCur->apPage[i]->nCell + 1;
  }
  return n;
}

//Advance the cursor to the next entry in the database.
//Return value:
//   SQLITE_OK        success
//   SQLITE_DONE      cursor is already pointing at the last element
//   otherwise        some kind of error occurred
//The main entry point is sqlite3BtreeNext().  That routine is optimized
//for the common case of merely incrementing the cell counter BtCursor.aiIdx
//to the next cell on the current page.  The (slower) btreeNext() helper
//routine is called when it is necessary to move to a different page or
//to restore the cursor.
//If bit 0x01 of the F argument in sqlite3BtreeNext(C,F) is 1, then the
//cursor corresponds to an SQL index and this routine could have been
//skipped if the SQL index had been a unique index.  The F argument
//is a hint to the implement.  SQLite btree implementation does not use
//this hint, but COMDB2 does.
I32 btreeNext(CBtCursor *pCur)
{
  I64 rc;
  I64 idx;
  CMemPage *pPage;

  //assert( cursorOwnsBtShared(pCur) );
  if (pCur->eState != CURSOR_VALID) {
    //assert( (pCur->curFlags & BTCF_ValidOvfl)==0 );
    if (pCur->eState >= 3) {
      rc = btreeRestoreCursorPosition(pCur);
    } else {
      rc = 0;
    }
    if (rc != SQLITE_OK) {
      return rc;
    }
    if (CURSOR_INVALID == pCur->eState) {
      return SQLITE_DONE;
    }
    if (pCur->eState == CURSOR_SKIPNEXT) {
      pCur->eState = CURSOR_VALID;
      if (pCur->skipNext > 0) {
        return SQLITE_OK;
      }
    }
  }

  pPage = pCur->pPage;
  idx = ++pCur->ix & 0xFFFF;
  if (sqlite3FaultSim(412)) {
    pPage->isInit = 0;
  }
  if (!pPage->isInit) {
    return sqlite3CorruptError(80543);
  }

  if (idx >= (pPage->nCell | 0)) {
    if (!pPage->leaf) {
      rc = moveToChild(pCur,sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]));
      if (rc) {
        return rc;
      }
      return moveToLeftmost(pCur);
    }
    do {
      if (pCur->iPage == 0) {
        pCur->eState = CURSOR_INVALID;
        return SQLITE_DONE;
      }
      moveToParent(pCur);
      pPage = pCur->pPage;
    } while (pCur->ix >= pPage->nCell);
    if (pPage->intKey) {
      return sqlite3BtreeNext(pCur,0);
    } else {
      return SQLITE_OK;
    }
  }
  if (pPage->leaf) {
    return SQLITE_OK;
  } else {
    return moveToLeftmost(pCur);
  }
}

I32 sqlite3BtreeNext(CBtCursor *pCur, I32 flags)
{
  CMemPage *pPage;  //Used in COMDB2 but not native SQLite
  //assert( cursorOwnsBtShared(pCur) );
  //assert( flags==0 || flags==1 );
  pCur->info.nSize = 0;
  pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl);
  if (pCur->eState != CURSOR_VALID) {
    return btreeNext(pCur);
  }
  pPage = pCur->pPage;
  if ((++pCur->ix & 0xFFFF) >= pPage->nCell) {
    pCur->ix--;
    return btreeNext(pCur);
  }
  if (pPage->leaf) {
    return SQLITE_OK;
  } else {
    return moveToLeftmost(pCur);
  }
  no_warn flags;
}

//Step the cursor to the back to the previous entry in the database.
//Return values:
//    SQLITE_OK     success
//    SQLITE_DONE   the cursor is already on the first element of the table
//    otherwise     some kind of error occurred
//The main entry point is sqlite3BtreePrevious().  That routine is optimized
//for the common case of merely decrementing the cell counter BtCursor.aiIdx
//to the previous cell on the current page.  The (slower) btreePrevious()
//helper routine is called when it is necessary to move to a different page
//or to restore the cursor.
//If bit 0x01 of the F argument to sqlite3BtreePrevious(C,F) is 1, then
//the cursor corresponds to an SQL index and this routine could have been
//skipped if the SQL index had been a unique index.  The F argument is a
//hint to the implement.  The native SQLite btree implementation does not
//use this hint, but COMDB2 does.
I32 btreePrevious(CBtCursor *pCur)
{
  I64 rc;
  CMemPage *pPage;

  //assert( cursorOwnsBtShared(pCur) );
  //assert( (pCur->curFlags & (BTCF_AtLast|BTCF_ValidOvfl|BTCF_ValidNKey))==0 );
  //assert( pCur->info.nSize==0 );
  if (pCur->eState != CURSOR_VALID) {
    if (pCur->eState >= 3) {
      rc = btreeRestoreCursorPosition(pCur);
    } else {
      rc = 0;
    }
    if (rc != SQLITE_OK) {
      return rc;
    }
    if (CURSOR_INVALID == pCur->eState) {
      return SQLITE_DONE;
    }
    if (CURSOR_SKIPNEXT == pCur->eState) {
      pCur->eState = CURSOR_VALID;
      if (pCur->skipNext < 0) {
        return SQLITE_OK;
      }
    }
  }

  pPage = pCur->pPage;
  if (sqlite3FaultSim(412)) {
    pPage->isInit = 0;
  }
  if (!pPage->isInit) {
    return sqlite3CorruptError(80636);
  }
  if (!pPage->leaf) {
    I64 idx = pCur->ix;
    rc = moveToChild(pCur,sqlite3Get4byte(pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*idx])[0] << 8) | (&pPage->aCellIdx[2*idx])[1]))));
    if (rc) {
      return rc;
    }
    rc = moveToRightmost(pCur);
  } else {
    while (pCur->ix == 0) {
      if (pCur->iPage == 0) {
        pCur->eState = CURSOR_INVALID;
        return SQLITE_DONE;
      }
      moveToParent(pCur);
    }
    //assert( pCur->info.nSize==0 );
    //assert( (pCur->curFlags & (BTCF_ValidOvfl))==0 );

    pCur->ix--;
    pPage = pCur->pPage;
    if (pPage->intKey && !pPage->leaf) {
      rc = sqlite3BtreePrevious(pCur,0);
    } else {
      rc = SQLITE_OK;
    }
  }
  return rc;
}

I32 sqlite3BtreePrevious(CBtCursor *pCur, I32 flags)
{
  //assert( cursorOwnsBtShared(pCur) );
  //assert( flags==0 || flags==1 );  //Used in COMDB2 but not native SQLite
  pCur->curFlags &= ~(BTCF_AtLast | BTCF_ValidOvfl | BTCF_ValidNKey);
  pCur->info.nSize = 0;
  if (pCur->eState != CURSOR_VALID || pCur->ix == 0 || pCur->pPage->leaf == 0) {
    return btreePrevious(pCur);
  }
  pCur->ix--;
  no_warn flags;
  return SQLITE_OK;
}

//Allocate a new page from the database file.
//The new page is marked as dirty.  (In other words, sqlite3PagerWrite()
//has already been called on the new page.)  The new page has also
//been referenced and the calling routine is responsible for calling
//sqlite3PagerUnref() on the new page when it is done.
//SQLITE_OK is returned on success.  Any other return value indicates
//an error.  *ppPage is set to NULL in the event of an error.
//If the "nearby" parameter is not 0, then an effort is made to
//locate a page close to the page number "nearby".  This can be used in an
//attempt to keep related pages close to each other in the database file,
//which in turn can make database access faster.
//If the eMode parameter is BTALLOC_EXACT and the nearby page exists
//anywhere on the free-list, then it is guaranteed to be returned.  If
//eMode is BTALLOC_LT then the page returned will be less than or equal
//to nearby if any such page exists.  If eMode is BTALLOC_ANY then there
//are no restrictions on which page is returned.
I32 allocateBtreePage(CBtShared *pBt, CMemPage **ppPage, U32 *pPgno, U32 nearby, U8 eMode)
{
  I64 sq_t1;
  CMemPage *pPage1;
  I64 rc;
  I64 n;  //Number of pages on the freelist
  I64 k;  //Number of leaves on the trunk of the freelist
  CMemPage *pTrunk = 0;
  CMemPage *pPrevTrunk = 0;
  I64 mxPage;  //Total size of the database file

  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( eMode==BTALLOC_ANY || (nearby>0 && IfNotOmitAV(pBt->autoVacuum)) );
  pPage1 = pBt->pPage1;
  mxPage = btreePagecount(pBt);
  // EVIDENCE-OF: R-21003-45125 The 4-byte big-endian integer at offset 36
  //stores the total number of pages on the freelist.
  n = sqlite3Get4byte(&pPage1->aData[36]);
  if (n >= mxPage) {
    return sqlite3CorruptError(80726);
  }
  if (n > 0) {
    // There are pages on the freelist.  Reuse one of those pages.
    I64 iTrunk;
    I64 searchList = 0;  //If the free-list must be searched for 'nearby'
    U32 noreg nSearch = 0;  //Count of the number of search attempts

    // If eMode==BTALLOC_EXACT and a query of the pointer-map
    //shows that the page 'nearby' is somewhere on the free-list, then
    //the entire-list will be searched for that page.
    if (eMode == BTALLOC_EXACT) {
      if (nearby <= mxPage) {
        U8 eType;
        //assert( nearby>0 );
        //assert( pBt->autoVacuum );
        rc = ptrmapGet(pBt,nearby,&eType,0);
        if (rc) {
          return rc;
        }
        if (eType == PTRMAP_FREEPAGE) {
          searchList = 1;
        }
      }
    } else if (eMode == BTALLOC_LE) {
      searchList = 1;
    }

    // Decrement the free-list count by 1. Set iTrunk to the index of the
    //first free-list trunk page. iPrevTrunk is initially 1.
    rc = sqlite3PagerWrite(pPage1->pDbPage);
    if (rc) {
      return rc;
    }
    sqlite3Put4byte(&pPage1->aData[36],(n - 1) & 0xFFFFFFFF);

    // The code within this loop is run only once if the 'searchList' variable
    //is not true. Otherwise, it runs once for each trunk-page on the
    //free-list until the page 'nearby' is located (eMode==BTALLOC_EXACT)
    //or until a page less than 'nearby' is located (eMode==BTALLOC_LT)
    do {
      pPrevTrunk = pTrunk;
      if (pPrevTrunk) {
        // EVIDENCE-OF: R-01506-11053 The first integer on a freelist trunk page
        //is the page number of the next freelist trunk page in the list or
        //zero if this is the last freelist trunk page.
        iTrunk = sqlite3Get4byte(&pPrevTrunk->aData[0]);
      } else {
        // EVIDENCE-OF: R-59841-13798 The 4-byte big-endian integer at offset 32
        //stores the page number of the first page of the freelist, or zero if
        //the freelist is empty.
        iTrunk = sqlite3Get4byte(&pPage1->aData[32]);
      }
      if (iTrunk > mxPage || nSearch++ > n) {
        rc = sqlite3CorruptError(80782);
      } else {
        rc = btreeGetUnusedPage(pBt,iTrunk,&pTrunk,0);
      }
      if (rc) {
        pTrunk = 0;
        goto end_allocate_page;
      }
      //assert( pTrunk!=0 );
      //assert( pTrunk->aData!=0 );
      // EVIDENCE-OF: R-13523-04394 The second integer on a freelist trunk page
      //is the number of leaf page pointers to follow.
      k = sqlite3Get4byte(&pTrunk->aData[4]);
      if (k == 0 && !searchList) {
        // The trunk has no leaves and the list is not being searched.
        //So extract the trunk page itself and use it as the newly
        //allocated page
        //assert( pPrevTrunk==0 );
        rc = sqlite3PagerWrite(pTrunk->pDbPage);
        if (rc) {
          goto end_allocate_page;
        }
        *pPgno = iTrunk;
        MemCpy(&pPage1->aData[32],&pTrunk->aData[0],4);
        *ppPage = pTrunk;
        pTrunk = 0;
      } else if (k > ((pBt->usableSize/4 - 2) & 0xFFFFFFFF)) {
        // Value of k is out of range.  Database corruption
        rc = sqlite3CorruptError(80811);
        goto end_allocate_page;
      } else if (searchList && (nearby == iTrunk || (iTrunk < nearby && eMode == BTALLOC_LE))) {
        // The list is being searched and this trunk page is the page
        //to allocate, regardless of whether it has leaves.
        *pPgno = iTrunk;
        *ppPage = pTrunk;
        searchList = 0;
        rc = sqlite3PagerWrite(pTrunk->pDbPage);
        if (rc) {
          goto end_allocate_page;
        }
        if (k == 0) {
          if (!pPrevTrunk) {
            MemCpy(&pPage1->aData[32],&pTrunk->aData[0],4);
          } else {
            rc = sqlite3PagerWrite(pPrevTrunk->pDbPage);
            if (rc != SQLITE_OK) {
              goto end_allocate_page;
            }
            MemCpy(&pPrevTrunk->aData[0],&pTrunk->aData[0],4);
          }
        } else {
          // The trunk page is required by the caller but it contains
          //pointers to free-list leaves. The first leaf becomes a trunk
          //page in this case.
          CMemPage *pNewTrunk;
          I64 iNewTrunk = sqlite3Get4byte(&pTrunk->aData[8]);
          if (iNewTrunk > mxPage) {
            rc = sqlite3CorruptError(80845);
            goto end_allocate_page;
          }
          rc = btreeGetUnusedPage(pBt,iNewTrunk,&pNewTrunk,0);
          if (rc != SQLITE_OK) {
            goto end_allocate_page;
          }
          rc = sqlite3PagerWrite(pNewTrunk->pDbPage);
          if (rc != SQLITE_OK) {
            releasePage(pNewTrunk);
            goto end_allocate_page;
          }
          MemCpy(&pNewTrunk->aData[0],&pTrunk->aData[0],4);
          sqlite3Put4byte(&pNewTrunk->aData[4],(k - 1) & 0xFFFFFFFF);
          MemCpy(&pNewTrunk->aData[8],&pTrunk->aData[12],(((k - 1) & 0xFFFFFFFF)*4) & 0xFFFFFFFF);
          releasePage(pNewTrunk);
          if (!pPrevTrunk) {
            //assert( sqlite3PagerIswriteable(pPage1->pDbPage) );
            sqlite3Put4byte(&pPage1->aData[32],iNewTrunk);
          } else {
            rc = sqlite3PagerWrite(pPrevTrunk->pDbPage);
            if (rc) {
              goto end_allocate_page;
            }
            sqlite3Put4byte(&pPrevTrunk->aData[0],iNewTrunk);
          }
        }
        pTrunk = 0;
      } else if (k > 0) {
        // Extract a leaf from the trunk
        I64 closest;
        I64 iPage;
        U8 *aData = pTrunk->aData;
        if (nearby > 0) {
          U32 noreg i;
          closest = 0;
          if (eMode == BTALLOC_LE) {
            for (i = 0; i < k; i++) {
              iPage = sqlite3Get4byte(&aData[(8 + ((i*4) & 0xFFFFFFFF)) & 0xFFFFFFFF]);
              if (iPage <= nearby) {
                closest = i;
                break;
              }
            }
          } else {
            I64 dist;
            dist = sqlite3AbsInt32(SqI32((sqlite3Get4byte(&aData[8]) - nearby) & 0xFFFFFFFF));
            for (i = 1; i < k; i++) {
              I64 d2 = sqlite3AbsInt32(SqI32((sqlite3Get4byte(&aData[(8 + ((i*4) & 0xFFFFFFFF)) & 0xFFFFFFFF]) - nearby) & 0xFFFFFFFF));
              if (d2 < dist) {
                closest = i;
                dist = d2;
              }
            }
          }
        } else {
          closest = 0;
        }

        iPage = sqlite3Get4byte(&aData[(8 + ((closest*4) & 0xFFFFFFFF)) & 0xFFFFFFFF]);
        if (iPage > mxPage || iPage < 2) {
          rc = sqlite3CorruptError(80910);
          goto end_allocate_page;
        }
        if (!searchList || (iPage == nearby || (iPage < nearby && eMode == BTALLOC_LE))) {
          I64 noContent;
          *pPgno = iPage;
          rc = sqlite3PagerWrite(pTrunk->pDbPage);
          if (rc) {
            goto end_allocate_page;
          }
          if (closest < ((k - 1) & 0xFFFFFFFF)) {
            MemCpy(&aData[(8 + ((closest*4) & 0xFFFFFFFF)) & 0xFFFFFFFF],
                &aData[(4 + ((k*4) & 0xFFFFFFFF)) & 0xFFFFFFFF],4);
          }
          sqlite3Put4byte(&aData[4],(k - 1) & 0xFFFFFFFF);
          if (!btreeGetHasContent(pBt,*pPgno)) {
            noContent = PAGER_GET_NOCONTENT;
          } else {
            noContent = 0;
          }
          rc = btreeGetUnusedPage(pBt,*pPgno,ppPage,noContent);
          if (rc == SQLITE_OK) {
            rc = sqlite3PagerWrite((*ppPage)->pDbPage);
            if (rc != SQLITE_OK) {
              releasePage(*ppPage);
              *ppPage = 0;
            }
          }
          searchList = 0;
        }
      }
      releasePage(pPrevTrunk);
      pPrevTrunk = 0;
    } while (searchList);
  } else {
    // There are no pages on the freelist, so append a new page to the
    //database image.

    //Normally, new pages allocated by this block can be requested from the
    //pager layer with the 'no-content' flag set. This prevents the pager
    //from trying to read the pages content from disk. However, if the
    //current transaction has already run one or more incremental-vacuum
    //steps, then the page we are about to allocate may contain content
    //that is required in the event of a rollback. In this case, do
    //not set the no-content flag. This causes the pager to load and journal
    //the current page content before overwriting it.

    //Note that the pager will not actually attempt to load or journal
    //content for any page that really does lie past the end of the database
    //file on disk. So the effects of disabling the no-content optimization
    //here are confined to those pages that lie between the end of the
    //database image and the end of the database file.
    I64 bNoContent;
    if (0 == pBt->bDoTruncate) {
      sq_t1 = PAGER_GET_NOCONTENT;
    } else {
      sq_t1 = 0;
    }
    bNoContent = sq_t1;

    rc = sqlite3PagerWrite(pBt->pPage1->pDbPage);
    if (rc) {
      return rc;
    }
    pBt->nPage++;
    if (pBt->nPage == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
      pBt->nPage++;
    }

    if (pBt->autoVacuum && ptrmapPageno(pBt,pBt->nPage) == pBt->nPage) {
      // If *pPgno refers to a pointer-map page, allocate two new pages
      //at the end of the file instead of one. The first allocated page
      //becomes a new pointer-map page, the second is used by the caller.
      CMemPage *pPg = 0;
      //assert( pBt->nPage!=PENDING_BYTE_PAGE(pBt) );
      rc = btreeGetUnusedPage(pBt,pBt->nPage,&pPg,bNoContent);
      if (rc == SQLITE_OK) {
        rc = sqlite3PagerWrite(pPg->pDbPage);
        releasePage(pPg);
      }
      if (rc) {
        return rc;
      }
      pBt->nPage++;
      if (pBt->nPage == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
        pBt->nPage++;
      }
    }
    sqlite3Put4byte(28 + pBt->pPage1->aData,pBt->nPage);
    *pPgno = pBt->nPage;

    //assert( *pPgno!=PENDING_BYTE_PAGE(pBt) );
    rc = btreeGetUnusedPage(pBt,*pPgno,ppPage,bNoContent);
    if (rc) {
      return rc;
    }
    rc = sqlite3PagerWrite((*ppPage)->pDbPage);
    if (rc != SQLITE_OK) {
      releasePage(*ppPage);
      *ppPage = 0;
    } else if (pBt->btsFlags & BTS_FAST_SECURE) {
      // The page may have been loaded from content that an incremental
      //vacuum step vacated earlier in this transaction.
      MemSet((*ppPage)->aData,0,pBt->pageSize);
    }
  }

  //assert( CORRUPT_DB || *pPgno!=PENDING_BYTE_PAGE(pBt) );

end_allocate_page:
  releasePage(pTrunk);
  releasePage(pPrevTrunk);
  //assert( rc!=SQLITE_OK || sqlite3PagerPageRefcount((*ppPage)->pDbPage)<=1 );
  //assert( rc!=SQLITE_OK || (*ppPage)->isInit==0 );
  return rc;
}

//This function is used to add page iPage to the database file free-list.
//It is assumed that the page is not already a part of the free-list.
//The value passed as the second argument to this function is optional.
//If the caller happens to have a pointer to the MemPage object
//corresponding to page iPage handy, it may pass it as the second value.
//Otherwise, it may pass NULL.
//If a pointer to a MemPage object is passed as the second argument,
//its reference count is not altered by this function.
I32 freePage2(CBtShared *pBt, CMemPage *pMemPage, U32 iPage)
{
  CMemPage *pTrunk = 0;  //Free-list trunk page
  I64 iTrunk = 0;  //Page number of free-list trunk page
  CMemPage *pPage1 = pBt->pPage1;  //Local reference to page 1
  CMemPage *pPage;  //Page being freed. May be NULL.
  I32 rc;  //Return Code
  I64 nFree;  //Initial number of pages on free-list

  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( CORRUPT_DB || iPage>1 );
  //assert( !pMemPage || pMemPage->pgno==iPage );

  if (iPage < 2 || iPage > pBt->nPage) {
    return sqlite3CorruptError(81041);
  }
  if (pMemPage) {
    pPage = pMemPage;
    sqlite3PagerRef(pPage->pDbPage);
  } else {
    pPage = btreePageLookup(pBt,iPage);
  }

  // Increment the free page count on pPage1
  rc = sqlite3PagerWrite(pPage1->pDbPage);
  if (rc) {
    goto freepage_out;
  }
  nFree = sqlite3Get4byte(&pPage1->aData[36]);
  sqlite3Put4byte(&pPage1->aData[36],(nFree + 1) & 0xFFFFFFFF);

  if (pBt->btsFlags & BTS_SECURE_DELETE) {
    // If the secure_delete option is enabled, then
    //always fully overwrite deleted information with zeros.
    if ((!pPage && SqI32(rc = btreeGetPage(pBt,iPage,&pPage,0)) != 0) ||
        SqI32(rc = sqlite3PagerWrite(pPage->pDbPage)) != 0) {
      goto freepage_out;
    }
    MemSet(pPage->aData,0,pPage->pBt->pageSize);
  }

  // If the database supports auto-vacuum, write an entry in the pointer-map
  //to indicate that the page is free.
  if (pBt->autoVacuum) {
    ptrmapPut(pBt,iPage,PTRMAP_FREEPAGE,0,&rc);
    if (rc) {
      goto freepage_out;
    }
  }

  // Now manipulate the actual database free-list structure. There are two
  //possibilities. If the free-list is currently empty, or if the first
  //trunk page in the free-list is full, then this page will become a
  //new free-list trunk page. Otherwise, it will become a leaf of the
  //first trunk page in the current free-list. This block tests if it
  //is possible to add the page as a new free-list leaf.
  if (nFree != 0) {
    I64 nLeaf;  //Initial number of leaf cells on trunk page

    iTrunk = sqlite3Get4byte(&pPage1->aData[32]);
    if (iTrunk > btreePagecount(pBt)) {
      rc = sqlite3CorruptError(81088);
      goto freepage_out;
    }
    rc = btreeGetPage(pBt,iTrunk,&pTrunk,0);
    if (rc != SQLITE_OK) {
      goto freepage_out;
    }

    nLeaf = sqlite3Get4byte(&pTrunk->aData[4]);
    //assert( pBt->usableSize>32 );
    if (nLeaf > ((pBt->usableSize/4 - 2) & 0xFFFFFFFF)) {
      rc = sqlite3CorruptError(81099);
      goto freepage_out;
    }
    if (nLeaf < ((pBt->usableSize/4 - 8) & 0xFFFFFFFF)) {
      // In this case there is room on the trunk page to insert the page
      //being freed as a new leaf.

      //Note that the trunk page is not really full until it contains
      //usableSize/4 - 2 entries, not usableSize/4 - 8 entries as we have
      //coded.  But due to a coding error in versions of SQLite prior to
      //3.6.0, databases with freelist trunk pages holding more than
      //usableSize/4 - 8 entries will be reported as corrupt.  In order
      //to maintain backwards compatibility with older versions of SQLite,
      //we will continue to restrict the number of entries to usableSize/4 - 8
      //for now.  At some point in the future (once everyone has upgraded
      //to 3.6.0 or later) we should consider fixing the conditional above
      //to read "usableSize/4-2" instead of "usableSize/4-8".

      //EVIDENCE-OF: R-19920-11576 However, newer versions of SQLite still
      //avoid using the last six entries in the freelist trunk page array in
      //order that database files created by newer versions of SQLite can be
      //read by older versions of SQLite.
      rc = sqlite3PagerWrite(pTrunk->pDbPage);
      if (rc == SQLITE_OK) {
        sqlite3Put4byte(&pTrunk->aData[4],(nLeaf + 1) & 0xFFFFFFFF);
        sqlite3Put4byte(&pTrunk->aData[(8 + ((nLeaf*4) & 0xFFFFFFFF)) & 0xFFFFFFFF],iPage);
        if (pPage && (pBt->btsFlags & BTS_SECURE_DELETE) == 0) {
          sqlite3PagerDontWrite(pPage->pDbPage);
        }
        rc = btreeSetHasContent(pBt,iPage);
      }
      goto freepage_out;
    }
  }

  // If control flows to this point, then it was not possible to add the
  //the page being freed as a leaf page of the first trunk in the free-list.
  //Possibly because the free-list is empty, or possibly because the
  //first trunk in the free-list is full. Either way, the page being freed
  //will become the new first trunk page in the free-list.
  if (pPage == 0 && SQLITE_OK != SqI32(rc = btreeGetPage(pBt,iPage,&pPage,0))) {
    goto freepage_out;
  }
  rc = sqlite3PagerWrite(pPage->pDbPage);
  if (rc != SQLITE_OK) {
    goto freepage_out;
  }
  sqlite3Put4byte(pPage->aData,iTrunk);
  sqlite3Put4byte(&pPage->aData[4],0);
  sqlite3Put4byte(&pPage1->aData[32],iPage);

freepage_out:
  if (pPage) {
    pPage->isInit = 0;
  }
  releasePage(pPage);
  releasePage(pTrunk);
  return rc;
}

U0 freePage(CMemPage *pPage, I32 *pRC)
{
  if (*pRC == SQLITE_OK) {
    *pRC = freePage2(pPage->pBt,pPage,pPage->pgno);
  }
}

//Free the overflow pages associated with the given Cell.
I32 clearCellOverflow(CMemPage *pPage, U8 *pCell, CCellInfo *pInfo)
{
  CBtShared *pBt;
  I64 ovflPgno;
  I64 rc;
  I64 nOvfl;
  I64 ovflPageSize;

  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pInfo->nLocal!=pInfo->nPayload );
  if (pCell + pInfo->nSize > pPage->aDataEnd) {
    // Cell extends past end of page
    return sqlite3CorruptError(81188);
  }
  ovflPgno = sqlite3Get4byte(pCell + pInfo->nSize - 4);
  pBt = pPage->pBt;
  //assert( pBt->usableSize > 4 );
  ovflPageSize = (pBt->usableSize - 4) & 0xFFFFFFFF;
  nOvfl = SqI32(SqU64(((pInfo->nPayload - pInfo->nLocal) & 0xFFFFFFFF) + ovflPageSize - 1)/ovflPageSize);
  //assert( nOvfl>0 );
  while (nOvfl--) {
    U32 iNext = 0;
    CMemPage *pOvfl = 0;
    if (ovflPgno < 2 || ovflPgno > btreePagecount(pBt)) {
      // 0 is not a legal page number and page 1 cannot be an
      //overflow page. Therefore if ovflPgno<2 or past the end of the
      //file the database must be corrupt.
      return sqlite3CorruptError(81203);
    }
    if (nOvfl) {
      rc = getOverflowPage(pBt,ovflPgno,&pOvfl,&iNext);
      if (rc) {
        return rc;
      }
    }

    if ((pOvfl || (pOvfl = btreePageLookup(pBt,ovflPgno)) != 0) &&
        sqlite3PagerPageRefcount(pOvfl->pDbPage) != 1) {
      // There is no reason any cursor should have an outstanding reference
      //to an overflow page belonging to a cell that is being deleted/updated.
      //So if there exists more than one reference to this page, then it
      //must not really be an overflow page and the database must be corrupt.
      //It is helpful to detect this before calling freePage2(), as
      //freePage2() may zero the page contents if secure-delete mode is
      //enabled. If this 'overflow' page happens to be a page that the
      //caller is iterating through or using in some other way, this
      //can be problematic.
      rc = sqlite3CorruptError(81223);
    } else {
      rc = freePage2(pBt,pOvfl,ovflPgno);
    }

    if (pOvfl) {
      sqlite3PagerUnref(pOvfl->pDbPage);
    }
    if (rc) {
      return rc;
    }
    ovflPgno = iNext;
  }
  return SQLITE_OK;
}

//Create the byte sequence used to represent a cell on page pPage
//and write that byte sequence into pCell[].  Overflow pages are
//allocated and filled in as necessary.  The calling procedure
//is responsible for making sure sufficient space has been allocated
//for pCell[].
//Note that pCell does not necessary need to point to the pPage->aData
//area.  pCell might point to some temporary storage.  The cell will
//be constructed in this temporary area then copied into pPage->aData
//later.
I32 fillInCell(CMemPage *pPage, U8 *pCell, CBtreePayload *pX, I32 *pnSize)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 nPayload;
  U8 *pSrc;
  I64 nSrc;
  I64 n;
  I32 rc;
  I64 mn;
  I64 spaceLeft;
  CMemPage *pToRelease;
  U8 *pPrior;
  U8 *pPayload;
  CBtShared *pBt;
  U32 pgnoOvfl;
  I64 nHeader;

  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );

  // pPage is not necessarily writeable since pCell might be auxiliary
  //buffer space that is separate from the pPage buffer area
  //assert( pCell<pPage->aData || pCell>=&pPage->aData[pPage->pBt->pageSize]
  //            || sqlite3PagerIswriteable(pPage->pDbPage) );

  // Fill in the header.
  nHeader = pPage->childPtrSize;
  if (pPage->intKey) {
    nPayload = pX->nData + pX->nZero;
    pSrc = pX->pData;
    nSrc = pX->nData;
    //assert( pPage->intKeyLeaf );  //fillInCell() only called for leaves
    if ((nPayload & 0xFFFFFFFF) < 128) {
      pCell[nHeader] = nPayload & 0xFF;
      sq_t1 = 1;
    } else {
      sq_t1 = sqlite3PutVarint(&pCell[nHeader],nPayload);
    }
    nHeader += sq_t1 & 0xFF;
    nHeader += sqlite3PutVarint(&pCell[nHeader],*(&pX->nKey)(U64 *));
  } else {
    //assert( pX->nKey<=0x7fffffff && pX->pKey!=0 );
    nSrc = nPayload = SqI32(pX->nKey);
    pSrc = pX->pKey;
    if ((nPayload & 0xFFFFFFFF) < 128) {
      pCell[nHeader] = nPayload & 0xFF;
      sq_t2 = 1;
    } else {
      sq_t2 = sqlite3PutVarint(&pCell[nHeader],nPayload);
    }
    nHeader += sq_t2 & 0xFF;
  }

  // Fill in the payload
  pPayload = &pCell[nHeader];
  if (nPayload <= (pPage->maxLocal | 0)) {
    // This is the common case where everything fits on the btree page
    //and no overflow pages are required.
    n = nHeader + nPayload;
    if (n < 4) {
      n = 4;
      pPayload[nPayload] = 0;
    }
    *pnSize = n;
    //assert( nSrc<=nPayload );
    MemCpy(pPayload,pSrc,nSrc);
    MemSet(pPayload + nSrc,0,nPayload - nSrc);
    return SQLITE_OK;
  }

  // If we reach this point, it means that some of the content will need
  //to spill onto overflow pages.
  mn = pPage->minLocal;
  n = SqI32(((mn & 0xFFFFFFFF) + ((nPayload - mn) & 0xFFFFFFFF)%((pPage->pBt->usableSize - 4) & 0xFFFFFFFF)) & 0xFFFFFFFF);
  if (n > (pPage->maxLocal | 0)) {
    n = mn;
  }
  spaceLeft = n;
  *pnSize = n + nHeader + 4;
  pPrior = &pCell[nHeader + n];
  pToRelease = 0;
  pgnoOvfl = 0;
  pBt = pPage->pBt;

  // At this point variables should be set as follows:

  //  nPayload           Total payload size in bytes
  //  pPayload           Begin writing payload here
  //  spaceLeft          Space available at pPayload.  If nPayload>spaceLeft,
  //                     that means content must spill into overflow pages.
  //  *pnSize            Size of the local cell (not counting overflow pages)
  //  pPrior             Where to write the pgno of the first overflow page

  //Use a call to btreeParseCellPtr() to verify that the values above
  //were computed correctly.

  // Write the payload into the local Cell and any extra into overflow pages
  while (1) {
    n = nPayload;
    if (n > spaceLeft) {
      n = spaceLeft;
    }

    // If pToRelease is not zero than pPayload points into the data area
    //of pToRelease.  Make sure pToRelease is still writeable.
    //assert( pToRelease==0 || sqlite3PagerIswriteable(pToRelease->pDbPage) );

    // If pPayload is part of the data area of pPage, then make sure pPage
    //is still writeable
    //assert( pPayload<pPage->aData || pPayload>=&pPage->aData[pBt->pageSize]
    //            || sqlite3PagerIswriteable(pPage->pDbPage) );

    if (nSrc >= n) {
      MemCpy(pPayload,pSrc,n);
    } else if (nSrc > 0) {
      n = nSrc;
      MemCpy(pPayload,pSrc,n);
    } else {
      MemSet(pPayload,0,n);
    }
    nPayload -= n;
    if (nPayload <= 0) {
      break;
    }
    pPayload += n;
    pSrc += n;
    nSrc -= n;
    spaceLeft -= n;
    if (spaceLeft == 0) {
      CMemPage *pOvfl = 0;
      I64 pgnoPtrmap = pgnoOvfl;  //Overflow page pointer-map entry page
      if (pBt->autoVacuum) {
        do {
          pgnoOvfl++;
        } while (ptrmapPageno(pBt,pgnoOvfl) == pgnoOvfl ||
            pgnoOvfl == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF));
      }
      rc = allocateBtreePage(pBt,&pOvfl,&pgnoOvfl,pgnoOvfl,0);
      // If the database supports auto-vacuum, and the second or subsequent
      //overflow page is being allocated, add an entry to the pointer-map
      //for that page now.

      //If this is the first overflow page, then write a partial entry
      //to the pointer-map. If we write nothing to this pointer-map slot,
      //then the optimistic overflow chain processing in clearCell()
      //may misinterpret the uninitialized values and delete the
      //wrong pages from the database.
      if (pBt->autoVacuum && rc == SQLITE_OK) {
        I64 eType;
        if (pgnoPtrmap) {
          sq_t3 = PTRMAP_OVERFLOW2;
        } else {
          sq_t3 = PTRMAP_OVERFLOW1;
        }
        eType = sq_t3;
        ptrmapPut(pBt,pgnoOvfl,eType,pgnoPtrmap,&rc);
        if (rc) {
          releasePage(pOvfl);
        }
      }
      if (rc) {
        releasePage(pToRelease);
        return rc;
      }

      // If pToRelease is not zero than pPrior points into the data area
      //of pToRelease.  Make sure pToRelease is still writeable.
      //assert( pToRelease==0 || sqlite3PagerIswriteable(pToRelease->pDbPage) );

      // If pPrior is part of the data area of pPage, then make sure pPage
      //is still writeable
      //assert( pPrior<pPage->aData || pPrior>=&pPage->aData[pBt->pageSize]
      //            || sqlite3PagerIswriteable(pPage->pDbPage) );

      sqlite3Put4byte(pPrior,pgnoOvfl);
      releasePage(pToRelease);
      pToRelease = pOvfl;
      pPrior = pOvfl->aData;
      sqlite3Put4byte(pPrior,0);
      pPayload = &pOvfl->aData[4];
      spaceLeft = SqI32((pBt->usableSize - 4) & 0xFFFFFFFF);
    }
  }
  releasePage(pToRelease);
  return SQLITE_OK;
}

//Remove the i-th cell from pPage.  This routine effects pPage only.
//The cell content is not freed or deallocated.  It is assumed that
//the cell content has been copied someplace else.  This routine just
//removes the reference to the cell from pPage.
//"sz" must be the number of bytes in the cell.
U0 dropCell(CMemPage *pPage, I32 idx, I32 sz, I32 *pRC)
{
  I64 pc;  //Offset to cell content of cell being deleted
  U8 *data;  //pPage->aData
  U8 *ptr;  //Used to move bytes around within data[]
  I64 rc;  //The return code
  I64 hdr;  //Beginning of the header.  0 most pages.  100 page 1

  if (*pRC) {
    return;
  }
  //assert( idx>=0 );
  //assert( idx<pPage->nCell );
  //assert( CORRUPT_DB || sz==cellSize(pPage, idx) );
  //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( pPage->nFree>=0 );
  data = pPage->aData;
  ptr = &pPage->aCellIdx[2*idx];
  //assert( pPage->pBt->usableSize > (u32)(ptr-data) );
  pc = (ptr[0] << 8) | ptr[1];
  hdr = pPage->hdrOffset;
  if (((pc + (sz & 0xFFFFFFFF)) & 0xFFFFFFFF) > pPage->pBt->usableSize) {
    *pRC = sqlite3CorruptError(81479);
    return;
  }
  rc = freeSpace(pPage,SqI32(pc),sz);
  if (rc) {
    *pRC = rc;
    return;
  }
  pPage->nCell--;
  if (pPage->nCell == 0) {
    MemSet(&data[hdr + 1],0,4);
    data[hdr + 7] = 0;
    (&data[hdr + 5])[0] = (pPage->pBt->usableSize >> 8) & 0xFF;
    (&data[hdr + 5])[1] = pPage->pBt->usableSize & 0xFF;
    pPage->nFree = (((((pPage->pBt->usableSize - pPage->hdrOffset) & 0xFFFFFFFF) - pPage->childPtrSize) & 0xFFFFFFFF) - 8) & 0xFFFFFFFF;
  } else {
    SqMemMove(ptr,ptr + 2,2*(pPage->nCell - idx));
    (&data[hdr + 3])[0] = pPage->nCell >> 8;
    (&data[hdr + 3])[1] = pPage->nCell & 0xFF;
    pPage->nFree += 2;
  }
}

//Insert a new cell on pPage at cell index "i".  pCell points to the
//content of the cell.
//If the cell content will fit on the page, then put it there.  If it
//will not fit, then make a copy of the cell content into pTemp if
//pTemp is not null.  Regardless of pTemp, allocate a new entry
//in pPage->apOvfl[] and make it point to the cell content (either
//in pTemp or the original pCell) and also record its index.
//Allocating a new entry in pPage->aCell[] implies that
//pPage->nOverflow is incremented.
//The insertCellFast() routine below works exactly the same as
//insertCell() except that it lacks the pTemp and iChild parameters
//which are assumed zero.  Other than that, the two routines are the
//same.
//Fixes or enhancements to this routine should be reflected in
//insertCellFast()!
I32 insertCell(CMemPage *pPage, I32 i, U8 *pCell, I32 sz, U8 *pTemp, U32 iChild)
{
  I32 idx = 0;  //Where to write new cell content in data[]
  I64 j;  //Loop counter
  U8 *data;  //The content of the whole page
  U8 *pIns;  //The point in pPage->aCellIdx[] where no cell inserted

  //assert( i>=0 && i<=pPage->nCell+pPage->nOverflow );
  //assert( MX_CELL(pPage->pBt)<=10921 );
  //assert( pPage->nCell<=MX_CELL(pPage->pBt) || CORRUPT_DB );
  //assert( pPage->nOverflow<=ArraySize(pPage->apOvfl) );
  //assert( ArraySize(pPage->apOvfl)==ArraySize(pPage->aiOvfl) );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( sz==pPage->xCellSize(pPage, pCell) || CORRUPT_DB );
  //assert( pPage->nFree>=0 );
  //assert( iChild>0 );
  if (pPage->nOverflow || sz + 2 > pPage->nFree) {
    if (pTemp) {
      MemCpy(pTemp,pCell,sz);
      pCell = pTemp;
    }
    sqlite3Put4byte(pCell,iChild);
    j = pPage->nOverflow++;
    // Comparison against ArraySize-1 since we hold back one extra slot
    //as a contingency.  In other words, never need more than 3 overflow
    //slots but 4 are allocated, just to be safe.
    //assert( j < ArraySize(pPage->apOvfl)-1 );
    pPage->apOvfl[j] = pCell;
    pPage->aiOvfl[j] = i & 0xFFFF;

    // When multiple overflows occur, they are always sequential and in
    //sorted order.  This invariants arise because multiple overflows can
    //only occur when inserting divider cells into the parent page during
    //balancing, and the dividers are adjacent and sorted.
    //assert( j==0 || pPage->aiOvfl[j-1]<(u16)i );  //Overflows in sorted order
    //assert( j==0 || i==pPage->aiOvfl[j-1]+1 );  //Overflows are sequential
  } else {
    I64 rc = sqlite3PagerWrite(pPage->pDbPage);
    if (rc != 0) {
      return rc;
    }
    //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
    data = pPage->aData;
    //assert( &data[pPage->cellOffset]==pPage->aCellIdx );
    rc = allocateSpace(pPage,sz,&idx);
    if (rc) {
      return rc;
    }
    // The allocateSpace() routine guarantees the following properties
    //if it returns successfully
    //assert( idx >= 0 );
    //assert( idx >= pPage->cellOffset+2*pPage->nCell+2 || CORRUPT_DB );
    //assert( idx+sz <= (int)pPage->pBt->usableSize );
    pPage->nFree -= (2 + sz) & 0xFFFF;
    // In a corrupt database where an entry in the cell index section of
    //a btree page has a value of 3 or less, the pCell value might point
    //as many as 4 bytes in front of the start of the aData buffer for
    //the source page.  Make sure this does not cause problems by not
    //reading the first 4 bytes
    MemCpy(&data[idx + 4],pCell + 4,sz - 4);
    sqlite3Put4byte(&data[idx],iChild);
    pIns = pPage->aCellIdx + i*2;
    if (i < (pPage->nCell | 0)) {
      SqMemMove(pIns + 2,pIns,2*(pPage->nCell - i));
    }
    pIns[0] = (idx >> 8) & 0xFF;
    pIns[1] = idx & 0xFF;
    pPage->nCell++;
    // increment the cell count
    if ((++data[pPage->hdrOffset + 4] & 0xFF) == 0) {
      data[pPage->hdrOffset + 3]++;
    }
    //assert( get2byte(&data[pPage->hdrOffset+3])==pPage->nCell || CORRUPT_DB );
    if (pPage->pBt->autoVacuum) {
      I32 rc2 = SQLITE_OK;
      // The cell may contain a pointer to an overflow page. If so, write
      //the entry for the overflow page into the pointer map.
      ptrmapPutOvflPtr(pPage,pPage,pCell,&rc2);
      if (rc2) {
        return rc2;
      }
    }
  }
  return SQLITE_OK;
}

//This variant of insertCell() assumes that the pTemp and iChild
//parameters are both zero.  Use this variant in sqlite3BtreeInsert()
//for performance improvement, and also so that this variant is only
//called from that one place, and is thus inlined, and thus runs must
//faster.
//Fixes or enhancements to this routine should be reflected into
//the insertCell() routine.
I32 insertCellFast(CMemPage *pPage, I32 i, U8 *pCell, I32 sz)
{
  I32 idx = 0;  //Where to write new cell content in data[]
  I64 j;  //Loop counter
  U8 *data;  //The content of the whole page
  U8 *pIns;  //The point in pPage->aCellIdx[] where no cell inserted

  //assert( i>=0 && i<=pPage->nCell+pPage->nOverflow );
  //assert( MX_CELL(pPage->pBt)<=10921 );
  //assert( pPage->nCell<=MX_CELL(pPage->pBt) || CORRUPT_DB );
  //assert( pPage->nOverflow<=ArraySize(pPage->apOvfl) );
  //assert( ArraySize(pPage->apOvfl)==ArraySize(pPage->aiOvfl) );
  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( sz==pPage->xCellSize(pPage, pCell) || CORRUPT_DB );
  //assert( pPage->nFree>=0 );
  //assert( pPage->nOverflow==0 );
  if (sz + 2 > pPage->nFree) {
    j = pPage->nOverflow++;
    // Comparison against ArraySize-1 since we hold back one extra slot
    //as a contingency.  In other words, never need more than 3 overflow
    //slots but 4 are allocated, just to be safe.
    //assert( j < ArraySize(pPage->apOvfl)-1 );
    pPage->apOvfl[j] = pCell;
    pPage->aiOvfl[j] = i & 0xFFFF;

    // When multiple overflows occur, they are always sequential and in
    //sorted order.  This invariants arise because multiple overflows can
    //only occur when inserting divider cells into the parent page during
    //balancing, and the dividers are adjacent and sorted.
    //assert( j==0 || pPage->aiOvfl[j-1]<(u16)i );  //Overflows in sorted order
    //assert( j==0 || i==pPage->aiOvfl[j-1]+1 );  //Overflows are sequential
  } else {
    I64 rc = sqlite3PagerWrite(pPage->pDbPage);
    if (rc != SQLITE_OK) {
      return rc;
    }
    //assert( sqlite3PagerIswriteable(pPage->pDbPage) );
    data = pPage->aData;
    //assert( &data[pPage->cellOffset]==pPage->aCellIdx );
    rc = allocateSpace(pPage,sz,&idx);
    if (rc) {
      return rc;
    }
    // The allocateSpace() routine guarantees the following properties
    //if it returns successfully
    //assert( idx >= 0 );
    //assert( idx >= pPage->cellOffset+2*pPage->nCell+2 || CORRUPT_DB );
    //assert( idx+sz <= (int)pPage->pBt->usableSize );
    pPage->nFree -= (2 + sz) & 0xFFFF;
    MemCpy(&data[idx],pCell,sz);
    pIns = pPage->aCellIdx + i*2;
    if (i < (pPage->nCell | 0)) {
      SqMemMove(pIns + 2,pIns,2*(pPage->nCell - i));
    }
    pIns[0] = (idx >> 8) & 0xFF;
    pIns[1] = idx & 0xFF;
    pPage->nCell++;
    // increment the cell count
    if ((++data[pPage->hdrOffset + 4] & 0xFF) == 0) {
      data[pPage->hdrOffset + 3]++;
    }
    //assert( get2byte(&data[pPage->hdrOffset+3])==pPage->nCell || CORRUPT_DB );
    if (pPage->pBt->autoVacuum) {
      I32 rc2 = SQLITE_OK;
      // The cell may contain a pointer to an overflow page. If so, write
      //the entry for the overflow page into the pointer map.
      ptrmapPutOvflPtr(pPage,pPage,pCell,&rc2);
      if (rc2) {
        return rc2;
      }
    }
  }
  return SQLITE_OK;
}

//Make sure the cell sizes at idx, idx+1, ..., idx+N-1 have been
//computed.
U0 populateCellCache(CCellArray *p, I32 idx, I32 N)
{
  CMemPage *pRef = p->pRef;
  U16 *szCell = p->szCell;
  //assert( idx>=0 && idx+N<=p->nCell );
  while (N > 0) {
    //assert( p->apCell[idx]!=0 );
    if (szCell[idx] == 0) {
      szCell[idx] = pRef->xCellSize(pRef,p->apCell[idx]);
    } else {
      //assert( CORRUPT_DB ||
      //              szCell[idx]==pRef->xCellSize(pRef, p->apCell[idx]) );
    }
    idx++;
    N--;
  }
}

//Return the size of the Nth element of the cell array
U16 computeCellSize(CCellArray *p, I32 N)
{
  //assert( N>=0 && N<p->nCell );
  //assert( p->szCell[N]==0 );
  p->szCell[N] = p->pRef->xCellSize(p->pRef,p->apCell[N]);
  return p->szCell[N];
}

U16 cachedCellSize(CCellArray *p, I32 N)
{
  //assert( N>=0 && N<p->nCell );
  if (p->szCell[N]) {
    return p->szCell[N];
  }
  return computeCellSize(p,N);
}

//Array apCell[] contains pointers to nCell b-tree page cells. The
//szCell[] array contains the size in bytes of each cell. This function
//replaces the current contents of page pPg with the contents of the cell
//array.
//Some of the cells in apCell[] may currently be stored in pPg. This
//function works around problems caused by this by making a copy of any
//such cells before overwriting the page data.
//The MemPage.nFree field is invalidated by this function. It is the
//responsibility of the caller to set it correctly.
I32 rebuildPage(CCellArray *pCArray, I32 iFirst, I32 nCell, CMemPage *pPg)
{
  I64 hdr = pPg->hdrOffset;  //Offset of header on pPg
  U8 *aData = pPg->aData;  //Pointer to data for pPg
  I64 usableSize = SqI32(pPg->pBt->usableSize);
  U8 *pEnd = &aData[usableSize];
  I64 i = iFirst;  //Which cell to copy from pCArray
  I64 j;  //Start of cell content area
  I64 iEnd = i + nCell;  //Loop terminator
  U8 *pCellptr = pPg->aCellIdx;
  U8 *pTmp = sqlite3PagerTempSpace(pPg->pBt->pPager);
  U8 *pData;
  I64 k;  //Current slot in pCArray->apEnd[]
  U8 *pSrcEnd;  //Current pCArray->apEnd[k] value

  //assert( nCell>0 );
  //assert( i<iEnd );
  j = ((&aData[hdr + 5])[0] << 8) | (&aData[hdr + 5])[1];
  if (j > (usableSize & 0xFFFFFFFF)) {
    j = 0;
  }
  MemCpy(&pTmp[j],&aData[j],((usableSize & 0xFFFFFFFF) - j) & 0xFFFFFFFF);

  //assert( pCArray->ixNx[NB*2-1]>i );
  for (k = 0; pCArray->ixNx[k] <= i; k++) {
  }
  pSrcEnd = pCArray->apEnd[k];

  pData = pEnd;
  while (1) {
    //exit by break
    U8 *pCell = pCArray->apCell[i];
    I64 sz = pCArray->szCell[i];
    //assert( sz>0 );
    if (SqU64(SqPtrInt(pCell)) >= SqPtrInt(aData + j) && SqU64(SqPtrInt(pCell)) < SqPtrInt(pEnd)) {
      if (SqU64(SqPtrInt(pCell + sz)) > SqPtrInt(pEnd)) {
        return sqlite3CorruptError(81869);
      }
      pCell = &pTmp[pCell - aData];
    } else if (SqU64(SqPtrInt(pCell + sz)) > SqPtrInt(pSrcEnd) &&
        SqU64(SqPtrInt(pCell)) < SqPtrInt(pSrcEnd)) {
      return sqlite3CorruptError(81874);
    }

    pData -= sz;
    pCellptr[0] = ((pData - aData) >> 8) & 0xFF;
    pCellptr[1] = (pData - aData) & 0xFF;
    pCellptr += 2;
    if (pData < pCellptr) {
      return sqlite3CorruptError(81880);
    }
    SqMemMove(pData,pCell,sz);
    //assert( sz==pPg->xCellSize(pPg, pCell) || CORRUPT_DB );
    i++;
    if (i >= iEnd) {
      break;
    }
    if (pCArray->ixNx[k] <= i) {
      k++;
      pSrcEnd = pCArray->apEnd[k];
    }
  }

  // The pPg->nFree field is now set incorrectly. The caller will fix it.
  //assert( nCell < 10922 );
  pPg->nCell = nCell & 0xFFFF;
  pPg->nOverflow = 0;

  (&aData[hdr + 1])[0] = 0 >> 8;
  (&aData[hdr + 1])[1] = 0;
  (&aData[hdr + 3])[0] = pPg->nCell >> 8;
  (&aData[hdr + 3])[1] = pPg->nCell & 0xFF;
  (&aData[hdr + 5])[0] = ((pData - aData) >> 8) & 0xFF;
  (&aData[hdr + 5])[1] = (pData - aData) & 0xFF;
  aData[hdr + 7] = 0x00;
  if (pPg->pBt->btsFlags & BTS_FAST_SECURE) {
    // Overwrite stale content in the unallocated gap with zeros when
    //the secure_delete option is enabled
    MemSet(pCellptr,0,pData - pCellptr);
  }
  return SQLITE_OK;
}

//The pCArray objects contains pointers to b-tree cells and the cell sizes.
//This function attempts to add the cells stored in the array to page pPg.
//If it cannot (because the page needs to be defragmented before the cells
//will fit), non-zero is returned. Otherwise, if the cells are added
//successfully, zero is returned.
//Argument pCellptr points to the first entry in the cell-pointer array
//(part of page pPg) to populate. After cell apCell[0] is written to the
//page body, a 16-bit offset is written to pCellptr. And so on, for each
//cell in the array. It is the responsibility of the caller to ensure
//that it is safe to overwrite this part of the cell-pointer array.
//When this function is called, *ppData points to the start of the
//content area on page pPg. If the size of the content area is extended,
//*ppData is updated to point to the new start of the content area
//before returning.
//Finally, argument pBegin points to the byte immediately following the
//end of the space required by this page for the cell-pointer area (for
//all cells - not just those inserted by the current call). If the content
//area must be extended to before this point in order to accommodate all
//cells in apCell[], then the cells do not fit and non-zero is returned.
I32 pageInsertArray(CMemPage *pPg, U8 *pBegin, U8 **ppData, U8 *pCellptr, I32 iFirst, I32 nCell,
    CCellArray *pCArray)
{
  I64 i = iFirst;  //Loop counter - cell index to insert
  U8 *aData = pPg->aData;  //Complete page
  U8 *pData = *ppData;  //Content area.  A subset of aData[]
  I64 iEnd = iFirst + nCell;  //End of loop. One past last cell to ins
  I64 k;  //Current slot in pCArray->apEnd[]
  U8 *pEnd;  //Maximum extent of cell data
  //assert( CORRUPT_DB || pPg->hdrOffset==0 );  //Never called on page 1
  if (iEnd <= iFirst) {
    return 0;
  }
  //assert( pCArray->ixNx[NB*2-1]>i );
  for (k = 0; pCArray->ixNx[k] <= i; k++) {
  }
  pEnd = pCArray->apEnd[k];
  while (1) {
    //Exit by break
    I64 sz;
    I32 rc;
    U8 *pSlot;
    //assert( pCArray->szCell[i]!=0 );
    sz = pCArray->szCell[i];
    if ((aData[1] == 0 && aData[2] == 0) || (pSlot = pageFindSlot(pPg,sz,&rc)) == 0) {
      if (pData - pBegin < sz) {
        return 1;
      }
      pData -= sz;
      pSlot = pData;
    }
    // pSlot and pCArray->apCell[i] will never overlap on a well-formed
    //database.  But they might for a corrupt database.  Hence use memmove()
    //since memcpy() sends SIGABORT with overlapping buffers on OpenBSD
    //assert( (pSlot+sz)<=pCArray->apCell[i]
    //         || pSlot>=(pCArray->apCell[i]+sz)
    //         || CORRUPT_DB );
    if (SqU64(SqPtrInt(pCArray->apCell[i] + sz)) > SqPtrInt(pEnd) &&
        SqU64(SqPtrInt(pCArray->apCell[i])) < SqPtrInt(pEnd)) {
      //assert( CORRUPT_DB );
      sqlite3CorruptError(81972);
      return 1;
    }
    SqMemMove(pSlot,pCArray->apCell[i],sz);
    pCellptr[0] = ((pSlot - aData) >> 8) & 0xFF;
    pCellptr[1] = (pSlot - aData) & 0xFF;
    pCellptr += 2;
    i++;
    if (i >= iEnd) {
      break;
    }
    if (pCArray->ixNx[k] <= i) {
      k++;
      pEnd = pCArray->apEnd[k];
    }
  }
  *ppData = pData;
  return 0;
}

//The pCArray object contains pointers to b-tree cells and their sizes.
//This function adds the space associated with each cell in the array
//that is currently stored within the body of pPg to the pPg free-list.
//The cell-pointers and other fields of the page are not updated.
//This function returns the total number of cells added to the free-list.
I32 pageFreeArray(CMemPage *pPg, I32 iFirst, I32 nCell, CCellArray *pCArray)
{
  U8 *aData = pPg->aData;
  U8 *pEnd = &aData[pPg->pBt->usableSize];
  U8 *pStart = &aData[pPg->hdrOffset + 8 + pPg->childPtrSize];
  I64 nRet = 0;
  I64 i;
  I64 j;
  I64 iEnd = iFirst + nCell;
  I64 nFree = 0;
  I32 aOfst[10];
  I32 aAfter[10];

  for (i = iFirst; i < iEnd; i++) {
    U8 *pCell = pCArray->apCell[i];
    if (SqU64(SqPtrInt(pCell)) >= SqPtrInt(pStart) && SqU64(SqPtrInt(pCell)) < SqPtrInt(pEnd)) {
      I64 sz;
      I64 iAfter;
      I64 iOfst;
      // No need to use cachedCellSize() here.  The sizes of all cells that
      //are to be freed have already been computing while deciding which
      //cells need freeing
      sz = pCArray->szCell[i];
      //assert( sz>0 );
      iOfst = (pCell - aData) & 0xFFFF;
      iAfter = iOfst + sz;
      for (j = 0; j < nFree; j++) {
        if (aOfst[j] == iAfter) {
          aOfst[j] = iOfst;
          break;
        } else if (aAfter[j] == iOfst) {
          aAfter[j] = iAfter;
          break;
        }
      }
      if (j >= nFree) {
        if (nFree >= 10*4/4) {
          for (j = 0; j < nFree; j++) {
            freeSpace(pPg,aOfst[j],aAfter[j] - aOfst[j]);
          }
          nFree = 0;
        }
        aOfst[nFree] = iOfst;
        aAfter[nFree] = iAfter;
        if (&aData[iAfter] > pEnd) {
          return 0;
        }
        nFree++;
      }
      nRet++;
    }
  }
  for (j = 0; j < nFree; j++) {
    freeSpace(pPg,aOfst[j],aAfter[j] - aOfst[j]);
  }
  return nRet;
}

//pCArray contains pointers to and sizes of all cells in the page being
//balanced.  The current page, pPg, has pPg->nCell cells starting with
//pCArray->apCell[iOld].  After balancing, this page should hold nNew cells
//starting at apCell[iNew].
//This routine makes the necessary adjustments to pPg so that it contains
//the correct cells after being balanced.
//The pPg->nFree field is invalid when this function returns. It is the
//responsibility of the caller to set it correctly.
I32 editPage(CMemPage *pPg, I32 iOld, I32 iNew, I32 nNew, CCellArray *pCArray)
{
  I64 sq_t1;
  U8 *aData = pPg->aData;
  I64 hdr = pPg->hdrOffset;
  U8 *pBegin = &pPg->aCellIdx[nNew*2];
  I64 nCell = pPg->nCell;  //Cells stored on pPg
  U8 *pData;
  U8 *pCellptr;
  I64 i;
  I64 iOldEnd = iOld + pPg->nCell + pPg->nOverflow;
  I64 iNewEnd = iNew + nNew;

  // Remove cells from the start and end of the page
  //assert( nCell>=0 );
  if (iOld < iNew) {
    I64 nShift = pageFreeArray(pPg,iOld,iNew - iOld,pCArray);
    if (nShift > nCell) {
      return sqlite3CorruptError(82094);
    }
    nCell -= nShift;
    SqMemMove(pPg->aCellIdx,&pPg->aCellIdx[nShift*2],nCell*2);
  }
  if (iNewEnd < iOldEnd) {
    I64 nTail = pageFreeArray(pPg,iNewEnd,iOldEnd - iNewEnd,pCArray);
    //assert( nCell>=nTail );
    nCell -= nTail;
  }

  pData = &aData[(((((&aData[hdr + 5])[0] << 8) | (&aData[hdr + 5])[1]) - 1) & 65535) + 1];
  if (pData < pBegin) {
    goto editpage_fail;
  }
  if (pData > pPg->aDataEnd) {
    goto editpage_fail;
  }

  // Add cells to the start of the page
  if (iNew < iOld) {
    I64 nAdd;
    if (nNew < iOld - iNew) {
      sq_t1 = nNew;
    } else {
      sq_t1 = iOld - iNew;
    }
    nAdd = sq_t1;
    //assert( (iOld-iNew)<nNew || nCell==0 || CORRUPT_DB );
    //assert( nAdd>=0 );
    pCellptr = pPg->aCellIdx;
    SqMemMove(&pCellptr[nAdd*2],pCellptr,nCell*2);
    if (pageInsertArray(pPg,pBegin,&pData,pCellptr,iNew,nAdd,pCArray)) {
      goto editpage_fail;
    }
    nCell += nAdd;
  }

  // Add any overflow cells
  for (i = 0; i < (pPg->nOverflow | 0); i++) {
    I64 iCell = iOld + pPg->aiOvfl[i] - iNew;
    if (iCell >= 0 && iCell < nNew) {
      pCellptr = &pPg->aCellIdx[iCell*2];
      if (nCell > iCell) {
        SqMemMove(&pCellptr[2],pCellptr,(nCell - iCell)*2);
      }
      nCell++;
      cachedCellSize(pCArray,iCell + iNew);
      if (pageInsertArray(pPg,pBegin,&pData,pCellptr,iCell + iNew,1,pCArray)) {
        goto editpage_fail;
      }
    }
  }

  // Append cells to the end of the page
  //assert( nCell>=0 );
  pCellptr = &pPg->aCellIdx[nCell*2];
  if (pageInsertArray(pPg,pBegin,&pData,pCellptr,iNew + nCell,nNew - nCell,pCArray)) {
    goto editpage_fail;
  }

  //assert( nNew < 10922 );
  pPg->nCell = nNew & 0xFFFF;
  pPg->nOverflow = 0;

  (&aData[hdr + 3])[0] = pPg->nCell >> 8;
  (&aData[hdr + 3])[1] = pPg->nCell & 0xFF;
  (&aData[hdr + 5])[0] = ((pData - aData) >> 8) & 0xFF;
  (&aData[hdr + 5])[1] = (pData - aData) & 0xFF;

  return SQLITE_OK;
editpage_fail:
  // Unable to edit this page. Rebuild it from scratch instead.
  if (nNew < 1) {
    return sqlite3CorruptError(82172);
  }
  populateCellCache(pCArray,iNew,nNew);
  return rebuildPage(pCArray,iNew,nNew,pPg);
}

//This version of balance() handles the common special case where
//a new entry is being inserted on the extreme right-end of the
//tree, in other words, when the new entry will become the largest
//entry in the tree.
//Instead of trying to balance the 3 right-most leaf pages, just add
//a new page to the right-hand side and put the one new entry in
//that page.  This leaves the right side of the tree somewhat
//unbalanced.  But odds are that we will be inserting new entries
//at the end soon afterwards so the nearly empty page will quickly
//fill up.  On average.
//pPage is the leaf page which is the right-most page in the tree.
//pParent is its parent.  pPage must have a single overflow entry
//which is also the right-most entry on the page.
//The pSpace buffer is used to store a temporary copy of the divider
//cell that will be inserted into pParent. Such a cell consists of a 4
//byte page number followed by a variable length integer. In other
//words, at most 13 bytes. Hence the pSpace buffer must be at
//least 13 bytes in size.
I32 balance_quick(CMemPage *pParent, CMemPage *pPage, U8 *pSpace)
{
  CBtShared *pBt = pPage->pBt;  //B-Tree Database
  CMemPage *pNew;  //Newly allocated page
  I32 rc;  //Return Code
  U32 pgnoNew;  //Page number of pNew

  //assert( sqlite3_mutex_held(pPage->pBt->mutex) );
  //assert( sqlite3PagerIswriteable(pParent->pDbPage) );
  //assert( pPage->nOverflow==1 );

  if (pPage->nCell == 0) {
    return sqlite3CorruptError(82212);
  }  //dbfuzz001.test
  //assert( pPage->nFree>=0 );
  //assert( pParent->nFree>=0 );

  // Allocate a new page. This page will become the right-sibling of
  //pPage. Make the parent page writable, so that the new divider cell
  //may be inserted. If both these operations are successful, proceed.
  rc = allocateBtreePage(pBt,&pNew,&pgnoNew,0,0);

  if (rc == SQLITE_OK) {
    U8 *pOut = &pSpace[4];
    U8 *pCell = pPage->apOvfl[0];
    U16 szCell = pPage->xCellSize(pPage,pCell);
    U8 *pStop;
    CCellArray b;

    //assert( sqlite3PagerIswriteable(pNew->pDbPage) );
    //assert( CORRUPT_DB || pPage->aData[0]==(PTF_INTKEY|PTF_LEAFDATA|PTF_LEAF) );
    zeroPage(pNew,PTF_INTKEY | PTF_LEAFDATA | PTF_LEAF);
    b.nCell = 1;
    b.pRef = pPage;
    b.apCell = &pCell;
    b.szCell = &szCell;
    b.apEnd[0] = pPage->aDataEnd;
    b.ixNx[0] = 2;
    b.ixNx[NB*2 - 1] = 0x7fffffff;
    rc = rebuildPage(&b,0,1,pNew);
    if (rc) {
      releasePage(pNew);
      return rc;
    }
    pNew->nFree = (((((pBt->usableSize - pNew->cellOffset) & 0xFFFFFFFF) - 2) & 0xFFFFFFFF) - szCell) & 0xFFFFFFFF;

    // If this is an auto-vacuum database, update the pointer map
    //with entries for the new page, and any pointer from the
    //cell on the page to an overflow page. If either of these
    //operations fails, the return code is set, but the contents
    //of the parent page are still manipulated by the code below.
    //That is Ok, at this point the parent page is guaranteed to
    //be marked as dirty. Returning an error code will cause a
    //rollback, undoing any changes made to the parent page.
    if (pBt->autoVacuum) {
      ptrmapPut(pBt,pgnoNew,PTRMAP_BTREE,pParent->pgno,&rc);
      if (szCell > pNew->minLocal) {
        ptrmapPutOvflPtr(pNew,pNew,pCell,&rc);
      }
    }

    // Create a divider cell to insert into pParent. The divider cell
    //consists of a 4-byte page number (the page number of pPage) and
    //a variable length key value (which must be the same value as the
    //largest key on pPage).

    //To find the largest key value on pPage, first find the right-most
    //cell on pPage. The first two fields of this cell are the
    //record-length (a variable length integer at most 32-bits in size)
    //and the key value (a variable length integer, may have any value).
    //The first of the while(...) loops below skips over the record-length
    //field. The second while(...) loop copies the key value from the
    //cell on pPage into the pSpace buffer.
    pCell = pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*(pPage->nCell - 1)])[0] << 8) | (&pPage->aCellIdx[2*(pPage->nCell - 1)])[1]));
    pStop = &pCell[9];
    while ((*pCell++ & 0x80) && pCell < pStop) {
    }
    pStop = &pCell[9];
    while (((*pOut++ = *pCell++) & 0xFF & 0x80) && pCell < pStop) {
    }

    // Insert the new divider cell into pParent.
    if (rc == SQLITE_OK) {
      rc = insertCell(pParent,pParent->nCell,pSpace,SqI32(pOut - pSpace),0,pPage->pgno);
    }

    // Set the right-child pointer of pParent to point to the new page.
    sqlite3Put4byte(&pParent->aData[pParent->hdrOffset + 8],pgnoNew);

    // Release the reference to the new page.
    releasePage(pNew);
  }

  return rc;
}

//This function is used to copy the contents of the b-tree node stored
//on page pFrom to page pTo. If page pFrom was not a leaf page, then
//the pointer-map entries for each child page are updated so that the
//parent page stored in the pointer map is page pTo. If pFrom contained
//any cells with overflow page pointers, then the corresponding pointer
//map entries are also updated so that the parent page is page pTo.
//If pFrom is currently carrying any overflow cells (entries in the
//MemPage.apOvfl[] array), they are not copied to pTo.
//Before returning, page pTo is reinitialized using btreeInitPage().
//The performance of this function is not critical. It is only used by
//the balance_shallower() and balance_deeper() procedures, neither of
//which are called often under normal circumstances.
U0 copyNodeContent(CMemPage *pFrom, CMemPage *pTo, I32 *pRC)
{
  I64 sq_t1;
  if (*pRC == SQLITE_OK) {
    CBtShared *pBt = pFrom->pBt;
    U8 *aFrom = pFrom->aData;
    U8 *aTo = pTo->aData;
    I64 iFromHdr = pFrom->hdrOffset;
    I64 iToHdr;
    if (pTo->pgno == 1) {
      sq_t1 = 100;
    } else {
      sq_t1 = 0;
    }
    iToHdr = sq_t1;
    I64 rc;
    I64 iData;

    //assert( pFrom->isInit );
    //assert( pFrom->nFree>=iToHdr );
    //assert( get2byte(&aFrom[iFromHdr+5]) <= (int)pBt->usableSize );

    // Copy the b-tree node content from page pFrom to page pTo.
    iData = (((((&aFrom[iFromHdr + 5])[0] << 8) | (&aFrom[iFromHdr + 5])[1]) - 1) & 65535) + 1;
    MemCpy(&aTo[iData],&aFrom[iData],(pBt->usableSize - (iData & 0xFFFFFFFF)) & 0xFFFFFFFF);
    MemCpy(&aTo[iToHdr],&aFrom[iFromHdr],pFrom->cellOffset + 2*pFrom->nCell);

    // Reinitialize page pTo so that the contents of the MemPage structure
    //match the new data. The initialization of pTo can actually fail under
    //fairly obscure circumstances, even though it is a copy of initialized
    //page pFrom.
    pTo->isInit = 0;
    rc = btreeInitPage(pTo);
    if (rc == SQLITE_OK) {
      rc = btreeComputeFreeSpace(pTo);
    }
    if (rc != SQLITE_OK) {
      *pRC = rc;
      return;
    }

    // If this is an auto-vacuum database, update the pointer-map entries
    //for any b-tree or overflow pages that pTo now contains the pointers to.
    if (pBt->autoVacuum) {
      *pRC = setChildPtrmaps(pTo);
    }
  }
}

//This routine redistributes cells on the iParentIdx'th child of pParent
//(hereafter "the page") and up to 2 siblings so that all pages have about the
//same amount of free space. Usually a single sibling on either side of the
//page are used in the balancing, though both siblings might come from one
//side if the page is the first or last child of its parent. If the page
//has fewer than 2 siblings (something which can only happen if the page
//is a root page or a child of a root page) then all available siblings
//participate in the balancing.
//The number of siblings of the page might be increased or decreased by
//one or two in an effort to keep pages nearly full but not over full.
//Note that when this routine is called, some of the cells on the page
//might not actually be stored in MemPage.aData[]. This can happen
//if the page is overfull. This routine ensures that all cells allocated
//to the page and its siblings fit into MemPage.aData[] before returning.
//In the course of balancing the page and its siblings, cells may be
//inserted into or removed from the parent page (pParent). Doing so
//may cause the parent page to become overfull or underfull. If this
//happens, it is the responsibility of the caller to invoke the correct
//balancing routine to fix this problem (see the balance() routine).
//If this routine fails for any reason, it might leave the database
//in a corrupted state. So if this routine fails, the database should
//be rolled back.
//The third argument to this function, aOvflSpace, is a pointer to a
//buffer big enough to hold one page. If while inserting cells into the parent
//page (pParent) the parent page becomes overfull, this buffer is
//used to store the parent's overflow cells. Because this function inserts
//a maximum of four divider cells into the parent page, and the maximum
//size of a cell stored within an internal node is always less than 1/4
//of the page-size, the aOvflSpace[] buffer is guaranteed to be large
//enough for all overflow cells.
//If aOvflSpace is set to a null pointer, this function returns
//SQLITE_NOMEM.
I32 balance_nonroot(CMemPage *pParent, I32 iParentIdx, U8 *aOvflSpace, I32 isRoot, I32 bBulk)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  I64 sq_t5;
  I64 sq_t6;
  I64 sq_t7;
  CBtShared *pBt;  //The whole database
  I64 nMaxCells = 0;  //Allocated size of apCell, szCell, aFrom.
  I64 nNew = 0;  //Number of pages in apNew[]
  I64 nOld;  //Number of pages in apOld[]
  I64 i;
  I64 j;
  I64 k;  //Loop counters
  I64 nxDiv;  //Next divider slot in pParent->aCell[]
  I32 rc = SQLITE_OK;  //The return code
  I64 leafCorrection;  //4 if pPage is a leaf.  0 if not
  I64 leafData;  //True if pPage is a leaf of a LEAFDATA tree
  I64 usableSpace;  //Bytes in pPage beyond the header
  I64 pageFlags;  //Value of pPage->aData[0]
  I64 iSpace1 = 0;  //First unused byte of aSpace1[]
  I64 iOvflSpace = 0;  //First unused byte of aOvflSpace[]
  U64 szScratch;  //Size of scratch memory requested
  CMemPage *apOld[3];  //pPage and up to two siblings
  CMemPage *apNew[5];  //pPage and up to NB siblings after balancing
  U8 *pRight;  //Location in parent of right-sibling pointer
  U8 *apDiv[2];  //Divider cells in pParent
  I32 cntNew[5];  //Index in b.paCell[] of cell after i-th page
  I32 cntOld[5];  //Old index in b.apCell[]
  I32 szNew[5];  //Combined size of cells placed on i-th page
  U8 *aSpace1;  //Space for copies of dividers cells
  U32 pgno;  //Temp var to store a page number in
  U8 abDone[5];  //True after i'th new page is populated
  U32 aPgno[5];  //Page numbers of new pages before shuffling
  CCellArray b;  //Parsed information on cells being balanced

  MemSet(abDone,0,5);
  //assert( sizeof(b) - sizeof(b.ixNx) == offsetof(CellArray,ixNx) );
  MemSet(&b,0,sizeof(CCellArray) - 4);
  b.ixNx[NB*2 - 1] = 0x7fffffff;
  pBt = pParent->pBt;
  //assert( sqlite3_mutex_held(pBt->mutex) );
  //assert( sqlite3PagerIswriteable(pParent->pDbPage) );

  // At this point pParent may have at most one overflow cell. And if
  //this overflow cell is present, it must be the cell with
  //index iParentIdx. This scenario comes about when this function
  //is called (indirectly) from sqlite3BtreeDelete().
  //assert( pParent->nOverflow==0 || pParent->nOverflow==1 );
  //assert( pParent->nOverflow==0 || pParent->aiOvfl[0]==iParentIdx );

  if (!aOvflSpace) {
    return SQLITE_NOMEM_BKPT;
  }
  //assert( pParent->nFree>=0 );

  // Find the sibling pages to balance. Also locate the cells in pParent
  //that divide the siblings. An attempt is made to find NN siblings on
  //either side of pPage. More siblings are taken from one side, however,
  //if there are fewer than NN siblings on the other side. If pParent
  //has NB or fewer children then all children of pParent are taken.

  //This loop also drops the divider cells from the parent page. This
  //way, the remainder of the function does not have to deal with any
  //overflow cells in the parent page, since if any existed they will
  //have already been removed.
  i = pParent->nOverflow + pParent->nCell;
  if (i < 2) {
    nxDiv = 0;
  } else {
    //assert( bBulk==0 || bBulk==1 );
    if (iParentIdx == 0) {
      nxDiv = 0;
    } else if (iParentIdx == i) {
      nxDiv = i - 2 + bBulk;
    } else {
      nxDiv = iParentIdx - 1;
    }
    i = 2 - bBulk;
  }
  nOld = i + 1;
  if (i + nxDiv - pParent->nOverflow == (pParent->nCell | 0)) {
    pRight = &pParent->aData[pParent->hdrOffset + 8];
  } else {
    pRight = pParent->aData + (pParent->maskPage & (((&pParent->aCellIdx[2*(i + nxDiv - pParent->nOverflow)])[0] << 8) | (&pParent->aCellIdx[2*(i + nxDiv - pParent->nOverflow)])[1]));
  }
  pgno = sqlite3Get4byte(pRight);
  while (1) {
    if (rc == SQLITE_OK) {
      rc = getAndInitPage(pBt,pgno,&apOld[i],0);
    }
    if (rc) {
      MemSet(apOld,0,(i + 1)*sizeof(U8 *));
      goto balance_cleanup;
    }
    if (apOld[i]->nFree < 0) {
      rc = btreeComputeFreeSpace(apOld[i]);
      if (rc) {
        MemSet(apOld,0,i*sizeof(U8 *));
        goto balance_cleanup;
      }
    }
    nMaxCells += apOld[i]->nCell + 4*sizeof(U8 *)/sizeof(U8 *);
    if (i-- == 0) {
      break;
    }

    if (pParent->nOverflow && i + nxDiv == (pParent->aiOvfl[0] | 0)) {
      apDiv[i] = pParent->apOvfl[0];
      pgno = sqlite3Get4byte(apDiv[i]);
      szNew[i] = pParent->xCellSize(pParent,apDiv[i]);
      pParent->nOverflow = 0;
    } else {
      apDiv[i] = pParent->aData + (pParent->maskPage & (((&pParent->aCellIdx[2*(i + nxDiv - pParent->nOverflow)])[0] << 8) | (&pParent->aCellIdx[2*(i + nxDiv - pParent->nOverflow)])[1]));
      pgno = sqlite3Get4byte(apDiv[i]);
      szNew[i] = pParent->xCellSize(pParent,apDiv[i]);

      // Drop the cell from the parent page. apDiv[i] still points to
      //the cell within the parent, even though it has been dropped.
      //This is safe because dropping a cell only overwrites the first
      //four bytes of it, and this function does not need the first
      //four bytes of the divider cell. So the pointer is safe to use
      //later on.

      //But not if we are in secure-delete mode. In secure-delete mode,
      //the dropCell() routine will overwrite the entire cell with zeroes.
      //In this case, temporarily copy the cell into the aOvflSpace[]
      //buffer. It will be copied out again as soon as the aSpace[] buffer
      //is allocated.
      if (pBt->btsFlags & BTS_FAST_SECURE) {
        I64 iOff;

        // If the following if() condition is not true, the db is corrupted.
        //The call to dropCell() below will detect this.
        iOff = SqI32(SqPtrInt(apDiv[i])) - SqI32(SqPtrInt(pParent->aData));
        if (iOff + szNew[i] <= SqI32(pBt->usableSize)) {
          MemCpy(&aOvflSpace[iOff],apDiv[i],szNew[i]);
          apDiv[i] = &aOvflSpace[apDiv[i] - pParent->aData];
        }
      }
      dropCell(pParent,i + nxDiv - pParent->nOverflow,szNew[i],&rc);
    }
  }

  // Make nMaxCells a multiple of 4 in order to preserve 8-byte
  //alignment
  nMaxCells = (nMaxCells + 3) & -4;

  //Allocate space for memory structures
  szScratch = nMaxCells*sizeof(U8 *) + nMaxCells*2 + pBt->pageSize;  //aSpace1

  //assert( szScratch<=7*(int)pBt->pageSize );
  b.apCell = sqlite3DbMallocRaw(0,szScratch);
  if (b.apCell == 0) {
    rc = SQLITE_NOMEM_BKPT;
    goto balance_cleanup;
  }
  b.szCell = (&b.apCell[nMaxCells])(U16 *);
  aSpace1 = (&b.szCell[nMaxCells])(U8 *);
  //assert( EIGHT_BYTE_ALIGNMENT(aSpace1) );

  //Load pointers to all cells on sibling pages and the divider cells
  //into the local b.apCell[] array.  Make copies of the divider cells
  //into space obtained from aSpace1[]. The divider cells have already
  //been removed from pParent.

  //If the siblings are on leaf pages, then the child pointers of the
  //divider cells are stripped from the cells before they are copied
  //into aSpace1[].  In this way, all cells in b.apCell[] are without
  //child pointers.  If siblings are not leaves, then all cell in
  //b.apCell[] include child pointers.  Either way, all cells in b.apCell[]
  //are alike.

  //leafCorrection:  4 if pPage is a leaf.  0 if pPage is not a leaf.
  //      leafData:  1 if pPage holds key+data and pParent holds only keys.
  b.pRef = apOld[0];
  leafCorrection = b.pRef->leaf*4;
  leafData = b.pRef->intKeyLeaf;
  for (i = 0; i < nOld; i++) {
    CMemPage *pOld = apOld[i];
    I64 limit = pOld->nCell;
    U8 *aData = pOld->aData;
    I64 maskPage = pOld->maskPage;
    U8 *piCell = aData + pOld->cellOffset;
    U8 *piEnd;
    U8 **ppCell;

    // Verify that all sibling pages are of the same "type" (table-leaf,
    //table-interior, index-leaf, or index-interior).
    if (pOld->aData[0] != apOld[0]->aData[0]) {
      rc = sqlite3CorruptError(82637);
      goto balance_cleanup;
    }

    // Load b.apCell[] with pointers to all cells in pOld.  If pOld
    //contains overflow cells, include them in the b.apCell[] array
    //in the correct spot.

    //Note that when there are multiple overflow cells, it is always the
    //case that they are sequential and adjacent.  This invariant arises
    //because multiple overflows can only occurs when inserting divider
    //cells into a parent on a prior balance, and divider cells are always
    //adjacent and are inserted in order.  There is an assert() tagged
    //with "NOTE 1" in the overflow cell insertion loop to prove this
    //invariant.

    //This must be done in advance.  Once the balance starts, the cell
    //offset section of the btree page will be overwritten and we will no
    //long be able to find the cells if a pointer to each cell is not saved
    //first.
    MemSet(&b.szCell[b.nCell],0,2*(limit + pOld->nOverflow));
    if (pOld->nOverflow > 0) {
      if (limit < (pOld->aiOvfl[0] | 0)) {
        rc = sqlite3CorruptError(82661);
        goto balance_cleanup;
      }
      limit = pOld->aiOvfl[0];
      for (j = 0; j < limit; j++) {
        b.apCell[b.nCell + j] = aData + (maskPage & ((piCell[0] << 8) | piCell[1]));
        piCell += 2;
      }
      b.nCell += limit;
      for (k = 0; k < (pOld->nOverflow | 0); k++) {
        //assert( k==0 || pOld->aiOvfl[k-1]+1==pOld->aiOvfl[k] );  //NOTE 1
        b.apCell[b.nCell] = pOld->apOvfl[k];
        b.nCell++;
      }
    }
    piEnd = aData + pOld->cellOffset + 2*pOld->nCell;
    // Collect cell pointers before updating the cell count.
    ppCell = &b.apCell[b.nCell];
    while (piCell < piEnd) {
      //assert( ppCell<&b.apCell[nMaxCells] );
      *ppCell++ = aData + (maskPage & ((piCell[0] << 8) | piCell[1]));
      piCell += 2;
    }
    b.nCell = SqI32(ppCell - b.apCell);
    //assert( (b.nCell-nCellAtStart)==(pOld->nCell+pOld->nOverflow) );

    cntOld[i] = b.nCell;
    if (i < nOld - 1 && !leafData) {
      I64 sz = szNew[i] & 0xFFFF;
      U8 *pTemp;
      //assert( b.nCell<nMaxCells );
      b.szCell[b.nCell] = sz;
      pTemp = &aSpace1[iSpace1];
      iSpace1 += sz;
      //assert( sz<=pBt->maxLocal+23 );
      //assert( iSpace1 <= (int)pBt->pageSize );
      MemCpy(pTemp,apDiv[i],sz);
      b.apCell[b.nCell] = pTemp + leafCorrection;
      //assert( leafCorrection==0 || leafCorrection==4 );
      b.szCell[b.nCell] = b.szCell[b.nCell] - leafCorrection;
      if (!pOld->leaf) {
        //assert( leafCorrection==0 );
        //assert( pOld->hdrOffset==0 || CORRUPT_DB );
        // The right pointer of the child page pOld becomes the left
        //pointer of the divider cell
        MemCpy(b.apCell[b.nCell],&pOld->aData[8],4);
      } else {
        //assert( leafCorrection==4 );
        while (b.szCell[b.nCell] < 4) {
          // Do not allow any cells smaller than 4 bytes. If a smaller cell
          //does exist, pad it with 0x00 bytes.
          //assert( b.szCell[b.nCell]==3 || CORRUPT_DB );
          //assert( b.apCell[b.nCell]==&aSpace1[iSpace1-3] || CORRUPT_DB );
          aSpace1[iSpace1++] = 0x00;
          b.szCell[b.nCell]++;
        }
      }
      b.nCell++;
    }
  }

  //Figure out the number of pages needed to hold all b.nCell cells.
  //Store this number in "k".  Also compute szNew[] which is the total
  //size of all cells on the i-th page and cntNew[] which is the index
  //in b.apCell[] of the cell that divides page i from page i+1.
  //cntNew[k] should equal b.nCell.

  //Values computed by this block:

  //          k: The total number of sibling pages
  //   szNew[i]: Spaced used on the i-th sibling page.
  //  cntNew[i]: Index in b.apCell[] and b.szCell[] for the first cell to
  //             the right of the i-th sibling page.
  //usableSpace: Number of bytes of space available on each sibling.
  usableSpace = SqI32((((pBt->usableSize - 12) & 0xFFFFFFFF) + leafCorrection) & 0xFFFFFFFF);
  for (i = k = 0; i < nOld; i++,k++) {
    CMemPage *p = apOld[i];
    b.apEnd[k] = p->aDataEnd;
    b.ixNx[k] = cntOld[i];
    if (k && b.ixNx[k] == b.ixNx[k - 1]) {
      k--;  //Omit b.ixNx[] entry for child pages with no cells
    }
    if (!leafData) {
      k++;
      b.apEnd[k] = pParent->aDataEnd;
      b.ixNx[k] = cntOld[i] + 1;
    }
    //assert( p->nFree>=0 );
    szNew[i] = usableSpace - p->nFree;
    for (j = 0; j < (p->nOverflow | 0); j++) {
      szNew[i] += 2 + p->xCellSize(p,p->apOvfl[j]);
    }
    cntNew[i] = cntOld[i];
  }
  k = nOld;
  for (i = 0; i < k; i++) {
    while (szNew[i] > usableSpace) {
      if (i + 1 >= k) {
        k = i + 2;
        if (k > NB + 2) {
          rc = sqlite3CorruptError(82764);
          goto balance_cleanup;
        }
        szNew[k - 1] = 0;
        cntNew[k - 1] = b.nCell;
      }
      sz = 2 + cachedCellSize(&b,cntNew[i] - 1);
      szNew[i] -= sz;
      if (!leafData) {
        if (cntNew[i] < b.nCell) {
          sz = 2 + cachedCellSize(&b,cntNew[i]);
        } else {
          sz = 0;
        }
      }
      szNew[i + 1] += sz;
      cntNew[i]--;
    }
    while (cntNew[i] < b.nCell) {
      sz = 2 + cachedCellSize(&b,cntNew[i]);
      if (szNew[i] + sz > usableSpace) {
        break;
      }
      szNew[i] += sz;
      cntNew[i]++;
      if (!leafData) {
        if (cntNew[i] < b.nCell) {
          sz = 2 + cachedCellSize(&b,cntNew[i]);
        } else {
          sz = 0;
        }
      }
      szNew[i + 1] -= sz;
    }
    if (cntNew[i] >= b.nCell) {
      k = i + 1;
    } else {
      if (i > 0) {
        sq_t1 = cntNew[i - 1];
      } else {
        sq_t1 = 0;
      }
      if (cntNew[i] <= sq_t1) {
        rc = sqlite3CorruptError(82797);
        goto balance_cleanup;
      }
    }
  }

  //The packing computed by the previous block is biased toward the siblings
  //on the left side (siblings with smaller keys). The left siblings are
  //always nearly full, while the right-most sibling might be nearly empty.
  //The next block of code attempts to adjust the packing of siblings to
  //get a better balance.

  //This adjustment is more than an optimization.  The packing above might
  //be so out of balance as to be illegal.  For example, the right-most
  //sibling might be completely empty.  This adjustment is not optional.
  for (i = k - 1; i > 0; i--) {
    I64 szRight = szNew[i];  //Size of sibling on the right
    I64 szLeft = szNew[i - 1];  //Size of sibling on the left
    I64 r;  //Index of right-most cell in left sibling
    I64 d;  //Index of first cell to the left of right sibling

    r = cntNew[i - 1] - 1;
    d = r + 1 - leafData;
    cachedCellSize(&b,d);
    do {
      I64 szR;
      I64 szD;
      //assert( d<nMaxCells );
      //assert( r<nMaxCells );
      szR = cachedCellSize(&b,r);
      szD = b.szCell[d];
      if (szRight != 0) {
        if (bBulk) {
          sq_t3 = 1;
        } else {
          if (i == k - 1) {
            sq_t2 = 0;
          } else {
            sq_t2 = 2;
          }
          if (szRight + szD + 2 > szLeft - (szR + sq_t2)) {
            sq_t3 = 1;
          } else {
            sq_t3 = 0;
          }
        }
        if (sq_t3) {
          sq_t4 = 1;
        } else {
          sq_t4 = 0;
        }
      } else {
        sq_t4 = 0;
      }
      if (sq_t4) {
        break;
      }
      szRight += szD + 2;
      szLeft -= szR + 2;
      cntNew[i - 1] = r;
      r--;
      d--;
    } while (r >= 0);
    szNew[i] = szRight;
    szNew[i - 1] = szLeft;
    if (i > 1) {
      sq_t5 = cntNew[i - 2];
    } else {
      sq_t5 = 0;
    }
    if (cntNew[i - 1] <= sq_t5) {
      rc = sqlite3CorruptError(82841);
      goto balance_cleanup;
    }
  }

  // Sanity check:  For a non-corrupt database file one of the following
  //must be true:
  //   (1) We found one or more cells (cntNew[0])>0), or
  //   (2) pPage is a virtual root page.  A virtual root page is when
  //       the real root page is page 1 and we are the only child of
  //       that page.
  //assert( cntNew[0]>0 || (pParent->pgno==1 && pParent->nCell==0) || CORRUPT_DB);

  //Allocate k new pages.  Reuse old pages where possible.
  pageFlags = apOld[0]->aData[0];
  for (i = 0; i < k; i++) {
    CMemPage *pNew;
    if (i < nOld) {
      pNew = apNew[i] = apOld[i];
      apOld[i] = 0;
      rc = sqlite3PagerWrite(pNew->pDbPage);
      nNew++;
      if (sqlite3PagerPageRefcount(pNew->pDbPage) != 1 + (i == iParentIdx - nxDiv) &&
          rc == SQLITE_OK) {
        rc = sqlite3CorruptError(82874);
      }
      if (rc) {
        goto balance_cleanup;
      }
    } else {
      //assert( i>0 );
      if (bBulk) {
        sq_t6 = 1;
      } else {
        sq_t6 = pgno;
      }
      rc = allocateBtreePage(pBt,&pNew,&pgno,sq_t6,0);
      if (rc) {
        goto balance_cleanup;
      }
      zeroPage(pNew,pageFlags);
      apNew[i] = pNew;
      nNew++;
      cntOld[i] = b.nCell;

      // Set the pointer-map entry for the new sibling page.
      if (pBt->autoVacuum) {
        ptrmapPut(pBt,pNew->pgno,PTRMAP_BTREE,pParent->pgno,&rc);
        if (rc != SQLITE_OK) {
          goto balance_cleanup;
        }
      }
    }
  }

  //Reassign page numbers so that the new pages are in ascending order.
  //This helps to keep entries in the disk file in order so that a scan
  //of the table is closer to a linear scan through the file. That in turn
  //helps the operating system to deliver pages from the disk more rapidly.

  //An O(N*N) sort algorithm is used, but since N is never more than NB+2
  //(5), that is not a performance concern.

  //When NB==3, this one optimization makes the database about 25% faster
  //for large insertions and deletions.
  for (i = 0; i < nNew; i++) {
    aPgno[i] = apNew[i]->pgno;
    //assert( apNew[i]->pDbPage->flags & PGHDR_WRITEABLE );
    //assert( apNew[i]->pDbPage->flags & PGHDR_DIRTY );
  }
  for (i = 0; i < nNew - 1; i++) {
    I64 iB = i;
    for (j = i + 1; j < nNew; j++) {
      if (apNew[j]->pgno < apNew[iB]->pgno) {
        iB = j;
      }
    }

    // If apNew[i] has a page number that is bigger than any of the
    //subsequence apNew[i] entries, then swap apNew[i] with the subsequent
    //entry that has the smallest page number (which we know to be
    //entry apNew[iB]).
    if (iB != i) {
      I64 pgnoA = apNew[i]->pgno;
      I64 pgnoB = apNew[iB]->pgno;
      I64 pgnoTemp = ((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF;
      I64 fgA = apNew[i]->pDbPage->flags;
      I64 fgB = apNew[iB]->pDbPage->flags;
      sqlite3PagerRekey(apNew[i]->pDbPage,pgnoTemp,fgB);
      sqlite3PagerRekey(apNew[iB]->pDbPage,pgnoA,fgA);
      sqlite3PagerRekey(apNew[i]->pDbPage,pgnoB,fgB);
      apNew[i]->pgno = pgnoB;
      apNew[iB]->pgno = pgnoA;
    }
  }

  //assert( sqlite3PagerIswriteable(pParent->pDbPage) );
  //assert( nNew>=1 && nNew<=ArraySize(apNew) );
  //assert( apNew[nNew-1]!=0 );
  sqlite3Put4byte(pRight,apNew[nNew - 1]->pgno);

  // If the sibling pages are not leaves, ensure that the right-child pointer
  //of the right-most new sibling page is set to the value that was
  //originally in the same field of the right-most old sibling page.
  if ((pageFlags & PTF_LEAF) == 0 && nOld != nNew) {
    if (nNew > nOld) {
      pOld = apNew[nOld - 1];
    } else {
      pOld = apOld[nOld - 1];
    }
    MemCpy(&apNew[nNew - 1]->aData[8],&pOld->aData[8],4);
  }

  // Make any required updates to pointer map entries associated with
  //cells stored on sibling pages following the balance operation. Pointer
  //map entries associated with divider cells are set by the insertCell()
  //routine. The associated pointer map entries are:

  //  a) if the cell contains a reference to an overflow chain, the
  //     entry associated with the first page in the overflow chain, and

  //  b) if the sibling pages are not leaves, the child page associated
  //     with the cell.

  //If the sibling pages are not leaves, then the pointer map entry
  //associated with the right-child of each sibling may also need to be
  //updated. This happens below, after the sibling pages have been
  //populated, not here.
  if (pBt->autoVacuum) {
    pNew = pOld = apNew[0];
    I64 cntOldNext = pNew->nCell + pNew->nOverflow;
    I64 iNew = 0;
    I64 iOld = 0;

    for (i = 0; i < b.nCell; i++) {
      U8 *pCell = b.apCell[i];
      while (i == cntOldNext) {
        iOld++;
        //assert( iOld<nNew || iOld<nOld );
        //assert( iOld>=0 && iOld<NB );
        if (iOld < nNew) {
          pOld = apNew[iOld];
        } else {
          pOld = apOld[iOld];
        }
        cntOldNext += pOld->nCell + pOld->nOverflow + !leafData;
      }
      if (i == cntNew[iNew]) {
        pNew = apNew[++iNew];
        if (!leafData) {
          continue;
        }
      }

      // Cell pCell is destined for new sibling page pNew. Originally, it
      //was either part of sibling page iOld (possibly an overflow cell),
      //or else the divider cell to the left of sibling page iOld. So,
      //if sibling page iOld had the same page number as pNew, and if
      //pCell really was a part of sibling page iOld (not a divider or
      //overflow cell), we can skip updating the pointer map entries.
      if (iOld >= nNew || pNew->pgno != aPgno[iOld] ||
          !(SqU64(SqPtrInt(pCell)) >= SqPtrInt(pOld->aData) &&
              SqU64(SqPtrInt(pCell)) < SqPtrInt(pOld->aDataEnd))) {
        if (!leafCorrection) {
          ptrmapPut(pBt,sqlite3Get4byte(pCell),PTRMAP_BTREE,pNew->pgno,&rc);
        }
        if (cachedCellSize(&b,i) > pNew->minLocal) {
          ptrmapPutOvflPtr(pNew,pOld,pCell,&rc);
        }
        if (rc) {
          goto balance_cleanup;
        }
      }
    }
  }

  // Insert new divider cells into pParent.
  for (i = 0; i < nNew - 1; i++) {
    U8 *pSrcEnd;
    pNew = apNew[i];
    j = cntNew[i];

    //assert( j<nMaxCells );
    //assert( b.apCell[j]!=0 );
    pCell = b.apCell[j];
    sz = b.szCell[j] + leafCorrection;
    pTemp = &aOvflSpace[iOvflSpace];
    if (!pNew->leaf) {
      MemCpy(&pNew->aData[8],pCell,4);
    } else if (leafData) {
      // If the tree is a leaf-data tree, and the siblings are leaves,
      //then there is no divider cell in b.apCell[]. Instead, the divider
      //cell consists of the integer key for the right-most cell of
      //the sibling-page assembled above only.
      CCellInfo info;
      j--;
      pNew->xParseCell(pNew,b.apCell[j],&info);
      pCell = pTemp;
      sz = 4 + sqlite3PutVarint(&pCell[4],info.nKey);
      pTemp = 0;
    } else {
      pCell -= 4;
      // Obscure case for non-leaf-data trees: If the cell at pCell was
      //previously stored on a leaf node, and its reported size was 4
      //bytes, then it may actually be smaller than this
      //(see btreeParseCellPtr(), 4 bytes is the minimum size of
      //any cell). But it is important to pass the correct size to
      //insertCell(), so reparse the cell now.

      //This can only happen for b-trees used to evaluate "IN (SELECT ...)"
      //and WITHOUT ROWID tables with exactly one column which is the
      //primary key.
      if (b.szCell[j] == 4) {
        //assert(leafCorrection==4);
        sz = pParent->xCellSize(pParent,pCell);
      }
    }
    iOvflSpace += sz;
    //assert( sz<=pBt->maxLocal+23 );
    //assert( iOvflSpace <= (int)pBt->pageSize );
    //assert( b.ixNx[NB*2-1]>j );
    for (k = 0; b.ixNx[k] <= j; k++) {
    }
    pSrcEnd = b.apEnd[k];
    if (SqU64(SqPtrInt(pCell)) < SqPtrInt(pSrcEnd) &&
        SqU64(SqPtrInt(pCell + sz)) > SqPtrInt(pSrcEnd)) {
      rc = sqlite3CorruptError(83080);
      goto balance_cleanup;
    }
    rc = insertCell(pParent,nxDiv + i,pCell,sz,pTemp,pNew->pgno);
    if (rc != SQLITE_OK) {
      goto balance_cleanup;
    }
    //assert( sqlite3PagerIswriteable(pParent->pDbPage) );
  }

  // Now update the actual sibling pages. The order in which they are updated
  //is important, as this code needs to avoid disrupting any page from which
  //cells may still to be read. In practice, this means:

  // (1) If cells are moving left (from apNew[iPg] to apNew[iPg-1])
  //     then it is not safe to update page apNew[iPg] until after
  //     the left-hand sibling apNew[iPg-1] has been updated.

  // (2) If cells are moving right (from apNew[iPg] to apNew[iPg+1])
  //     then it is not safe to update page apNew[iPg] until after
  //     the right-hand sibling apNew[iPg+1] has been updated.

  //If neither of the above apply, the page is safe to update.

  //The iPg value in the following loop starts at nNew-1 goes down
  //to 0, then back up to nNew-1 again, thus making two passes over
  //the pages.  On the initial downward pass, only condition (1) above
  //needs to be tested because (2) will always be true from the previous
  //step.  On the upward pass, both conditions are always true, so the
  //upwards pass simply processes pages that were missed on the downward
  //pass.
  for (i = 1 - nNew; i < nNew; i++) {
    I64 iPg;
    if (i < 0) {
      sq_t7 = -i;
    } else {
      sq_t7 = i;
    }
    iPg = sq_t7;
    //assert( iPg>=0 && iPg<nNew );
    //assert( iPg>=1 || i>=0 );
    //assert( iPg<ArraySize(cntOld) );
    if (abDone[iPg]) {
      continue;
    }  //Skip pages already processed
    if (i >= 0 || cntOld[iPg - 1] >= cntNew[iPg - 1]) {
      // Condition (1) is true
      I64 nNewCell;

      // Verify condition (1):  If cells are moving left, update iPg
      //only after iPg-1 has already been updated.
      //assert( iPg==0 || cntOld[iPg-1]>=cntNew[iPg-1] || abDone[iPg-1] );

      // Verify condition (2):  If cells are moving right, update iPg
      //only after iPg+1 has already been updated.
      //assert( cntNew[iPg]>=cntOld[iPg] || abDone[iPg+1] );

      if (iPg == 0) {
        iNew = iOld = 0;
        nNewCell = cntNew[0];
      } else {
        if (iPg < nOld) {
          iOld = cntOld[iPg - 1] + !leafData;
        } else {
          iOld = b.nCell;
        }
        iNew = cntNew[iPg - 1] + !leafData;
        nNewCell = cntNew[iPg] - iNew;
      }

      rc = editPage(apNew[iPg],iOld,iNew,nNewCell,&b);
      if (rc) {
        goto balance_cleanup;
      }
      abDone[iPg]++;
      apNew[iPg]->nFree = usableSpace - szNew[iPg];
      //assert( apNew[iPg]->nOverflow==0 );
      //assert( apNew[iPg]->nCell==nNewCell );
    }
  }

  // All pages have been processed exactly once
  //assert( memcmp(abDone, "\01\01\01\01\01", nNew)==0 );

  //assert( nOld>0 );
  //assert( nNew>0 );

  if (isRoot && pParent->nCell == 0 && (pParent->hdrOffset | 0) <= apNew[0]->nFree) {
    // The root page of the b-tree now contains no cells. The only sibling
    //page is the right-child of the parent. Copy the contents of the
    //child page into the parent, decreasing the overall height of the
    //b-tree structure by one. This is described as the "balance-shallower"
    //sub-algorithm in some documentation.

    //If this is an auto-vacuum database, the call to copyNodeContent()
    //sets all pointer-map entries corresponding to database image pages
    //for which the pointer is stored within the content being copied.

    //It is critical that the child page be defragmented before being
    //copied into the parent, because if the parent is page 1 then it will
    //by smaller than the child due to the database header, and so all the
    //free space needs to be up front.
    //assert( nNew==1 || CORRUPT_DB );
    rc = defragmentPage(apNew[0],-1);
    //assert( apNew[0]->nFree ==
    //        (get2byteNotZero(&apNew[0]->aData[5]) - apNew[0]->cellOffset
    //          - apNew[0]->nCell*2)
    //      || rc!=SQLITE_OK
    //    );
    copyNodeContent(apNew[0],pParent,&rc);
    freePage(apNew[0],&rc);
  } else if (pBt->autoVacuum && !leafCorrection) {
    // Fix the pointer map entries associated with the right-child of each
    //sibling page. All other pointer map entries have already been taken
    //care of.
    for (i = 0; i < nNew; i++) {
      I64 key = sqlite3Get4byte(&apNew[i]->aData[8]);
      ptrmapPut(pBt,key,PTRMAP_BTREE,apNew[i]->pgno,&rc);
    }
  }

  //assert( pParent->isInit );

  // Free any old pages that were not reused as new pages.
  for (i = nNew; i < nOld; i++) {
    freePage(apOld[i],&rc);
  }

  //Cleanup before returning.
balance_cleanup:
  sqlite3DbFree(0,b.apCell);
  for (i = 0; i < nOld; i++) {
    releasePage(apOld[i]);
  }
  for (i = 0; i < nNew; i++) {
    releasePage(apNew[i]);
  }

  return rc;
}

//This function is called when the root page of a b-tree structure is
//overfull (has one or more overflow pages).
//A new child page is allocated and the contents of the current root
//page, including overflow cells, are copied into the child. The root
//page is then overwritten to make it an empty page with the right-child
//pointer pointing to the new page.
//Before returning, all pointer-map entries corresponding to pages
//that the new child-page now contains pointers to are updated. The
//entry corresponding to the new right-child pointer of the root
//page is also updated.
//If successful, *ppChild is set to contain a reference to the child
//page and SQLITE_OK is returned. In this case the caller is required
//to call releasePage() on *ppChild exactly once. If an error occurs,
//an error code is returned and *ppChild is set to 0.
I32 balance_deeper(CMemPage *pRoot, CMemPage **ppChild)
{
  I32 rc;  //Return value from subprocedures
  CMemPage *pChild = 0;  //Pointer to a new child page
  U32 pgnoChild = 0;  //Page number of the new child page
  CBtShared *pBt = pRoot->pBt;  //The BTree

  //assert( pRoot->nOverflow>0 );
  //assert( sqlite3_mutex_held(pBt->mutex) );

  // Make pRoot, the root page of the b-tree, writable. Allocate a new
  //page that will become the new right-child of pPage. Copy the contents
  //of the node stored on pRoot into the new child page.
  rc = sqlite3PagerWrite(pRoot->pDbPage);
  if (rc == SQLITE_OK) {
    rc = allocateBtreePage(pBt,&pChild,&pgnoChild,pRoot->pgno,0);
    copyNodeContent(pRoot,pChild,&rc);
    if (pBt->autoVacuum) {
      ptrmapPut(pBt,pgnoChild,PTRMAP_BTREE,pRoot->pgno,&rc);
    }
  }
  if (rc) {
    *ppChild = 0;
    releasePage(pChild);
    return rc;
  }
  //assert( sqlite3PagerIswriteable(pChild->pDbPage) );
  //assert( sqlite3PagerIswriteable(pRoot->pDbPage) );
  //assert( pChild->nCell==pRoot->nCell || CORRUPT_DB );

  // Copy the overflow cells from pRoot to pChild
  MemCpy(pChild->aiOvfl,pRoot->aiOvfl,pRoot->nOverflow*2);
  MemCpy(pChild->apOvfl,pRoot->apOvfl,pRoot->nOverflow*sizeof(U8 *));
  pChild->nOverflow = pRoot->nOverflow;

  // Zero the contents of pRoot. Then install pChild as the right-child.
  zeroPage(pRoot,pChild->aData[0] & -9);
  sqlite3Put4byte(&pRoot->aData[pRoot->hdrOffset + 8],pgnoChild);

  *ppChild = pChild;
  return SQLITE_OK;
}

//Return SQLITE_CORRUPT if any cursor other than pCur is currently valid
//on the same B-tree as pCur.
//This can occur if a database is corrupt with two or more SQL tables
//pointing to the same b-tree.  If an insert occurs on one SQL table
//and causes a BEFORE TRIGGER to do a secondary insert on the other SQL
//table linked to the same b-tree.  If the secondary insert causes a
//rebalance, that can change content out from under the cursor on the
//first SQL table, violating invariants on the first insert.
I32 anotherValidCursor(CBtCursor *pCur)
{
  CBtCursor *pOther;
  for (pOther = pCur->pBt->pCursor; pOther; pOther = pOther->pNext) {
    if (pOther != pCur && pOther->eState == CURSOR_VALID && pOther->pPage == pCur->pPage) {
      return sqlite3CorruptError(83312);
    }
  }
  return SQLITE_OK;
}

//The page that pCur currently points to has just been modified in
//some way. This function figures out if this modification means the
//tree needs to be balanced, and if so calls the appropriate balancing
//routine. Balancing routines are:
//  balance_quick()
//  balance_deeper()
//  balance_nonroot()
I32 balance(CBtCursor *pCur)
{
  I64 rc = SQLITE_OK;
  U8 aBalanceQuickSpace[13];
  U8 *pFree = 0;

  do {
    I64 iPage;
    CMemPage *pPage = pCur->pPage;

    if (pPage->nFree < 0 && btreeComputeFreeSpace(pPage)) {
      break;
    }
    if (pPage->nOverflow == 0 && pPage->nFree*3 <= SqI32(pCur->pBt->usableSize)*2) {
      // No rebalance required as long as:
      //  (1) There are no overflow cells
      //  (2) The amount of free space on the page is less than 2/3rds of
      //      the total usable space on the page.
      break;
    } else if ((iPage = pCur->iPage) == 0) {
      if (pPage->nOverflow && (rc = anotherValidCursor(pCur)) == SQLITE_OK) {
        // The root page of the b-tree is overfull. In this case call the
        //balance_deeper() function to create a new child for the root-page
        //and copy the current contents of the root-page to it. The
        //next iteration of the do-loop will balance the child page.
        //assert( balance_deeper_called==0 );
        rc = balance_deeper(pPage,&pCur->apPage[1]);
        if (rc == SQLITE_OK) {
          pCur->iPage = 1;
          pCur->ix = 0;
          pCur->aiIdx[0] = 0;
          pCur->apPage[0] = pPage;
          pCur->pPage = pCur->apPage[1];
          //assert( pCur->pPage->nOverflow );
        }
      } else {
        break;
      }
    } else if (sqlite3PagerPageRefcount(pPage->pDbPage) > 1) {
      // The page being written is not a root page, and there is currently
      //more than one reference to it. This only happens if the page is one
      //of its own ancestor pages. Corruption.
      rc = sqlite3CorruptError(83372);
    } else {
      CMemPage *pParent = pCur->apPage[iPage - 1];
      I64 iIdx = pCur->aiIdx[iPage - 1];

      rc = sqlite3PagerWrite(pParent->pDbPage);
      if (rc == SQLITE_OK && pParent->nFree < 0) {
        rc = btreeComputeFreeSpace(pParent);
      }
      if (rc == SQLITE_OK) {
        if (pPage->intKeyLeaf && pPage->nOverflow == 1 && pPage->aiOvfl[0] == pPage->nCell &&
            pParent->pgno != 1 && (pParent->nCell | 0) == iIdx) {
          // Call balance_quick() to create a new sibling of pPage on which
          //to store the overflow cell. balance_quick() inserts a new cell
          //into pParent, which may cause pParent overflow. If this
          //happens, the next iteration of the do-loop will balance pParent
          //use either balance_nonroot() or balance_deeper(). Until this
          //happens, the overflow cell is stored in the aBalanceQuickSpace[]
          //buffer.

          //The purpose of the following assert() is to check that only a
          //single call to balance_quick() is made for each call to this
          //function. If this were not verified, a subtle bug involving reuse
          //of the aBalanceQuickSpace[] might sneak in.
          //assert( balance_quick_called==0 );
          rc = balance_quick(pParent,pPage,aBalanceQuickSpace);
        } else {
          // In this case, call balance_nonroot() to redistribute cells
          //between pPage and up to 2 of its sibling pages. This involves
          //modifying the contents of pParent, which may cause pParent to
          //become overfull or underfull. The next iteration of the do-loop
          //will balance the parent page to correct this.

          //If the parent page becomes overfull, the overflow cell or cells
          //are stored in the pSpace buffer allocated immediately below.
          //A subsequent iteration of the do-loop will deal with this by
          //calling balance_nonroot() (balance_deeper() may be called first,
          //but it doesn't deal with overflow cells - just moves them to a
          //different page). Once this subsequent call to balance_nonroot()
          //has completed, it is safe to release the pSpace buffer used by
          //the previous call, as the overflow cell data will have been
          //copied either into the body of a database page or into the new
          //pSpace buffer passed to the latter call to balance_nonroot().
          U8 *pSpace = sqlite3PageMalloc(SqI32(pCur->pBt->pageSize));
          rc = balance_nonroot(pParent,iIdx,pSpace,iPage == 1,pCur->hints & BTREE_BULKLOAD);
          if (pFree) {
            // If pFree is not NULL, it points to the pSpace buffer used
            //by a previous call to balance_nonroot(). Its contents are
            //now stored either on real database pages or within the
            //new pSpace buffer, so it may be safely freed here.
            sqlite3PageFree(pFree);
          }

          // The pSpace buffer will be freed after the next call to
          //balance_nonroot(), or just before this function returns, whichever
          //comes first.
          pFree = pSpace;
        }
      }

      pPage->nOverflow = 0;

      // The next iteration of the do-loop balances the parent page.
      releasePage(pPage);
      pCur->iPage--;
      //assert( pCur->iPage>=0 );
      pCur->pPage = pCur->apPage[pCur->iPage];
    }
  } while (rc == SQLITE_OK);

  if (pFree) {
    sqlite3PageFree(pFree);
  }
  return rc;
}

// Overwrite content from pX into pDest.  Only do the write if the
//content is different from what is already there.
I32 btreeOverwriteContent(CMemPage *pPage, U8 *pDest, CBtreePayload *pX, I32 iOffset, I32 iAmt)
{
  I64 nData = pX->nData - iOffset;
  if (nData <= 0) {
    // Overwriting with zeros
    I64 i;
    for (i = 0; i < iAmt && pDest[i] == 0; i++) {
    }
    if (i < iAmt) {
      I64 rc = sqlite3PagerWrite(pPage->pDbPage);
      if (rc) {
        return rc;
      }
      MemSet(pDest + i,0,iAmt - i);
    }
  } else {
    if (nData < iAmt) {
      // Mixed read data and zeros at the end.  Make a recursive call
      //to write the zeros then fall through to write the real data
      rc = btreeOverwriteContent(pPage,pDest + nData,pX,iOffset + nData,iAmt - nData);
      if (rc) {
        return rc;
      }
      iAmt = nData;
    }
    if (SqMemCmp(pDest,pX->pData + iOffset,iAmt) != 0) {
      rc = sqlite3PagerWrite(pPage->pDbPage);
      if (rc) {
        return rc;
      }
      // In a corrupt database, it is possible for the source and destination
      //buffers to overlap.  This is harmless since the database is already
      //corrupt but it does cause valgrind and ASAN warnings.  So use
      //memmove().
      SqMemMove(pDest,pX->pData + iOffset,iAmt);
    }
  }
  return SQLITE_OK;
}

//Overwrite the cell that cursor pCur is pointing to with fresh content
//contained in pX.  In this variant, pCur is pointing to an overflow
//cell.
I32 btreeOverwriteOverflowCell(CBtCursor *pCur, CBtreePayload *pX)
{
  I64 iOffset;  //Next byte of pX->pData to write
  I64 nTotal = pX->nData + pX->nZero;  //Total bytes of to write
  I64 rc;  //Return code
  CMemPage *pPage = pCur->pPage;  //Page being written
  CBtShared *pBt;  //Btree
  I64 ovflPgno;  //Next overflow page to write
  I64 ovflPageSize;  //Size to write on overflow page

  //assert( pCur->info.nLocal<nTotal );  //pCur is an overflow cell

  // Overwrite the local portion first
  rc = btreeOverwriteContent(pPage,pCur->info.pPayload,pX,0,pCur->info.nLocal);
  if (rc) {
    return rc;
  }

  // Now overwrite the overflow pages
  iOffset = pCur->info.nLocal;
  //assert( nTotal>=0 );
  //assert( iOffset>=0 );
  ovflPgno = sqlite3Get4byte(pCur->info.pPayload + iOffset);
  pBt = pPage->pBt;
  ovflPageSize = (pBt->usableSize - 4) & 0xFFFFFFFF;
  do {
    if (ovflPgno > btreePagecount(pBt)) {
      return sqlite3CorruptError(83534);
    }
    rc = btreeGetPage(pBt,ovflPgno,&pPage,0);
    if (rc) {
      return rc;
    }
    if (sqlite3PagerPageRefcount(pPage->pDbPage) != 1 || pPage->isInit) {
      rc = sqlite3CorruptError(83539);
    } else {
      if ((((iOffset & 0xFFFFFFFF) + ovflPageSize) & 0xFFFFFFFF) < (nTotal & 0xFFFFFFFF)) {
        ovflPgno = sqlite3Get4byte(pPage->aData);
      } else {
        ovflPageSize = (nTotal - iOffset) & 0xFFFFFFFF;
      }
      rc = btreeOverwriteContent(pPage,pPage->aData + 4,pX,iOffset,SqI32(ovflPageSize));
    }
    sqlite3PagerUnref(pPage->pDbPage);
    if (rc) {
      return rc;
    }
    iOffset = SqI32(((iOffset & 0xFFFFFFFF) + ovflPageSize) & 0xFFFFFFFF);
  } while (iOffset < nTotal);
  return SQLITE_OK;
}

//Overwrite the cell that cursor pCur is pointing to with fresh content
//contained in pX.
I32 btreeOverwriteCell(CBtCursor *pCur, CBtreePayload *pX)
{
  I64 nTotal = pX->nData + pX->nZero;  //Total bytes of to write
  CMemPage *pPage = pCur->pPage;  //Page being written

  if (pCur->info.pPayload + pCur->info.nLocal > pPage->aDataEnd ||
      pCur->info.pPayload < pPage->aData + pPage->cellOffset) {
    return sqlite3CorruptError(83567);
  }
  if ((pCur->info.nLocal | 0) == nTotal) {
    // The entire cell is local
    return btreeOverwriteContent(pPage,pCur->info.pPayload,pX,0,pCur->info.nLocal);
  } else {
    // The cell contains overflow content.  Make sure the 4-byte pointer
    //to the first overflow page lies within the page.
    if (pCur->info.pPayload + pCur->info.nLocal + 4 > pPage->aDataEnd) {
      return sqlite3CorruptError(83577);
    }
    return btreeOverwriteOverflowCell(pCur,pX);
  }
}

//Insert a new record into the BTree.  The content of the new record
//is described by the pX object.  The pCur cursor is used only to
//define what table the record should be inserted into, and is left
//pointing at a random location.
//For a table btree (used for rowid tables), only the pX.nKey value of
//the key is used. The pX.pKey value must be NULL.  The pX.nKey is the
//rowid or INTEGER PRIMARY KEY of the row.  The pX.nData,pData,nZero fields
//hold the content of the row.
//For an index btree (used for indexes and WITHOUT ROWID tables), the
//key is an arbitrary byte sequence stored in pX.pKey,nKey.  The
//pX.pData,nData,nZero fields must be zero.
//If the seekResult parameter is non-zero, then a successful call to
//sqlite3BtreeIndexMoveto() to seek cursor pCur to (pKey,nKey) has already
//been performed.  In other words, if seekResult!=0 then the cursor
//is currently pointing to a cell that will be adjacent to the cell
//to be inserted.  If seekResult<0 then pCur points to a cell that is
//smaller then (pKey,nKey).  If seekResult>0 then pCur points to a cell
//that is larger than (pKey,nKey).
//If seekResult==0, that means pCur is pointing at some unknown location.
//In that case, this routine must seek the cursor to the correct insertion
//point for (pKey,nKey) before doing the insertion.  For index btrees,
//if pX->nMem is non-zero, then pX->aMem contains pointers to the unpacked
//key values and pX->aMem can be used instead of pX->pKey to avoid having
//to decode the key.
I32 sqlite3BtreeInsert(CBtCursor *pCur, CBtreePayload *pX, I32 flags, I32 seekResult)
{
  I32 rc;
  I32 loc = seekResult;  //-1: before desired location  +1: after
  I32 szNew = 0;
  I64 idx;
  CMemPage *pPage;
  CBtree *p = pCur->pBtree;
  U8 *oldCell;
  U8 *newCell = 0;

  //assert( (flags & (BTREE_SAVEPOSITION|BTREE_APPEND|BTREE_PREFORMAT))==flags );
  //assert( (flags & BTREE_PREFORMAT)==0 || seekResult || pCur->pKeyInfo==0 );

  // Save the positions of any other cursors open on this table.

  //In some cases, the call to btreeMoveto() below is a no-op. For
  //example, when inserting data into a table with auto-generated integer
  //keys, the VDBE layer invokes sqlite3BtreeLast() to figure out the
  //integer key to use. It then calls this function to actually insert the
  //data into the intkey B-Tree. In this case btreeMoveto() recognizes
  //that the cursor is already where it needs to be and returns without
  //doing any work. To avoid thwarting these optimizations, it is important
  //not to clear the cursor here.
  if (pCur->curFlags & BTCF_Multiple) {
    rc = saveAllCursors(p->pBt,pCur->pgnoRoot,pCur);
    if (rc) {
      return rc;
    }
    if (loc && pCur->iPage < 0) {
      // This can only happen if the schema is corrupt such that there is more
      //than one table or index with the same root page as used by the cursor.
      //Which can only happen if the SQLITE_NoSchemaError flag was set when
      //the schema was loaded. This cannot be asserted though, as a user might
      //set the flag, load the schema, and then unset the flag.
      return sqlite3CorruptError(83652);
    }
  }

  // Ensure that the cursor is not in the CURSOR_FAULT state and that it
  //points to a valid cell.
  if (pCur->eState >= CURSOR_REQUIRESEEK) {
    rc = moveToRoot(pCur);
    if (rc && rc != SQLITE_EMPTY) {
      return rc;
    }
    loc = 0;  //Indicate the the cursor is not in a known position
  }

  //assert( cursorOwnsBtShared(pCur) );
  //assert( (pCur->curFlags & BTCF_WriteFlag)!=0
  //              && p->pBt->inTransaction==TRANS_WRITE
  //              && (p->pBt->btsFlags & BTS_READ_ONLY)==0 );
  //assert( hasSharedCacheTableLock(p, pCur->pgnoRoot, pCur->pKeyInfo!=0, 2) );

  // Assert that the caller has been consistent. If this cursor was opened
  //expecting an index b-tree, then the caller should be inserting blob
  //keys with no associated data. If the cursor was opened expecting an
  //intkey table, the caller should be inserting integer keys with a
  //blob of associated data.
  //assert( (flags & BTREE_PREFORMAT) || (pX->pKey==0)==(pCur->pKeyInfo==0) );

  if (pCur->pKeyInfo == 0) {
    //assert( pX->pKey==0 );
    // If this is an insert into a table b-tree, invalidate any incrblob
    //cursors open on the row being replaced
    if (p->hasIncrblobCur) {
    }

    // If BTREE_SAVEPOSITION is set and seekResult is non-zero and
    //if we didn't have to reposition the cursor initially, then
    //the cursor must already be pointing to a row with the same
    //key as the new entry being inserted.  Verify that this is so.

    // On the other hand, BTREE_SAVEPOSITION==0 does not imply
    //that the cursor is not pointing to a row to be overwritten.
    //So do a complete check.
    if ((pCur->curFlags & BTCF_ValidNKey) != 0 && pX->nKey == pCur->info.nKey) {
      // The cursor is pointing to the entry that is to be
      //overwritten
      //assert( pX->nData>=0 && pX->nZero>=0 );
      if (pCur->info.nSize != 0 &&
          pCur->info.nPayload == (((pX->nData & 0xFFFFFFFF) + (pX->nZero & 0xFFFFFFFF)) & 0xFFFFFFFF)) {
        // New entry is the same size as the old.  Do an overwrite
        return btreeOverwriteCell(pCur,pX);
      }
      //assert( loc==0 );
    } else if (loc == 0) {
      // The cursor is *not* pointing to the cell to be overwritten, nor
      //to an adjacent cell.  Move the cursor so that it is pointing either
      //to the cell to be overwritten or an adjacent cell.
      rc = sqlite3BtreeTableMoveto(pCur,pX->nKey,(flags & BTREE_APPEND) != 0,&loc);
      if (rc) {
        return rc;
      }
    }
  } else {
    // This is an index or a WITHOUT ROWID table

    // If BTREE_SAVEPOSITION is set, the cursor must already be pointing
    //to a row with the same key as the new entry being inserted.
    //assert( (flags & BTREE_SAVEPOSITION)==0 || loc==0 );

    // If the cursor is not already pointing either to the cell to be
    //overwritten, or if a new cell is being inserted, if the cursor is
    //not pointing to an immediately adjacent cell, then move the cursor
    //so that it does.
    if (loc == 0 && (flags & BTREE_SAVEPOSITION) == 0) {
      if (pX->nMem) {
        CUnpackedRecord r;
        r.pKeyInfo = pCur->pKeyInfo;
        r.aMem = pX->aMem;
        r.nField = pX->nMem;
        r.default_rc = 0;
        r.eqSeen = 0;
        rc = sqlite3BtreeIndexMoveto(pCur,&r,&loc);
      } else {
        rc = btreeMoveto(pCur,pX->pKey,pX->nKey,(flags & BTREE_APPEND) != 0,&loc);
      }
      if (rc) {
        return rc;
      }
    }

    // If the cursor is currently pointing to an entry to be overwritten
    //and the new content is the same as as the old, then use the
    //overwrite optimization.
    if (loc == 0) {
      getCellInfo(pCur);
      if (pCur->info.nKey == pX->nKey) {
        CBtreePayload x2;
        x2.pData = pX->pKey;
        x2.nData = SqI32(pX->nKey);
        //assert( pX->nKey<=0x7fffffff );
        x2.nZero = 0;
        return btreeOverwriteCell(pCur,&x2);
      }
    }
  }
  //assert( pCur->eState==CURSOR_VALID
  //       || (pCur->eState==CURSOR_INVALID && loc) || CORRUPT_DB );

  pPage = pCur->pPage;
  //assert( pPage->intKey || pX->nKey>=0 || (flags & BTREE_PREFORMAT) );
  //assert( pPage->leaf || !pPage->intKey );
  if (pPage->nFree < 0) {
    if (pCur->eState > 1) {
      // ^^^^^--- due to the moveToRoot() call above
      rc = sqlite3CorruptError(83778);
    } else {
      rc = btreeComputeFreeSpace(pPage);
    }
    if (rc) {
      return rc;
    }
  }

  //assert( pPage->isInit || CORRUPT_DB );
  newCell = p->pBt->pTmpSpace;
  //assert( newCell!=0 );
  //assert( BTREE_PREFORMAT==OPFLAG_PREFORMAT );
  if (flags & BTREE_PREFORMAT) {
    rc = SQLITE_OK;
    szNew = p->pBt->nPreformatSize;
    if (szNew < 4) {
      szNew = 4;
      newCell[3] = 0;
    }
    if (p->pBt->autoVacuum && szNew > (pPage->maxLocal | 0)) {
      CCellInfo info;
      pPage->xParseCell(pPage,newCell,&info);
      if (info.nPayload != info.nLocal) {
        I64 ovfl = sqlite3Get4byte(&newCell[szNew - 4]);
        ptrmapPut(p->pBt,ovfl,PTRMAP_OVERFLOW1,pPage->pgno,&rc);
        if (rc) {
          goto end_insert;
        }
      }
    }
  } else {
    rc = fillInCell(pPage,newCell,pX,&szNew);
    if (rc) {
      goto end_insert;
    }
  }
  //assert( szNew==pPage->xCellSize(pPage, newCell) );
  //assert( szNew <= MX_CELL_SIZE(p->pBt) );
  idx = pCur->ix;
  pCur->info.nSize = 0;
  if (loc == 0) {
    //assert( idx>=0 );
    if (idx >= (pPage->nCell | 0)) {
      return sqlite3CorruptError(83820);
    }
    rc = sqlite3PagerWrite(pPage->pDbPage);
    if (rc) {
      goto end_insert;
    }
    oldCell = pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*idx])[0] << 8) | (&pPage->aCellIdx[2*idx])[1]));
    if (!pPage->leaf) {
      MemCpy(newCell,oldCell,4);
    }
    pPage->xParseCell(pPage,oldCell,&info);
    if (info.nLocal != info.nPayload) {
      rc = clearCellOverflow(pPage,oldCell,&info);
    } else {
      rc = 0;
    }
    pCur->curFlags &= -5;
    if ((info.nSize | 0) == szNew && info.nLocal == info.nPayload && (!p->pBt->autoVacuum ||
        szNew < (pPage->minLocal | 0))) {
      // Overwrite the old cell with the new if they are the same size.
      //We could also try to do this if the old cell is smaller, then add
      //the leftover space to the free list.  But experiments show that
      //doing that is no faster then skipping this optimization and just
      //calling dropCell() and insertCell().

      //This optimization cannot be used on an autovacuum database if the
      //new entry uses overflow pages, as the insertCell() call below is
      //necessary to add the PTRMAP_OVERFLOW1 pointer-map entry.
      //assert( rc==SQLITE_OK );  //clearCell never fails when nLocal==nPayload
      if (oldCell < pPage->aData + pPage->hdrOffset + 10) {
        return sqlite3CorruptError(83847);
      }
      if (oldCell + szNew > pPage->aDataEnd) {
        return sqlite3CorruptError(83850);
      }
      MemCpy(oldCell,newCell,szNew);
      return SQLITE_OK;
    }
    dropCell(pPage,idx,info.nSize,&rc);
    if (rc) {
      goto end_insert;
    }
  } else if (loc < 0 && pPage->nCell > 0) {
    //assert( pPage->leaf );
    idx = ++pCur->ix & 0xFFFF;
    pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl);
  } else {
    //assert( pPage->leaf );
  }
  rc = insertCellFast(pPage,idx,newCell,szNew);
  //assert( pPage->nOverflow==0 || rc==SQLITE_OK );
  //assert( rc!=SQLITE_OK || pPage->nCell>0 || pPage->nOverflow>0 );

  // If no error has occurred and pPage has an overflow cell, call balance()
  //to redistribute the cells within the tree. Since balance() may move
  //the cursor, zero the BtCursor.info.nSize and BTCF_ValidNKey
  //variables.

  //Previous versions of SQLite called moveToRoot() to move the cursor
  //back to the root page as balance() used to invalidate the contents
  //of BtCursor.apPage[] and BtCursor.aiIdx[]. Instead of doing that,
  //set the cursor state to "invalid". This makes common insert operations
  //slightly faster.

  //There is a subtle but important optimization here too. When inserting
  //multiple records into an intkey b-tree using a single cursor (as can
  //happen while processing an "INSERT INTO ... SELECT" statement), it
  //is advantageous to leave the cursor pointing to the last entry in
  //the b-tree if possible. If the cursor is left pointing to the last
  //entry in the table, and the next row inserted has an integer key
  //larger than the largest existing key, it is possible to insert the
  //row without seeking the cursor. This can be a big performance boost.
  if (pPage->nOverflow) {
    //assert( rc==SQLITE_OK );
    pCur->curFlags &= ~(BTCF_ValidNKey | BTCF_ValidOvfl);
    rc = balance(pCur);

    // Must make sure nOverflow is reset to zero even if the balance()
    //fails. Internal data structure corruption will result otherwise.
    //Also, set the cursor state to invalid. This stops saveCursorPosition()
    //from trying to save the current position of the cursor.
    pCur->pPage->nOverflow = 0;
    pCur->eState = CURSOR_INVALID;
    if ((flags & BTREE_SAVEPOSITION) && rc == SQLITE_OK) {
      btreeReleaseAllCursorPages(pCur);
      if (pCur->pKeyInfo) {
        //assert( pCur->pKey==0 );
        pCur->pKey = sqlite3Malloc(pX->nKey);
        if (pCur->pKey == 0) {
          rc = SQLITE_NOMEM;
        } else {
          MemCpy(pCur->pKey,pX->pKey,pX->nKey);
        }
      }
      pCur->eState = CURSOR_REQUIRESEEK;
      pCur->nKey = pX->nKey;
    }
  }
  //assert( pCur->iPage<0 || pCur->pPage->nOverflow==0 );

end_insert:
  return rc;
}

//This function is used as part of copying the current row from cursor
//pSrc into cursor pDest. If the cursors are open on intkey tables, then
//parameter iKey is used as the rowid value when the record is copied
//into pDest. Otherwise, the record is copied verbatim.
//This function does not actually write the new value to cursor pDest.
//Instead, it creates and populates any required overflow pages and
//writes the data for the new cell into the BtShared.pTmpSpace buffer
//for the destination database. The size of the cell, in bytes, is left
//in BtShared.nPreformatSize. The caller completes the insertion by
//calling sqlite3BtreeInsert() with the BTREE_PREFORMAT flag specified.
//SQLITE_OK is returned if successful, or an SQLite error code otherwise.
I32 sqlite3BtreeTransferRow(CBtCursor *pDest, CBtCursor *pSrc, I64 iKey)
{
  I64 sq_t1;
  CBtShared *pBt = pDest->pBt;
  U8 *aOut = pBt->pTmpSpace;  //Pointer to next output buffer
  U8 *aIn;  //Pointer to next input buffer
  U32 noreg nIn;  //Size of input buffer aIn[]
  U32 noreg nRem;  //Bytes of data still to copy

  getCellInfo(pSrc);
  if (pSrc->info.nPayload < 0x80) {
    *aOut++ = pSrc->info.nPayload & 0xFF;
  } else {
    aOut += sqlite3PutVarint(aOut,pSrc->info.nPayload);
  }
  if (pDest->pKeyInfo == 0) {
    aOut += sqlite3PutVarint(aOut,iKey);
  }
  nIn = pSrc->info.nLocal;
  aIn = pSrc->info.pPayload;
  if (aIn + nIn > pSrc->pPage->aDataEnd) {
    return sqlite3CorruptError(83952);
  }
  nRem = pSrc->info.nPayload;
  if (nIn == nRem && nIn < pDest->pPage->maxLocal) {
    MemCpy(aOut,aIn,nIn);
    pBt->nPreformatSize = (nIn + (SqI32(aOut - pBt->pTmpSpace) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    return SQLITE_OK;
  } else {
    I32 rc = SQLITE_OK;
    CPager *pSrcPager = pSrc->pBt->pPager;
    U8 *pPgnoOut = 0;
    I64 ovflIn = 0;
    CPgHdr *pPageIn = 0;
    CMemPage *pPageOut = 0;
    U32 noreg nOut;  //Size of output buffer aOut[]

    nOut = btreePayloadToLocal(pDest->pPage,pSrc->info.nPayload);
    pBt->nPreformatSize = SqI32(nOut) + SqI32(aOut - pBt->pTmpSpace);
    if (nOut < pSrc->info.nPayload) {
      pPgnoOut = &aOut[nOut];
      pBt->nPreformatSize += 4;
    }

    if (nRem > nIn) {
      if (aIn + nIn + 4 > pSrc->pPage->aDataEnd) {
        return sqlite3CorruptError(83977);
      }
      ovflIn = sqlite3Get4byte(&pSrc->info.pPayload[nIn]);
    }

    do {
      nRem -= nOut;
      do {
        //assert( nOut>0 );
        if (nIn > 0) {
          I64 nCopy;
          if (nOut < nIn) {
            sq_t1 = nOut;
          } else {
            sq_t1 = nIn;
          }
          nCopy = SqI32(sq_t1);
          MemCpy(aOut,aIn,nCopy);
          nOut -= nCopy;
          nIn -= nCopy;
          aOut += nCopy;
          aIn += nCopy;
        }
        if (nOut > 0) {
          sqlite3PagerUnref(pPageIn);
          pPageIn = 0;
          rc = sqlite3PagerGet(pSrcPager,ovflIn,&pPageIn,PAGER_GET_READONLY);
          if (rc == SQLITE_OK) {
            aIn = sqlite3PagerGetData(pPageIn);
            ovflIn = sqlite3Get4byte(aIn);
            aIn += 4;
            nIn = (pSrc->pBt->usableSize - 4) & 0xFFFFFFFF;
          }
        }
      } while (rc == SQLITE_OK && nOut > 0);

      if (rc == SQLITE_OK && nRem > 0 && pPgnoOut) {
        U32 pgnoNew = 0;  //Prevent harmless static-analyzer warning
        CMemPage *pNew = 0;
        rc = allocateBtreePage(pBt,&pNew,&pgnoNew,0,0);
        sqlite3Put4byte(pPgnoOut,pgnoNew);
        if (pBt->autoVacuum && pPageOut) {
          ptrmapPut(pBt,pgnoNew,PTRMAP_OVERFLOW2,pPageOut->pgno,&rc);
        }
        releasePage(pPageOut);
        pPageOut = pNew;
        if (pPageOut) {
          pPgnoOut = pPageOut->aData;
          sqlite3Put4byte(pPgnoOut,0);
          aOut = &pPgnoOut[4];
          if (((pBt->usableSize - 4) & 0xFFFFFFFF) < nRem) {
            nOut = (pBt->usableSize - 4) & 0xFFFFFFFF;
          } else {
            nOut = nRem;
          }
        }
      }
    } while (nRem > 0 && rc == SQLITE_OK);

    releasePage(pPageOut);
    sqlite3PagerUnref(pPageIn);
    return rc;
  }
}

//Delete the entry that the cursor is pointing to.
//If the BTREE_SAVEPOSITION bit of the flags parameter is zero, then
//the cursor is left pointing at an arbitrary location after the delete.
//But if that bit is set, then the cursor is left in a state such that
//the next call to BtreeNext() or BtreePrev() moves it to the same row
//as it would have been on if the call to BtreeDelete() had been omitted.
//The BTREE_AUXDELETE bit of flags indicates that is one of several deletes
//associated with a single table entry and its indexes.  Only one of those
//deletes is considered the "primary" delete.  The primary delete occurs
//on a cursor that is not a BTREE_FORDELETE cursor.  All but one delete
//operation on non-FORDELETE cursors is tagged with the AUXDELETE flag.
//The BTREE_AUXDELETE bit is a hint that is not used by this implementation,
//but which might be used by alternative storage engines.
I32 sqlite3BtreeDelete(CBtCursor *pCur, U8 flags)
{
  CBtree *p = pCur->pBtree;
  CBtShared *pBt = p->pBt;
  I32 rc;  //Return code
  CMemPage *pPage;  //Page to delete cell from
  U8 *pCell;  //Pointer to cell to delete
  I64 iCellIdx;  //Index of cell to delete
  I64 iCellDepth;  //Depth of node containing pCell
  CCellInfo info;  //Size of the cell being deleted
  I64 bPreserve;  //Keep cursor valid.  2 for CURSOR_SKIPNEXT

  //assert( cursorOwnsBtShared(pCur) );
  //assert( pBt->inTransaction==TRANS_WRITE );
  //assert( (pBt->btsFlags & BTS_READ_ONLY)==0 );
  //assert( pCur->curFlags & BTCF_WriteFlag );
  //assert( hasSharedCacheTableLock(p, pCur->pgnoRoot, pCur->pKeyInfo!=0, 2) );
  //assert( !hasReadConflicts(p, pCur->pgnoRoot) );
  //assert( (flags & ~(BTREE_SAVEPOSITION | BTREE_AUXDELETE))==0 );
  if (pCur->eState != CURSOR_VALID) {
    if (pCur->eState >= CURSOR_REQUIRESEEK) {
      rc = btreeRestoreCursorPosition(pCur);
      //assert( rc!=SQLITE_OK || CORRUPT_DB || pCur->eState==CURSOR_VALID );
      if (rc || pCur->eState != CURSOR_VALID) {
        return rc;
      }
    } else {
      return sqlite3CorruptError(84073);
    }
  }
  //assert( pCur->eState==CURSOR_VALID );

  iCellDepth = pCur->iPage;
  iCellIdx = pCur->ix;
  pPage = pCur->pPage;
  if ((pPage->nCell | 0) <= iCellIdx) {
    return sqlite3CorruptError(84082);
  }
  pCell = pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*iCellIdx])[0] << 8) | (&pPage->aCellIdx[2*iCellIdx])[1]));
  if (pPage->nFree < 0 && btreeComputeFreeSpace(pPage)) {
    return sqlite3CorruptError(84086);
  }
  if (pCell < &pPage->aCellIdx[pPage->nCell]) {
    return sqlite3CorruptError(84089);
  }

  // If the BTREE_SAVEPOSITION bit is on, then the cursor position must
  //be preserved following this delete operation. If the current delete
  //will cause a b-tree rebalance, then this is done by saving the cursor
  //key and leaving the cursor in CURSOR_REQUIRESEEK state before
  //returning.

  //If the current delete will not cause a rebalance, then the cursor
  //will be left in CURSOR_SKIPNEXT state pointing to the entry immediately
  //before or after the deleted entry.

  //The bPreserve value records which path is required:

  //   bPreserve==0         Not necessary to save the cursor position
  //   bPreserve==1         Use CURSOR_REQUIRESEEK to save the cursor position
  //   bPreserve==2         Cursor won't move.  Set CURSOR_SKIPNEXT.
  bPreserve = (flags & BTREE_SAVEPOSITION) != 0;
  if (bPreserve) {
    if (!pPage->leaf || pPage->nFree + pPage->xCellSize(pPage,
        pCell) + 2 > SqI32(((pBt->usableSize*2) & 0xFFFFFFFF)/3) || pPage->nCell == 1) {
      // See dbfuzz001.test for a test case
      // A b-tree rebalance will be required after deleting this entry.
      //Save the cursor key.
      rc = saveCursorKey(pCur);
      if (rc) {
        return rc;
      }
    } else {
      bPreserve = 2;
    }
  }

  // If the page containing the entry to delete is not a leaf page, move
  //the cursor to the largest entry in the tree that is smaller than
  //the entry being deleted. This cell will replace the cell being deleted
  //from the internal node. The 'previous' entry is used for this instead
  //of the 'next' entry, as the previous entry is always a part of the
  //sub-tree headed by the child page of the cell being deleted. This makes
  //balancing the tree following the delete operation easier.
  if (!pPage->leaf) {
    rc = sqlite3BtreePrevious(pCur,0);
    //assert( rc!=SQLITE_DONE );
    if (rc) {
      return rc;
    }
  }

  // Save the positions of any other cursors open on this table before
  //making any modifications.
  if (pCur->curFlags & BTCF_Multiple) {
    rc = saveAllCursors(pBt,pCur->pgnoRoot,pCur);
    if (rc) {
      return rc;
    }
  }

  // If this is a delete operation to remove a row from a table b-tree,
  //invalidate any incrblob cursors open on the row being deleted.
  if (pCur->pKeyInfo == 0 && p->hasIncrblobCur) {
  }

  // Make the page containing the entry to be deleted writable. Then free any
  //overflow pages associated with the entry and finally remove the cell
  //itself from within the page.
  rc = sqlite3PagerWrite(pPage->pDbPage);
  if (rc) {
    return rc;
  }
  pPage->xParseCell(pPage,pCell,&info);
  if (info.nLocal != info.nPayload) {
    rc = clearCellOverflow(pPage,pCell,&info);
  } else {
    rc = 0;
  }
  dropCell(pPage,iCellIdx,info.nSize,&rc);
  if (rc) {
    return rc;
  }

  // If the cell deleted was not located on a leaf page, then the cursor
  //is currently pointing to the largest entry in the sub-tree headed
  //by the child-page of the cell that was just deleted from an internal
  //node. The cell from the leaf node needs to be moved to the internal
  //node to replace the deleted cell.
  if (!pPage->leaf) {
    CMemPage *pLeaf = pCur->pPage;
    I64 nCell;
    I64 n;
    U8 *pTmp;

    if (pLeaf->nFree < 0) {
      rc = btreeComputeFreeSpace(pLeaf);
      if (rc) {
        return rc;
      }
    }
    if (iCellDepth < pCur->iPage - 1) {
      n = pCur->apPage[iCellDepth + 1]->pgno;
    } else {
      n = pCur->pPage->pgno;
    }
    pCell = pLeaf->aData + (pLeaf->maskPage & (((&pLeaf->aCellIdx[2*(pLeaf->nCell - 1)])[0] << 8) | (&pLeaf->aCellIdx[2*(pLeaf->nCell - 1)])[1]));
    if (pCell < &pLeaf->aData[4]) {
      return sqlite3CorruptError(84180);
    }
    nCell = pLeaf->xCellSize(pLeaf,pCell);
    //assert( MX_CELL_SIZE(pBt) >= nCell );
    pTmp = pBt->pTmpSpace;
    //assert( pTmp!=0 );
    rc = sqlite3PagerWrite(pLeaf->pDbPage);
    if (rc == SQLITE_OK) {
      rc = insertCell(pPage,iCellIdx,pCell - 4,nCell + 4 - (pCell[0] == 2),pTmp,n);
    }
    dropCell(pLeaf,pLeaf->nCell - 1,nCell,&rc);
    if (rc) {
      return rc;
    }
  }

  // Balance the tree. If the entry deleted was located on a leaf page,
  //then the cursor still points to that page. In this case the first
  //call to balance() repairs the tree, and the if(...) condition is
  //never true.

  //Otherwise, if the entry deleted was on an internal node page, then
  //pCur is pointing to the leaf page from which a cell was removed to
  //replace the cell deleted from the internal node. This is slightly
  //tricky as the leaf node may be underfull, and the internal node may
  //be either under or overfull. In this case run the balancing algorithm
  //on the leaf node first. If the balance proceeds far enough up the
  //tree that we can be sure that any problem in the internal node has
  //been corrected, so be it. Otherwise, after balancing the leaf node,
  //walk the cursor up the tree to the internal node and balance it as
  //well.
  //assert( pCur->pPage->nOverflow==0 );
  //assert( pCur->pPage->nFree>=0 );
  if (pCur->pPage->nFree*3 <= SqI32(pCur->pBt->usableSize)*2) {
    // Optimization: If the free space is less than 2/3rds of the page,
    //then balance() will always be a no-op.  No need to invoke it.
    rc = SQLITE_OK;
  } else {
    rc = balance(pCur);
  }
  if (rc == SQLITE_OK && pCur->iPage > iCellDepth) {
    releasePageNotNull(pCur->pPage);
    pCur->iPage--;
    while (pCur->iPage > iCellDepth) {
      releasePage(pCur->apPage[pCur->iPage--]);
    }
    pCur->pPage = pCur->apPage[pCur->iPage];
    rc = balance(pCur);
  }

  if (rc == SQLITE_OK) {
    if (bPreserve > 1) {
      //assert( (pCur->iPage==iCellDepth || CORRUPT_DB) );
      //assert( pPage==pCur->pPage || CORRUPT_DB );
      //assert( (pPage->nCell>0 || CORRUPT_DB) && iCellIdx<=pPage->nCell );
      pCur->eState = CURSOR_SKIPNEXT;
      if (iCellIdx >= (pPage->nCell | 0)) {
        pCur->skipNext = -1;
        pCur->ix = pPage->nCell - 1;
      } else {
        pCur->skipNext = 1;
      }
      // The pCur->info structure is currently populated with the details
      //of the cell that was just removed. But pCur->ix now points to a
      //different cell in the b-tree. So zero info.nSize here so that if
      //saveCursorPosition() is called on this cursor it does not trust
      //the contents of pCur->info.
      pCur->info.nSize = 0;
    } else {
      rc = moveToRoot(pCur);
      if (bPreserve) {
        btreeReleaseAllCursorPages(pCur);
        pCur->eState = CURSOR_REQUIRESEEK;
      }
      if (rc == SQLITE_EMPTY) {
        rc = SQLITE_OK;
      }
    }
  }
  return rc;
}

//Create a new BTree table.  Write into *piTable the page
//number for the root page of the new table.
//The type of type is determined by the flags parameter.  Only the
//following values of flags are currently in use.  Other values for
//flags might not work:
//    BTREE_INTKEY|BTREE_LEAFDATA     Used for SQL tables with rowid keys
//    BTREE_ZERODATA                  Used for SQL indices
I32 btreeCreateTable(CBtree *p, U32 *piTable, I32 createTabFlags)
{
  CBtShared *pBt = p->pBt;
  CMemPage *pRoot;
  U32 pgnoRoot;
  I32 rc;
  I64 ptfFlags;  //Page-type flags for the root page of new table

  //assert( sqlite3BtreeHoldsMutex(p) );
  //assert( pBt->inTransaction==TRANS_WRITE );
  //assert( (pBt->btsFlags & BTS_READ_ONLY)==0 );

  if (pBt->autoVacuum) {
    U32 pgnoMove;  //Move a page here to make room for the root-page
    CMemPage *pPageMove;  //The page to move to.

    // Creating a new table may probably require moving an existing database
    //to make room for the new tables root page. In case this page turns
    //out to be an overflow page, delete all overflow page-map caches
    //held by open cursors.
    invalidateAllOverflowCache(pBt);

    // Read the value of meta[3] from the database to determine where the
    //root page of the new table should go. meta[3] is the largest root-page
    //created so far, so the new root-page is (meta[3]+1).
    sqlite3BtreeGetMeta(p,BTREE_LARGEST_ROOT_PAGE,&pgnoRoot);
    if (pgnoRoot > btreePagecount(pBt)) {
      return sqlite3CorruptError(84302);
    }
    pgnoRoot++;

    // The new root-page may not be allocated on a pointer-map page, or the
    //PENDING_BYTE page.
    while (pgnoRoot == ptrmapPageno(pBt,pgnoRoot) ||
        pgnoRoot == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF)) {
      pgnoRoot++;
    }
    //assert( pgnoRoot>=3 );

    // Allocate a page. The page that currently resides at pgnoRoot will
    //be moved to the allocated page (unless the allocated page happens
    //to reside at pgnoRoot).
    rc = allocateBtreePage(pBt,&pPageMove,&pgnoMove,pgnoRoot,BTALLOC_EXACT);
    if (rc != SQLITE_OK) {
      return rc;
    }

    if (pgnoMove != pgnoRoot) {
      // pgnoRoot is the page that will be used for the root-page of
      //the new table (assuming an error did not occur). But we were
      //allocated pgnoMove. If required (i.e. if it was not allocated
      //by extending the file), the current page at position pgnoMove
      //is already journaled.
      U8 eType = 0;
      U32 iPtrPage = 0;

      // Save the positions of any open cursors. This is required in
      //case they are holding a reference to an xFetch reference
      //corresponding to page pgnoRoot.
      rc = saveAllCursors(pBt,0,0);
      releasePage(pPageMove);
      if (rc != SQLITE_OK) {
        return rc;
      }

      // Move the page currently at pgnoRoot to pgnoMove.
      rc = btreeGetPage(pBt,pgnoRoot,&pRoot,0);
      if (rc != SQLITE_OK) {
        return rc;
      }
      rc = ptrmapGet(pBt,pgnoRoot,&eType,&iPtrPage);
      if (eType == PTRMAP_ROOTPAGE || eType == PTRMAP_FREEPAGE) {
        rc = sqlite3CorruptError(84350);
      }
      if (rc != SQLITE_OK) {
        releasePage(pRoot);
        return rc;
      }
      //assert( eType!=PTRMAP_ROOTPAGE );
      //assert( eType!=PTRMAP_FREEPAGE );
      rc = relocatePage(pBt,pRoot,eType,iPtrPage,pgnoMove,0);
      releasePage(pRoot);

      // Obtain the page at pgnoRoot
      if (rc != SQLITE_OK) {
        return rc;
      }
      rc = btreeGetPage(pBt,pgnoRoot,&pRoot,0);
      if (rc != SQLITE_OK) {
        return rc;
      }
      rc = sqlite3PagerWrite(pRoot->pDbPage);
      if (rc != SQLITE_OK) {
        releasePage(pRoot);
        return rc;
      }
    } else {
      pRoot = pPageMove;
    }

    // Update the pointer-map and meta-data with the new root-page number.
    ptrmapPut(pBt,pgnoRoot,PTRMAP_ROOTPAGE,0,&rc);
    if (rc) {
      releasePage(pRoot);
      return rc;
    }

    // When the new root page was allocated, page 1 was made writable in
    //order either to increase the database filesize, or to decrement the
    //freelist count.  Hence, the sqlite3BtreeUpdateMeta() call cannot fail.
    //assert( sqlite3PagerIswriteable(pBt->pPage1->pDbPage) );
    rc = sqlite3BtreeUpdateMeta(p,4,pgnoRoot);
    if (rc) {
      releasePage(pRoot);
      return rc;
    }

  } else {
    rc = allocateBtreePage(pBt,&pRoot,&pgnoRoot,1,0);
    if (rc) {
      return rc;
    }
  }
  //assert( sqlite3PagerIswriteable(pRoot->pDbPage) );
  if (createTabFlags & BTREE_INTKEY) {
    ptfFlags = PTF_INTKEY | PTF_LEAFDATA | PTF_LEAF;
  } else {
    ptfFlags = PTF_ZERODATA | PTF_LEAF;
  }
  zeroPage(pRoot,ptfFlags);
  sqlite3PagerUnref(pRoot->pDbPage);
  //assert( (pBt->openFlags & BTREE_SINGLE)==0 || pgnoRoot==2 );
  *piTable = pgnoRoot;
  return SQLITE_OK;
}

I32 sqlite3BtreeCreateTable(CBtree *p, U32 *piTable, I32 flags)
{
  I64 rc;
  rc = btreeCreateTable(p,piTable,flags);
  return rc;
}

//Erase the given database page and all its children.  Return
//the page to the freelist.
//The freePageFlag parameter serves a double role:
//   *  Bit 0 (freePageFlag&1) means that the page should be freed
//      after it is cleared.
//   *  Bits 1-31 (freePageFlag>>1) is the depth of recursion.  Use this
//      to prevent a corrupt database file from recursing too deeply and
//      overflowing the CPU stack.
I32 clearDatabasePage(CBtShared *pBt, U32 pgno, I32 freePageFlag, I64 *pnChange)
{
  CMemPage *pPage;
  I32 rc;
  U8 *pCell;
  I64 i;
  I64 hdr;
  CCellInfo info;

  //assert( sqlite3_mutex_held(pBt->mutex) );
  if (pgno > btreePagecount(pBt)) {
    return sqlite3CorruptError(84449);
  }
  if ((freePageFlag >> 1) > BTCURSOR_MAX_DEPTH) {
    return sqlite3CorruptError(84452);
  }
  rc = getAndInitPage(pBt,pgno,&pPage,0);
  if (rc) {
    return rc;
  }
  if ((pBt->openFlags & BTREE_SINGLE) == 0 &&
      sqlite3PagerPageRefcount(pPage->pDbPage) != 1 + (pgno == 1)) {
    rc = sqlite3CorruptError(84459);
    goto cleardatabasepage_out;
  }
  hdr = pPage->hdrOffset;
  for (i = 0; i < (pPage->nCell | 0); i++) {
    pCell = pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*i])[0] << 8) | (&pPage->aCellIdx[2*i])[1]));
    if (!pPage->leaf) {
      rc = clearDatabasePage(pBt,sqlite3Get4byte(pCell),(freePageFlag + 2) | 1,pnChange);
      if (rc) {
        goto cleardatabasepage_out;
      }
    }
    pPage->xParseCell(pPage,pCell,&info);
    if (info.nLocal != info.nPayload) {
      rc = clearCellOverflow(pPage,pCell,&info);
    } else {
      rc = 0;
    }
    if (rc) {
      goto cleardatabasepage_out;
    }
  }
  if (!pPage->leaf) {
    rc = clearDatabasePage(pBt,sqlite3Get4byte(&pPage->aData[hdr + 8]),(freePageFlag + 2) | 1,
        pnChange);
    if (rc) {
      goto cleardatabasepage_out;
    }
    if (pPage->intKey) {
      pnChange = 0;
    }
  }
  if (pnChange) {
    *pnChange += pPage->nCell;
  }
  if ((freePageFlag & 1) != 0) {
    freePage(pPage,&rc);
  } else if (SqI32(rc = sqlite3PagerWrite(pPage->pDbPage)) == 0) {
    zeroPage(pPage,pPage->aData[hdr] | PTF_LEAF);
  }

cleardatabasepage_out:
  releasePage(pPage);
  return rc;
}

//Delete all information from a single table in the database.  iTable is
//the page number of the root of the table.  After this routine returns,
//the root page is empty, but still exists.
//This routine will fail with SQLITE_LOCKED if there are any open
//read cursors on the table.  Open write cursors are moved to the
//root of the table.
//If pnChange is not NULL, then the integer value pointed to by pnChange
//is incremented by the number of entries in the table.
I32 sqlite3BtreeClearTable(CBtree *p, I32 iTable, I64 *pnChange)
{
  I64 rc;
  CBtShared *pBt = p->pBt;
  //assert( p->inTrans==TRANS_WRITE );

  rc = saveAllCursors(pBt,iTable & 0xFFFFFFFF,0);

  if (SQLITE_OK == rc) {
    // Invalidate all incrblob cursors open on table iTable (assuming iTable
    //is the root of a table b-tree - if it is not, the following call is
    //a no-op).
    if (p->hasIncrblobCur) {
    }
    rc = clearDatabasePage(pBt,iTable & 0xFFFFFFFF,0,pnChange);
  }
  return rc;
}

//Delete all information from the single table that pCur is open on.
//This routine only work for pCur on an ephemeral table.
I32 sqlite3BtreeClearTableOfCursor(CBtCursor *pCur)
{
  return sqlite3BtreeClearTable(pCur->pBtree,SqI32(pCur->pgnoRoot),0);
}

//Erase all information in a table and add the root of the table to
//the freelist.  Except, the root of the principle table (the one on
//page 1) is never added to the freelist.
//This routine will fail with SQLITE_LOCKED if there are any open
//cursors on the table.
//If AUTOVACUUM is enabled and the page at iTable is not the last
//root page in the database file, then the last root page
//in the database file is moved into the slot formerly occupied by
//iTable and that last slot formerly occupied by the last root page
//is added to the freelist instead of iTable.  In this say, all
//root pages are kept at the beginning of the database file, which
//is necessary for AUTOVACUUM to work right.  *piMoved is set to the
//page number that used to be the last root page in the file before
//the move.  If no page gets moved, *piMoved is set to 0.
//The last root page is recorded in meta[3] and the value of
//meta[3] is updated by this procedure.
I32 btreeDropTable(CBtree *p, U32 iTable, I32 *piMoved)
{
  I32 rc;
  CMemPage *pPage = 0;
  CBtShared *pBt = p->pBt;

  //assert( sqlite3BtreeHoldsMutex(p) );
  //assert( p->inTrans==TRANS_WRITE );
  //assert( iTable>=2 );
  if (iTable > btreePagecount(pBt)) {
    return sqlite3CorruptError(84565);
  }

  rc = sqlite3BtreeClearTable(p,SqI32(iTable),0);
  if (rc) {
    return rc;
  }
  rc = btreeGetPage(pBt,iTable,&pPage,0);
  if (rc) {
    releasePage(pPage);
    return rc;
  }

  *piMoved = 0;

  if (pBt->autoVacuum) {
    U32 maxRootPgno;
    sqlite3BtreeGetMeta(p,BTREE_LARGEST_ROOT_PAGE,&maxRootPgno);

    if (iTable == maxRootPgno) {
      // If the table being dropped is the table with the largest root-page
      //number in the database, put the root page on the free list.
      freePage(pPage,&rc);
      releasePage(pPage);
      if (rc != SQLITE_OK) {
        return rc;
      }
    } else {
      // The table being dropped does not have the largest root-page
      //number in the database. So move the page that does into the
      //gap left by the deleted root-page.
      CMemPage *pMove;
      releasePage(pPage);
      rc = btreeGetPage(pBt,maxRootPgno,&pMove,0);
      if (rc != SQLITE_OK) {
        return rc;
      }
      rc = relocatePage(pBt,pMove,PTRMAP_ROOTPAGE,0,iTable,0);
      releasePage(pMove);
      if (rc != SQLITE_OK) {
        return rc;
      }
      pMove = 0;
      rc = btreeGetPage(pBt,maxRootPgno,&pMove,0);
      if (rc == SQLITE_OK) {
        rc = sqlite3PagerWrite(pMove->pDbPage);
      }
      freePage(pMove,&rc);
      releasePage(pMove);
      if (rc != SQLITE_OK) {
        return rc;
      }
      *piMoved = maxRootPgno;
    }

    // Set the new 'max-root-page' value in the database header. This
    //is the old value less one, less one more if that happens to
    //be a root-page number, less one again if that is the
    //PENDING_BYTE_PAGE.
    maxRootPgno--;
    while (maxRootPgno == (((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF) ||
        ptrmapPageno(pBt,maxRootPgno) == maxRootPgno) {
      maxRootPgno--;
    }
    //assert( maxRootPgno!=PENDING_BYTE_PAGE(pBt) );

    rc = sqlite3BtreeUpdateMeta(p,4,maxRootPgno);
  } else {
    freePage(pPage,&rc);
    releasePage(pPage);
  }
  return rc;
}

I32 sqlite3BtreeDropTable(CBtree *p, I32 iTable, I32 *piMoved)
{
  I64 rc;
  rc = btreeDropTable(p,iTable & 0xFFFFFFFF,piMoved);
  return rc;
}

//This function may only be called if the b-tree connection already
//has a read or write transaction open on the database.
//Read the meta-information out of a database file.  Meta[0]
//is the number of free pages currently in the database.  Meta[1]
//through meta[15] are available for use by higher layers.  Meta[0]
//is read-only, the others are read/write.
//The schema layer numbers meta values differently.  At the schema
//layer (and the SetCookie and ReadCookie opcodes) the number of
//free pages is not visible.  So Cookie[0] is the same as Meta[1].
//This routine treats Meta[BTREE_DATA_VERSION] as a special case.  Instead
//of reading the value out of the header, it instead loads the "DataVersion"
//from the pager.  The BTREE_DATA_VERSION value is not actually stored in the
//database file.  It is a number computed by the pager.  But its access
//pattern is the same as header meta values, and so it is convenient to
//read it from this routine.
U0 sqlite3BtreeGetMeta(CBtree *p, I32 idx, U32 *pMeta)
{
  CBtShared *pBt = p->pBt;

  //assert( p->inTrans>TRANS_NONE );
  //assert( SQLITE_OK==querySharedCacheTableLock(p, SCHEMA_ROOT, READ_LOCK) );
  //assert( pBt->pPage1 );
  //assert( idx>=0 && idx<=15 );

  if (idx == BTREE_DATA_VERSION) {
    *pMeta = (sqlite3PagerDataVersion(pBt->pPager) + p->iBDataVersion) & 0xFFFFFFFF;
  } else {
    *pMeta = sqlite3Get4byte(&pBt->pPage1->aData[36 + idx*4]);
  }

  // If auto-vacuum is disabled in this build and this is an auto-vacuum
  //database, mark the database as read-only.

}

//Write meta-information back into the database.  Meta[0] is
//read-only and may not be written.
I32 sqlite3BtreeUpdateMeta(CBtree *p, I32 idx, U32 iMeta)
{
  CBtShared *pBt = p->pBt;
  U8 *pP1;
  I64 rc;
  //assert( idx>=1 && idx<=15 );
  //assert( p->inTrans==TRANS_WRITE );
  //assert( pBt->pPage1!=0 );
  pP1 = pBt->pPage1->aData;
  rc = sqlite3PagerWrite(pBt->pPage1->pDbPage);
  if (rc == SQLITE_OK) {
    sqlite3Put4byte(&pP1[36 + idx*4],iMeta);
    if (idx == BTREE_INCR_VACUUM) {
      //assert( pBt->autoVacuum || iMeta==0 );
      //assert( iMeta==0 || iMeta==1 );
      pBt->incrVacuum = iMeta & 0xFF;
    }
  }
  return rc;
}

//The first argument, pCur, is a cursor opened on some b-tree. Count the
//number of entries in the b-tree and write the result to *pnEntry.
//SQLITE_OK is returned if the operation is successfully executed.
//Otherwise, if an error is encountered (i.e. an IO error or database
//corruption) an SQLite error code is returned.
I32 sqlite3BtreeCount(Csqlite3 *db, CBtCursor *pCur, I64 *pnEntry)
{
  I64 nEntry = 0;  //Value to return in *pnEntry
  I64 rc;  //Return code

  rc = moveToRoot(pCur);
  if (rc == SQLITE_EMPTY) {
    *pnEntry = 0;
    return SQLITE_OK;
  }

  // Unless an error occurs, the following loop runs one iteration for each
  //page in the B-Tree structure (not including overflow pages).
  while (rc == SQLITE_OK && !SqInterrupted(&db->u1.isInterrupted)) {
    I64 iIdx;  //Index of child node in parent
    CMemPage *pPage;  //Current page of the b-tree

    // If this is a leaf page or the tree is not an int-key tree, then
    //this page contains countable entries. Increment the entry counter
    //accordingly.
    pPage = pCur->pPage;
    if (pPage->leaf || !pPage->intKey) {
      nEntry += pPage->nCell;
    }

    // pPage is a leaf node. This loop navigates the cursor so that it
    //points to the first interior cell that it points to the parent of
    //the next page in the tree that has not yet been visited. The
    //pCur->aiIdx[pCur->iPage] value is set to the index of the parent cell
    //of the page, or to the number of cells in the page if the next page
    //to visit is the right-child of its parent.

    //If all pages in the tree have been visited, return SQLITE_OK to the
    //caller.
    if (pPage->leaf) {
      do {
        if (pCur->iPage == 0) {
          // All pages of the b-tree have been visited. Return successfully.
          *pnEntry = nEntry;
          return moveToRoot(pCur);
        }
        moveToParent(pCur);
      } while (pCur->ix >= pCur->pPage->nCell);

      pCur->ix++;
      pPage = pCur->pPage;
    }

    // Descend to the child node of the cell that the cursor currently
    //points at. This is the right-child if (iIdx==pPage->nCell).
    iIdx = pCur->ix;
    if (iIdx == (pPage->nCell | 0)) {
      rc = moveToChild(pCur,sqlite3Get4byte(&pPage->aData[pPage->hdrOffset + 8]));
    } else {
      rc = moveToChild(pCur,sqlite3Get4byte(pPage->aData + (pPage->maskPage & (((&pPage->aCellIdx[2*iIdx])[0] << 8) | (&pPage->aCellIdx[2*iIdx])[1]))));
    }
  }

  // An error has occurred. Return an error code.
  return rc;
}

//Return the pager associated with a BTree.  This routine is used for
//testing and debugging only.
CPager *sqlite3BtreePager(CBtree *p)
{
  return p->pBt->pPager;
}

//Record an OOM error during integrity_check if rc is SQLITE_NOMEM
//or SQLITE_IOERR_NOMEM.
U0 checkOom(CIntegrityCk *pCheck, I32 rc)
{
  if (rc == SQLITE_NOMEM || rc == SQLITE_IOERR_NOMEM) {
    pCheck->rc = SQLITE_NOMEM;
    pCheck->mxErr = 0;  //Causes integrity_check processing to stop
    if (pCheck->nErr == 0) {
      pCheck->nErr++;
    }
  }
}

//Invoke the progress handler, if appropriate.  Also check for an
//interrupt.
U0 checkProgress(CIntegrityCk *pCheck)
{
  Csqlite3 *db = pCheck->db;
  if (SqInterrupted(&db->u1.isInterrupted)) {
    pCheck->rc = SQLITE_INTERRUPT;
    pCheck->nErr++;
    pCheck->mxErr = 0;
  }

}

//Append a message to the error message string.
U0 checkAppendMsg(CIntegrityCk *pCheck, U8 *zFormat, ...)
{
  I64 *ap;
  checkProgress(pCheck);
  if (!pCheck->mxErr) {
    return;
  }
  pCheck->mxErr--;
  pCheck->nErr++;
  ap = argv;
  if (pCheck->errMsg.nChar) {
    sqlite3_str_append(&pCheck->errMsg,"\n",1);
  }
  if (pCheck->zPfx) {
    sqlite3_str_appendf(&pCheck->errMsg,pCheck->zPfx,pCheck->v0,pCheck->v1,pCheck->v2);
  }
  sqlite3_str_vappendf(&pCheck->errMsg,zFormat,ap);
  if (pCheck->errMsg.accError == SQLITE_NOMEM) {
    checkOom(pCheck,SQLITE_NOMEM);
  }
  no_warn argc;
}

//Return non-zero if the bit in the IntegrityCk.aPgRef[] array that
//corresponds to page iPg is already set.
I32 getPageReferenced(CIntegrityCk *pCheck, U32 iPg)
{
  //assert( pCheck->aPgRef!=0 );
  //assert( iPg<=pCheck->nCkPage && sizeof(pCheck->aPgRef[0])==1 );
  return pCheck->aPgRef[iPg/8] & (1 << (iPg & 0x07));
}

//Set the bit in the IntegrityCk.aPgRef[] array that corresponds to page iPg.
U0 setPageReferenced(CIntegrityCk *pCheck, U32 iPg)
{
  //assert( pCheck->aPgRef!=0 );
  //assert( iPg<=pCheck->nCkPage && sizeof(pCheck->aPgRef[0])==1 );
  pCheck->aPgRef[iPg/8] |= 1 << (iPg & 0x07);
}

//Add 1 to the reference count for page iPage.  If this is the second
//reference to the page, add an error message to pCheck->zErrMsg.
//Return 1 if there are 2 or more references to the page and 0 if
//if this is the first reference to the page.
//Also check that the page number is in bounds.
I32 checkRef(CIntegrityCk *pCheck, U32 iPage)
{
  if (iPage > pCheck->nCkPage || iPage == 0) {
    checkAppendMsg(pCheck,"invalid page number %u",iPage);
    return 1;
  }
  if (getPageReferenced(pCheck,iPage)) {
    checkAppendMsg(pCheck,"2nd reference to page %u",iPage);
    return 1;
  }
  setPageReferenced(pCheck,iPage);
  return 0;
}

//Check that the entry in the pointer-map for page iChild maps to
//page iParent, pointer type ptrType. If not, append an error message
//to pCheck.
U0 checkPtrmap(CIntegrityCk *pCheck, U32 iChild, U8 eType, U32 iParent)
{
  I64 rc;
  U8 ePtrmapType;
  U32 iPtrmapParent;

  rc = ptrmapGet(pCheck->pBt,iChild,&ePtrmapType,&iPtrmapParent);
  if (rc != SQLITE_OK) {
    checkOom(pCheck,rc);
    checkAppendMsg(pCheck,"Failed to read ptrmap key=%u",iChild);
    return;
  }

  if (ePtrmapType != eType || iPtrmapParent != iParent) {
    checkAppendMsg(pCheck,"Bad ptr map entry key=%u expected=(%u,%u) got=(%u,%u)",iChild,eType,
        iParent,ePtrmapType,iPtrmapParent);
  }
}

//Check the integrity of the freelist or of an overflow page list.
//Verify that the number of pages on the list is N.
U0 checkList(CIntegrityCk *pCheck, I32 isFreeList, U32 iPage, U32 noreg N)
{
  U8 *sq_t1;
  I64 i;
  I64 expected = N;
  I64 nErrAtStart = pCheck->nErr;
  while (iPage != 0 && pCheck->mxErr) {
    I64 rc;
    CPgHdr *pOvflPage;
    U8 *pOvflData;
    if (checkRef(pCheck,iPage)) {
      break;
    }
    N--;
    if (rc = sqlite3PagerGet(pCheck->pPager,iPage,&pOvflPage,0)) {
      checkOom(pCheck,rc);
      checkAppendMsg(pCheck,"failed to get page %u",iPage);
      break;
    }
    pOvflData = sqlite3PagerGetData(pOvflPage);
    if (isFreeList) {
      I64 n = sqlite3Get4byte(&pOvflData[4]);
      if (pCheck->pBt->autoVacuum) {
        checkPtrmap(pCheck,iPage,PTRMAP_FREEPAGE,0);
      }
      if (n > ((pCheck->pBt->usableSize/4 - 2) & 0xFFFFFFFF)) {
        checkAppendMsg(pCheck,"freelist leaf count too big on page %u",iPage);
        N--;
      } else {
        for (i = 0; i < SqI32(n); i++) {
          I64 iFreePage = sqlite3Get4byte(&pOvflData[8 + i*4]);
          if (pCheck->pBt->autoVacuum) {
            checkPtrmap(pCheck,iFreePage,PTRMAP_FREEPAGE,0);
          }
          checkRef(pCheck,iFreePage);
        }
        N -= n;
      }
      // If this database supports auto-vacuum and iPage is not the last
      //page in this overflow list, check that the pointer-map entry for
      //the following page matches iPage.
    } else if (pCheck->pBt->autoVacuum && N > 0) {
      i = SqI32(sqlite3Get4byte(pOvflData));
      checkPtrmap(pCheck,i & 0xFFFFFFFF,PTRMAP_OVERFLOW2,iPage);
    }
    iPage = sqlite3Get4byte(pOvflData);
    sqlite3PagerUnref(pOvflPage);
  }
  if (N && nErrAtStart == pCheck->nErr) {
    if (isFreeList) {
      sq_t1 = "size";
    } else {
      sq_t1 = "overflow list length";
    }
    checkAppendMsg(pCheck,"%s is %u but should be %u",sq_t1,(expected - N) & 0xFFFFFFFF,expected);
  }
}

//An implementation of a min-heap.
//aHeap[0] is the number of elements on the heap.  aHeap[1] is the
//root element.  The daughter nodes of aHeap[N] are aHeap[N*2]
//and aHeap[N*2+1].
//The heap property is this:  Every node is less than or equal to both
//of its daughter nodes.  A consequence of the heap property is that the
//root node aHeap[1] is always the minimum value currently in the heap.
//The btreeHeapInsert() routine inserts an unsigned 32-bit number onto
//the heap, preserving the heap property.  The btreeHeapPull() routine
//removes the root element from the heap (the minimum value in the heap)
//and then moves other nodes around as necessary to preserve the heap
//property.
//This heap is used for cell overlap and coverage testing.  Each u32
//entry represents the span of a cell or freeblock on a btree page.
//The upper 16 bits are the index of the first byte of a range and the
//lower 16 bits are the index of the last byte of that range.
U0 btreeHeapInsert(U32 *aHeap, U32 x)
{
  I64 j;
  I64 i;
  //assert( aHeap!=0 );
  i = ++aHeap[0] & 0xFFFFFFFF;
  aHeap[i] = x;
  while ((j = i/2) > 0 && aHeap[j] > aHeap[i]) {
    x = aHeap[j];
    aHeap[j] = aHeap[i];
    aHeap[i] = x;
    i = j;
  }
}

I32 btreeHeapPull(U32 *aHeap, U32 *pOut)
{
  U32 noreg j;
  I64 i;
  I64 x;
  if ((x = aHeap[0]) == 0) {
    return 0;
  }
  *pOut = aHeap[1];
  aHeap[1] = aHeap[x];
  aHeap[x] = 0xffffffff;
  aHeap[0]--;
  i = 1;
  while (((j = (i*2) & 0xFFFFFFFF) & 0xFFFFFFFF) <= aHeap[0]) {
    if (aHeap[j] > aHeap[(j + 1) & 0xFFFFFFFF]) {
      j++;
    }
    if (aHeap[i] < aHeap[j]) {
      break;
    }
    x = aHeap[i];
    aHeap[i] = aHeap[j];
    aHeap[j] = x;
    i = j;
  }
  return 1;
}

//Do various sanity checks on a single page of a tree.  Return
//the tree depth.  Root pages return 0.  Parents of root pages
//return 1, and so forth.
//These checks are done:
//     1.  Make sure that cells and freeblocks do not overlap
//         but combine to completely cover the page.
//     2.  Make sure integer cell keys are in order.
//     3.  Check the integrity of overflow pages.
//     4.  Recursively call checkTreePage on all children.
//     5.  Verify that the depth of all children is the same.
I32 checkTreePage(CIntegrityCk *pCheck, U32 iPage, I64 *piMinKey, I64 maxKey)
{
  I64 sq_t1;
  CMemPage *pPage = 0;  //The page being analyzed
  I64 i;  //Loop counter
  I64 rc;  //Result code from subroutine call
  I64 depth = -1;
  I64 d2;  //Depth of a subtree
  I64 pgno;  //Page number
  I64 nFrag;  //Number of fragmented bytes on the page
  I64 hdr;  //Offset to the page header
  I64 cellStart;  //Offset to the start of the cell pointer array
  I64 nCell;  //Number of cells
  I64 doCoverageCheck = 1;  //True if cell coverage checking should be done
  I64 keyCanBeEqual = 1;
  // True if IPK can be equal to maxKey
  //False if IPK must be strictly less than maxKey
  U8 *data;  //Page content
  U8 *pCell;  //Cell content
  U8 *pCellIdx;  //Next element of the cell pointer array
  CBtShared *pBt;  //The BtShared object that owns pPage
  I64 pc;  //Address of a cell
  I64 usableSize;  //Usable size of the page
  I64 contentOffset;  //Offset to the start of the cell content area
  U32 *heap = 0;  //Min-heap used for checking cell coverage
  U32 x;
  I64 prev = 0;  //Next and previous entry on the min-heap
  U8 *saved_zPfx = pCheck->zPfx;
  I64 saved_v1 = SqI32(pCheck->v1);
  I64 saved_v2 = pCheck->v2;
  I64 savedIsInit = 0;

  // Check that the page exists
  checkProgress(pCheck);
  if (pCheck->mxErr == 0) {
    return 0;
  }
  pBt = pCheck->pBt;
  usableSize = pBt->usableSize;
  if (iPage == 0) {
    return 0;
  }
  if (checkRef(pCheck,iPage)) {
    return 0;
  }
  pCheck->zPfx = "Tree %u page %u: ";
  pCheck->v1 = iPage;
  pCheck->nAbove++;
  if ((rc = btreeGetPage(pBt,iPage,&pPage,0)) != 0) {
    checkOom(pCheck,rc);
    checkAppendMsg(pCheck,"unable to get the page. error code=%d",rc);
    goto end_of_check;
  }
  if (pCheck->nAbove > BTCURSOR_MAX_DEPTH) {
    checkAppendMsg(pCheck,"btree depth exceeds %d",BTCURSOR_MAX_DEPTH);
    goto end_of_check;
  }

  // Clear MemPage.isInit to make sure the corruption detection code in
  //btreeInitPage() is executed.
  savedIsInit = pPage->isInit;
  pPage->isInit = 0;
  if ((rc = btreeInitPage(pPage)) != 0) {
    //assert( rc==SQLITE_CORRUPT );  //The only possible error from InitPage
    checkAppendMsg(pCheck,"btreeInitPage() returns error code %d",rc);
    goto end_of_check;
  }
  if ((rc = btreeComputeFreeSpace(pPage)) != 0) {
    //assert( rc==SQLITE_CORRUPT );
    checkAppendMsg(pCheck,"free space corruption",rc);
    goto end_of_check;
  }
  data = pPage->aData;
  hdr = pPage->hdrOffset;

  // Set up for cell analysis
  pCheck->zPfx = "Tree %u page %u cell %u: ";
  contentOffset = (((((&data[hdr + 5])[0] << 8) | (&data[hdr + 5])[1]) - 1) & 65535) + 1;
  //assert( contentOffset<=usableSize );  //Enforced by btreeInitPage()

  // EVIDENCE-OF: R-37002-32774 The two-byte integer at offset 3 gives the
  //number of cells on the page.
  nCell = ((&data[hdr + 3])[0] << 8) | (&data[hdr + 3])[1];
  //assert( pPage->nCell==nCell );
  if (pPage->leaf || pPage->intKey == 0) {
    pCheck->nRow += nCell;
  }

  // EVIDENCE-OF: R-23882-45353 The cell pointer array of a b-tree page
  //immediately follows the b-tree page header.
  cellStart = hdr + 12 - 4*pPage->leaf;
  //assert( pPage->aCellIdx==&data[cellStart] );
  pCellIdx = &data[cellStart + 2*(nCell - 1)];

  if (!pPage->leaf) {
    // Analyze the right-child page of internal pages
    pgno = SqI32(sqlite3Get4byte(&data[hdr + 8]));
    if (pBt->autoVacuum) {
      pCheck->zPfx = "Tree %u page %u right child: ";
      checkPtrmap(pCheck,pgno & 0xFFFFFFFF,PTRMAP_BTREE,iPage);
    }
    depth = checkTreePage(pCheck,pgno & 0xFFFFFFFF,&maxKey,maxKey);
    keyCanBeEqual = 0;
  } else {
    // For leaf pages, the coverage check will occur in the same loop
    //as the other cell checks, so initialize the heap.
    heap = pCheck->heap;
    heap[0] = 0;
  }

  // EVIDENCE-OF: R-02776-14802 The cell pointer array consists of K 2-byte
  //integer offsets to the cell contents.
  for (i = nCell - 1; i >= 0 && pCheck->mxErr; i--) {
    CCellInfo info;

    // Check cell size
    pCheck->v2 = i;
    //assert( pCellIdx==&data[cellStart + i*2] );
    pc = (pCellIdx[0] << 8) | pCellIdx[1];
    pCellIdx -= 2;
    if (pc < contentOffset || pc > ((usableSize - 4) & 0xFFFFFFFF)) {
      checkAppendMsg(pCheck,"Offset %u out of range %u..%u",pc,contentOffset,
          (usableSize - 4) & 0xFFFFFFFF);
      doCoverageCheck = 0;
      continue;
    }
    pCell = &data[pc];
    pPage->xParseCell(pPage,pCell,&info);
    if (((pc + info.nSize) & 0xFFFFFFFF) > usableSize) {
      checkAppendMsg(pCheck,"Extends off end of page");
      doCoverageCheck = 0;
      continue;
    }
    if (info.nPayload && info.pPayload[0] < 2) {
      checkAppendMsg(pCheck,"Bad cell header size");
      doCoverageCheck = 0;
      continue;
    }

    // Check for integer primary key out of range
    if (pPage->intKey) {
      if (keyCanBeEqual) {
        sq_t1 = info.nKey > maxKey;
      } else {
        sq_t1 = info.nKey >= maxKey;
      }
      if (sq_t1) {
        checkAppendMsg(pCheck,"Rowid %lld out of order",info.nKey);
      }
      maxKey = info.nKey;
      keyCanBeEqual = 0;  //Only the first key on the page may ==maxKey
    }

    // Check the content overflow list
    if (info.nPayload > info.nLocal) {
      I64 nPage;  //Number of pages on the overflow chain
      I64 pgnoOvfl;  //First page of the overflow chain
      //assert( pc + info.nSize - 4 <= usableSize );
      nPage = ((((((info.nPayload - info.nLocal) & 0xFFFFFFFF) + usableSize) & 0xFFFFFFFF) - 5) & 0xFFFFFFFF)/((usableSize - 4) & 0xFFFFFFFF);
      pgnoOvfl = sqlite3Get4byte(&pCell[info.nSize - 4]);
      if (pBt->autoVacuum) {
        checkPtrmap(pCheck,pgnoOvfl,PTRMAP_OVERFLOW1,iPage);
      }
      checkList(pCheck,0,pgnoOvfl,nPage);
    }

    if (!pPage->leaf) {
      // Check sanity of left child page for internal pages
      pgno = SqI32(sqlite3Get4byte(pCell));
      if (pBt->autoVacuum) {
        checkPtrmap(pCheck,pgno & 0xFFFFFFFF,PTRMAP_BTREE,iPage);
      }
      d2 = checkTreePage(pCheck,pgno & 0xFFFFFFFF,&maxKey,maxKey);
      keyCanBeEqual = 0;
      if (d2 != depth) {
        checkAppendMsg(pCheck,"Child page depth differs");
        depth = d2;
      }
    } else {
      // Populate the coverage-checking heap for leaf pages
      //assert( heap!=0 && heap[0] < pCheck->mxHeap );
      btreeHeapInsert(heap,((pc << 16) & 0xFFFFFFFF) | ((((pc + info.nSize) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF));
    }
  }
  *piMinKey = maxKey;

  // Check for complete coverage of the page
  pCheck->zPfx = 0;
  if (doCoverageCheck && pCheck->mxErr > 0) {
    // For leaf pages, the min-heap has already been initialized and the
    //cells have already been inserted.  But for internal pages, that has
    //not yet been done, so do it now
    if (!pPage->leaf) {
      heap = pCheck->heap;
      heap[0] = 0;
      for (i = nCell - 1; i >= 0; i--) {
        I64 size;
        pc = ((&data[cellStart + i*2])[0] << 8) | (&data[cellStart + i*2])[1];
        size = pPage->xCellSize(pPage,&data[pc]);
        //assert( heap!=0 && heap[0] < pCheck->mxHeap );
        btreeHeapInsert(heap,((pc << 16) & 0xFFFFFFFF) | ((((pc + size) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF));
      }
    }
    //assert( heap!=0 );
    // Add the freeblocks to the min-heap

    //EVIDENCE-OF: R-20690-50594 The second field of the b-tree page header
    //is the offset of the first freeblock, or zero if there are no
    //freeblocks on the page.
    i = ((&data[hdr + 1])[0] << 8) | (&data[hdr + 1])[1];
    while (i > 0) {
      I64 j;
      //assert( (u32)i<=usableSize-4 );  //Enforced by btreeComputeFreeSpace()
      size = ((&data[i + 2])[0] << 8) | (&data[i + 2])[1];
      //assert( (u32)(i+size)<=usableSize );  //due to btreeComputeFreeSpace()
      //assert( heap!=0 && heap[0] < pCheck->mxHeap );
      btreeHeapInsert(heap,(((i & 0xFFFFFFFF) << 16) & 0xFFFFFFFF) | ((i + size - 1) & 0xFFFFFFFF));
      // EVIDENCE-OF: R-58208-19414 The first 2 bytes of a freeblock are a
      //big-endian integer which is the offset in the b-tree page of the next
      //freeblock in the chain, or zero if the freeblock is the last on the
      //chain.
      j = ((&data[i])[0] << 8) | (&data[i])[1];
      // EVIDENCE-OF: R-06866-39125 Freeblocks are always connected in order of
      //increasing offset.
      //assert( j==0 || j>i+size );  //Enforced by btreeComputeFreeSpace()
      //assert( (u32)j<=usableSize-4 );  //Enforced by btreeComputeFreeSpace()
      i = j;
    }
    // Analyze the min-heap looking for overlap between cells and/or
    //freeblocks, and counting the number of untracked bytes in nFrag.

    //Each min-heap entry is of the form:    (start_address<<16)|end_address.
    //There is an implied first entry the covers the page header, the cell
    //pointer index, and the gap between the cell pointer index and the start
    //of cell content.

    //The loop below pulls entries from the min-heap in order and compares
    //the start_address against the previous end_address.  If there is an
    //overlap, that means bytes are used multiple times.  If there is a gap,
    //that gap is added to the fragmentation count.
    nFrag = 0;
    prev = (contentOffset - 1) & 0xFFFFFFFF;  //Implied first min-heap entry
    while (btreeHeapPull(heap,&x)) {
      if ((prev & 0xffff) >= (x >> 16)) {
        checkAppendMsg(pCheck,"Multiple uses for byte %u of page %u",x >> 16,iPage);
        break;
      } else {
        nFrag = SqI32(((nFrag & 0xFFFFFFFF) + (((((x >> 16) - (prev & 0xffff)) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF)) & 0xFFFFFFFF);
        prev = x;
      }
    }
    nFrag = SqI32(((nFrag & 0xFFFFFFFF) + ((((usableSize - (prev & 0xffff)) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF)) & 0xFFFFFFFF);
    // EVIDENCE-OF: R-43263-13491 The total number of bytes in all fragments
    //is stored in the fifth field of the b-tree page header.
    //EVIDENCE-OF: R-07161-27322 The one-byte integer at offset 7 gives the
    //number of fragmented free bytes within the cell content area.
    if (heap[0] == 0 && nFrag != (data[hdr + 7] | 0)) {
      checkAppendMsg(pCheck,"Fragmentation of %u bytes reported as %u on page %u",nFrag,
          data[hdr + 7],iPage);
    }
  }

end_of_check:
  if (!doCoverageCheck) {
    pPage->isInit = savedIsInit;
  }
  releasePage(pPage);
  pCheck->zPfx = saved_zPfx;
  pCheck->v1 = saved_v1;
  pCheck->v2 = saved_v2;
  pCheck->nAbove--;
  return depth + 1;
}

//This routine does a complete check of the given BTree file.  aRoot[] is
//an array of pages numbers were each page number is the root page of
//a table.  nRoot is the number of entries in aRoot.
//A read-only or read-write transaction must be opened before calling
//this function.
//Write the number of error seen in *pnErr.  Except for some memory
//allocation errors,  an error message held in memory obtained from
//malloc is returned if *pnErr is non-zero.  If *pnErr==0 then NULL is
//returned.  If a memory allocation error occurs, NULL is returned.
//If the first entry in aRoot[] is 0, that indicates that the list of
//root pages is incomplete.  This is a "partial integrity-check".  This
//happens when performing an integrity check on a single table.  The
//zero is skipped, of course.  But in addition, the freelist checks
//and the checks to make sure every page is referenced are also skipped,
//since obviously it is not possible to know which pages are covered by
//the unverified btrees.  Except, if aRoot[1] is 1, then the freelist
//checks are still performed.
I32 sqlite3BtreeIntegrityCheck(Csqlite3 *db, CBtree *p, U32 *aRoot, CMem *aCnt, I32 nRoot,
    I32 mxErr, I32 *pnErr, U8 **pzOut)
{
  U32 noreg i;
  CIntegrityCk sCheck;
  CBtShared *pBt = p->pBt;
  U64 savedDbFlags = pBt->db->flags;
  U8 zErr[100];
  I64 bPartial = 0;  //True if not checking all btrees
  I64 bCkFreelist = 1;  //True to scan the freelist

  //assert( nRoot>0 );
  //assert( aCnt!=0 );

  // aRoot[0]==0 means this is a partial check
  if (aRoot[0] == 0) {
    //assert( nRoot>1 );
    bPartial = 1;
    if (aRoot[1] != 1) {
      bCkFreelist = 0;
    }
  }

  //assert( p->inTrans>TRANS_NONE && pBt->inTransaction>TRANS_NONE );
  //assert( nRef>=0 );
  MemSet(&sCheck,0,sizeof(CIntegrityCk));
  sCheck.db = db;
  sCheck.pBt = pBt;
  sCheck.pPager = pBt->pPager;
  sCheck.nCkPage = btreePagecount(sCheck.pBt);
  sCheck.mxErr = mxErr;
  sqlite3StrAccumInit(&sCheck.errMsg,0,zErr,100,SQLITE_MAX_LENGTH);
  sCheck.errMsg.printfFlags = SQLITE_PRINTF_INTERNAL;
  if (sCheck.nCkPage == 0) {
    goto integrity_ck_cleanup;
  }

  sCheck.aPgRef = sqlite3MallocZero((sCheck.nCkPage/8 + 1) & 0xFFFFFFFF);
  if (!sCheck.aPgRef) {
    checkOom(&sCheck,SQLITE_NOMEM);
    goto integrity_ck_cleanup;
  }
  sCheck.heap = sqlite3Malloc((pBt->pageSize*2) & 0xFFFFFFFF)(U32 *);

  if (sCheck.heap == 0) {
    checkOom(&sCheck,SQLITE_NOMEM);
    goto integrity_ck_cleanup;
  }

  i = ((sqlite3PendingByte & 0xFFFFFFFF)/pBt->pageSize + 1) & 0xFFFFFFFF;
  if (i <= sCheck.nCkPage) {
    setPageReferenced(&sCheck,i);
  }

  // Check the integrity of the freelist
  if (bCkFreelist) {
    sCheck.zPfx = "Freelist: ";
    checkList(&sCheck,1,sqlite3Get4byte(&pBt->pPage1->aData[32]),
        sqlite3Get4byte(&pBt->pPage1->aData[36]));
    sCheck.zPfx = 0;
  }

  // Check all the tables.
  if (!bPartial) {
    if (pBt->autoVacuum) {
      I64 mx = 0;
      I64 mxInHdr;
      for (i = 0; SqI32(i) < nRoot; i++) {
        if (mx < aRoot[i]) {
          mx = aRoot[i];
        }
      }
      mxInHdr = sqlite3Get4byte(&pBt->pPage1->aData[52]);
      if (mx != mxInHdr) {
        checkAppendMsg(&sCheck,"max rootpage (%u) disagrees with header (%u)",mx,mxInHdr);
      }
    } else if (sqlite3Get4byte(&pBt->pPage1->aData[64]) != 0) {
      checkAppendMsg(&sCheck,"incremental_vacuum enabled with a max rootpage of zero");
    }
  }
  pBt->db->flags &= 0xFFFFFFFFFFDFFFFF;
  for (i = 0; SqI32(i) < nRoot && sCheck.mxErr; i++) {
    sCheck.nRow = 0;
    if (aRoot[i]) {
      I64 notUsed;
      if (pBt->autoVacuum && aRoot[i] > 1 && !bPartial) {
        checkPtrmap(&sCheck,aRoot[i],PTRMAP_ROOTPAGE,0);
      }
      sCheck.v0 = aRoot[i];
      //assert( sCheck.nAbove==0 );
      checkTreePage(&sCheck,aRoot[i],&notUsed,LARGEST_INT64);
      //assert( sCheck.nAbove==0 );
    }
    sqlite3MemSetArrayInt64(aCnt,SqI32(i),sCheck.nRow);
  }
  pBt->db->flags = savedDbFlags;

  // Make sure every page in the file is referenced
  if (!bPartial) {
    for (i = 1; i <= sCheck.nCkPage && sCheck.mxErr; i++) {
      // If the database supports auto-vacuum, make sure no tables contain
      //references to pointer-map pages.
      if (getPageReferenced(&sCheck,i) == 0 && (ptrmapPageno(pBt,i) != i || !pBt->autoVacuum)) {
        checkAppendMsg(&sCheck,"Page %u: never used",i);
      }
      if (getPageReferenced(&sCheck,i) != 0 && (ptrmapPageno(pBt,i) == i && pBt->autoVacuum)) {
        checkAppendMsg(&sCheck,"Page %u: pointer map referenced",i);
      }
    }
  }

  // Clean  up and report errors.
integrity_ck_cleanup:
  sqlite3_free(sCheck.heap);
  sqlite3_free(sCheck.aPgRef);
  *pnErr = sCheck.nErr;
  if (sCheck.nErr == 0) {
    sqlite3_str_reset(&sCheck.errMsg);
    *pzOut = 0;
  } else {
    *pzOut = sqlite3StrAccumFinish(&sCheck.errMsg);
  }
  // Make sure this analysis did not leave any unref() pages.
  //assert( nRef==sqlite3PagerRefcount(pBt->pPager) );
  return sCheck.rc;
}

//Return the full pathname of the underlying database file.  Return
//an empty string if the database is in-memory or a TEMP database.
//The pager filename is invariant as long as the pager is
//open so it is safe to access without the BtShared mutex.
U8 *sqlite3BtreeGetFilename(CBtree *p)
{
  //assert( p->pBt->pPager!=0 );
  return sqlite3PagerFilename(p->pBt->pPager,1);
}

//Return the pathname of the journal file for this database. The return
//value of this routine is the same regardless of whether the journal file
//has been created or not.
//The pager journal filename is invariant as long as the pager is
//open so it is safe to access without the BtShared mutex.
U8 *sqlite3BtreeGetJournalname(CBtree *p)
{
  //assert( p->pBt->pPager!=0 );
  return sqlite3PagerJournalname(p->pBt->pPager);
}

//Return one of SQLITE_TXN_NONE, SQLITE_TXN_READ, or SQLITE_TXN_WRITE
//to describe the current transaction state of Btree p.
I32 sqlite3BtreeTxnState(CBtree *p)
{
  //assert( p==0 || sqlite3_mutex_held(p->db->mutex) );
  if (p) {
    return p->inTrans;
  }
  return 0;
}

//Return true if there is currently a backup running on Btree p.
I32 sqlite3BtreeIsInBackup(CBtree *p)
{
  //assert( p );
  //assert( sqlite3_mutex_held(p->db->mutex) );
  return p->nBackup != 0;
}

//This function returns a pointer to a blob of memory associated with
//a single shared-btree. The memory is used by client code for its own
//purposes (for example, to store a high-level schema associated with
//the shared-btree). The btree layer manages reference counting issues.
//The first time this is called on a shared-btree, nBytes bytes of memory
//are allocated, zeroed, and returned to the caller. For each subsequent
//call the nBytes parameter is ignored and a pointer to the same blob
//of memory returned.
//If the nBytes parameter is 0 and the blob of memory has not yet been
//allocated, a null pointer is returned. If the blob has already been
//allocated, it is returned as normal.
//Just before the shared-btree is closed, the function passed as the
//xFree argument when the memory allocation was made is invoked on the
//blob of allocated memory. The xFree function should not call sqlite3_free()
//on the memory, the btree layer does that.
U8 *sqlite3BtreeSchema(CBtree *p, I32 nBytes, U0 (*xFree)(U8 *p0))
{
  CBtShared *pBt = p->pBt;
  //assert( nBytes==0 || nBytes==sizeof(Schema) );
  if (!pBt->pSchema && nBytes) {
    pBt->pSchema = sqlite3DbMallocZero(0,nBytes);
    pBt->xFreeSchema = xFree;
  }
  return pBt->pSchema;
}

//Return SQLITE_LOCKED_SHAREDCACHE if another user of the same shared
//btree as the argument handle holds an exclusive lock on the
//sqlite_schema table. Otherwise SQLITE_OK.
I32 sqlite3BtreeSchemaLocked(CBtree *p)
{
  I64 rc;  //only used in DEBUG builds
  //assert( sqlite3_mutex_held(p->db->mutex) );
  rc = 0;
  //assert( rc==SQLITE_OK || rc==SQLITE_LOCKED_SHAREDCACHE );
  no_warn p;
  return rc;
}

//Set both the "read version" (single byte at byte offset 18) and
//"write version" (single byte at byte offset 19) fields in the database
//header to iVersion.
I32 sqlite3BtreeSetVersion(CBtree *pBtree, I32 iVersion)
{
  CBtShared *pBt = pBtree->pBt;
  I64 rc;  //Return code

  //assert( iVersion==1 || iVersion==2 );

  // If setting the version fields to 1, do not automatically open the
  //WAL connection, even if the version fields are currently set to 2.
  pBt->btsFlags &= -33;
  if (iVersion == 1) {
    pBt->btsFlags |= BTS_NO_WAL;
  }

  rc = sqlite3BtreeBeginTrans(pBtree,0,0);
  if (rc == SQLITE_OK) {
    U8 *aData = pBt->pPage1->aData;
    if (aData[18] != (iVersion & 0xFF) || aData[19] != (iVersion & 0xFF)) {
      rc = sqlite3BtreeBeginTrans(pBtree,2,0);
      if (rc == SQLITE_OK) {
        rc = sqlite3PagerWrite(pBt->pPage1->pDbPage);
        if (rc == SQLITE_OK) {
          aData[18] = iVersion & 0xFF;
          aData[19] = iVersion & 0xFF;
        }
      }
    }
  }

  pBt->btsFlags &= -33;
  return rc;
}

//Return true if the cursor has a hint specified.  This routine is
//only used from within assert() statements
I32 sqlite3BtreeCursorHasHint(CBtCursor *pCsr, U32 mask)
{
  return (pCsr->hints & mask) != 0;
}

//Return true if the given Btree is read-only.
I32 sqlite3BtreeIsReadonly(CBtree *p)
{
  return (p->pBt->btsFlags & BTS_READ_ONLY) != 0;
}

//Return the size of the header added to each page by this module.
I32 sqlite3HeaderSizeBtree()
{
  return SqI32((sizeof(CMemPage) + 7) & 0xFFFFFFFFFFFFFFF8);
}

//If no transaction is active and the database is not a temp-db, clear
//the in-memory pager cache.
U0 sqlite3BtreeClearCache(CBtree *p)
{
  CBtShared *pBt = p->pBt;
  if (pBt->inTransaction == TRANS_NONE) {
    sqlite3PagerClearCache(pBt->pPager);
  }
}
;;
