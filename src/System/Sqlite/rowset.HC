//rowset.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Allocate a RowSet object.  Return NULL if a memory allocation
//error occurs.
CRowSet *sqlite3RowSetInit(Csqlite3 *db)
{
  CRowSet *p = sqlite3DbMallocRawNN(db,sizeof(CRowSet));
  if (p) {
    I64 N = sqlite3DbMallocSize(db,p);
    p->pChunk = 0;
    p->db = db;
    p->pEntry = 0;
    p->pLast = 0;
    p->pForest = 0;
    p->pFresh = (((sizeof(CRowSet) + 7) & 0xFFFFFFFFFFFFFFF8) + p(U8 *))(CRowSetEntry *);
    p->nFresh = ((N - ((sizeof(CRowSet) + 7) & 0xFFFFFFFFFFFFFFF8))/sizeof(CRowSetEntry)) & 0xFFFF;
    p->rsFlags = ROWSET_SORTED;
    p->iBatch = 0;
  }
  return p;
}

//Deallocate all chunks from a RowSet.  This frees all memory that
//the RowSet has allocated over its lifetime.  This routine is
//the destructor for the RowSet.
U0 sqlite3RowSetClear(U8 *pArg)
{
  CRowSet *p = pArg(CRowSet *);
  CRowSetChunk *pChunk;
  CRowSetChunk *pNextChunk;
  for (pChunk = p->pChunk; pChunk; pChunk = pNextChunk) {
    pNextChunk = pChunk->pNextChunk;
    sqlite3DbFree(p->db,pChunk);
  }
  p->pChunk = 0;
  p->nFresh = 0;
  p->pEntry = 0;
  p->pLast = 0;
  p->pForest = 0;
  p->rsFlags = ROWSET_SORTED;
}

//Deallocate all chunks from a RowSet.  This frees all memory that
//the RowSet has allocated over its lifetime.  This routine is
//the destructor for the RowSet.
U0 sqlite3RowSetDelete(U8 *pArg)
{
  sqlite3RowSetClear(pArg);
  sqlite3DbFree(pArg(CRowSet *)->db,pArg);
}

//Allocate a new RowSetEntry object that is associated with the
//given RowSet.  Return a pointer to the new and completely uninitialized
//object.
//In an OOM situation, the RowSet.db->mallocFailed flag is set and this
//routine returns NULL.
CRowSetEntry *rowSetEntryAlloc(CRowSet *p)
{
  //assert( p!=0 );
  if (p->nFresh == 0) {
    //OPTIMIZATION-IF-FALSE
    // We could allocate a fresh RowSetEntry each time one is needed, but it
    //is more efficient to pull a preallocated entry from the pool
    CRowSetChunk *pNew;
    pNew = sqlite3DbMallocRawNN(p->db,sizeof(CRowSetChunk));
    if (pNew == 0) {
      return 0;
    }
    pNew->pNextChunk = p->pChunk;
    p->pChunk = pNew;
    p->pFresh = pNew->aEntry;
    p->nFresh = SqU64(1024 - 8)/sizeof(CRowSetEntry);
  }
  p->nFresh--;
  return p->pFresh++;
}

//Insert a new value into a RowSet.
//The mallocFailed flag of the database connection is set if a
//memory allocation fails.
U0 sqlite3RowSetInsert(CRowSet *p, I64 rowid)
{
  CRowSetEntry *pEntry;  //The new entry
  CRowSetEntry *pLast;  //The last prior entry

  // This routine is never called after sqlite3RowSetNext()
  //assert( p!=0 && (p->rsFlags & ROWSET_NEXT)==0 );

  pEntry = rowSetEntryAlloc(p);
  if (pEntry == 0) {
    return;
  }
  pEntry->v = rowid;
  pEntry->pRight = 0;
  pLast = p->pLast;
  if (pLast) {
    if (rowid <= pLast->v) {
      //OPTIMIZATION-IF-FALSE
      // Avoid unnecessary sorts by preserving the ROWSET_SORTED flags
      //where possible
      p->rsFlags &= -2;
    }
    pLast->pRight = pEntry;
  } else {
    p->pEntry = pEntry;
  }
  p->pLast = pEntry;
}

//Merge two lists of RowSetEntry objects.  Remove duplicates.
//The input lists are connected via pRight pointers and are
//assumed to each already be in sorted order.
CRowSetEntry *rowSetEntryMerge(CRowSetEntry *pA, CRowSetEntry *pB)
{
  CRowSetEntry head;
  CRowSetEntry *pTail;

  pTail = &head;
  //assert( pA!=0 && pB!=0 );
  for (; TRUE; ) {
    //assert( pA->pRight==0 || pA->v<=pA->pRight->v );
    //assert( pB->pRight==0 || pB->v<=pB->pRight->v );
    if (pA->v <= pB->v) {
      if (pA->v < pB->v) {
        pTail = pTail->pRight = pA;
      }
      pA = pA->pRight;
      if (pA == 0) {
        pTail->pRight = pB;
        break;
      }
    } else {
      pTail = pTail->pRight = pB;
      pB = pB->pRight;
      if (pB == 0) {
        pTail->pRight = pA;
        break;
      }
    }
  }
  return head.pRight;
}

//Sort all elements on the list of RowSetEntry objects into order of
//increasing v.
CRowSetEntry *rowSetEntrySort(CRowSetEntry *pIn)
{
  U32 noreg i;
  CRowSetEntry *pNext;
  CRowSetEntry *aBucket[40];

  MemSet(aBucket,0,40*sizeof(U8 *));
  while (pIn) {
    pNext = pIn->pRight;
    pIn->pRight = 0;
    for (i = 0; aBucket[i]; i++) {
      pIn = rowSetEntryMerge(aBucket[i],pIn);
      aBucket[i] = 0;
    }
    aBucket[i] = pIn;
    pIn = pNext;
  }
  pIn = aBucket[0];
  for (i = 1; i < 40*sizeof(U8 *)/sizeof(U8 *); i++) {
    if (aBucket[i] == 0) {
      continue;
    }
    if (pIn) {
      pIn = rowSetEntryMerge(pIn,aBucket[i]);
    } else {
      pIn = aBucket[i];
    }
  }
  return pIn;
}

//The input, pIn, is a binary tree (or subtree) of RowSetEntry objects.
//Convert this tree into a linked list connected by the pRight pointers
//and return pointers to the first and last elements of the new list.
U0 rowSetTreeToList(CRowSetEntry *pIn, CRowSetEntry **ppFirst, CRowSetEntry **ppLast)
{
  //assert( pIn!=0 );
  if (pIn->pLeft) {
    CRowSetEntry *p;
    rowSetTreeToList(pIn->pLeft,ppFirst,&p);
    p->pRight = pIn;
  } else {
    *ppFirst = pIn;
  }
  if (pIn->pRight) {
    rowSetTreeToList(pIn->pRight,&pIn->pRight,ppLast);
  } else {
    *ppLast = pIn;
  }
  //assert( (*ppLast)->pRight==0 );
}

//Convert a sorted list of elements (connected by pRight) into a binary
//tree with depth of iDepth.  A depth of 1 means the tree contains a single
//node taken from the head of *ppList.  A depth of 2 means a tree with
//three nodes.  And so forth.
//Use as many entries from the input list as required and update the
//*ppList to point to the unused elements of the list.  If the input
//list contains too few elements, then construct an incomplete tree
//and leave *ppList set to NULL.
//Return a pointer to the root of the constructed binary tree.
CRowSetEntry *rowSetNDeepTree(CRowSetEntry **ppList, I32 iDepth)
{
  CRowSetEntry *p;  //Root of the new tree
  CRowSetEntry *pLeft;  //Left subtree
  if (*ppList == 0) {
    //OPTIMIZATION-IF-TRUE
    // Prevent unnecessary deep recursion when we run out of entries
    return 0;
  }
  if (iDepth > 1) {
    //OPTIMIZATION-IF-TRUE
    // This branch causes a *balanced* tree to be generated.  A valid tree
    //is still generated without this branch, but the tree is wildly
    //unbalanced and inefficient.
    pLeft = rowSetNDeepTree(ppList,iDepth - 1);
    p = *ppList;
    if (p == 0) {
      //OPTIMIZATION-IF-FALSE
      // It is safe to always return here, but the resulting tree
      //would be unbalanced
      return pLeft;
    }
    p->pLeft = pLeft;
    *ppList = p->pRight;
    p->pRight = rowSetNDeepTree(ppList,iDepth - 1);
  } else {
    p = *ppList;
    *ppList = p->pRight;
    p->pLeft = p->pRight = 0;
  }
  return p;
}

//Convert a sorted list of elements into a binary tree. Make the tree
//as deep as it needs to be in order to contain the entire list.
CRowSetEntry *rowSetListToTree(CRowSetEntry *pList)
{
  I64 iDepth;  //Depth of the tree so far
  CRowSetEntry *p;  //Current tree root
  CRowSetEntry *pLeft;  //Left subtree

  //assert( pList!=0 );
  p = pList;
  pList = p->pRight;
  p->pLeft = p->pRight = 0;
  for (iDepth = 1; pList; iDepth++) {
    pLeft = p;
    p = pList;
    pList = p->pRight;
    p->pLeft = pLeft;
    p->pRight = rowSetNDeepTree(&pList,iDepth);
  }
  return p;
}

//Extract the smallest element from the RowSet.
//Write the element into *pRowid.  Return 1 on success.  Return
//0 if the RowSet is already empty.
//After this routine has been called, the sqlite3RowSetInsert()
//routine may not be called again.
//This routine may not be called after sqlite3RowSetTest() has
//been used.  Older versions of RowSet allowed that, but as the
//capability was not used by the code generator, it was removed
//for code economy.
I32 sqlite3RowSetNext(CRowSet *p, I64 *pRowid)
{
  //assert( p!=0 );
  //assert( p->pForest==0 );  //Cannot be used with sqlite3RowSetText()

  // Merge the forest into a single sorted list on first call
  if ((p->rsFlags & ROWSET_NEXT) == 0) {
    //OPTIMIZATION-IF-FALSE
    if ((p->rsFlags & ROWSET_SORTED) == 0) {
      //OPTIMIZATION-IF-FALSE
      p->pEntry = rowSetEntrySort(p->pEntry);
    }
    p->rsFlags |= ROWSET_SORTED | ROWSET_NEXT;
  }

  // Return the next entry on the list
  if (p->pEntry) {
    *pRowid = p->pEntry->v;
    p->pEntry = p->pEntry->pRight;
    if (p->pEntry == 0) {
      //OPTIMIZATION-IF-TRUE
      // Free memory immediately, rather than waiting on sqlite3_finalize()
      sqlite3RowSetClear(p);
    }
    return 1;
  } else {
    return 0;
  }
}

//Check to see if element iRowid was inserted into the rowset as
//part of any insert batch prior to iBatch.  Return 1 or 0.
//If this is the first test of a new batch and if there exist entries
//on pRowSet->pEntry, then sort those entries into the forest at
//pRowSet->pForest so that they can be tested.
I32 sqlite3RowSetTest(CRowSet *pRowSet, I32 iBatch, I64 iRowid)
{
  CRowSetEntry *p;
  CRowSetEntry *pTree;

  // This routine is never called after sqlite3RowSetNext()
  //assert( pRowSet!=0 && (pRowSet->rsFlags & ROWSET_NEXT)==0 );

  // Sort entries into the forest on the first test of a new batch.
  //To save unnecessary work, only do this when the batch number changes.
  if (iBatch != pRowSet->iBatch) {
    //OPTIMIZATION-IF-FALSE
    p = pRowSet->pEntry;
    if (p) {
      CRowSetEntry **ppPrevTree = &pRowSet->pForest;
      if ((pRowSet->rsFlags & ROWSET_SORTED) == 0) {
        //OPTIMIZATION-IF-FALSE
        // Only sort the current set of entries if they need it
        p = rowSetEntrySort(p);
      }
      for (pTree = pRowSet->pForest; pTree; pTree = pTree->pRight) {
        ppPrevTree = &pTree->pRight;
        if (pTree->pLeft == 0) {
          pTree->pLeft = rowSetListToTree(p);
          break;
        } else {
          CRowSetEntry *pAux;
          CRowSetEntry *pTail;
          rowSetTreeToList(pTree->pLeft,&pAux,&pTail);
          pTree->pLeft = 0;
          p = rowSetEntryMerge(pAux,p);
        }
      }
      if (pTree == 0) {
        *ppPrevTree = pTree = rowSetEntryAlloc(pRowSet);
        if (pTree) {
          pTree->v = 0;
          pTree->pRight = 0;
          pTree->pLeft = rowSetListToTree(p);
        }
      }
      pRowSet->pEntry = 0;
      pRowSet->pLast = 0;
      pRowSet->rsFlags |= ROWSET_SORTED;
    }
    pRowSet->iBatch = iBatch;
  }

  // Test to see if the iRowid value appears anywhere in the forest.
  //Return 1 if it does and 0 if not.
  for (pTree = pRowSet->pForest; pTree; pTree = pTree->pRight) {
    p = pTree->pLeft;
    while (p) {
      if (p->v < iRowid) {
        p = p->pRight;
      } else if (p->v > iRowid) {
        p = p->pLeft;
      } else {
        return 1;
      }
    }
  }
  return 0;
}
;;
