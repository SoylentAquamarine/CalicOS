//hash.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CHashElem findElementWithHash_nullElement;

// Turn bulk memory into a hash table object by initializing the
//fields of the Hash structure.
//"pNew" is a pointer to the hash table that is to be initialized.
U0 sqlite3HashInit(CSqHash *pNew)
{
  //assert( pNew!=0 );
  pNew->first = 0;
  pNew->count = 0;
  pNew->htsize = 0;
  pNew->ht = 0;
}

// Remove all entries from a hash table.  Reclaim all memory.
//Call this routine to delete a hash table or to reset a hash table
//to the empty state.
U0 sqlite3HashClear(CSqHash *pH)
{
  CHashElem *elem;  //For looping over all elements of the table

  //assert( pH!=0 );
  elem = pH->first;
  pH->first = 0;
  sqlite3_free(pH->ht);
  pH->ht = 0;
  pH->htsize = 0;
  while (elem) {
    CHashElem *next_elem = elem->next;
    sqlite3_free(elem);
    elem = next_elem;
  }
  pH->count = 0;
}

//The hashing function.
U32 strHash(U8 *z)
{
  U32 noreg h = 0;
  while (z[0]) {
    //OPTIMIZATION-IF-TRUE
    // Knuth multiplicative hashing.  (Sorting & Searching, p. 510).
    //0x9e3779b1 is 2654435761 which is the closest prime number to
    //(2**32)*golden_ratio, where golden_ratio = (sqrt(5) - 1)/2.

    //Only bits 0xdf for ASCII and bits 0xbf for EBCDIC each octet are
    //hashed since the omitted bits determine the upper/lower case difference.

    h += 0xdf & *z++;
    h *= 0x9e3779b1;
  }
  return h;
}

// Link pNew element into the hash table pH.  If pEntry!=0 then also
//insert pNew into the pEntry hash bucket.
U0 insertElement(CSqHash *pH, C_ht *pEntry, CHashElem *pNew)
{
  CHashElem *pHead;  //First element already in pEntry
  if (pEntry) {
    if (pEntry->count) {
      pHead = pEntry->chain;
    } else {
      pHead = 0;
    }
    pEntry->count++;
    pEntry->chain = pNew;
  } else {
    pHead = 0;
  }
  if (pHead) {
    pNew->next = pHead;
    pNew->prev = pHead->prev;
    if (pHead->prev) {
      pHead->prev->next = pNew;
    } else {
      pH->first = pNew;
    }
    pHead->prev = pNew;
  } else {
    pNew->next = pH->first;
    if (pH->first) {
      pH->first->prev = pNew;
    }
    pNew->prev = 0;
    pH->first = pNew;
  }
}

// Resize the hash table so that it contains "new_size" buckets.
//The hash table might fail to resize if sqlite3_malloc() fails or
//if the new size is the same as the prior size.
//Return TRUE if the resize occurs and false if not.
I32 rehash(CSqHash *pH, U32 new_size)
{
  C_ht *new_ht;  //The new hash table
  CHashElem *elem;
  CHashElem *next_elem;  //For looping over existing elements

  if (new_size*sizeof(C_ht) > SQLITE_MALLOC_SOFT_LIMIT) {
    new_size = SQLITE_MALLOC_SOFT_LIMIT/sizeof(C_ht);
  }
  if (new_size == pH->htsize) {
    return 0;
  }

  // The inability to allocates space for a larger hash table is
  //a performance hit but it is not a fatal error.  So mark the
  //allocation as a benign. Use sqlite3Malloc()/memset(0) instead of
  //sqlite3MallocZero() to make the allocation, as sqlite3MallocZero()
  //only zeroes the requested number of bytes whereas this module will
  //use the actual amount of space allocated for the hash table (which
  //may be larger than the requested amount).
  sqlite3BeginBenignMalloc();
  new_ht = sqlite3Malloc(new_size*sizeof(C_ht))(C_ht *);
  sqlite3EndBenignMalloc();

  if (new_ht == 0) {
    return 0;
  }
  sqlite3_free(pH->ht);
  pH->ht = new_ht;
  new_size = (SqU64(sqlite3MallocSize(new_ht))/sizeof(C_ht)) & 0xFFFFFFFF;
  pH->htsize = new_size;
  MemSet(new_ht,0,new_size*sizeof(C_ht));
  for (elem = pH->first,pH->first = 0; elem; elem = next_elem) {
    next_elem = elem->next;
    insertElement(pH,&new_ht[elem->h%new_size],elem);
  }
  return 1;
}

// This function (for internal use only) locates an element in an
//hash table that matches the given key.  If no element is found,
//a pointer to a static null element with HashElem.data==0 is returned.
//If pH is not NULL, then the hash for this key is written to *pH.
CHashElem *findElementWithHash(CSqHash *pH, U8 *pKey, U32 *pHash)
{
  CHashElem *elem;  //Used to loop thru the element list
  U32 noreg count;  //Number of elements left to test
  I64 h;  //The computed hash

  h = strHash(pKey);
  if (pH->ht) {
    //OPTIMIZATION-IF-TRUE
    C_ht *pEntry;
    pEntry = &pH->ht[h%pH->htsize];
    elem = pEntry->chain;
    count = pEntry->count;
  } else {
    elem = pH->first;
    count = pH->count;
  }
  if (pHash) {
    *pHash = h;
  }
  while (count) {
    //assert( elem!=0 );
    if (h == elem->h && sqlite3StrICmp(elem->pKey,pKey) == 0) {
      return elem;
    }
    elem = elem->next;
    count--;
  }
  return &findElementWithHash_nullElement;
}

// Remove a single entry from the hash table given a pointer to that
//element and a hash on the element's key.
U0 removeElement(CSqHash *pH, CHashElem *elem)
{
  C_ht *pEntry;
  if (elem->prev) {
    elem->prev->next = elem->next;
  } else {
    pH->first = elem->next;
  }
  if (elem->next) {
    elem->next->prev = elem->prev;
  }
  if (pH->ht) {
    pEntry = &pH->ht[elem->h%pH->htsize];
    if (pEntry->chain == elem) {
      pEntry->chain = elem->next;
    }
    //assert( pEntry->count>0 );
    pEntry->count--;
  }
  sqlite3_free(elem);
  pH->count--;
  if (pH->count == 0) {
    //assert( pH->first==0 );
    //assert( pH->count==0 );
    sqlite3HashClear(pH);
  }
}

// Attempt to locate an element of the hash table pH with a key
//that matches pKey.  Return the data for this element if it is
//found, or NULL if there is no match.
U8 *sqlite3HashFind(CSqHash *pH, U8 *pKey)
{
  //assert( pH!=0 );
  //assert( pKey!=0 );
  return findElementWithHash(pH,pKey,0)->data;
}

// Insert an element into the hash table pH.  The key is pKey
//and the data is "data".
//If no element exists with a matching key, then a new
//element is created and NULL is returned.
//If another element already exists with the same key, then the
//new data replaces the old data and the old data is returned.
//The key is not copied in this instance.  If a malloc fails, then
//the new data is returned and the hash table is unchanged.
//If the "data" parameter to this function is NULL, then the
//element corresponding to "key" is removed from the hash table.
U8 *sqlite3HashInsert(CSqHash *pH, U8 *pKey, U8 *data)
{
  C_ht *sq_t1;
  U32 h;  //the hash of the key modulo hash table size
  CHashElem *elem;  //Used to loop thru the element list
  CHashElem *new_elem;  //New element added to the pH

  //assert( pH!=0 );
  //assert( pKey!=0 );
  elem = findElementWithHash(pH,pKey,&h);
  if (elem->data) {
    U8 *old_data = elem->data;
    if (data == 0) {
      removeElement(pH,elem);
    } else {
      elem->data = data;
      elem->pKey = pKey;
    }
    return old_data;
  }
  if (data == 0) {
    return 0;
  }
  new_elem = sqlite3Malloc(sizeof(CHashElem))(CHashElem *);
  if (new_elem == 0) {
    return data;
  }
  new_elem->pKey = pKey;
  new_elem->h = h;
  new_elem->data = data;
  pH->count++;
  if (pH->count >= 5 && pH->count > ((2*pH->htsize) & 0xFFFFFFFF)) {
    rehash(pH,(pH->count*3) & 0xFFFFFFFF);
  }
  if (pH->ht) {
    sq_t1 = &pH->ht[new_elem->h%pH->htsize];
  } else {
    sq_t1 = 0;
  }
  insertElement(pH,sq_t1,new_elem);
  return 0;
}
;;
