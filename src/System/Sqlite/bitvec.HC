//bitvec.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Create a new bitmap object able to handle bits between 0 and iSize,
//inclusive.  Return a pointer to the new object.  Return NULL if
//malloc fails.
CBitvec *sqlite3BitvecCreate(U32 iSize)
{
  CBitvec *p;
  //assert( sizeof(*p)==BITVEC_SZ );
  p = sqlite3MallocZero(sizeof(CBitvec));
  if (p) {
    p->iSize = iSize;
  }
  return p;
}

//Check to see if the i-th bit is set.  Return true or false.
//If p is NULL (if the bitmap has not been created) or if
//i is out of range, then return false.
I32 sqlite3BitvecTestNotNull(CBitvec *p, U32 noreg i)
{
  //assert( p!=0 );
  i--;
  if (i >= p->iSize) {
    return 0;
  }
  while (p->iDivisor) {
    I64 bin = i/p->iDivisor;
    i = i%p->iDivisor;
    p = p->u.apSub[bin];
    if (!p) {
      return 0;
    }
  }
  if (p->iSize <= SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/1*8) {
    return (p->u.aBitmap[i/BITVEC_SZELEM] & (1 << (i & ((BITVEC_SZELEM - 1) & 0xFFFFFFFF)))) != 0;
  } else {
    I64 h = (((i++*1) & 0xFFFFFFFF)%(SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4)) & 0xFFFFFFFF;
    while (p->u.aHash[h]) {
      if (p->u.aHash[h] == i) {
        return 1;
      }
      h = (((h + 1) & 0xFFFFFFFF)%(SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4)) & 0xFFFFFFFF;
    }
    return 0;
  }
}

I32 sqlite3BitvecTest(CBitvec *p, U32 i)
{
  I64 sq_t1;
  if (p != 0 && sqlite3BitvecTestNotNull(p,i)) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Set the i-th bit.  Return 0 on success and an error code if
//anything goes wrong.
//This routine might cause sub-bitmaps to be allocated.  Failing
//to get the memory needed to hold the sub-bitmap is the only
//that can go wrong with an insert, assuming p and i are valid.
//The calling function must ensure that p is a valid Bitvec object
//and that the value for "i" is within range of the Bitvec object.
//Otherwise the behavior is undefined.
I32 sqlite3BitvecSet(CBitvec *p, U32 noreg i)
{
  U32 noreg h;
  if (p == 0) {
    return SQLITE_OK;
  }
  //assert( i>0 );
  //assert( i<=p->iSize );
  i--;
  while (p->iSize > SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/1*8 && p->iDivisor) {
    I64 bin = i/p->iDivisor;
    i = i%p->iDivisor;
    if (p->u.apSub[bin] == 0) {
      p->u.apSub[bin] = sqlite3BitvecCreate(p->iDivisor);
      if (p->u.apSub[bin] == 0) {
        return SQLITE_NOMEM_BKPT;
      }
    }
    p = p->u.apSub[bin];
  }
  if (p->iSize <= SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/1*8) {
    p->u.aBitmap[i/BITVEC_SZELEM] |= 1 << (i & ((BITVEC_SZELEM - 1) & 0xFFFFFFFF));
    return SQLITE_OK;
  }
  h = ((i++*1) & 0xFFFFFFFF)%(SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4);
  // if there wasn't a hash collision, and this doesn't
  // completely fill the hash, then just add it without
  // worrying about sub-dividing and re-hashing.
  if (!p->u.aHash[h]) {
    if (p->nSet < SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4 - 1) {
      goto bitvec_set_end;
    } else {
      goto bitvec_set_rehash;
    }
  }
  // there was a collision, check to see if it's already
  // in hash, if not, try to find a spot for it
  do {
    if (p->u.aHash[h] == i) {
      return SQLITE_OK;
    }
    h++;
    if (h >= SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4) {
      h = 0;
    }
  } while (p->u.aHash[h]);
  // we didn't find it in the hash.  h points to the first
  // available free spot. check to see if this is going to
  // make our hash too "full".
bitvec_set_rehash:
  if (p->nSet >= SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4/2) {
    U32 noreg j;
    I64 rc;
    U32 *aiValues = sqlite3DbMallocRaw(0,124*4);
    if (aiValues == 0) {
      return SQLITE_NOMEM_BKPT;
    } else {
      MemCpy(aiValues,p->u.aHash,124*4);
      MemSet(p->u.apSub,0,62*sizeof(U8 *));
      p->iDivisor = p->iSize/((SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/sizeof(U8 *)) & 0xFFFFFFFF);
      if (p->iSize%((SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/sizeof(U8 *)) & 0xFFFFFFFF) != 0) {
        p->iDivisor++;
      }
      if (p->iDivisor < SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/1*8) {
        p->iDivisor = SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/1*8;
      }
      rc = sqlite3BitvecSet(p,i);
      for (j = 0; j < SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4; j++) {
        if (aiValues[j]) {
          rc |= sqlite3BitvecSet(p,aiValues[j]);
        }
      }
      sqlite3DbFree(0,aiValues);
      return rc;
    }
  }
bitvec_set_end:
  p->nSet++;
  p->u.aHash[h] = i;
  return SQLITE_OK;
}

//Clear the i-th bit.
//pBuf must be a pointer to at least BITVEC_SZ bytes of temporary storage
//that BitvecClear can use to rebuilt its hash table.
U0 sqlite3BitvecClear(CBitvec *p, U32 noreg i, U8 *pBuf)
{
  if (p == 0) {
    return;
  }
  //assert( i>0 );
  i--;
  while (p->iDivisor) {
    I64 bin = i/p->iDivisor;
    i = i%p->iDivisor;
    p = p->u.apSub[bin];
    if (!p) {
      return;
    }
  }
  if (p->iSize <= SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/1*8) {
    p->u.aBitmap[i/BITVEC_SZELEM] &= ~((1 << (i & ((BITVEC_SZELEM - 1) & 0xFFFFFFFF))) & 0xFF);
  } else {
    U32 noreg j;
    U32 *aiValues = pBuf;
    MemCpy(aiValues,p->u.aHash,124*4);
    MemSet(p->u.aHash,0,124*4);
    p->nSet = 0;
    for (j = 0; j < SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4; j++) {
      if (aiValues[j] && aiValues[j] != ((i + 1) & 0xFFFFFFFF)) {
        U32 noreg h = ((((aiValues[j] - 1) & 0xFFFFFFFF)*1) & 0xFFFFFFFF)%(SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4);
        p->nSet++;
        while (p->u.aHash[h]) {
          h++;
          if (h >= SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/4) {
            h = 0;
          }
        }
        p->u.aHash[h] = aiValues[j];
      }
    }
  }
}

//Destroy a bitmap object.  Reclaim all memory used.
U0 sqlite3BitvecDestroy(CBitvec *p)
{
  if (p == 0) {
    return;
  }
  if (p->iDivisor) {
    U32 noreg i;
    for (i = 0; i < ((SqU64(512 - 3*4)/sizeof(U8 *)*sizeof(U8 *)/sizeof(U8 *)) & 0xFFFFFFFF); i++) {
      sqlite3BitvecDestroy(p->u.apSub[i]);
    }
  }
  sqlite3_free(p);
}

//Return the value of the iSize parameter specified when Bitvec *p
//was created.
U32 sqlite3BitvecSize(CBitvec *p)
{
  return p->iSize;
}

//This routine runs an extensive test of the Bitvec code.
//The input is an array of integers that acts as a program
//to test the Bitvec.  The integers are opcodes followed
//by 0, 1, or 3 operands, depending on the opcode.  Another
//opcode follows immediately after the last operand.
//There are opcodes numbered starting with 0.  0 is the
//"halt" opcode and causes the test to end.
//   0          Halt and return the number of errors
//   1 N S X    Set N bits beginning with S and incrementing by X
//   2 N S X    Clear N bits beginning with S and incrementing by X
//   3 N        Set N randomly chosen bits
//   4 N        Clear N randomly chosen bits
//   5 N S X    Set N bits from S increment X in array only, not in bitvec
//   6          Invoice sqlite3ShowBitvec() on the Bitvec object so far
//   7 X        Show compile-time parameters and the hash of X
//The opcodes 1 through 4 perform set and clear operations are performed
//on both a Bitvec object and on a linear array of bits obtained from malloc.
//Opcode 5 works on the linear array only, not on the Bitvec.
//Opcode 5 is used to deliberately induce a fault in order to
//confirm that error detection works.  Opcodes 6 and greater are
//state output opcodes.  Opcodes 6 and greater are no-ops unless
//SQLite has been compiled with SQLITE_DEBUG.
//At the conclusion of the test the linear array is compared
//against the Bitvec object.  If there are any differences,
//an error is returned.  If they are the same, zero is returned.
//If a memory allocation error occurs, return -1.
//sz is the size of the Bitvec.  Or if sz is negative, make the size
//2*(unsigned)(-sz) and disabled the linear vector check.
I32 sqlite3BitvecBuiltinTest(I32 sz, I32 *aOp)
{
  CBitvec *pBitvec = 0;
  U8 *pV = 0;
  I64 rc = -1;
  I32 i;
  I64 nx;
  I64 pc;
  I64 op;
  U8 *pTmpSpace;

  // Allocate the Bitvec to be tested and a linear array of
  //bits to act as the reference
  if (sz <= 0) {
    pBitvec = sqlite3BitvecCreate((2*(-sz & 0xFFFFFFFF)) & 0xFFFFFFFF);
    pV = 0;
  } else {
    pBitvec = sqlite3BitvecCreate(sz & 0xFFFFFFFF);
    pV = sqlite3MallocZero((7 + sz)/8 + 1);
  }
  pTmpSpace = sqlite3_malloc64(BITVEC_SZ);
  if (pBitvec == 0 || pTmpSpace == 0 || (pV == 0 && sz > 0)) {
    goto bitvec_end;
  }

  // NULL pBitvec tests
  sqlite3BitvecSet(0,1);
  sqlite3BitvecClear(0,1,pTmpSpace);

  // Run the program
  i = 0;
  pc = i;
  while ((op = aOp[pc]) != 0) {
    if (op >= 6) {
      pc++;
      continue;
    }
    switch (op) {
      case 1:
      case 2:
      case 5:
      {
        nx = 4;
        i = aOp[pc + 2] - 1;
        aOp[pc + 2] += aOp[pc + 3];
        break;
      }
      case 3:
      case 4:
      default:
      {
        nx = 2;
        sqlite3_randomness(4,&i);
        break;
      }
    }
    if (SqI32(--aOp[pc + 1]) > 0) {
      nx = 0;
    }
    pc += nx;
    i = (i & 0x7fffffff)%sz;
    if ((op & 1) != 0) {
      if (pV) {
        pV[(i + 1) >> 3] |= 1 << ((i + 1) & 7);
      }
      if (op != 5) {
        if (sqlite3BitvecSet(pBitvec,(i + 1) & 0xFFFFFFFF)) {
          goto bitvec_end;
        }
      }
    } else {
      if (pV) {
        pV[(i + 1) >> 3] &= ~((1 << ((i + 1) & 7)) & 0xFF);
      }
      sqlite3BitvecClear(pBitvec,(i + 1) & 0xFFFFFFFF,pTmpSpace);
    }
  }

  // Test to make sure the linear array exactly matches the
  //Bitvec object.  Start with the assumption that they do
  //match (rc==0).  Change rc to non-zero if a discrepancy
  //is found.
  if (pV) {
    rc = SqI32((((sqlite3BitvecTest(0,0) + sqlite3BitvecTest(pBitvec,
        (sz + 1) & 0xFFFFFFFF) + sqlite3BitvecTest(pBitvec,
            0)) & 0xFFFFFFFF) + ((sqlite3BitvecSize(pBitvec) - (sz & 0xFFFFFFFF)) & 0xFFFFFFFF)) & 0xFFFFFFFF);
    for (i = 1; i <= sz; i++) {
      if (((pV[i >> 3] & (1 << (i & 7))) != 0) != sqlite3BitvecTest(pBitvec,i & 0xFFFFFFFF)) {
        rc = i;
        break;
      }
    }
  } else {
    rc = 0;
  }

  // Free allocated structure
bitvec_end:
  sqlite3_free(pTmpSpace);
  sqlite3_free(pV);
  sqlite3BitvecDestroy(pBitvec);
  return rc;
}
;;
