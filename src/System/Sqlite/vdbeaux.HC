//vdbeaux.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 sqlite3SmallTypeSizes[128]=
{
 0,1,2,3,4,6,8,8,0,0,0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13,14,14,
 15,15,16,16,17,17,18,18,19,19,20,20,21,21,22,22,23,23,24,24,25,25,26,26,27,27,28,28,29,29,30,
 30,31,31,32,32,33,33,34,34,35,35,36,36,37,37,38,38,39,39,40,40,41,41,42,42,43,43,44,44,45,45,
 46,46,47,47,48,48,49,49,50,50,51,51,52,52,53,53,54,54,55,55,56,56,57,57};
U8 *sqlite3VdbeDisplayP4_encnames[4]=
{
 "?","8","16LE","16BE"};
CVdbeOp sqlite3VdbeGetOp_dummy;
U16 sqlite3VdbeSerialGet_aFlag[2];
U8 vdbeCommit_aMJNeeded[6]=
{
 1,1,0,1,0,0};
U8 vdbeRecordCompareInt_aShift[7]=
{
 0,56,48,40,32,16,0};

//Create a new virtual database engine.
CVdbe *sqlite3VdbeCreate(CParse *pParse)
{
  Csqlite3 *db = pParse->db;
  CVdbe *p;
  p = sqlite3DbMallocRawNN(db,sizeof(CVdbe));
  if (p == 0) {
    return 0;
  }
  MemSet(&p->aOp,0,sizeof(CVdbe) - offset(CVdbe.aOp));
  p->db = db;
  if (db->pVdbe) {
    db->pVdbe->ppVPrev = &p->pVNext;
  }
  p->pVNext = db->pVdbe;
  p->ppVPrev = &db->pVdbe;
  db->pVdbe = p;
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  p->pParse = pParse;
  pParse->pVdbe = p;
  //assert( pParse->aLabel==0 );
  //assert( pParse->nLabel==0 );
  //assert( p->nOpAlloc==0 );
  //assert( pParse->szOpAlloc==0 );
  sqlite3VdbeAddOp2(p,OP_Init,0,1);
  return p;
}

//Return the Parse object that owns a Vdbe object.
CParse *sqlite3VdbeParser(CVdbe *p)
{
  return p->pParse;
}

//Change the error string stored in Vdbe.zErrMsg
U0 sqlite3VdbeError(CVdbe *p, U8 *zFormat, ...)
{
  I64 *ap;
  sqlite3DbFree(p->db,p->zErrMsg);
  ap = argv;
  p->zErrMsg = sqlite3VMPrintf(p->db,zFormat,ap);
  no_warn argc;
}

//Remember the SQL string for a prepared statement.
U0 sqlite3VdbeSetSql(CVdbe *p, U8 *z, I32 n, U8 prepFlags)
{
  if (p == 0) {
    return;
  }
  p->prepFlags = prepFlags;
  if ((prepFlags & SQLITE_PREPARE_SAVESQL) == 0) {
    p->expmask = 0;
    p->smimask = 0;
  }
  //assert( p->zSql==0 );
  p->zSql = sqlite3DbStrNDup(p->db,z,n);
}

//Swap byte-code between two VDBE structures.
//This happens after pB was previously run and returned
//SQLITE_SCHEMA.  The statement was then reprepared in pA.
//This routine transfers the new bytecode in pA over to pB
//so that pB can be run again.  The old pB byte code is
//moved back to pA so that it will be cleaned up when pA is
//finalized.
U0 sqlite3VdbeSwap(CVdbe *pA, CVdbe *pB)
{
  CVdbe tmp;
  CVdbe *pTmp;
  CVdbe **ppTmp;
  U8 *zTmp;
  //assert( pA->db==pB->db );
  MemCpy(&tmp,pA,sizeof(CVdbe));
  MemCpy(pA,pB,sizeof(CVdbe));
  MemCpy(pB,&tmp,sizeof(CVdbe));
  pTmp = pA->pVNext;
  pA->pVNext = pB->pVNext;
  pB->pVNext = pTmp;
  ppTmp = pA->ppVPrev;
  pA->ppVPrev = pB->ppVPrev;
  pB->ppVPrev = ppTmp;
  zTmp = pA->zSql;
  pA->zSql = pB->zSql;
  pB->zSql = zTmp;

  pB->prepFlags = pA->prepFlags;
  MemCpy(pB->aCounter,pA->aCounter,9*4);
  pB->aCounter[SQLITE_STMTSTATUS_REPREPARE]++;
}

//Resize the Vdbe.aOp array so that it is at least nOp elements larger
//than its current size. nOp is guaranteed to be less than or equal
//to 1024/sizeof(Op).
//If an out-of-memory error occurs while resizing the array, return
//SQLITE_NOMEM. In this case Vdbe.aOp and Vdbe.nOpAlloc remain
//unchanged (this is so that any opcodes already allocated can be
//correctly deallocated along with the rest of the Vdbe).
I32 growOpArray(CVdbe *v, I32 nOp)
{
  I64 sq_t1;
  CVdbeOp *pNew;
  CParse *p = v->pParse;

  // The SQLITE_TEST_REALLOC_STRESS compile-time option is designed to force
  //more frequent reallocs and hence provide more opportunities for
  //simulated OOM faults.  SQLITE_TEST_REALLOC_STRESS is generally used
  //during testing only.  With SQLITE_TEST_REALLOC_STRESS grow the op array
  //by the minimum* amount required until the size reaches 512.  Normal
  //operation (without SQLITE_TEST_REALLOC_STRESS) is to double the current
  //size of the op array or add 1KB of space, whichever is smaller.

  I64 nNew;
  if (v->nOpAlloc) {
    sq_t1 = 2*v->nOpAlloc;
  } else {
    sq_t1 = 1024/sizeof(CVdbeOp);
  }
  nNew = sq_t1;

  // Ensure that the size of a VDBE does not grow too large
  if (nNew > p->db->aLimit[SQLITE_LIMIT_VDBE_OP]) {
    sqlite3OomFault(p->db);
    return SQLITE_NOMEM;
  }

  //assert( nOp<=(int)(1024/sizeof(Op)) );
  //assert( nNew>=(v->nOpAlloc+nOp) );
  pNew = sqlite3DbRealloc(p->db,v->aOp,nNew*sizeof(CVdbeOp));
  if (pNew) {
    p->szOpAlloc = sqlite3DbMallocSize(p->db,pNew);
    v->nOpAlloc = SqU64(p->szOpAlloc)/sizeof(CVdbeOp);
    v->aOp = pNew;
  }
  if (pNew) {
    return SQLITE_OK;
  }
  no_warn nOp;
  return SQLITE_NOMEM_BKPT;
}

//Slow paths for sqlite3VdbeAddOp3() and sqlite3VdbeAddOp4Int() for the
//unusual case when we need to increase the size of the Vdbe.aOp[] array
//before adding the new opcode.
I32 growOp3(CVdbe *p, I32 op, I32 p1, I32 p2, I32 p3)
{
  //assert( p->nOpAlloc<=p->nOp );
  if (growOpArray(p,1)) {
    return 1;
  }
  //assert( p->nOpAlloc>p->nOp );
  return sqlite3VdbeAddOp3(p,op,p1,p2,p3);
}

I32 addOp4IntSlow(CVdbe *p, I32 op, I32 p1, I32 p2, I32 p3, I32 p4)
{
  I64 addr = sqlite3VdbeAddOp3(p,op,p1,p2,p3);
  if (p->db->mallocFailed == 0) {
    CVdbeOp *pOp = &p->aOp[addr];
    pOp->p4type = P4_INT32;
    pOp->p4.i = p4;
  }
  return addr;
}

//Add a new instruction to the list of instructions current in the
//VDBE.  Return the address of the new instruction.
//Parameters:
//   p               Pointer to the VDBE
//   op              The opcode for this instruction
//   p1, p2, p3, p4  Operands
I32 sqlite3VdbeAddOp0(CVdbe *p, I32 op)
{
  return sqlite3VdbeAddOp3(p,op,0,0,0);
}

I32 sqlite3VdbeAddOp1(CVdbe *p, I32 op, I32 p1)
{
  return sqlite3VdbeAddOp3(p,op,p1,0,0);
}

I32 sqlite3VdbeAddOp2(CVdbe *p, I32 op, I32 p1, I32 p2)
{
  return sqlite3VdbeAddOp3(p,op,p1,p2,0);
}

I32 sqlite3VdbeAddOp3(CVdbe *p, I32 op, I32 p1, I32 p2, I32 p3)
{
  I64 i;
  CVdbeOp *pOp;

  i = p->nOp;
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  //assert( op>=0 && op<0xff );
  if (p->nOpAlloc <= i) {
    return growOp3(p,op,p1,p2,p3);
  }
  //assert( p->aOp!=0 );
  p->nOp++;
  pOp = &p->aOp[i];
  //assert( pOp!=0 );
  pOp->opcode = op & 0xFF;
  pOp->p5 = 0;
  pOp->p1 = p1;
  pOp->p2 = p2;
  pOp->p3 = p3;
  pOp->p4.p = 0;
  pOp->p4type = P4_NOTUSED;

  // Replicate this logic in sqlite3VdbeAddOp4Int()
  //vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv

  // ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  //Replicate in sqlite3VdbeAddOp4Int()

  return i;
}

I32 sqlite3VdbeAddOp4Int(CVdbe *p, I32 op, I32 p1, I32 p2, I32 p3, I32 p4)
{
  I64 i;
  CVdbeOp *pOp;

  i = p->nOp;
  if (p->nOpAlloc <= i) {
    return addOp4IntSlow(p,op,p1,p2,p3,p4);
  }
  p->nOp++;
  pOp = &p->aOp[i];
  //assert( pOp!=0 );
  pOp->opcode = op & 0xFF;
  pOp->p5 = 0;
  pOp->p1 = p1;
  pOp->p2 = p2;
  pOp->p3 = p3;
  pOp->p4.i = p4;
  pOp->p4type = P4_INT32;

  // Replicate this logic in sqlite3VdbeAddOp3()
  //vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv

  // ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  //Replicate in sqlite3VdbeAddOp3()

  return i;
}

// Generate an opcode that loads a 64-bit integer into register iDest
I32 sqlite3VdbeAddInt64(CVdbe *p, I32 iDest, I64 iVal)
{
  return sqlite3VdbeAddOp3(p,OP_Int64,SqI32(iVal & 0xFFFFFFFF),iDest,SqI32(SqU64(iVal) >> 32));
}

// Generate an opcode that loads a 64-floating point value into register iDest.
I32 sqlite3VdbeAddDouble(CVdbe *p, I32 iDest, F64 rVal)
{
  I64 iVal;
  MemCpy(&iVal,&rVal,8);
  return sqlite3VdbeAddOp3(p,OP_Real,SqI32(iVal & 0xFFFFFFFF),iDest,SqI32(SqU64(iVal) >> 32));
}

// Generate code for an unconditional jump to instruction iDest
I32 sqlite3VdbeGoto(CVdbe *p, I32 iDest)
{
  return sqlite3VdbeAddOp3(p,OP_Goto,0,iDest,0);
}

// Generate code to cause the string zStr to be loaded into
//register iDest
I32 sqlite3VdbeLoadString(CVdbe *p, I32 iDest, U8 *zStr)
{
  return sqlite3VdbeAddOp4(p,OP_String8,0,iDest,0,zStr,0);
}

//Generate code that initializes multiple registers to string or integer
//constants.  The registers begin with iDest and increase consecutively.
//One register is initialized for each characgter in zTypes[].  For each
//"s" character in zTypes[], the register is a string if the argument is
//not NULL, or OP_Null if the value is a null pointer.  For each "i" character
//in zTypes[], the register is initialized to an integer.
//If the input string does not end with "X" then an OP_ResultRow instruction
//is generated for the values inserted.
U0 sqlite3VdbeMultiLoad(CVdbe *p, I32 iDest, U8 *zTypes, ...)
{
  I64 sq_t1;
  I64 *ap;
  I64 i;
  I64 c;
  ap = argv;
  for (i = 0; (c = zTypes[i]) != 0; i++) {
    if (c == 's') {
      U8 *z = *SqPtr(ap++)(U8 **);
      if (z == 0) {
        sq_t1 = OP_Null;
      } else {
        sq_t1 = OP_String8;
      }
      sqlite3VdbeAddOp4(p,sq_t1,0,iDest + i,0,z,0);
    } else if (c == 'i') {
      sqlite3VdbeAddOp2(p,OP_Integer,*SqPtr(ap++)(I32 *),iDest + i);
    } else {
      goto skip_op_resultrow;
    }
  }
  sqlite3VdbeAddOp2(p,OP_ResultRow,iDest,i);
skip_op_resultrow:
  no_warn argc;
}

//Add an opcode that includes the p4 value as a pointer.
I32 sqlite3VdbeAddOp4(CVdbe *p, I32 op, I32 p1, I32 p2, I32 p3, U8 *zP4, I32 p4type)
{
  I64 addr = sqlite3VdbeAddOp3(p,op,p1,p2,p3);
  sqlite3VdbeChangeP4(p,addr,zP4,p4type);
  return addr;
}

//Add an OP_Function or OP_PureFunc opcode.
//The eCallCtx argument is information (typically taken from Expr.op2)
//that describes the calling context of the function.  0 means a general
//function call.  NC_IsCheck means called by a check constraint,
//NC_IdxExpr means called as part of an index expression.  NC_PartIdx
//means in the WHERE clause of a partial index.  NC_GenCol means called
//while computing a generated column value.  0 is the usual case.
I32 sqlite3VdbeAddFunctionCall(CParse *pParse, I32 p1, I32 p2, I32 p3, I32 nArg, CFuncDef *pFunc,
    I32 eCallCtx)
{
  I64 sq_t1;
  CVdbe *v = pParse->pVdbe;
  I64 addr;
  Csqlite3_context *pCtx;
  //assert( v );
  pCtx = sqlite3DbMallocRawNN(pParse->db,offset(Csqlite3_context.argv_) + nArg*sizeof(U8 *));
  if (pCtx == 0) {
    //assert( pParse->db->mallocFailed );
    freeEphemeralFunction(pParse->db,pFunc);
    return 0;
  }
  pCtx->pOut = 0;
  pCtx->pFunc = pFunc;
  pCtx->pVdbe = 0;
  pCtx->isError = 0;
  pCtx->argc_ = nArg;
  pCtx->iOp = sqlite3VdbeCurrentAddr(v);
  if (eCallCtx) {
    sq_t1 = OP_PureFunc;
  } else {
    sq_t1 = OP_Function;
  }
  addr = sqlite3VdbeAddOp4(v,sq_t1,p1,p2,p3,pCtx(U8 *),P4_FUNCCTX);
  sqlite3VdbeChangeP5(v,eCallCtx & NC_SelfRef);
  sqlite3MayAbort(pParse);
  return addr;
}

//Return the address of the current EXPLAIN QUERY PLAN baseline.
//0 means "none".
I32 sqlite3VdbeExplainParent(CParse *pParse)
{
  CVdbeOp *pOp;
  if (pParse->addrExplain == 0) {
    return 0;
  }
  pOp = sqlite3VdbeGetOp(pParse->pVdbe,pParse->addrExplain);
  return pOp->p2;
}

//Add a new OP_Explain opcode.
//If the bPush flag is true, then make this opcode the parent for
//subsequent Explains until sqlite3VdbeExplainPop() is called.
I32 sqlite3VdbeExplain(CParse *pParse, U8 bPush, U8 *zFmt, ...)
{
  I64 addr = 0;
  // Always include the OP_Explain opcodes if SQLITE_DEBUG is defined.
  //But omit them (for performance) during production builds
  if (pParse->explain == 2 || 0) {
    U8 *zMsg;
    CVdbe *v;
    I64 *ap;
    I64 iThis;
    ap = argv;
    zMsg = sqlite3VMPrintf(pParse->db,zFmt,ap);
    v = pParse->pVdbe;
    iThis = v->nOp;
    addr = sqlite3VdbeAddOp4(v,OP_Explain,iThis,pParse->addrExplain,0,zMsg,P4_DYNAMIC);
    if (bPush) {
      pParse->addrExplain = iThis;
    }
  }
  no_warn argc;
  return addr;
}

//Pop the EXPLAIN QUERY PLAN stack one level.
U0 sqlite3VdbeExplainPop(CParse *pParse)
{
  pParse->addrExplain = sqlite3VdbeExplainParent(pParse);
}

//Add an OP_ParseSchema opcode.  This routine is broken out from
//sqlite3VdbeAddOp4() since it needs to also needs to mark all btrees
//as having been used.
//zWhere is a WHERE clause that defines which entries of the schema
//to reparse.  If zWhere==0, that means all entries.  p5 is a mask
//of INITFLAG_* values for the parse.
//In the current usage, the following are always true:
//    ALTER TABLE:     zWhere==0,  p5!=0
//    Otherwise:       zWhere!=0,  p5==0
//The zWhere string must have been obtained from sqlite3DbMalloc().
//This routine will take ownership of the allocated memory.
U0 sqlite3VdbeAddParseSchemaOp(CVdbe *p, I32 iDb, U8 *zWhere, U16 p5)
{
  I64 j;
  //assert( p5==0 || zWhere==0 );
  sqlite3VdbeAddOp4(p,OP_ParseSchema,iDb,0,0,zWhere,P4_DYNAMIC);
  sqlite3VdbeChangeP5(p,p5);
  for (j = 0; j < p->db->nDb; j++) {
    sqlite3VdbeUsesBtree(p,j);
  }
  sqlite3MayAbort(p->pParse);
}

// Insert the end of a co-routine
U0 sqlite3VdbeEndCoroutine(CVdbe *v, I32 regYield)
{
  sqlite3VdbeAddOp1(v,OP_EndCoroutine,regYield);

  // Clear the temporary register cache, thereby ensuring that each
  //co-routine has its own independent set of registers, because co-routines
  //might expect their registers to be preserved across an OP_Yield, and
  //that could cause problems if two or more co-routines are using the same
  //temporary register.
  v->pParse->nTempReg = 0;
  v->pParse->nRangeReg = 0;
}

//Create a new symbolic label for an instruction that has yet to be
//coded.  The symbolic label is really just a negative number.  The
//label can be used as the P2 value of an operation.  Later, when
//the label is resolved to a specific address, the VDBE will scan
//through its operation list and change all values of P2 which match
//the label into the resolved address.
//The VDBE knows that a P2 value is a label because labels are
//always negative and P2 values are suppose to be non-negative.
//Hence, a negative P2 value is a label that has yet to be resolved.
//(Later:) This is only true for opcodes that have the OPFLG_JUMP
//property.
//Variable usage notes:
//    Parse.aLabel[x]     Stores the address that the x-th label resolves
//                        into.  For testing (SQLITE_DEBUG), unresolved
//                        labels stores -1, but that is not required.
//    Parse.nLabelAlloc   Number of slots allocated to Parse.aLabel[]
//    Parse.nLabel        The *negative* of the number of labels that have
//                        been issued.  The negative is stored because
//                        that gives a performance improvement over storing
//                        the equivalent positive value.
I32 sqlite3VdbeMakeLabel(CParse *pParse)
{
  return SqI32(--pParse->nLabel);
}

//Resolve label "x" to be the address of the next instruction to
//be inserted.  The parameter "x" must have been obtained from
//a prior call to sqlite3VdbeMakeLabel().
U0 resizeResolveLabel(CParse *p, CVdbe *v, I32 j)
{
  I64 nNewSize = 25 - p->nLabel;
  p->aLabel = sqlite3DbReallocOrFree(p->db,p->aLabel,nNewSize*4);
  if (p->aLabel == 0) {
    p->nLabelAlloc = 0;
  } else {
    if (nNewSize >= 100 && nNewSize/100 > p->nLabelAlloc/100) {
      sqlite3ProgressCheck(p);
    }
    p->nLabelAlloc = nNewSize;
    p->aLabel[j] = v->nOp;
  }
}

U0 sqlite3VdbeResolveLabel(CVdbe *v, I32 x)
{
  CParse *p = v->pParse;
  I64 j = ~x;
  //assert( v->eVdbeState==VDBE_INIT_STATE );
  //assert( j<-p->nLabel );
  //assert( j>=0 );

  if (p->nLabelAlloc + p->nLabel < 0) {
    resizeResolveLabel(p,v,j);
  } else {
    //assert( p->aLabel[j]==(-1) );  //Labels may only be resolved once
    p->aLabel[j] = v->nOp;
  }
}

//Mark the VDBE as one that can only be run one time.
U0 sqlite3VdbeRunOnlyOnce(CVdbe *p)
{
  sqlite3VdbeAddOp2(p,OP_Expire,1,1);
}

//Mark the VDBE as one that can be run multiple times.
U0 sqlite3VdbeReusable(CVdbe *p)
{
  I64 i;
  for (i = 1; i < p->nOp; i++) {
    if (p->aOp[i].opcode == 170) {
      p->aOp[1].opcode = OP_Noop;
      break;
    }
  }
}

//This routine is called after all opcodes have been inserted.  It loops
//through all the opcodes and fixes up some details.
//(1) For each jump instruction with a negative P2 value (a label)
//    resolve the P2 value to an actual address.
//(2) Compute the maximum number of arguments used by the xUpdate/xFilter
//    methods of any virtual table and store that value in *pMaxVtabArgs.
//(3) Update the Vdbe.readOnly and Vdbe.bIsReader flags to accurately
//    indicate what the prepared statement actually does.
//(4) (discontinued)
//(5) Reclaim the memory allocated for storing labels.
//This routine will only function correctly if the mkopcodeh.tcl generator
//script numbers the opcodes correctly.  Changes to this routine must be
//coordinated with changes to mkopcodeh.tcl.
U0 resolveP2Values(CVdbe *p, I32 *pMaxVtabArgs)
{
  I64 nMaxVtabArgs = *pMaxVtabArgs;
  CVdbeOp *pOp;
  CParse *pParse = p->pParse;
  I32 *aLabel = pParse->aLabel;

  //assert( pParse->db->mallocFailed==0 );  //tag-20230419-1
  p->readOnly = 1;
  p->bIsReader = 0;
  pOp = &p->aOp[p->nOp - 1];
  //assert( p->aOp[0].opcode==OP_Init );
  while (1) {
    // Loop terminates when it reaches the OP_Init opcode
    // Only JUMP opcodes and the short list of special opcodes in the switch
    //below need to be considered.  The mkopcodeh.tcl generator script groups
    //all these opcodes together near the front of the opcode list.  Skip
    //any opcode that does not need processing by virtual of the fact that
    //it is larger than SQLITE_MX_JUMP_OPCODE, as a performance optimization.
    if (pOp->opcode <= SQLITE_MX_JUMP_OPCODE) {
      // NOTE: Be sure to update mkopcodeh.tcl when adding or removing
      //cases from this switch!
      switch (pOp->opcode) {
        case OP_Transaction:
        {
          if (pOp->p2 != 0) {
            p->readOnly = 0;
          }
          // no break
        }
        case OP_AutoCommit:
        case OP_Savepoint:
        {
          p->bIsReader = 1;
          break;
        }

        case OP_Vacuum:
        case OP_JournalMode:
        {
          p->readOnly = 0;
          p->bIsReader = 1;
          break;
        }
        case OP_Init:
        {
          //assert( pOp->p2>=0 );
          goto resolve_p2_values_loop_exit;
        }

        default:
        {
          if (pOp->p2 < 0) {
            // The mkopcodeh.tcl script has so arranged things that the only
            //non-jump opcodes less than SQLITE_MX_JUMP_CODE are guaranteed to
            //have non-negative values for P2.
            //assert( (sqlite3OpcodeProperty[pOp->opcode] & OPFLG_JUMP)!=0 );
            //assert( ADDR(pOp->p2)<-pParse->nLabel );
            //assert( aLabel!=0 );  //True because of tag-20230419-1
            pOp->p2 = aLabel[~pOp->p2];
          }

          // OPFLG_JUMP opcodes never have P2==0, though OPFLG_JUMP0 opcodes
          //might
          //assert( pOp->p2>0
          //                  || (sqlite3OpcodeProperty[pOp->opcode] & OPFLG_JUMP0)!=0 );

          // Jumps never go off the end of the bytecode array
          //assert( pOp->p2<p->nOp
          //                  || (sqlite3OpcodeProperty[pOp->opcode] & OPFLG_JUMP)==0 );
          break;
        }
      }
      // The mkopcodeh.tcl script has so arranged things that the only
      //non-jump opcodes less than SQLITE_MX_JUMP_CODE are guaranteed to
      //have non-negative values for P2.
      //assert( (sqlite3OpcodeProperty[pOp->opcode]&OPFLG_JUMP)==0 || pOp->p2>=0);
    }
    //assert( pOp>p->aOp );
    pOp--;
  }
resolve_p2_values_loop_exit:
  if (aLabel) {
    sqlite3DbNNFreeNN(p->db,pParse->aLabel);
    pParse->aLabel = 0;
  }
  pParse->nLabel = 0;
  *pMaxVtabArgs = nMaxVtabArgs;
  //assert( p->bIsReader!=0 || DbMaskAllZero(p->btreeMask) );
}

//Return the address of the next instruction to be inserted.
I32 sqlite3VdbeCurrentAddr(CVdbe *p)
{
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  return p->nOp;
}

//This function returns a pointer to the array of opcodes associated with
//the Vdbe passed as the first argument. It is the callers responsibility
//to arrange for the returned array to be eventually freed using the
//vdbeFreeOpArray() function.
//Before returning, *pnOp is set to the number of entries in the returned
//array. Also, *pnMaxArg is set to the larger of its current value and
//the number of entries in the Vdbe.apArg[] array required to execute the
//returned program.
CVdbeOp *sqlite3VdbeTakeOpArray(CVdbe *p, I32 *pnOp, I32 *pnMaxArg)
{
  CVdbeOp *aOp = p->aOp;
  //assert( aOp && !p->db->mallocFailed );

  // Check that sqlite3VdbeUsesBtree() was not called on this VM
  //assert( DbMaskAllZero(p->btreeMask) );

  resolveP2Values(p,pnMaxArg);
  *pnOp = p->nOp;
  p->aOp = 0;
  return aOp;
}

//Add a whole list of operations to the operation stack.  Return a
//pointer to the first operation inserted.
//Non-zero P2 arguments to jump instructions are automatically adjusted
//so that the jump target is relative to the first operation inserted.
CVdbeOp *sqlite3VdbeAddOpList(CVdbe *p, I32 nOp, CVdbeOpList *aOp, I32 iLineno)
{
  I64 i;
  CVdbeOp *pOut;
  CVdbeOp *pFirst;
  //assert( nOp>0 );
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  if (p->nOp + nOp > p->nOpAlloc && growOpArray(p,nOp)) {
    return 0;
  }
  pFirst = pOut = &p->aOp[p->nOp];
  for (i = 0; i < nOp; i++,aOp++,pOut++) {
    pOut->opcode = aOp->opcode;
    pOut->p1 = aOp->p1;
    pOut->p2 = aOp->p2;
    //assert( aOp->p2>=0 );
    if ((sqlite3OpcodeProperty[aOp->opcode] & OPFLG_JUMP) != 0 && aOp->p2 > 0) {
      pOut->p2 += p->nOp;
    }
    pOut->p3 = aOp->p3;
    pOut->p4type = P4_NOTUSED;
    pOut->p4.p = 0;
    pOut->p5 = 0;

  }
  p->nOp += nOp;
  no_warn iLineno;
  return pFirst;
}

//Change the value of the opcode, or P1, P2, P3, or P5 operands
//for a specific instruction.
U0 sqlite3VdbeChangeOpcode(CVdbe *p, I32 addr, U8 iNewOpcode)
{
  //assert( addr>=0 );
  sqlite3VdbeGetOp(p,addr)->opcode = iNewOpcode;
}

U0 sqlite3VdbeChangeP1(CVdbe *p, I32 addr, I32 val)
{
  //assert( addr>=0 );
  sqlite3VdbeGetOp(p,addr)->p1 = val;
}

U0 sqlite3VdbeChangeP2(CVdbe *p, I32 addr, I32 val)
{
  //assert( addr>=0 || p->db->mallocFailed );
  sqlite3VdbeGetOp(p,addr)->p2 = val;
}

U0 sqlite3VdbeChangeP3(CVdbe *p, I32 addr, I32 val)
{
  //assert( addr>=0 );
  sqlite3VdbeGetOp(p,addr)->p3 = val;
}

U0 sqlite3VdbeChangeP5(CVdbe *p, U16 p5)
{
  //assert( p->nOp>0 || p->db->mallocFailed );
  if (p->nOp > 0) {
    p->aOp[p->nOp - 1].p5 = p5;
  }
}

//If the previous opcode is an OP_Column that delivers results
//into register iDest, then add the OPFLAG_TYPEOFARG flag to that
//opcode.
U0 sqlite3VdbeTypeofColumn(CVdbe *p, I32 iDest)
{
  CVdbeOp *pOp = sqlite3VdbeGetLastOp(p);

  if (pOp->p3 == iDest && pOp->opcode == OP_Column) {
    pOp->p5 |= OPFLAG_TYPEOFARG;
  }
}

//Change the P2 operand of instruction addr so that it points to
//the address of the next instruction to be coded.
U0 sqlite3VdbeJumpHere(CVdbe *p, I32 addr)
{
  sqlite3VdbeChangeP2(p,addr,p->nOp);
}

//Change the P2 operand of the jump instruction at addr so that
//the jump lands on the next opcode.  Or if the jump instruction was
//the previous opcode (and is thus a no-op) then simply back up
//the next instruction counter by one slot so that the jump is
//overwritten by the next inserted opcode.
//This routine is an optimization of sqlite3VdbeJumpHere() that
//strives to omit useless byte-code like this:
//       7   Once 0 8 0
//       8   ...
U0 sqlite3VdbeJumpHereOrPopInst(CVdbe *p, I32 addr)
{
  if (addr == p->nOp - 1) {
    //assert( p->aOp[addr].opcode==OP_Once
    //         || p->aOp[addr].opcode==OP_If
    //         || p->aOp[addr].opcode==OP_FkIfZero );
    //assert( p->aOp[addr].p4type==0 );

    p->nOp--;
  } else {
    sqlite3VdbeChangeP2(p,addr,p->nOp);
  }
}

//If the input FuncDef structure is ephemeral, then free it.  If
//the FuncDef is not ephemeral, then do nothing.
U0 freeEphemeralFunction(Csqlite3 *db, CFuncDef *pDef)
{
  //assert( db!=0 );
  if ((pDef->funcFlags & SQLITE_FUNC_EPHEM) != 0) {
    sqlite3DbNNFreeNN(db,pDef);
  }
}

//Delete a P4 value if necessary.
U0 freeP4Mem(Csqlite3 *db, CMem *p)
{
  if (p->szMalloc) {
    sqlite3DbFree(db,p->zMalloc);
  }
  sqlite3DbNNFreeNN(db,p);
}

U0 freeP4FuncCtx(Csqlite3 *db, Csqlite3_context *p)
{
  //assert( db!=0 );
  freeEphemeralFunction(db,p->pFunc);
  sqlite3DbNNFreeNN(db,p);
}

U0 freeP4(Csqlite3 *db, I32 p4type, U8 *p4)
{
  //assert( db );
  switch (p4type) {
    case P4_FUNCCTX:
    {
      freeP4FuncCtx(db,p4(Csqlite3_context *));
      break;
    }
    case P4_DYNAMIC:
    case P4_INTARRAY:
    {
      if (p4) {
        sqlite3DbNNFreeNN(db,p4);
      }
      break;
    }
    case P4_KEYINFO:
    {
      if (db->pnBytesFreed == 0) {
        sqlite3KeyInfoUnref(p4(CKeyInfo *));
      }
      break;
    }

    case P4_FUNCDEF:
    {
      freeEphemeralFunction(db,p4(CFuncDef *));
      break;
    }
    case P4_MEM:
    {
      if (db->pnBytesFreed == 0) {
        sqlite3ValueFree(p4(CMem *));
      } else {
        freeP4Mem(db,p4(CMem *));
      }
      break;
    }
    case P4_VTAB:
    {
      if (db->pnBytesFreed == 0) {
      }
      break;
    }
    case P4_TABLEREF:
    {
      if (db->pnBytesFreed == 0) {
        sqlite3DeleteTable(db,p4(CTable *));
      }
      break;
    }
    case P4_SUBRTNSIG:
    {
      CSubrtnSig *pSig = p4(CSubrtnSig *);
      sqlite3DbFree(db,pSig->zAff);
      sqlite3DbFree(db,pSig);
      break;
    }
  }
}

//Free the space allocated for aOp and any p4 values allocated for the
//opcodes contained within. If aOp is not NULL it is assumed to contain
//nOp entries.
U0 vdbeFreeOpArray(Csqlite3 *db, CVdbeOp *aOp, I32 nOp)
{
  //assert( nOp>=0 );
  //assert( db!=0 );
  if (aOp) {
    CVdbeOp *pOp = &aOp[nOp - 1];
    while (1) {
      // Exit via break
      if (pOp->p4type <= P4_FREE_IF_LE) {
        freeP4(db,pOp->p4type,pOp->p4.p);
      }

      if (pOp == aOp) {
        break;
      }
      pOp--;
    }
    sqlite3DbNNFreeNN(db,aOp);
  }
}

//Link the SubProgram object passed as the second argument into the linked
//list at Vdbe.pSubProgram. This list is used to delete all sub-program
//objects when the VM is no longer required.
U0 sqlite3VdbeLinkSubProgram(CVdbe *pVdbe, CSubProgram *p)
{
  p->pNext = pVdbe->pProgram;
  pVdbe->pProgram = p;
}

//Return true if the given Vdbe has any SubPrograms.
I32 sqlite3VdbeHasSubProgram(CVdbe *pVdbe)
{
  return pVdbe->pProgram != 0;
}

//Change the opcode at addr into OP_Noop
I32 sqlite3VdbeChangeToNoop(CVdbe *p, I32 addr)
{
  CVdbeOp *pOp;
  if (p->db->mallocFailed) {
    return 0;
  }
  //assert( addr>=0 && addr<p->nOp );
  pOp = &p->aOp[addr];
  freeP4(p->db,pOp->p4type,pOp->p4.p);
  pOp->p4type = P4_NOTUSED;
  pOp->p4.z = 0;
  pOp->opcode = OP_Noop;
  return 1;
}

//If the last opcode is "op" and it is not a jump destination,
//then remove it.  Return true if and only if an opcode was removed.
I32 sqlite3VdbeDeletePriorOpcode(CVdbe *p, U8 op)
{
  if (p->nOp > 0 && p->aOp[p->nOp - 1].opcode == op) {
    return sqlite3VdbeChangeToNoop(p,p->nOp - 1);
  } else {
    return 0;
  }
}

//Change the value of the P4 operand for a specific instruction.
//This routine is useful when a large program is loaded from a
//static array using sqlite3VdbeAddOpList but we want to make a
//few minor changes to the program.
//If n>=0 then the P4 operand is dynamic, meaning that a copy of
//the string is made into memory obtained from sqlite3_malloc().
//A value of n==0 means copy bytes of zP4 up to and including the
//first null byte.  If n>0 then copy n+1 bytes of zP4.
//Other values of n (P4_STATIC, P4_COLLSEQ etc.) indicate that zP4 points
//to a string or structure that is guaranteed to exist for the lifetime of
//the Vdbe. In these cases we can just copy the pointer.
//If addr<0 then change P4 on the most recently inserted instruction.
U0 vdbeChangeP4Full(CVdbe *p, CVdbeOp *pOp, U8 *zP4, I32 n)
{
  if (pOp->p4type) {
    //assert( pOp->p4type > P4_FREE_IF_LE );
    pOp->p4type = 0;
    pOp->p4.p = 0;
  }
  if (n < 0) {
    sqlite3VdbeChangeP4(p,SqI32(pOp - p->aOp),zP4,n);
  } else {
    if (n == 0) {
      n = sqlite3Strlen30(zP4);
    }
    pOp->p4.z = sqlite3DbStrNDup(p->db,zP4,n);
    pOp->p4type = P4_DYNAMIC;
  }
}

U0 sqlite3VdbeChangeP4(CVdbe *p, I32 addr, U8 *zP4, I32 n)
{
  CVdbeOp *pOp;
  Csqlite3 *db;
  //assert( p!=0 );
  db = p->db;
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  //assert( p->aOp!=0 || db->mallocFailed );
  if (db->mallocFailed) {
    if (n != P4_VTAB) {
      freeP4(db,n,zP4);
    }
    return;
  }
  //assert( p->nOp>0 );
  //assert( addr<p->nOp );
  if (addr < 0) {
    addr = p->nOp - 1;
  }
  pOp = &p->aOp[addr];
  if (n >= 0 || pOp->p4type) {
    vdbeChangeP4Full(p,pOp,zP4,n);
    return;
  }
  if (n == P4_INT32) {
    // Note: this cast is safe, because the origin data point was an int
    //that was cast to a (const char *).
    pOp->p4.i = SqI32(SqPtrInt(zP4));
    pOp->p4type = P4_INT32;
  } else if (zP4 != 0) {
    //assert( n<0 );
    pOp->p4.p = zP4;
    pOp->p4type = SqI8(n);
    if (n == P4_VTAB) {
    }
  }
}

//Change the P4 operand of the most recently coded instruction
//to the value defined by the arguments.  This is a high-speed
//version of sqlite3VdbeChangeP4().
//The P4 operand must not have been previously defined.  And the new
//P4 must not be P4_INT32.  Use sqlite3VdbeChangeP4() in either of
//those cases.
U0 sqlite3VdbeAppendP4(CVdbe *p, U8 *pP4, I32 n)
{
  CVdbeOp *pOp;
  //assert( n!=P4_INT32 && n!=P4_VTAB );
  //assert( n<=0 );
  if (p->db->mallocFailed) {
    freeP4(p->db,n,pP4);
  } else {
    //assert( pP4!=0 || n==P4_DYNAMIC );
    //assert( p->nOp>0 );
    pOp = &p->aOp[p->nOp - 1];
    //assert( pOp->p4type==P4_NOTUSED );
    pOp->p4type = n;
    pOp->p4.p = pP4;
  }
}

//Set the P4 on the most recently added opcode to the KeyInfo for the
//index given.
U0 sqlite3VdbeSetP4KeyInfo(CParse *pParse, CIndex *pIdx)
{
  CVdbe *v = pParse->pVdbe;
  CKeyInfo *pKeyInfo;
  //assert( v!=0 );
  //assert( pIdx!=0 );
  pKeyInfo = sqlite3KeyInfoOfIndex(pParse,pIdx);
  if (pKeyInfo) {
    sqlite3VdbeAppendP4(v,pKeyInfo,P4_KEYINFO);
  }
}

//Return the opcode for a given address.  The address must be non-negative.
//See sqlite3VdbeGetLastOp() to get the most recently added opcode.
//If a memory allocation error has occurred prior to the calling of this
//routine, then a pointer to a dummy VdbeOp will be returned.  That opcode
//is readable but not writable, though it is cast to a writable value.
//The return of a dummy opcode allows the call to continue functioning
//after an OOM fault without having to check to see if the return from
//this routine is a valid pointer.  But because the dummy.opcode is 0,
//dummy will never be written to.  This is verified by code inspection and
//by running with Valgrind.
CVdbeOp *sqlite3VdbeGetOp(CVdbe *p, I32 addr)
{
  // C89 specifies that the constant "dummy" will be initialized to all
  //zeros, which is correct.  MSVC generates a warning, nevertheless.  //Ignore the MSVC warning about no initializer
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  //assert( (addr>=0 && addr<p->nOp) || p->db->mallocFailed );
  if (p->db->mallocFailed) {
    return &sqlite3VdbeGetOp_dummy;
  } else {
    return &p->aOp[addr];
  }
}

// Return the most recently added opcode
CVdbeOp *sqlite3VdbeGetLastOp(CVdbe *p)
{
  return sqlite3VdbeGetOp(p,p->nOp - 1);
}

//Compute a string that describes the P4 parameter for an opcode.
U8 *sqlite3VdbeDisplayP4(Csqlite3 *db, CVdbeOp *pOp)
{
  U8 *sq_t1;
  U8 *sq_t2;
  U8 *sq_t3;
  I64 sq_t4;
  U8 *zP4 = 0;
  Csqlite3_str x;

  sqlite3StrAccumInit(&x,0,0,0,SQLITE_MAX_LENGTH);
  switch (pOp->p4type) {
    case P4_KEYINFO:
    {
      I64 j;
      CKeyInfo *pKeyInfo = pOp->p4.pKeyInfo;
      //assert( pKeyInfo->aSortFlags!=0 );
      sqlite3_str_appendf(&x,"k(%d",pKeyInfo->nKeyField);
      for (j = 0; j < (pKeyInfo->nKeyField | 0); j++) {
        CCollSeq *pColl = pKeyInfo->aColl[j];
        U8 *zColl;
        if (pColl) {
          sq_t1 = pColl->zName;
        } else {
          sq_t1 = "";
        }
        zColl = sq_t1;
        if (SqStrCmp(zColl,"BINARY") == 0) {
          zColl = "B";
        }
        if (pKeyInfo->aSortFlags[j] & KEYINFO_ORDER_DESC) {
          sq_t2 = "-";
        } else {
          sq_t2 = "";
        }
        if (pKeyInfo->aSortFlags[j] & KEYINFO_ORDER_BIGNULL) {
          sq_t3 = "N.";
        } else {
          sq_t3 = "";
        }
        sqlite3_str_appendf(&x,",%s%s%s",sq_t2,sq_t3,zColl);
      }
      sqlite3_str_append(&x,")",1);
      break;
    }

    case P4_COLLSEQ:
    {
      pColl = pOp->p4.pColl;
      //assert( pColl->enc<4 );
      sqlite3_str_appendf(&x,"%.18s-%s",pColl->zName,sqlite3VdbeDisplayP4_encnames[pColl->enc]);
      break;
    }
    case P4_FUNCDEF:
    {
      CFuncDef *pDef = pOp->p4.pFunc;
      sqlite3_str_appendf(&x,"%s(%d)",pDef->zName,pDef->nArg);
      break;
    }
    case P4_FUNCCTX:
    {
      pDef = pOp->p4.pCtx->pFunc;
      sqlite3_str_appendf(&x,"%s(%d)",pDef->zName,pDef->nArg);
      break;
    }
    case P4_INT32:
    {
      sqlite3_str_appendf(&x,"%d",pOp->p4.i);
      break;
    }
    case P4_MEM:
    {
      CMem *pMem = pOp->p4.pMem;
      if (pMem->flags & MEM_Str) {
        zP4 = pMem->z;
      } else if (pMem->flags & (MEM_Int | MEM_IntReal)) {
        sqlite3_str_appendf(&x,"%lld",pMem->u.i);
      } else if (pMem->flags & MEM_Real) {
        sqlite3_str_appendf(&x,"%.16g",pMem->u.r);
      } else if (pMem->flags & MEM_Null) {
        zP4 = "NULL";
      } else {
        //assert( pMem->flags & MEM_Blob );
        zP4 = "(blob)";
      }
      break;
    }

    case P4_INTARRAY:
    {
      U32 noreg i;
      U32 *ai = pOp->p4.ai;
      I64 n = ai[0];
      // The first element of an INTARRAY is always the
      //count of the number of elements to follow
      for (i = 1; i <= n; i++) {
        if (i == 1) {
          sq_t4 = '[';
        } else {
          sq_t4 = ',';
        }
        sqlite3_str_appendf(&x,"%c%u",sq_t4,ai[i]);
      }
      sqlite3_str_append(&x,"]",1);
      break;
    }
    case P4_SUBPROGRAM:
    {
      zP4 = "program";
      break;
    }
    case P4_TABLEREF:
    case P4_TABLE:
    {
      zP4 = pOp->p4.pTab->zName;
      break;
    }
    case P4_INDEX:
    {
      zP4 = pOp->p4.pIdx->zName;
      break;
    }
    case P4_SUBRTNSIG:
    {
      CSubrtnSig *pSig = pOp->p4.pSubrtnSig;
      sqlite3_str_appendf(&x,"subrtnsig:%d,%s",pSig->selId,pSig->zAff);
      break;
    }
    default:
    {
      zP4 = pOp->p4.z;
    }
  }
  if (zP4) {
    sqlite3_str_appendall(&x,zP4);
  }
  if ((x.accError & SQLITE_NOMEM) != 0) {
    sqlite3OomFault(db);
  }
  return sqlite3StrAccumFinish(&x);
}

//Declare to the Vdbe that the BTree object at db->aDb[i] is used.
//The prepared statements need to know in advance the complete set of
//attached databases that will be use.  A mask of these databases
//is maintained in p->btreeMask.  The p->lockMask value is the subset of
//p->btreeMask of databases that will require a lock.
U0 sqlite3VdbeUsesBtree(CVdbe *p, I32 i)
{
  //assert( i>=0 && i<p->db->nDb && i<(int)sizeof(yDbMask)*8 );
  //assert( i<(int)sizeof(p->btreeMask)*8 );
  p->btreeMask |= (1 << i) & 0xFFFFFFFF;
  if (i != 1 && 0) {
    p->lockMask |= (1 << i) & 0xFFFFFFFF;
  }
}

//Initialize an array of N Mem element.
//This is a high-runner, so only those fields that really do need to
//be initialized are set.  The Mem structure is organized so that
//the fields that get initialized are nearby and hopefully on the same
//cache line.
//   Mem.flags = flags
//   Mem.db = db
//   Mem.szMalloc = 0
//All other fields of Mem can safely remain uninitialized for now.  They
//will be initialized before use.
U0 initMemArray(CMem *p, I32 N, Csqlite3 *db, U16 flags)
{
  //assert( db!=0 );
  if (N > 0) {
    do {
      p->flags = flags;
      p->db = db;
      p->szMalloc = 0;

      p++;
    } while (SqI32(--N) > 0);
  }
}

//Release auxiliary memory held in an array of N Mem elements.
//After this routine returns, all Mem elements in the array will still
//be valid.  Those Mem elements that were not holding auxiliary resources
//will be unchanged.  Mem elements which had something freed will be
//set to MEM_Undefined.
U0 releaseMemArray(CMem *p, I32 N)
{
  if (p && N) {
    CMem *pEnd = &p[N];
    Csqlite3 *db = p->db;
    //assert( db!=0 );
    if (db->pnBytesFreed) {
      do {
        if (p->szMalloc) {
          sqlite3DbFree(db,p->zMalloc);
        }
      } while (++p < pEnd);
      return;
    }
    do {
      //assert( (&p[1])==pEnd || p[0].db==p[1].db );
      //assert( sqlite3VdbeCheckMemInvariants(p) );

      // This block is really an inlined version of sqlite3VdbeMemRelease()
      //that takes advantage of the fact that the memory cell value is
      //being set to NULL after releasing any dynamic resources.

      //The justification for duplicating code is that according to
      //callgrind, this causes a certain test case to hit the CPU 4.7
      //percent less (x86 linux, gcc version 4.1.2, -O6) than if
      //sqlite3MemRelease() were called from here. With -O2, this jumps
      //to 6.6 percent. The test case is inserting 1000 rows into a table
      //with no indexes using a single prepared INSERT statement, bind()
      //and reset(). Inserts are grouped into a transaction.
      if (p->flags & (MEM_Agg | MEM_Dyn)) {
        sqlite3VdbeMemRelease(p);
        p->flags = MEM_Undefined;
      } else if (p->szMalloc) {
        sqlite3DbNNFreeNN(db,p->zMalloc);
        p->szMalloc = 0;
        p->flags = MEM_Undefined;
      }

    } while (++p < pEnd);
  }
}

//This is a destructor on a Mem object (which is really an sqlite3_value)
//that deletes the Frame object that is attached to it as a blob.
//This routine does not delete the Frame right away.  It merely adds the
//frame to a list of frames to be deleted when the Vdbe halts.
U0 sqlite3VdbeFrameMemDel(U8 *pArg)
{
  CVdbeFrame *pFrame = pArg(CVdbeFrame *);
  //assert( sqlite3VdbeFrameIsValid(pFrame) );
  pFrame->pParent = pFrame->v->pDelFrame;
  pFrame->v->pDelFrame = pFrame;
}

//Locate the next opcode to be displayed in EXPLAIN or EXPLAIN
//QUERY PLAN output.
//Return SQLITE_ROW on success.  Return SQLITE_DONE if there are no
//more opcodes to be displayed.
I32 sqlite3VdbeNextOpcode(CVdbe *p, CMem *pSub, I32 eMode, I32 *piPc, I32 *piAddr, CVdbeOp **paOp)
{
  I64 nRow;  //Stop when row count reaches this
  I64 nSub = 0;  //Number of sub-vdbes seen so far
  CSubProgram **apSub = 0;  //Array of sub-vdbes
  I64 i;  //Next instruction address
  I64 rc = SQLITE_OK;  //Result code
  CVdbeOp *aOp = 0;  //Opcode array
  I64 iPc;  //Rowid.  Copy of value in *piPc

  // When the number of output rows reaches nRow, that means the
  //listing has finished and sqlite3_step() should return SQLITE_DONE.
  //nRow is the sum of the number of rows in the main program, plus
  //the sum of the number of rows in all trigger subprograms encountered
  //so far.  The nRow value will increase as new trigger subprograms are
  //encountered, but p->pc will eventually catch up to nRow.
  nRow = p->nOp;
  if (pSub != 0) {
    if (pSub->flags & MEM_Blob) {
      // pSub is initiallly NULL.  It is initialized to a BLOB by
      //the P4_SUBPROGRAM processing logic below
      nSub = SqI32(SqU64(pSub->n)/sizeof(U8 *));
      apSub = pSub->z(CSubProgram **);
    }
    for (i = 0; i < nSub; i++) {
      nRow += apSub[i]->nOp;
    }
  }
  iPc = *piPc;
  while (1) {
    // Loop exits via break
    i = iPc++;
    if (i >= nRow) {
      p->rc = SQLITE_OK;
      rc = SQLITE_DONE;
      break;
    }
    if (i < p->nOp) {
      // The rowid is small enough that we are still in the
      //main program.
      aOp = p->aOp;
    } else {
      // We are currently listing subprograms.  Figure out which one and
      //pick up the appropriate opcode.
      I64 j;
      i -= p->nOp;
      //assert( apSub!=0 );
      //assert( nSub>0 );
      for (j = 0; i >= apSub[j]->nOp; j++) {
        i -= apSub[j]->nOp;
        //assert( i<apSub[j]->nOp || j+1<nSub );
      }
      aOp = apSub[j]->aOp;
    }

    // When an OP_Program opcode is encounter (the only opcode that has
    //a P4_SUBPROGRAM argument), expand the size of the array of subprograms
    //kept in p->aMem[9].z to hold the new program - assuming this subprogram
    //has not already been seen.
    if (pSub != 0 && aOp[i].p4type == P4_SUBPROGRAM) {
      I64 nByte = SqI32((nSub + 1)*sizeof(U8 *));
      for (j = 0; j < nSub; j++) {
        if (apSub[j] == aOp[i].p4.pProgram) {
          break;
        }
      }
      if (j == nSub) {
        p->rc = sqlite3VdbeMemGrow(pSub,nByte,nSub != 0);
        if (p->rc != SQLITE_OK) {
          rc = SQLITE_ERROR;
          break;
        }
        apSub = pSub->z(CSubProgram **);
        apSub[nSub++] = aOp[i].p4.pProgram;
        pSub->flags = (pSub->flags & ~(3519 | 1024)) | 16;
        pSub->n = nSub*sizeof(U8 *);
        nRow += aOp[i].p4.pProgram->nOp;
      }
    }
    if (eMode == 0) {
      break;
    }

    {
      //assert( eMode==1 );
      if (aOp[i].opcode == OP_Explain) {
        break;
      }
      if (aOp[i].opcode == OP_Init && iPc > 1) {
        break;
      }
    }
  }
  *piPc = iPc;
  *piAddr = i;
  *paOp = aOp;
  return rc;
}

//Delete a VdbeFrame object and its contents. VdbeFrame objects are
//allocated by the OP_Program opcode in sqlite3VdbeExec().
U0 sqlite3VdbeFrameDelete(CVdbeFrame *p)
{
  I64 i;
  CMem *aMem = (&p(U8 *)[(sizeof(CVdbeFrame) + 7) & 0xFFFFFFFFFFFFFFF8])(CMem *);
  CVdbeCursor **apCsr = (&aMem[p->nChildMem])(CVdbeCursor **);
  //assert( sqlite3VdbeFrameIsValid(p) );
  for (i = 0; i < p->nChildCsr; i++) {
    if (apCsr[i]) {
      sqlite3VdbeFreeCursorNN(p->v,apCsr[i]);
    }
  }
  releaseMemArray(aMem,p->nChildMem);
  sqlite3VdbeDeleteAuxData(p->v->db,&p->pAuxData,-1,0);
  sqlite3DbFree(p->v->db,p);
}

//Give a listing of the program in the virtual machine.
//The interface is the same as sqlite3VdbeExec().  But instead of
//running the code, it invokes the callback once for each instruction.
//This feature is used to implement "EXPLAIN".
//When p->explain==1, each instruction is listed.  When
//p->explain==2, only OP_Explain instructions are listed and these
//are shown in a different format.  p->explain==2 is used to implement
//EXPLAIN QUERY PLAN.
//2018-04-24:  In p->explain==2 mode, the OP_Init opcodes of triggers
//are also shown, so that the boundaries between the main program and
//each trigger are clear.
//When p->explain==1, first the main program is listed, then each of
//the trigger subprograms are listed one by one.
I32 sqlite3VdbeList(CVdbe *p)
{
  I64 sq_t1;
  CMem *pSub = 0;  //Memory cell hold array of subprogs
  Csqlite3 *db = p->db;  //The database connection
  I32 i;  //Loop counter
  I64 rc = SQLITE_OK;  //Return code
  CMem *pMem = &p->aMem[1];  //First Mem of result set
  I64 bListSubprogs;
  if (p->explain == 1 || (db->flags & SQLITE_TriggerEQP) != 0) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  bListSubprogs = sq_t1;
  CVdbeOp *aOp;  //Array of opcodes
  CVdbeOp *pOp;  //Current opcode

  //assert( p->explain );
  //assert( p->eVdbeState==VDBE_RUN_STATE );
  //assert( p->rc==SQLITE_OK || p->rc==SQLITE_BUSY || p->rc==SQLITE_NOMEM );

  // Even though this opcode does not use dynamic strings for
  //the result, result columns may become dynamic if the user calls
  //sqlite3_column_text16(), causing a translation to UTF-16 encoding.
  releaseMemArray(pMem,8);

  if (p->rc == SQLITE_NOMEM) {
    // This happens if a malloc() inside a call to sqlite3_column_text() or
    //sqlite3_column_text16() failed.
    sqlite3OomFault(db);
    return SQLITE_ERROR;
  }

  if (bListSubprogs) {
    // The first 8 memory cells are used for the result set.  So we will
    //commandeer the 9th cell to use as storage for an array of pointers
    //to trigger subprograms.  The VDBE is guaranteed to have at least 9
    //cells.
    //assert( p->nMem>9 );
    pSub = &p->aMem[9];
  } else {
    pSub = 0;
  }

  // Figure out which opcode is next to display
  rc = sqlite3VdbeNextOpcode(p,pSub,p->explain == 2,&p->pc,&i,&aOp);

  if (rc == SQLITE_OK) {
    pOp = aOp + i;
    if (SqInterrupted(&db->u1.isInterrupted)) {
      p->rc = SQLITE_INTERRUPT;
      rc = SQLITE_ERROR;
      sqlite3VdbeError(p,sqlite3ErrStr(p->rc));
    } else {
      U8 *zP4 = sqlite3VdbeDisplayP4(db,pOp);
      if (p->explain == 2) {
        sqlite3VdbeMemSetInt64(pMem,pOp->p1);
        sqlite3VdbeMemSetInt64(pMem + 1,pOp->p2);
        sqlite3VdbeMemSetInt64(pMem + 2,pOp->p3);
        sqlite3VdbeMemSetStr(pMem + 3,zP4,-1,SQLITE_UTF8,&sqlite3_free);
        //assert( p->nResColumn==4 );
      } else {
        sqlite3VdbeMemSetInt64(pMem + 0,i);
        sqlite3VdbeMemSetStr(pMem + 1,sqlite3OpcodeName(pOp->opcode),-1,SQLITE_UTF8,SQLITE_STATIC);
        sqlite3VdbeMemSetInt64(pMem + 2,pOp->p1);
        sqlite3VdbeMemSetInt64(pMem + 3,pOp->p2);
        sqlite3VdbeMemSetInt64(pMem + 4,pOp->p3);
        // pMem+5 for p4 is done last
        sqlite3VdbeMemSetInt64(pMem + 6,pOp->p5);

        sqlite3VdbeMemSetNull(pMem + 7);
        sqlite3VdbeMemSetStr(pMem + 5,zP4,-1,SQLITE_UTF8,&sqlite3_free);
        //assert( p->nResColumn==8 );
      }
      p->pResultRow = pMem;
      if (db->mallocFailed) {
        p->rc = SQLITE_NOMEM;
        rc = SQLITE_ERROR;
      } else {
        p->rc = SQLITE_OK;
        rc = SQLITE_ROW;
      }
    }
  }
  return rc;
}

// Try to allocate nByte bytes of 8-byte aligned bulk memory for pBuf
//from the ReusableSpace object.  Return a pointer to the allocated
//memory on success.  If insufficient memory is available in the
//ReusableSpace object, increase the ReusableSpace.nNeeded
//value by the amount needed and return NULL.
//If pBuf is not initially NULL, that means that the memory has already
//been allocated by a prior call to this routine, so just return a copy
//of pBuf and leave ReusableSpace unchanged.
//This allocator is employed to repurpose unused slots at the end of the
//opcode array of prepared state for other memory needs of the prepared
//statement.
U8 *allocSpace(CReusableSpace *p, U8 *pBuf, I64 nByte)
{
  //assert( EIGHT_BYTE_ALIGNMENT(p->pSpace) );
  if (pBuf == 0) {
    nByte = nByte;
    if (nByte <= p->nFree) {
      p->nFree -= nByte;
      pBuf = &p->pSpace[p->nFree];
    } else {
      p->nNeeded += nByte;
    }
  }
  //assert( EIGHT_BYTE_ALIGNMENT(pBuf) );
  return pBuf;
}

//Rewind the VDBE back to the beginning in preparation for
//running it.
U0 sqlite3VdbeRewind(CVdbe *p)
{
  //assert( p!=0 );
  //assert( p->eVdbeState==VDBE_INIT_STATE
  //       || p->eVdbeState==VDBE_READY_STATE
  //       || p->eVdbeState==VDBE_HALT_STATE );

  // There should be at least one opcode.
  //assert( p->nOp>0 );

  p->eVdbeState = VDBE_READY_STATE;

  p->pc = -1;
  p->rc = SQLITE_OK;
  p->errorAction = OE_Abort;
  p->nChange = 0;
  p->cacheCtr = 1;
  p->minWriteFileFormat = 255;
  p->iStatement = 0;
  p->nFkConstraint = 0;

}

//Prepare a virtual machine for execution for the first time after
//creating the virtual machine.  This involves things such
//as allocating registers and initializing the program counter.
//After the VDBE has be prepped, it can be executed by one or more
//calls to sqlite3VdbeExec().
//This function may be called exactly once on each virtual machine.
//After this routine is called the VM has been "packaged" and is ready
//to run.  After this routine is called, further calls to
//sqlite3VdbeAddOp() functions are prohibited.  This routine disconnects
//the Vdbe from the Parse object that helped generate it so that the
//the Vdbe becomes an independent entity and the Parse object can be
//destroyed.
//Use the sqlite3VdbeRewind() procedure to restore a virtual machine back
//to its initial state after it has been run.
U0 sqlite3VdbeMakeReady(CVdbe *p, CParse *pParse)
{
  I64 sq_t1;
  Csqlite3 *db;  //The database connection
  I64 nVar;  //Number of parameters
  I64 nMem;  //Number of VM memory registers
  I64 nCursor;  //Number of cursors required
  I32 nArg;  //Max number args to xFilter or xUpdate
  I64 n;  //Loop counter
  CReusableSpace x;  //Reusable bulk memory

  //assert( p!=0 );
  //assert( p->nOp>0 );
  //assert( pParse!=0 );
  //assert( p->eVdbeState==VDBE_INIT_STATE );
  //assert( pParse==p->pParse );
  //assert( pParse->db==p->db );
  p->pVList = pParse->pVList;
  pParse->pVList = 0;
  db = p->db;
  //assert( db->mallocFailed==0 );
  nVar = pParse->nVar;
  nMem = pParse->nMem;
  nCursor = pParse->nTab;
  nArg = pParse->nMaxArg;

  // Each cursor uses a memory cell.  The first cursor (cursor 0) can
  //use aMem[0] which is not otherwise used by the VDBE program.  Allocate
  //space at the end of aMem[] for cursors 1 and greater.
  //See also: allocateCursor().
  nMem += nCursor;
  if (nCursor == 0 && nMem > 0) {
    nMem++;
  }  //Space for aMem[0] even if not used

  // Figure out how much reusable memory is available at the end of the
  //opcode array.  This extra memory will be reallocated for other elements
  //of the prepared statement.
  n = SqI32(sizeof(CVdbeOp)*p->nOp);  //Bytes of opcode memory used
  x.pSpace = &p->aOp(U8 *)[n];  //Unused opcode memory
  //assert( EIGHT_BYTE_ALIGNMENT(x.pSpace) );
  x.nFree = (pParse->szOpAlloc - n) & -8;  //Bytes unused memory
  //assert( x.nFree>=0 );
  //assert( EIGHT_BYTE_ALIGNMENT(&x.pSpace[x.nFree]) );

  resolveP2Values(p,&nArg);
  if (pParse->isMultiWrite && (pParse->mayAbort || (db->dbOptFlags & (1 << (34 - 1))) != 0)) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  p->usesStmtJournal = sq_t1;
  if (pParse->explain) {
    if (nMem < 10) {
      nMem = 10;
    }
    p->explain = pParse->explain & 0x3;
    p->nResColumn = 12 - 4*p->explain;
  }
  p->expired = 0;

  // Memory for registers, parameters, cursor, etc, is allocated in one or two
  //passes.  On the first pass, we try to reuse unused memory at the
  //end of the opcode array.  If we are unable to satisfy all memory
  //requirements by reusing the opcode array tail, then the second
  //pass will fill in the remainder using a fresh memory allocation.

  //This two-pass approach that reuses as much memory as possible from
  //the leftover memory at the end of the opcode array.  This can significantly
  //reduce the amount of memory held by a prepared statement.
  x.nNeeded = 0;
  p->aMem = allocSpace(&x,0,nMem*sizeof(CMem));
  p->aVar = allocSpace(&x,0,nVar*sizeof(CMem));
  p->apArg = allocSpace(&x,0,nArg*sizeof(U8 *));
  p->apCsr = allocSpace(&x,0,nCursor*sizeof(U8 *));
  if (x.nNeeded) {
    x.pSpace = p->pFree = sqlite3DbMallocRawNN(db,x.nNeeded);
    x.nFree = x.nNeeded;
    if (!db->mallocFailed) {
      p->aMem = allocSpace(&x,p->aMem,nMem*sizeof(CMem));
      p->aVar = allocSpace(&x,p->aVar,nVar*sizeof(CMem));
      p->apArg = allocSpace(&x,p->apArg,nArg*sizeof(U8 *));
      p->apCsr = allocSpace(&x,p->apCsr,nCursor*sizeof(U8 *));
    }
  }

  if (db->mallocFailed) {
    p->nVar = 0;
    p->nCursor = 0;
    p->nMem = 0;
  } else {
    p->nCursor = nCursor;
    p->nVar = SqI16(nVar);
    initMemArray(p->aVar,nVar,db,MEM_Null);
    p->nMem = nMem;
    initMemArray(p->aMem,nMem,db,MEM_Undefined);
    MemSet(p->apCsr,0,nCursor*sizeof(U8 *));
  }
  sqlite3VdbeRewind(p);
}

//Close a VDBE cursor and release all the resources that cursor
//happens to hold.
U0 sqlite3VdbeFreeCursor(CVdbe *p, CVdbeCursor *pCx)
{
  if (pCx) {
    sqlite3VdbeFreeCursorNN(p,pCx);
  }
}

U0 freeCursorWithCache(CVdbe *p, CVdbeCursor *pCx)
{
  CVdbeTxtBlbCache *pCache = pCx->pCache;
  //assert( pCx->colCache );
  pCx->colCache = 0;
  pCx->pCache = 0;
  if (pCache->pCValue) {
    sqlite3RCStrUnref(pCache->pCValue);
    pCache->pCValue = 0;
  }
  sqlite3DbFree(p->db,pCache);
  sqlite3VdbeFreeCursorNN(p,pCx);
}

U0 sqlite3VdbeFreeCursorNN(CVdbe *p, CVdbeCursor *pCx)
{
  if (pCx->colCache) {
    freeCursorWithCache(p,pCx);
    return;
  }
  switch (pCx->eCurType) {
    case CURTYPE_SORTER:
    {
      sqlite3VdbeSorterClose(p->db,pCx);
      break;
    }
    case CURTYPE_BTREE:
    {
      //assert( pCx->uc.pCursor!=0 );
      sqlite3BtreeCloseCursor(pCx->uc.pCursor);
      break;
    }

  }
}

//Close all cursors in the current frame.
U0 closeCursorsInFrame(CVdbe *p)
{
  I64 i;
  for (i = 0; i < p->nCursor; i++) {
    CVdbeCursor *pC = p->apCsr[i];
    if (pC) {
      sqlite3VdbeFreeCursorNN(p,pC);
      p->apCsr[i] = 0;
    }
  }
}

//Copy the values stored in the VdbeFrame structure to its Vdbe. This
//is used, for example, when a trigger sub-program is halted to restore
//control to the main program.
I32 sqlite3VdbeFrameRestore(CVdbeFrame *pFrame)
{
  CVdbe *v = pFrame->v;
  closeCursorsInFrame(v);
  v->aOp = pFrame->aOp;
  v->nOp = pFrame->nOp;
  v->aMem = pFrame->aMem;
  v->nMem = pFrame->nMem;
  v->apCsr = pFrame->apCsr;
  v->nCursor = pFrame->nCursor;
  v->db->lastRowid = pFrame->lastRowid;
  v->nChange = pFrame->nChange;
  v->db->nChange = pFrame->nDbChange;
  sqlite3VdbeDeleteAuxData(v->db,&v->pAuxData,-1,0);
  v->pAuxData = pFrame->pAuxData;
  pFrame->pAuxData = 0;
  return pFrame->pc;
}

//Close all cursors.
//Also release any dynamic memory held by the VM in the Vdbe.aMem memory
//cell array. This is necessary as the memory cell array may contain
//pointers to VdbeFrame objects, which may in turn contain pointers to
//open cursors.
U0 closeAllCursors(CVdbe *p)
{
  if (p->pFrame) {
    CVdbeFrame *pFrame;
    for (pFrame = p->pFrame; pFrame->pParent; pFrame = pFrame->pParent) {
    }
    sqlite3VdbeFrameRestore(pFrame);
    p->pFrame = 0;
    p->nFrame = 0;
  }
  //assert( p->nFrame==0 );
  closeCursorsInFrame(p);
  releaseMemArray(p->aMem,p->nMem);
  while (p->pDelFrame) {
    CVdbeFrame *pDel = p->pDelFrame;
    p->pDelFrame = pDel->pParent;
    sqlite3VdbeFrameDelete(pDel);
  }

  // Delete any auxdata allocations made by the VM
  if (p->pAuxData) {
    sqlite3VdbeDeleteAuxData(p->db,&p->pAuxData,-1,0);
  }
  //assert( p->pAuxData==0 );
}

//Set the number of result columns that will be returned by this SQL
//statement. This is now set at compile time, rather than during
//execution of the vdbe program so that sqlite3_column_count() can
//be called on an SQL statement before sqlite3_step().
U0 sqlite3VdbeSetNumCols(CVdbe *p, I32 nResColumn)
{
  I64 n;
  Csqlite3 *db = p->db;

  if (p->nResAlloc) {
    releaseMemArray(p->aColName,p->nResAlloc*COLNAME_N);
    sqlite3DbFree(db,p->aColName);
  }
  n = nResColumn*COLNAME_N;
  p->nResAlloc = nResColumn & 0xFFFF;
  p->nResColumn = p->nResAlloc;
  p->aColName = sqlite3DbMallocRawNN(db,sizeof(CMem)*n)(CMem *);
  if (p->aColName == 0) {
    return;
  }
  initMemArray(p->aColName,n,db,MEM_Null);
}

//Set the name of the idx'th column to be returned by the SQL statement.
//zName must be a pointer to a nul terminated string.
//This call must be made after a call to sqlite3VdbeSetNumCols().
//The final parameter, xDel, must be one of SQLITE_DYNAMIC, SQLITE_STATIC
//or SQLITE_TRANSIENT. If it is SQLITE_DYNAMIC, then the buffer pointed
//to by zName will be freed by sqlite3DbFree() when the vdbe is destroyed.
I32 sqlite3VdbeSetColName(CVdbe *p, I32 idx, I32 var, U8 *zName, U0 (*xDel)(U8 *p0))
{
  I64 rc;
  CMem *pColName;
  //assert( idx<p->nResAlloc );
  //assert( var<COLNAME_N );
  if (p->db->mallocFailed) {
    //assert( !zName || xDel!=SQLITE_DYNAMIC );
    return SQLITE_NOMEM_BKPT;
  }
  //assert( p->aColName!=0 );
  pColName = &p->aColName[idx + var*p->nResAlloc];
  rc = sqlite3VdbeMemSetText(pColName,zName,-1,xDel);
  //assert( rc!=0 || !zName || (pColName->flags&MEM_Term)!=0 );
  return rc;
}

//A read or write transaction may or may not be active on database handle
//db. If a transaction is active, commit it. If there is a
//write-transaction spanning more than one database file, this routine
//takes care of the super-journal trickery.
I32 vdbeCommit(Csqlite3 *db, CVdbe *p)
{
  I64 i;
  I64 nTrans = 0;
  // Number of databases with an active write-transaction
  //that are candidates for a two-phase commit using a
  //super-journal
  I64 rc = SQLITE_OK;
  I64 needXcommit = 0;

  // With this option, sqlite3VtabSync() is defined to be simply
  //SQLITE_OK so p is not used.

  // Before doing anything else, call the xSync() callback for any
  //virtual module tables written in this transaction. This has to
  //be done before determining whether a super-journal file is
  //required, as an xSync() callback may add an attached database
  //to the transaction.
  rc = 0;

  // This loop determines (a) if the commit hook should be invoked and
  //(b) how many database files have open write transactions, not
  //including the temp database. (b) is important because if more than
  //one database file has an open write transaction, a super-journal
  //file is required for an atomic commit.
  for (i = 0; rc == SQLITE_OK && i < db->nDb; i++) {
    CBtree *pBt = db->aDb[i].pBt;
    if (sqlite3BtreeTxnState(pBt) == SQLITE_TXN_WRITE) {
      // Whether or not a database might need a super-journal depends upon
      //its journal mode (among other things).  This matrix determines which
      //journal modes use a super-journal and which do not
      CPager *pPager;  //Pager associated with pBt
      needXcommit = 1;
      pPager = sqlite3BtreePager(pBt);
      if (db->aDb[i].safety_level != PAGER_SYNCHRONOUS_OFF &&
          vdbeCommit_aMJNeeded[sqlite3PagerGetJournalMode(pPager)] &&
              sqlite3PagerIsMemdb(pPager) == 0) {
        //assert( i!=1 );
        nTrans++;
      }
      rc = sqlite3PagerExclusiveLock(pPager);
    }
  }
  if (rc != SQLITE_OK) {
    return rc;
  }

  // If there are any write-transactions at all, invoke the commit hook
  if (needXcommit && db->xCommitCallback) {
    rc = db->xCommitCallback(db->pCommitArg);
    if (rc) {
      return SQLITE_CONSTRAINT_COMMITHOOK;
    }
  }

  // The simple case - no more than one database file (not counting the
  //TEMP database) has a transaction active.   There is no need for the
  //super-journal.

  //If the return value of sqlite3BtreeGetFilename() is a zero length
  //string, it means the main database is :memory: or a temp file.  In
  //that case we do not support atomic multi-file commits, so use the
  //simple case then too.
  if (0 == sqlite3Strlen30(sqlite3BtreeGetFilename(db->aDb[0].pBt)) || nTrans <= 1) {
    if (needXcommit) {
      for (i = 0; rc == SQLITE_OK && i < db->nDb; i++) {
        pBt = db->aDb[i].pBt;
        if (sqlite3BtreeTxnState(pBt) >= SQLITE_TXN_WRITE) {
          rc = sqlite3BtreeCommitPhaseOne(pBt,0);
        }
      }
    }

    // Do the commit only if all databases successfully complete phase 1.
    //If one of the BtreeCommitPhaseOne() calls fails, this indicates an
    //IO error while deleting or truncating a journal file. It is unlikely,
    //but could happen. In this case abandon processing and return the error.
    for (i = 0; rc == SQLITE_OK && i < db->nDb; i++) {
      pBt = db->aDb[i].pBt;
      I64 txn = sqlite3BtreeTxnState(pBt);
      if (txn != SQLITE_TXN_NONE) {
        //assert( needXcommit || txn==SQLITE_TXN_READ );
        rc = sqlite3BtreeCommitPhaseTwo(pBt,0);
      }
    }
    if (rc == SQLITE_OK) {
    }
  } else {
    // The complex case - There is a multi-file write-transaction active.
    //This requires a super-journal file to ensure the transaction is
    //committed atomically.
    Csqlite3_vfs *pVfs = db->pVfs;
    U8 *zSuper = 0;  //File-name for the super-journal
    U8 *zMainFile = sqlite3BtreeGetFilename(db->aDb[0].pBt);
    Csqlite3_file *pSuperJrnl = 0;
    I64 offset_ = 0;
    I32 res;
    I64 retryCount = 0;
    I64 nMainFile;

    // Select a super-journal file name
    nMainFile = sqlite3Strlen30(zMainFile);
    zSuper = sqlite3MPrintf(db,"%.4c%s%.16c",0,zMainFile,0);
    if (zSuper == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    zSuper += 4;
    do {
      U32 iRandom;
      if (retryCount) {
        if (retryCount > 100) {
          sqlite3_log(SQLITE_FULL,"MJ delete: %s",zSuper);
          sqlite3OsDelete(pVfs,zSuper,0);
          break;
        } else if (retryCount == 1) {
          sqlite3_log(SQLITE_FULL,"MJ collide: %s",zSuper);
        }
      }
      retryCount++;
      sqlite3_randomness(4,&iRandom);
      sqlite3_snprintf(13,&zSuper[nMainFile],"-mj%06X9%02X",(iRandom >> 8) & 0xffffff,
          iRandom & 0xff);
      // The antipenultimate character of the super-journal name must
      //be "9" to avoid name collisions when using 8+3 filenames.
      //assert( zSuper[sqlite3Strlen30(zSuper)-3]=='9' );
      rc = sqlite3OsAccess(pVfs,zSuper,SQLITE_ACCESS_EXISTS,&res);
    } while (rc == SQLITE_OK && res);
    if (rc == SQLITE_OK) {
      // Open the super-journal.
      rc = sqlite3OsOpenMalloc(pVfs,zSuper,&pSuperJrnl,
          SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_SUPER_JOURNAL,0);
    }
    if (rc != SQLITE_OK) {
      sqlite3DbFree(db,zSuper - 4);
      return rc;
    }

    // Write the name of each database file in the transaction into the new
    //super-journal file. If an error occurs at this point close
    //and delete the super-journal file. All the individual journal files
    //still have 'null' as the super-journal pointer, so they will roll
    //back independently if a failure occurs.
    for (i = 0; i < db->nDb; i++) {
      pBt = db->aDb[i].pBt;
      if (sqlite3BtreeTxnState(pBt) == SQLITE_TXN_WRITE) {
        U8 *zFile = sqlite3BtreeGetJournalname(pBt);
        if (zFile == 0) {
          continue;  //Ignore TEMP and :memory: databases
        }
        //assert( zFile[0]!=0 );
        rc = sqlite3OsWrite(pSuperJrnl,zFile,sqlite3Strlen30(zFile) + 1,offset_);
        offset_ += sqlite3Strlen30(zFile) + 1;
        if (rc != SQLITE_OK) {
          sqlite3OsCloseFree(pSuperJrnl);
          sqlite3OsDelete(pVfs,zSuper,0);
          sqlite3DbFree(db,zSuper - 4);
          return rc;
        }
      }
    }

    // Sync the super-journal file. If the IOCAP_SEQUENTIAL device
    //flag is set this is not required.
    if (0 == (sqlite3OsDeviceCharacteristics(pSuperJrnl) & SQLITE_IOCAP_SEQUENTIAL) &&
        SQLITE_OK != (rc = sqlite3OsSync(pSuperJrnl,SQLITE_SYNC_NORMAL))) {
      sqlite3OsCloseFree(pSuperJrnl);
      sqlite3OsDelete(pVfs,zSuper,0);
      sqlite3DbFree(db,zSuper - 4);
      return rc;
    }

    // Sync all the db files involved in the transaction. The same call
    //sets the super-journal pointer in each individual journal. If
    //an error occurs here, do not delete the super-journal file.

    //If the error occurs during the first call to
    //sqlite3BtreeCommitPhaseOne(), then there is a chance that the
    //super-journal file will be orphaned. But we cannot delete it,
    //in case the super-journal file name was written into the journal
    //file before the failure occurred.
    for (i = 0; rc == SQLITE_OK && i < db->nDb; i++) {
      pBt = db->aDb[i].pBt;
      if (pBt) {
        rc = sqlite3BtreeCommitPhaseOne(pBt,zSuper);
      }
    }
    sqlite3OsCloseFree(pSuperJrnl);
    //assert( rc!=SQLITE_BUSY );
    if (rc != SQLITE_OK) {
      sqlite3DbFree(db,zSuper - 4);
      return rc;
    }

    // Delete the super-journal file. This commits the transaction. After
    //doing this the directory is synced again before any individual
    //transaction files are deleted.
    rc = sqlite3OsDelete(pVfs,zSuper,1);
    sqlite3DbFree(db,zSuper - 4);
    zSuper = 0;
    if (rc) {
      return rc;
    }

    // All files and directories have already been synced, so the following
    //calls to sqlite3BtreeCommitPhaseTwo() are only closing files and
    //deleting or truncating journals. If something goes wrong while
    //this is happening we don't really care. The integrity of the
    //transaction is already guaranteed, but some stray 'cold' journals
    //may be lying around. Returning an error code won't help matters.
    sqlite3BeginBenignMalloc();
    for (i = 0; i < db->nDb; i++) {
      pBt = db->aDb[i].pBt;
      if (pBt) {
        sqlite3BtreeCommitPhaseTwo(pBt,1);
      }
    }
    sqlite3EndBenignMalloc();

  }

  no_warn p;
  return rc;
}

//Return a bitmask of all schemas referenced by active VDBEs, other
//than pExcept.
U0 sqlite3VdbeSchemaInUse(Csqlite3 *db, CVdbe *pExcept, U32 *pM)
{
  CVdbe *p;
  U32 m;
  m = 0;
  for (p = db->pVdbe; p; p = p->pVNext) {
    if (p == pExcept) {
      continue;
    }
    if (p->eVdbeState != VDBE_RUN_STATE) {
      continue;
    }
    m |= p->btreeMask;
  }
  MemCpy(pM,&m,4);
}

//If the Vdbe passed as the first argument opened a statement-transaction,
//close it now. Argument eOp must be either SAVEPOINT_ROLLBACK or
//SAVEPOINT_RELEASE. If it is SAVEPOINT_ROLLBACK, then the statement
//transaction is rolled back. If eOp is SAVEPOINT_RELEASE, then the
//statement transaction is committed.
//If an IO error occurs, an SQLITE_IOERR_XXX error code is returned.
//Otherwise SQLITE_OK.
I32 sqlite3VdbeCloseStatement(CVdbe *p, I32 eOp)
{
  Csqlite3 *db = p->db;
  I64 rc = SQLITE_OK;
  I64 i;
  I64 iSavepoint = p->iStatement - 1;

  //assert( eOp==SAVEPOINT_ROLLBACK || eOp==SAVEPOINT_RELEASE);
  //assert( db->nStatement>0 );
  //assert( p->iStatement==(db->nStatement+db->nSavepoint) );

  for (i = 0; i < db->nDb; i++) {
    I64 rc2 = SQLITE_OK;
    CBtree *pBt = db->aDb[i].pBt;
    if (pBt) {
      if (eOp == SAVEPOINT_ROLLBACK) {
        rc2 = sqlite3BtreeSavepoint(pBt,SAVEPOINT_ROLLBACK,iSavepoint);
      }
      if (rc2 == SQLITE_OK) {
        rc2 = sqlite3BtreeSavepoint(pBt,SAVEPOINT_RELEASE,iSavepoint);
      }
      if (rc == SQLITE_OK) {
        rc = rc2;
      }
    }
  }
  db->nStatement--;
  p->iStatement = 0;

  if (rc == SQLITE_OK) {
    if (eOp == SAVEPOINT_ROLLBACK) {
      rc = 0;
    }
    if (rc == SQLITE_OK) {
      rc = 0;
    }
  }

  // If the statement transaction is being rolled back, also restore the
  //database handles deferred constraint counter to the value it had when
  //the statement transaction was opened.
  if (eOp == SAVEPOINT_ROLLBACK) {
    db->nDeferredCons = p->nStmtDefCons;
    db->nDeferredImmCons = p->nStmtDefImmCons;
  }
  if (sqlite3FaultSim(203)) {
    return SQLITE_IOERR_WRITE;
  }
  return rc;
}

I32 sqlite3VdbeCloseStatementIfNeeded(CVdbe *p, I32 eOp)
{
  if (p->db->nStatement && p->iStatement) {
    return sqlite3VdbeCloseStatement(p,eOp);
  }
  return SQLITE_OK;
}

//These functions are called when a transaction opened by the database
//handle associated with the VM passed as an argument is about to be
//committed. If there are outstanding foreign key constraint violations
//return an error code. Otherwise, SQLITE_OK.
//If there are outstanding FK violations and this function returns
//non-zero, set the result of the VM to SQLITE_CONSTRAINT_FOREIGNKEY
//and write an error message to it.
I32 vdbeFkError(CVdbe *p)
{
  p->rc = SQLITE_CONSTRAINT_FOREIGNKEY;
  p->errorAction = OE_Abort;
  sqlite3VdbeError(p,"FOREIGN KEY constraint failed");
  if ((p->prepFlags & SQLITE_PREPARE_SAVESQL) == 0) {
    return SQLITE_ERROR;
  }
  return SQLITE_CONSTRAINT_FOREIGNKEY;
}

I32 sqlite3VdbeCheckFkImmediate(CVdbe *p)
{
  if (p->nFkConstraint == 0) {
    return SQLITE_OK;
  }
  return vdbeFkError(p);
}

I32 sqlite3VdbeCheckFkDeferred(CVdbe *p)
{
  Csqlite3 *db = p->db;
  if (db->nDeferredCons + db->nDeferredImmCons == 0) {
    return SQLITE_OK;
  }
  return vdbeFkError(p);
}

//This routine is called the when a VDBE tries to halt.  If the VDBE
//has made changes and is in autocommit mode, then commit those
//changes.  If a rollback is needed, then do the rollback.
//This routine is the only way to move the sqlite3eOpenState of a VM from
//SQLITE_STATE_RUN to SQLITE_STATE_HALT.  It is harmless to
//call this on a VM that is in the SQLITE_STATE_HALT state.
//Return an error code.  If the commit could not complete because of
//lock contention, return SQLITE_BUSY.  If SQLITE_BUSY is returned, it
//means the close did not happen and needs to be repeated.
I32 sqlite3VdbeHalt(CVdbe *p)
{
  I64 sq_t1;
  I64 rc;  //Used to store transient return codes
  Csqlite3 *db = p->db;

  // This function contains the logic that determines if a statement or
  //transaction will be committed or rolled back as a result of the
  //execution of this virtual machine.

  //If any of the following errors occur:

  //    SQLITE_NOMEM
  //    SQLITE_IOERR
  //    SQLITE_FULL
  //    SQLITE_INTERRUPT

  //Then the internal cache might have been left in an inconsistent
  //state.  We need to rollback the statement transaction, if there is
  //one, or the complete transaction if there is no statement transaction.

  //An SQLITE_TOOBIG error is also treated as a special error.  It can
  //occur after some changes have already been made by the statement, for
  //example when the key for a second index is too big.  So roll back the
  //statement transaction if there is one, or else the complete transaction.

  //assert( p->eVdbeState==VDBE_RUN_STATE );
  if (db->mallocFailed) {
    p->rc = SQLITE_NOMEM_BKPT;
  }
  closeAllCursors(p);

  // No commit or rollback needed if the program never started or if the
  //SQL statement does not read or write a database file.
  if (p->bIsReader) {
    I64 mrc;  //Primary error code from p->rc
    I64 eStatementOp = 0;
    I64 isSpecialError;  //Set to true if a 'special' error

    // Lock all btrees used by the statement

    // Check for one of the special errors
    if (p->rc) {
      mrc = p->rc & 0xff;
      if (mrc == SQLITE_NOMEM || mrc == SQLITE_IOERR || mrc == SQLITE_INTERRUPT ||
          mrc == SQLITE_FULL || mrc == SQLITE_TOOBIG) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      isSpecialError = sq_t1;
    } else {
      mrc = isSpecialError = 0;
    }
    if (isSpecialError) {
      // If the query was read-only and the error code is SQLITE_INTERRUPT
      //or SQLITE_TOOBIG, no rollback is necessary. Otherwise, at least a
      //savepoint transaction must be rolled back to restore the database
      //to a consistent state.

      //Even if the statement is read-only, it is important to perform
      //a statement or transaction rollback operation. If the error
      //occurred while writing to the journal, sub-journal or database
      //file as part of an effort to free up cache space (see function
      //pagerStress() in pager.c), the rollback is required to restore
      //the pager to a consistent state.
      if (!p->readOnly || (mrc != SQLITE_INTERRUPT && mrc != SQLITE_TOOBIG)) {
        if ((mrc == SQLITE_NOMEM || mrc == SQLITE_FULL || mrc == SQLITE_TOOBIG) &&
            p->usesStmtJournal) {
          eStatementOp = SAVEPOINT_ROLLBACK;
        } else {
          // We are forced to roll back the active transaction. Before doing
          //so, abort any other statements this handle currently has active.
          sqlite3RollbackAll(db,SQLITE_ABORT_ROLLBACK);
          sqlite3CloseSavepoints(db);
          db->autoCommit = 1;
          p->nChange = 0;
        }
      }
    }

    // Check for immediate foreign key violations.
    if (p->rc == SQLITE_OK || (p->errorAction == OE_Fail && !isSpecialError)) {
      sqlite3VdbeCheckFkImmediate(p);
    }

    // If the auto-commit flag is set and this is the only active writer
    //VM, then we do either a commit or rollback of the current transaction.

    //Note: This block also runs if one of the special errors handled
    //above has occurred.
    if (!0 && db->autoCommit && db->nVdbeWrite == (p->readOnly == 0)) {
      if (p->rc == SQLITE_OK || (p->errorAction == OE_Fail && !isSpecialError)) {
        rc = sqlite3VdbeCheckFkDeferred(p);
        if (rc != SQLITE_OK) {
          if (p->readOnly) {
            return SQLITE_ERROR;
          }
          rc = SQLITE_CONSTRAINT_FOREIGNKEY;
        } else if (db->flags & SQLITE_CorruptRdOnly) {
          rc = SQLITE_CORRUPT;
          db->flags &= 0xFFFFFFFDFFFFFFFF;
        } else {
          // The auto-commit flag is true, the vdbe program was successful
          //or hit an 'OR FAIL' constraint and there are no deferred foreign
          //key constraints to hold up the transaction. This means a commit
          //is required.
          rc = vdbeCommit(db,p);
        }
        if (rc == SQLITE_BUSY && p->readOnly) {
          return SQLITE_BUSY;
        } else if (rc != SQLITE_OK) {
          sqlite3SystemError(db,rc);
          p->rc = rc;
          sqlite3RollbackAll(db,SQLITE_OK);
          p->nChange = 0;
        } else {
          db->nDeferredCons = 0;
          db->nDeferredImmCons = 0;
          db->flags &= 0xFFFFFFFFFFF7FFFF;
          sqlite3CommitInternalChanges(db);
        }
      } else if (p->rc == SQLITE_SCHEMA && db->nVdbeActive > 1) {
        p->nChange = 0;
      } else {
        sqlite3RollbackAll(db,SQLITE_OK);
        p->nChange = 0;
      }
      db->nStatement = 0;
    } else if (eStatementOp == 0) {
      if (p->rc == SQLITE_OK || p->errorAction == OE_Fail) {
        eStatementOp = SAVEPOINT_RELEASE;
      } else if (p->errorAction == OE_Abort) {
        eStatementOp = SAVEPOINT_ROLLBACK;
      } else {
        sqlite3RollbackAll(db,SQLITE_ABORT_ROLLBACK);
        sqlite3CloseSavepoints(db);
        db->autoCommit = 1;
        p->nChange = 0;
      }
    }

    // If eStatementOp is non-zero, then a statement transaction needs to
    //be committed or rolled back. Call sqlite3VdbeCloseStatementIfNeeded()
    //to do so. If this operation returns an error, and the current
    //statement error code is SQLITE_OK or SQLITE_CONSTRAINT, then
    //promote the current statement error code.
    if (eStatementOp) {
      rc = sqlite3VdbeCloseStatementIfNeeded(p,eStatementOp);
      if (rc) {
        if (p->rc == SQLITE_OK || (p->rc & 0xff) == SQLITE_CONSTRAINT) {
          p->rc = rc;
          sqlite3DbFree(db,p->zErrMsg);
          p->zErrMsg = 0;
        }
        sqlite3RollbackAll(db,SQLITE_ABORT_ROLLBACK);
        sqlite3CloseSavepoints(db);
        db->autoCommit = 1;
        p->nChange = 0;
      }
    }

    // If this was an INSERT, UPDATE or DELETE and no statement transaction
    //has been rolled back, update the database connection change-counter.
    if (p->changeCntOn) {
      if (eStatementOp != SAVEPOINT_ROLLBACK) {
        sqlite3VdbeSetChanges(db,p->nChange);
      } else {
        sqlite3VdbeSetChanges(db,0);
      }
      p->nChange = 0;
    }

    // Release the locks
  }

  // We have successfully halted and closed the VM.  Record this fact.
  db->nVdbeActive--;
  if (!p->readOnly) {
    db->nVdbeWrite--;
  }
  if (p->bIsReader) {
    db->nVdbeRead--;
  }
  //assert( db->nVdbeActive>=db->nVdbeRead );
  //assert( db->nVdbeRead>=db->nVdbeWrite );
  //assert( db->nVdbeWrite>=0 );
  p->eVdbeState = VDBE_HALT_STATE;
  if (db->mallocFailed) {
    p->rc = SQLITE_NOMEM_BKPT;
  }

  // If the auto-commit flag is set to true, then any locks that were held
  //by connection db have now been released. Call sqlite3ConnectionUnlocked()
  //to invoke any required unlock-notify callbacks.
  if (db->autoCommit) {
  }

  // Do any pending schema resets that were deferred because multiple
  //VDBEs where active at the same time.
  if (db->bPendingSchemaReset && db->nVdbeActive == 0) {
    sqlite3ResetOneSchema(db,-1,0);
  }

  //assert( db->nVdbeActive>0 || db->autoCommit==0 || db->nStatement==0 );
  if (p->rc == SQLITE_BUSY) {
    return SQLITE_BUSY;
  }
  return SQLITE_OK;
}

//Each VDBE holds the result of the most recent sqlite3_step() call
//in p->rc.  This routine sets that result back to SQLITE_OK.
U0 sqlite3VdbeResetStepResult(CVdbe *p)
{
  p->rc = SQLITE_OK;
}

//Copy the error code and error message belonging to the VDBE passed
//as the first argument to its database handle (so that they will be
//returned by calls to sqlite3_errcode() and sqlite3_errmsg()).
//This function does not clear the VDBE error code or message, just
//copies them to the database handle.
I32 sqlite3VdbeTransferError(CVdbe *p)
{
  Csqlite3 *db = p->db;
  I64 rc = p->rc;
  if (p->zErrMsg) {
    db->bBenignMalloc++;
    sqlite3BeginBenignMalloc();
    if (db->pErr == 0) {
      db->pErr = sqlite3ValueNew(db);
    }
    sqlite3ValueSetStr(db->pErr,-1,p->zErrMsg,SQLITE_UTF8,SQLITE_TRANSIENT);
    sqlite3EndBenignMalloc();
    db->bBenignMalloc--;
  } else if (db->pErr) {
    sqlite3ValueSetNull(db->pErr);
  }
  db->errCode = rc;
  db->errByteOffset = -1;
  return rc;
}

//Clean up a VDBE after execution but do not delete the VDBE just yet.
//Write any error messages into *pzErrMsg.  Return the result code.
//After this routine is run, the VDBE should be ready to be executed
//again.
//To look at it another way, this routine resets the state of the
//virtual machine from VDBE_RUN_STATE or VDBE_HALT_STATE back to
//VDBE_READY_STATE.
I32 sqlite3VdbeReset(CVdbe *p)
{
  Csqlite3 *db;
  db = p->db;

  // If the VM did not run to completion or if it encountered an
  //error, then it might not have been halted properly.  So halt
  //it now.
  if (p->eVdbeState == VDBE_RUN_STATE) {
    sqlite3VdbeHalt(p);
  }

  // If the VDBE has been run even partially, then transfer the error code
  //and error message from the VDBE into the main database structure.  But
  //if the VDBE has just been set to run but has not actually executed any
  //instructions yet, leave the main database error information unchanged.
  if (p->pc >= 0) {
    if (db->pErr || p->zErrMsg) {
      sqlite3VdbeTransferError(p);
    } else {
      db->errCode = p->rc;
    }
  }

  // Reset register contents and reclaim error message memory.

  if (p->zErrMsg) {
    sqlite3DbFree(db,p->zErrMsg);
    p->zErrMsg = 0;
  }
  p->pResultRow = 0;

  // Save profiling information from this VDBE run.

  return p->rc & db->errMask;
}

//Clean up and delete a VDBE after execution.  Return an integer which is
//the result code.  Write any error message text into *pzErrMsg.
I32 sqlite3VdbeFinalize(CVdbe *p)
{
  I64 rc = SQLITE_OK;
  //assert( VDBE_RUN_STATE>VDBE_READY_STATE );
  //assert( VDBE_HALT_STATE>VDBE_READY_STATE );
  //assert( VDBE_INIT_STATE<VDBE_READY_STATE );
  if (p->eVdbeState >= VDBE_READY_STATE) {
    rc = sqlite3VdbeReset(p);
    //assert( (rc & p->db->errMask)==rc );
  }
  sqlite3VdbeDelete(p);
  return rc;
}

//If parameter iOp is less than zero, then invoke the destructor for
//all auxiliary data pointers currently cached by the VM passed as
//the first argument.
//Or, if iOp is greater than or equal to zero, then the destructor is
//only invoked for those auxiliary data pointers created by the user
//function invoked by the OP_Function opcode at instruction iOp of
//VM pVdbe, and only then if:
//   * the associated function parameter is the 32nd or later (counting
//     from left to right), or
//   * the corresponding bit in argument mask is clear (where the first
//     function parameter corresponds to bit 0 etc.).
U0 sqlite3VdbeDeleteAuxData(Csqlite3 *db, CAuxData **pp, I32 iOp, I32 mask)
{
  while (*pp) {
    CAuxData *pAux = *pp;
    if (iOp < 0 || (pAux->iAuxOp == iOp && pAux->iAuxArg >= 0 && (pAux->iAuxArg > 31 ||
        !(mask & 0xFFFFFFFF & ((1 << pAux->iAuxArg) & 0xFFFFFFFF))))) {
      if (pAux->xDeleteAux) {
        pAux->xDeleteAux(pAux->pAux);
      }
      *pp = pAux->pNextAux;
      sqlite3DbFree(db,pAux);
    } else {
      pp = &pAux->pNextAux;
    }
  }
}

//Free all memory associated with the Vdbe passed as the second argument,
//except for object itself, which is preserved.
//The difference between this function and sqlite3VdbeDelete() is that
//VdbeDelete() also unlinks the Vdbe from the list of VMs associated with
//the database connection and frees the object itself.
U0 sqlite3VdbeClearObject(Csqlite3 *db, CVdbe *p)
{
  CSubProgram *pSub;
  CSubProgram *pNext;
  //assert( db!=0 );
  //assert( p->db==0 || p->db==db );
  if (p->aColName) {
    releaseMemArray(p->aColName,p->nResAlloc*COLNAME_N);
    sqlite3DbNNFreeNN(db,p->aColName);
  }
  for (pSub = p->pProgram; pSub; pSub = pNext) {
    pNext = pSub->pNext;
    vdbeFreeOpArray(db,pSub->aOp,pSub->nOp);
    sqlite3DbFree(db,pSub);
  }
  if (p->eVdbeState != VDBE_INIT_STATE) {
    releaseMemArray(p->aVar,p->nVar);
    if (p->pVList) {
      sqlite3DbNNFreeNN(db,p->pVList);
    }
    if (p->pFree) {
      sqlite3DbNNFreeNN(db,p->pFree);
    }
  }
  vdbeFreeOpArray(db,p->aOp,p->nOp);
  if (p->zSql) {
    sqlite3DbNNFreeNN(db,p->zSql);
  }

}

//Delete an entire VDBE.
U0 sqlite3VdbeDelete(CVdbe *p)
{
  Csqlite3 *db;

  //assert( p!=0 );
  db = p->db;
  //assert( db!=0 );
  //assert( sqlite3_mutex_held(db->mutex) );
  sqlite3VdbeClearObject(db,p);
  if (db->pnBytesFreed == 0) {
    //assert( p->ppVPrev!=0 );
    *p->ppVPrev = p->pVNext;
    if (p->pVNext) {
      p->pVNext->ppVPrev = p->ppVPrev;
    }
  }
  sqlite3DbNNFreeNN(db,p);
}

//The cursor "p" has a pending seek operation that has not yet been
//carried out.  Seek the cursor now.  If an error occurs, return
//the appropriate error code.
I32 sqlite3VdbeFinishMoveto(CVdbeCursor *p)
{
  I32 res;
  I64 rc;

  //assert( p->deferredMoveto );
  //assert( p->isTable );
  //assert( p->eCurType==CURTYPE_BTREE );
  rc = sqlite3BtreeTableMoveto(p->uc.pCursor,p->movetoTarget,0,&res);
  if (rc) {
    return rc;
  }
  if (res != 0) {
    return sqlite3CorruptError(92873);
  }

  p->deferredMoveto = 0;
  p->cacheStatus = CACHE_STALE;
  return SQLITE_OK;
}

//Something has moved cursor "p" out of place.  Maybe the row it was
//pointed to was deleted out from under it.  Or maybe the btree was
//rebalanced.  Whatever the cause, try to restore "p" to the place it
//is supposed to be pointing.  If the row was deleted out from under the
//cursor, set the cursor to point to a NULL row.
I32 sqlite3VdbeHandleMovedCursor(CVdbeCursor *p)
{
  I32 isDifferentRow;
  I64 rc;
  //assert( p->eCurType==CURTYPE_BTREE );
  //assert( p->uc.pCursor!=0 );
  //assert( sqlite3BtreeCursorHasMoved(p->uc.pCursor) );
  rc = sqlite3BtreeCursorRestore(p->uc.pCursor,&isDifferentRow);
  p->cacheStatus = CACHE_STALE;
  if (p->colCache) {
    p->pCache->cacheStatus = CACHE_STALE;
  }
  if (isDifferentRow) {
    p->nullRow = 1;
  }
  return rc;
}

//Check to ensure that the cursor is valid.  Restore the cursor
//if need be.  Return any I/O error from the restore operation.
I32 sqlite3VdbeCursorRestore(CVdbeCursor *p)
{
  //assert( p->eCurType==CURTYPE_BTREE || IsNullCursor(p) );
  if (sqlite3BtreeCursorHasMoved(p->uc.pCursor)) {
    return sqlite3VdbeHandleMovedCursor(p);
  }
  return SQLITE_OK;
}

//Return the length of the data corresponding to the supplied serial-type.
U32 sqlite3VdbeSerialTypeLen(U32 serial_type)
{
  if (serial_type >= 128) {
    return ((serial_type - 12) & 0xFFFFFFFF)/2;
  } else {
    //assert( serial_type<12
    //            || sqlite3SmallTypeSizes[serial_type]==(serial_type - 12)/2 );
    return sqlite3SmallTypeSizes[serial_type];
  }
}

U8 sqlite3VdbeOneByteSerialTypeLen(U8 serial_type)
{
  //assert( serial_type<128 );
  return sqlite3SmallTypeSizes[serial_type];
}

//Deserialize the REAL number pointed to by buf and store it in pMem.
I32 sqlite3VdbeSerialGet7(U8 *buf, CMem *pMem)
{
  // EVIDENCE-OF: R-57343-49114 Value is a big-endian IEEE 754-2008 64-bit
  //floating point number.
  U64 x = sqlite3Get8byte(buf);
  //assert( sizeof(x)==8 && sizeof(pMem->u.r)==8 );
  MemCpy(&pMem->u.r,&x,8);
  if ((x & (2047 << 52)) == (2047 << 52) && (x & ((1 << 52) - 1)) != 0) {
    pMem->flags = MEM_Null;
    return 1;
  }
  pMem->flags = MEM_Real;
  return 0;
}

//Deserialize the data blob pointed to by buf as serial type serial_type
//and store the result in pMem.
//Similar code is found in the implementation of the OP_Column opcode.
U0 sqlite3VdbeSerialGet(U8 *buf, U32 serial_type, CMem *pMem)
{
  switch (serial_type) {
    case 10:
    {
      // Internal use only: NULL with virtual table
      //UPDATE no-change flag set
      pMem->flags = MEM_Null | MEM_Zero;
      pMem->n = 0;
      pMem->u.nZero = 0;
      return;
    }
    case 11:  //Reserved for future use
    case 0:
    {
      // Null
      // EVIDENCE-OF: R-24078-09375 Value is a NULL.
      pMem->flags = MEM_Null;
      return;
    }
    case 1:
    {
      // EVIDENCE-OF: R-44885-25196 Value is an 8-bit twos-complement
      //integer.
      pMem->u.i = SqI8(buf[0]);
      pMem->flags = MEM_Int;
      return;
    }
    case 2:
    {
      // 2-byte signed integer
      // EVIDENCE-OF: R-49794-35026 Value is a big-endian 16-bit
      //twos-complement integer.
      pMem->u.i = (256*SqI8(buf[0])) | buf[1];
      pMem->flags = MEM_Int;
      return;
    }
    case 3:
    {
      // 3-byte signed integer
      // EVIDENCE-OF: R-37839-54301 Value is a big-endian 24-bit
      //twos-complement integer.
      pMem->u.i = (65536*SqI8(buf[0])) | (buf[1] << 8) | buf[2];
      pMem->flags = MEM_Int;
      return;
    }
    case 4:
    {
      // 4-byte signed integer
      // EVIDENCE-OF: R-01849-26079 Value is a big-endian 32-bit
      //twos-complement integer.
      pMem->u.i = SqI32(((buf[0] << 24) & 0xFFFFFFFF) | (buf[1] << 16) | (buf[2] << 8) | buf[3]);

      pMem->flags = MEM_Int;
      return;
    }
    case 5:
    {
      // 6-byte signed integer
      // EVIDENCE-OF: R-50385-09674 Value is a big-endian 48-bit
      //twos-complement integer.
      pMem->u.i = ((((buf + 2)[0] << 24) & 0xFFFFFFFF) | ((buf + 2)[1] << 16) | ((buf + 2)[2] << 8) | (buf + 2)[3]) + 0x100000000*((256*SqI8(buf[0])) | buf[1]);
      pMem->flags = MEM_Int;
      return;
    }
    case 6:
    {
      // 8-byte signed integer
      // EVIDENCE-OF: R-29851-52272 Value is a big-endian 64-bit
      //twos-complement integer.
      pMem->u.i = sqlite3Get8byte(buf);
      pMem->flags = MEM_Int;
      return;
    }
    case 7:
    {
      // IEEE floating point
      sqlite3VdbeSerialGet7(buf,pMem);
      return;
    }
    case 8:  //Integer 0
    case 9:
    {
      // Integer 1
      // EVIDENCE-OF: R-12976-22893 Value is the integer 0.
      // EVIDENCE-OF: R-18143-12121 Value is the integer 1.
      pMem->u.i = (serial_type - 8) & 0xFFFFFFFF;
      pMem->flags = MEM_Int;
      return;
    }
    default:
    {
      // EVIDENCE-OF: R-14606-31564 Value is a BLOB that is (N-12)/2 bytes in
      //length.
      //EVIDENCE-OF: R-28401-00140 Value is a string in the text encoding and
      //(N-13)/2 bytes in length.
      pMem->z = buf;
      pMem->n = ((serial_type - 12) & 0xFFFFFFFF)/2;
      pMem->flags = sqlite3VdbeSerialGet_aFlag[serial_type & 1];
      return;
    }
  }
  return;
}

//Allocate sufficient space for an UnpackedRecord structure large enough
//to hold a decoded index record for pKeyInfo.
//The space is allocated using sqlite3DbMallocRaw().  If an OOM error
//occurs, NULL is returned.
CUnpackedRecord *sqlite3VdbeAllocUnpackedRecord(CKeyInfo *pKeyInfo)
{
  CUnpackedRecord *p;  //Unpacked record to return
  U64 nByte;  //Number of bytes required for *p
  //assert( sizeof(UnpackedRecord) + sizeof(Mem)*65536 < 0x7fffffff );
  nByte = sizeof(CUnpackedRecord) + sizeof(CMem)*(pKeyInfo->nKeyField + 1);
  p = sqlite3DbMallocRaw(pKeyInfo->db,nByte)(CUnpackedRecord *);
  if (!p) {
    return 0;
  }
  p->aMem = (&p(U8 *)[sizeof(CUnpackedRecord)])(CMem *);
  p->pKeyInfo = pKeyInfo;
  p->nField = pKeyInfo->nKeyField + 1;
  return p;
}

//Given the nKey-byte encoding of a record in pKey[], populate the
//UnpackedRecord structure indicated by the fourth argument with the
//contents of the decoded record.
U0 sqlite3VdbeRecordUnpack(I32 nKey, U8 *pKey, CUnpackedRecord *p)
{
  I64 sq_t1;
  I64 sq_t2;
  U8 *aKey = pKey;
  U32 noreg d;
  U32 noreg idx;  //Offset in aKey[] to read from
  U16 noreg u;  //Unsigned loop counter
  U32 szHdr;
  CMem *pMem = p->aMem;
  CKeyInfo *pKeyInfo = p->pKeyInfo;

  p->default_rc = 0;
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );
  if (*aKey < 128) {
    szHdr = *aKey;
    sq_t1 = 1;
  } else {
    sq_t1 = sqlite3GetVarint32(aKey,&szHdr);
  }
  idx = sq_t1;
  d = szHdr;
  u = 0;
  while (idx < szHdr && d <= (nKey & 0xFFFFFFFF)) {
    U32 serial_type;

    if (aKey[idx] < 128) {
      serial_type = aKey[idx];
      sq_t2 = 1;
    } else {
      sq_t2 = sqlite3GetVarint32(&aKey[idx],&serial_type);
    }
    idx += sq_t2;
    pMem->enc = pKeyInfo->enc;
    pMem->db = pKeyInfo->db;
    // pMem->flags = 0; // sqlite3VdbeSerialGet() will set this for us
    pMem->szMalloc = 0;
    pMem->z = 0;
    sqlite3VdbeSerialGet(&aKey[d],serial_type,pMem);
    d += sqlite3VdbeSerialTypeLen(serial_type);
    if ((++u & 0xFFFF) >= p->nField) {
      break;
    }
    pMem++;
  }
  if (d > (nKey & 0xFFFFFFFF) && u) {
    //assert( CORRUPT_DB );
    // In a corrupt record entry, the last pMem might have been set up using
    //uninitialized memory. Overwrite its value with NULL, to prevent
    //warnings from MSAN.
    sqlite3VdbeMemSetNull(pMem - (u < p->nField));
  }
  //assert( u<=pKeyInfo->nKeyField + 1 );
  p->nField = u;
}

//Both *pMem1 and *pMem2 contain string values. Compare the two values
//using the collation sequence pColl. As usual, return a negative , zero
//or positive value if *pMem1 is less than, equal to or greater than
//*pMem2, respectively. Similar in spirit to "rc = (*pMem1) - (*pMem2);".
I32 vdbeCompareMemStringWithEncodingChange(CMem *pMem1, CMem *pMem2, CCollSeq *pColl, U8 *prcErr)
{
  I64 rc;
  U8 *v1;
  U8 *v2;
  CMem c1;
  CMem c2;
  sqlite3VdbeMemInit(&c1,pMem1->db,MEM_Null);
  sqlite3VdbeMemInit(&c2,pMem1->db,MEM_Null);
  sqlite3VdbeMemShallowCopy(&c1,pMem1,MEM_Ephem);
  sqlite3VdbeMemShallowCopy(&c2,pMem2,MEM_Ephem);
  v1 = sqlite3ValueText(&c1,pColl->enc);
  v2 = sqlite3ValueText(&c2,pColl->enc);
  if (v1 == 0 || v2 == 0) {
    if (prcErr) {
      *prcErr = SQLITE_NOMEM_BKPT;
    }
    rc = 0;
  } else {
    rc = pColl->xCmp(pColl->pUser,c1.n,v1,c2.n,v2);
  }
  sqlite3VdbeMemReleaseMalloc(&c1);
  sqlite3VdbeMemReleaseMalloc(&c2);
  return rc;
}

I32 vdbeCompareMemString(CMem *pMem1, CMem *pMem2, CCollSeq *pColl, U8 *prcErr)
{
  if (pMem1->enc == pColl->enc) {
    // The strings are already in the correct encoding.  Call the
    //comparison function directly
    return pColl->xCmp(pColl->pUser,pMem1->n,pMem1->z,pMem2->n,pMem2->z);
  } else {
    return vdbeCompareMemStringWithEncodingChange(pMem1,pMem2,pColl,prcErr);
  }
}

//The input pBlob is guaranteed to be a Blob that is not marked
//with MEM_Zero.  Return true if it could be a zero-blob.
I32 isAllZero(U8 *z, I32 n)
{
  I64 i;
  for (i = 0; i < n; i++) {
    if (z[i]) {
      return 0;
    }
  }
  return 1;
}

//Compare two blobs.  Return negative, zero, or positive if the first
//is less than, equal to, or greater than the second, respectively.
//If one blob is a prefix of the other, then the shorter is the lessor.
I32 sqlite3BlobCompare(CMem *pB1, CMem *pB2)
{
  I64 sq_t1;
  I64 c;
  I64 n1 = pB1->n;
  I64 n2 = pB2->n;

  // It is possible to have a Blob value that has some non-zero content
  //followed by zero content.  But that only comes up for Blobs formed
  //by the OP_MakeRecord opcode, and such Blobs never get passed into
  //sqlite3MemCompare().
  //assert( (pB1->flags & MEM_Zero)==0 || n1==0 );
  //assert( (pB2->flags & MEM_Zero)==0 || n2==0 );

  if ((pB1->flags | pB2->flags) & MEM_Zero) {
    if (pB1->flags & pB2->flags & MEM_Zero) {
      return pB1->u.nZero - pB2->u.nZero;
    } else if (pB1->flags & MEM_Zero) {
      if (!isAllZero(pB2->z,pB2->n)) {
        return -1;
      }
      return pB1->u.nZero - n2;
    } else {
      if (!isAllZero(pB1->z,pB1->n)) {
        return 1;
      }
      return n1 - pB2->u.nZero;
    }
  }
  if (n1 > n2) {
    sq_t1 = n2;
  } else {
    sq_t1 = n1;
  }
  c = SqMemCmp(pB1->z,pB2->z,sq_t1);
  if (c) {
    return c;
  }
  return n1 - n2;
}

//Do a comparison between a 64-bit signed integer and a 64-bit floating-point
//number.  Return negative, zero, or positive if the first (i64) is less than,
//equal to, or greater than the second (double).
I32 sqlite3IntFloatCompare(I64 i, F64 r)
{
  if (sqlite3IsNaN(r)) {
    // SQLite considers NaN to be a NULL. And all integer values are greater
    //than NULL
    return 1;
  } else {
    I64 y;
    if (SqFLt(r,-SqF(0x43E0000000000000))) {
      return 1;
    }
    if (SqFLe(SqF(0x43E0000000000000),r)) {
      return -1;
    }
    y = ToI64(r);
    if (i < y) {
      return -1;
    }
    if (i > y) {
      return 1;
    }
    if (SqFLt(ToF64(i),r)) {
      return -1;
    }
    return SqFLt(r,ToF64(i));
  }
}

//Compare the values contained by the two memory cells, returning
//negative, zero or positive if pMem1 is less than, equal to, or greater
//than pMem2. Sorting order is NULL's first, followed by numbers (integers
//and reals) sorted numerically, followed by text ordered by the collating
//sequence pColl and finally blob's ordered by memcmp().
//Two NULL values are considered equal by this function.
I32 sqlite3MemCompare(CMem *pMem1, CMem *pMem2, CCollSeq *pColl)
{
  I64 f1;
  I64 f2;
  I64 combined_flags;

  f1 = pMem1->flags;
  f2 = pMem2->flags;
  combined_flags = f1 | f2;
  //assert( !sqlite3VdbeMemIsRowSet(pMem1) && !sqlite3VdbeMemIsRowSet(pMem2) );

  // If one value is NULL, it is less than the other. If both values
  //are NULL, return 0.
  if (combined_flags & MEM_Null) {
    return (f2 & MEM_Null) - (f1 & MEM_Null);
  }

  // At least one of the two values is a number
  if (combined_flags & (MEM_Int | MEM_Real | MEM_IntReal)) {
    if ((f1 & f2 & (MEM_Int | MEM_IntReal)) != 0) {
      if (pMem1->u.i < pMem2->u.i) {
        return -1;
      }
      if (pMem1->u.i > pMem2->u.i) {
        return 1;
      }
      return 0;
    }
    if ((f1 & f2 & MEM_Real) != 0) {
      if (SqFLt(pMem1->u.r,pMem2->u.r)) {
        return -1;
      }
      if (SqFLt(pMem2->u.r,pMem1->u.r)) {
        return 1;
      }
      return 0;
    }
    if ((f1 & (MEM_Int | MEM_IntReal)) != 0) {
      if ((f2 & MEM_Real) != 0) {
        return sqlite3IntFloatCompare(pMem1->u.i,pMem2->u.r);
      } else if ((f2 & (MEM_Int | MEM_IntReal)) != 0) {
        if (pMem1->u.i < pMem2->u.i) {
          return -1;
        }
        if (pMem1->u.i > pMem2->u.i) {
          return 1;
        }
        return 0;
      } else {
        return -1;
      }
    }
    if ((f1 & MEM_Real) != 0) {
      if ((f2 & (MEM_Int | MEM_IntReal)) != 0) {
        return -sqlite3IntFloatCompare(pMem2->u.i,pMem1->u.r);
      } else {
        return -1;
      }
    }
    return 1;
  }

  // If one value is a string and the other is a blob, the string is less.
  //If both are strings, compare using the collating functions.
  if (combined_flags & MEM_Str) {
    if ((f1 & MEM_Str) == 0) {
      return 1;
    }
    if ((f2 & MEM_Str) == 0) {
      return -1;
    }

    //assert( pMem1->enc==pMem2->enc || pMem1->db->mallocFailed );
    //assert( pMem1->enc==SQLITE_UTF8 ||
    //            pMem1->enc==SQLITE_UTF16LE || pMem1->enc==SQLITE_UTF16BE );

    // The collation sequence must be defined at this point, even if
    //the user deletes the collation sequence after the vdbe program is
    //compiled (this was not always the case).
    //assert( !pColl || pColl->xCmp );

    if (pColl) {
      return vdbeCompareMemString(pMem1,pMem2,pColl,0);
    }
    // If a NULL pointer was passed as the collate function, fall through
    //to the blob case and use memcmp().
  }

  // Both values must be blobs.  Compare using memcmp().
  return sqlite3BlobCompare(pMem1,pMem2);
}

//The first argument passed to this function is a serial-type that
//corresponds to an integer - all values between 1 and 9 inclusive
//except 7. The second points to a buffer containing an integer value
//serialized according to serial_type. This function deserializes
//and returns the value.
I64 vdbeRecordDecodeInt(U32 serial_type, U8 *aKey)
{
  U32 y;
  //assert( CORRUPT_DB || (serial_type>=1 && serial_type<=9 && serial_type!=7) );
  switch (serial_type) {
    case 0:
    case 1:
    return SqI8(aKey[0]);
    case 2:
    return (256*SqI8(aKey[0])) | aKey[1];
    case 3:
    return (65536*SqI8(aKey[0])) | (aKey[1] << 8) | aKey[2];
    case 4:
    {
      y = ((aKey[0] << 24) & 0xFFFFFFFF) | (aKey[1] << 16) | (aKey[2] << 8) | aKey[3];
      return *(&y)(I32 *);
    }
    case 5:
    {
      return ((((aKey + 2)[0] << 24) & 0xFFFFFFFF) | ((aKey + 2)[1] << 16) | ((aKey + 2)[2] << 8) | (aKey + 2)[3]) + (1 << 32)*((256*SqI8(aKey[0])) | aKey[1]);
    }
    case 6:
    {
      U64 x = ((aKey[0] << 24) & 0xFFFFFFFF) | (aKey[1] << 16) | (aKey[2] << 8) | aKey[3];
      x = (x << 32) | ((((aKey + 4)[0] << 24) & 0xFFFFFFFF) | ((aKey + 4)[1] << 16) | ((aKey + 4)[2] << 8) | (aKey + 4)[3]);
      return *(&x)(I64 *);
    }
  }

  return (serial_type - 8) & 0xFFFFFFFF;
}

//This function compares the two table rows or index records
//specified by {nKey1, pKey1} and pPKey2.  It returns a negative, zero
//or positive integer if key1 is less than, equal to or
//greater than key2.  The {nKey1, pKey1} key must be a blob
//created by the OP_MakeRecord opcode of the VDBE.  The pPKey2
//key must be a parsed key such as obtained from
//sqlite3VdbeParseRecord.
//If argument bSkip is non-zero, it is assumed that the caller has already
//determined that the first fields of the keys are equal.
//Key1 and Key2 do not have to contain the same number of fields. If all
//fields that appear in both keys are equal, then pPKey2->default_rc is
//returned.
//If database corruption is discovered, set pPKey2->errCode to
//SQLITE_CORRUPT and return 0. If an OOM error is encountered,
//pPKey2->errCode is set to SQLITE_NOMEM and, if it is not NULL, the
//malloc-failed flag set on database handle (pPKey2->pKeyInfo->db).
I32 sqlite3VdbeRecordCompareWithSkip(I32 nKey1, U8 *pKey1, CUnpackedRecord *pPKey2, I32 bSkip)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  U32 noreg d1;  //Offset into aKey[] of next data element
  I64 i;  //Index of next field to compare
  U32 szHdr1;  //Size of record header in bytes
  U32 noreg idx1;  //Offset of first type in header
  I64 rc = 0;  //Return value
  CMem *pRhs = pPKey2->aMem;  //Next field of pPKey2 to compare
  CKeyInfo *pKeyInfo;
  U8 *aKey1 = pKey1;
  CMem mem1;

  // If bSkip is true, then the caller has already determined that the first
  //two elements in the keys are equal. Fix the various stack variables so
  //that this routine begins comparing at the second field.
  if (bSkip) {
    U32 s1 = aKey1[1];
    if (s1 < 0x80) {
      idx1 = 2;
    } else {
      idx1 = 1 + sqlite3GetVarint32(&aKey1[1],&s1);
    }
    szHdr1 = aKey1[0];
    d1 = (szHdr1 + sqlite3VdbeSerialTypeLen(s1)) & 0xFFFFFFFF;
    i = 1;
    pRhs++;
  } else {
    if (((szHdr1 = aKey1[0]) & 0xFFFFFFFF) < 0x80) {
      idx1 = 1;
    } else {
      idx1 = sqlite3GetVarint32(aKey1,&szHdr1);
    }
    d1 = szHdr1;
    i = 0;
  }
  if (d1 > (nKey1 & 0xFFFFFFFF)) {
    pPKey2->errCode = sqlite3CorruptError(93798) & 0xFF;
    return 0;  //Corruption
  }

  // Only needed by assert() statements
  //assert( pPKey2->pKeyInfo->nAllField>=pPKey2->nField
  //       || CORRUPT_DB );
  //assert( pPKey2->pKeyInfo->aSortFlags!=0 );
  //assert( pPKey2->pKeyInfo->nKeyField>0 );
  //assert( idx1<=szHdr1 || CORRUPT_DB );
  while (1) {
    //exit-by-break
    U32 serial_type;

    // RHS is an integer
    if (pRhs->flags & (MEM_Int | MEM_IntReal)) {
      serial_type = aKey1[idx1];
      if (serial_type >= 10) {
        if (serial_type == 10) {
          rc = -1;
        } else {
          rc = 1;
        }
      } else if (serial_type == 0) {
        rc = -1;
      } else if (serial_type == 7) {
        sqlite3VdbeSerialGet7(&aKey1[d1],&mem1);
        rc = -sqlite3IntFloatCompare(pRhs->u.i,mem1.u.r);
      } else {
        I64 lhs = vdbeRecordDecodeInt(serial_type,&aKey1[d1]);
        I64 rhs = pRhs->u.i;
        if (lhs < rhs) {
          rc = -1;
        } else if (lhs > rhs) {
          rc = 1;
        }
      }
      // RHS is real
    } else if (pRhs->flags & MEM_Real) {
      serial_type = aKey1[idx1];
      if (serial_type >= 10) {
        // Serial types 12 or greater are strings and blobs (greater than
        //numbers). Types 10 and 11 are currently "reserved for future
        //use", so it doesn't really matter what the results of comparing
        //them to numeric values are.
        if (serial_type == 10) {
          rc = -1;
        } else {
          rc = 1;
        }
      } else if (serial_type == 0) {
        rc = -1;
      } else if (serial_type == 7) {
        if (sqlite3VdbeSerialGet7(&aKey1[d1],&mem1)) {
          rc = -1;  //mem1 is a NaN
        } else if (SqFLt(mem1.u.r,pRhs->u.r)) {
          rc = -1;
        } else if (SqFLt(pRhs->u.r,mem1.u.r)) {
          rc = 1;
        } else {
          //assert( rc==0 );
        }
      } else {
        sqlite3VdbeSerialGet(&aKey1[d1],serial_type,&mem1);
        rc = sqlite3IntFloatCompare(mem1.u.i,pRhs->u.r);
      }
      // RHS is a string
    } else if (pRhs->flags & MEM_Str) {
      serial_type = aKey1[idx1];
      if (serial_type >= 128) {
        sqlite3GetVarint32(&aKey1[idx1],&serial_type);
      }
      if (serial_type < 12) {
        rc = -1;
      } else if (!(serial_type & 0x01)) {
        rc = 1;
      } else {
        mem1.n = ((serial_type - 12) & 0xFFFFFFFF)/2;
        if (((d1 + (mem1.n & 0xFFFFFFFF)) & 0xFFFFFFFF) > (nKey1 & 0xFFFFFFFF) ||
            ((pKeyInfo = pPKey2->pKeyInfo)->nAllField | 0) <= i) {
          pPKey2->errCode = sqlite3CorruptError(93879) & 0xFF;
          return 0;  //Corruption
        } else if (pKeyInfo->aColl[i]) {
          mem1.enc = pKeyInfo->enc;
          mem1.db = pKeyInfo->db;
          mem1.flags = MEM_Str;
          mem1.z = &aKey1[d1];
          rc = vdbeCompareMemString(&mem1,pRhs,pKeyInfo->aColl[i],&pPKey2->errCode);
        } else {
          I64 nCmp;
          if (mem1.n < pRhs->n) {
            sq_t1 = mem1.n;
          } else {
            sq_t1 = pRhs->n;
          }
          nCmp = sq_t1;
          rc = SqMemCmp(&aKey1[d1],pRhs->z,nCmp);
          if (rc == 0) {
            rc = mem1.n - pRhs->n;
          }
        }
      }
      // RHS is a blob
    } else if (pRhs->flags & MEM_Blob) {
      //assert( (pRhs->flags & MEM_Zero)==0 || pRhs->n==0 );
      serial_type = aKey1[idx1];
      if (serial_type >= 128) {
        sqlite3GetVarint32(&aKey1[idx1],&serial_type);
      }
      if (serial_type < 12 || (serial_type & 0x01)) {
        rc = -1;
      } else {
        I64 nStr = SqI32(((serial_type - 12) & 0xFFFFFFFF)/2);
        if (((d1 + (nStr & 0xFFFFFFFF)) & 0xFFFFFFFF) > (nKey1 & 0xFFFFFFFF)) {
          pPKey2->errCode = sqlite3CorruptError(93909) & 0xFF;
          return 0;  //Corruption
        } else if (pRhs->flags & MEM_Zero) {
          if (!isAllZero(&aKey1[d1],nStr)) {
            rc = 1;
          } else {
            rc = nStr - pRhs->u.nZero;
          }
        } else {
          if (nStr < pRhs->n) {
            sq_t2 = nStr;
          } else {
            sq_t2 = pRhs->n;
          }
          nCmp = sq_t2;
          rc = SqMemCmp(&aKey1[d1],pRhs->z,nCmp);
          if (rc == 0) {
            rc = nStr - pRhs->n;
          }
        }
      }
    } else {
      // RHS is null
      serial_type = aKey1[idx1];
      if (serial_type == 0 || serial_type == 10 || (serial_type == 7 &&
          sqlite3VdbeSerialGet7(&aKey1[d1],&mem1) != 0)) {
        //assert( rc==0 );
      } else {
        rc = 1;
      }
    }

    if (rc != 0) {
      I64 sortFlags = pPKey2->pKeyInfo->aSortFlags[i];
      if (sortFlags) {
        if ((sortFlags & KEYINFO_ORDER_BIGNULL) == 0) {
          sq_t4 = 1;
        } else {
          if (serial_type == 0 || (pRhs->flags & MEM_Null)) {
            sq_t3 = 1;
          } else {
            sq_t3 = 0;
          }
          if ((sortFlags & KEYINFO_ORDER_DESC) != sq_t3) {
            sq_t4 = 1;
          } else {
            sq_t4 = 0;
          }
        }
        if (sq_t4) {
          rc = -rc;
        }
      }
      //assert( vdbeRecordCompareDebug(nKey1, pKey1, pPKey2, rc) );
      //assert( mem1.szMalloc==0 );  //See comment below
      return rc;
    }

    i++;
    if (i == (pPKey2->nField | 0)) {
      break;
    }
    pRhs++;
    d1 += sqlite3VdbeSerialTypeLen(serial_type);
    if (d1 > (nKey1 & 0xFFFFFFFF)) {
      break;
    }
    idx1 += sqlite3VarintLen(serial_type);
    if (idx1 >= szHdr1) {
      pPKey2->errCode = sqlite3CorruptError(93960) & 0xFF;
      return 0;  //Corrupt index
    }
  }

  // No memory allocation is ever used on mem1.  Prove this using
  //the following assert().  If the assert() fails, it indicates a
  //memory leak and a need to call sqlite3VdbeMemRelease(&mem1).
  //assert( mem1.szMalloc==0 );

  // rc==0 here means that one or both of the keys ran out of fields and
  //all the fields up to that point were equal. Return the default_rc
  //value.
  //assert( CORRUPT_DB
  //       || vdbeRecordCompareDebug(nKey1, pKey1, pPKey2, pPKey2->default_rc)
  //       || pPKey2->pKeyInfo->db->mallocFailed
  //  );
  pPKey2->eqSeen = 1;
  return pPKey2->default_rc;
}

I32 sqlite3VdbeRecordCompare(I32 nKey1, U8 *pKey1, CUnpackedRecord *pPKey2)
{
  return sqlite3VdbeRecordCompareWithSkip(nKey1,pKey1,pPKey2,0);
}

//This function is an optimized version of sqlite3VdbeRecordCompare()
//that (a) the first field of pPKey2 is an integer, and (b) the
//size-of-header varint at the start of (pKey1/nKey1) fits in a single
//byte (i.e. is less than 128).
//To avoid concerns about buffer overreads, this routine is only used
//on schemas where the maximum valid header size is 63 bytes or less.
I32 vdbeRecordCompareInt(I32 nKey1, U8 *pKey1, CUnpackedRecord *pPKey2)
{
  U8 *aKey = &pKey1[*pKey1 & 0x3F];
  I64 serial_type = pKey1[1];
  I64 res;
  I64 v;
  I64 lhs;

  //assert( (*(u8*)pKey1)<=0x3F || CORRUPT_DB );

  // Serial types 1 through 6 are big-endian integers of 1, 2, 3, 4,
  //6, or 8 bytes.  Rather than handle each width in its own switch
  //case, read 8 bytes and use an arithmetic right shift to drop the
  //unwanted low-order bytes and sign-extend the value.  This helps
  //because the switch tends to mispredict when a key column contains
  //integers of varying sizes.  The first entry of aShift[] is a
  //placeholder so that the table can be indexed by serial_type
  //directly.  Reading 8 bytes is always safe, because a buffer passed
  //to this routine has at least 74 bytes of padding after it, as
  //explained in sqlite3VdbeFindCompare() below.
  if (((serial_type - 1) & 0xFFFFFFFF) <= 5) {
    lhs = SqI64(sqlite3Get8byte(aKey)) >> (vdbeRecordCompareInt_aShift[serial_type] | 0);
    //                                 ^^--- This shift operator
    //needs to be an arithmetic right-shift, which means that
    //if the left-hand operand (LHS) is negative, it will be sign-extended
    //so that the final results is also negative.  All modern C
    //compilers work this way as long as the LHS is a signed integer
    //(which is why the unsigned result from sqlite3Get8byte() is cast
    //into i64), but it is not defined by the C standards, or so Claude
    //tells me.  That the correct result is obtained is verified by the
    //following assert() and testcase() macros:
    //assert( 0<=(i64)sqlite3Get8byte(aKey) || lhs<0 );
  } else if (serial_type == 8 || serial_type == 9) {
    lhs = serial_type - 8;
  } else {
    return sqlite3VdbeRecordCompare(nKey1,pKey1,pPKey2);
  }

  //assert( pPKey2->u.i == pPKey2->aMem[0].u.i );
  v = pPKey2->u.i;
  if (v > lhs) {
    res = pPKey2->r1;
  } else if (v < lhs) {
    res = pPKey2->r2;
  } else if (pPKey2->nField > 1) {
    // The first fields of the two keys are equal. Compare the trailing
    //fields.
    res = sqlite3VdbeRecordCompareWithSkip(nKey1,pKey1,pPKey2,1);
  } else {
    // The first fields of the two keys are equal and there are no trailing
    //fields. Return pPKey2->default_rc in this case.
    res = pPKey2->default_rc;
    pPKey2->eqSeen = 1;
  }

  //assert( vdbeRecordCompareDebug(nKey1, pKey1, pPKey2, res) );
  return res;
}

//This function is an optimized version of sqlite3VdbeRecordCompare()
//that (a) the first field of pPKey2 is a string, that (b) the first field
//uses the collation sequence BINARY and (c) that the size-of-header varint
//at the start of (pKey1/nKey1) fits in a single byte.
I32 vdbeRecordCompareString(I32 nKey1, U8 *pKey1, CUnpackedRecord *pPKey2)
{
  U8 *aKey1 = pKey1;
  I32 serial_type;
  I64 res;

  //assert( pPKey2->aMem[0].flags & MEM_Str );
  //assert( pPKey2->aMem[0].n == pPKey2->n );
  //assert( pPKey2->aMem[0].z == pPKey2->u.z );
  serial_type = SqI8(aKey1[1]);

vrcs_restart:
  if (serial_type < 12) {
    if (serial_type < 0) {
      sqlite3GetVarint32(&aKey1[1],(&serial_type)(U32 *));
      if (serial_type >= 12) {
        goto vrcs_restart;
      }
      //assert( CORRUPT_DB );
    }
    res = pPKey2->r1;  //(pKey1/nKey1) is a number or a null
  } else if (!(serial_type & 0x01)) {
    res = pPKey2->r2;  //(pKey1/nKey1) is a blob
  } else {
    I64 nCmp;
    I64 nStr;
    I64 szHdr = aKey1[0];

    nStr = (serial_type - 12)/2;
    if (szHdr + nStr > nKey1) {
      pPKey2->errCode = sqlite3CorruptError(94100) & 0xFF;
      return 0;  //Corruption
    }
    if (pPKey2->n < nStr) {
      nCmp = pPKey2->n;
    } else {
      nCmp = nStr;
    }
    res = SqMemCmp(&aKey1[szHdr],pPKey2->u.z,nCmp);

    if (res > 0) {
      res = pPKey2->r2;
    } else if (res < 0) {
      res = pPKey2->r1;
    } else {
      res = nStr - pPKey2->n;
      if (res == 0) {
        if (pPKey2->nField > 1) {
          res = sqlite3VdbeRecordCompareWithSkip(nKey1,pKey1,pPKey2,1);
        } else {
          res = pPKey2->default_rc;
          pPKey2->eqSeen = 1;
        }
      } else if (res > 0) {
        res = pPKey2->r2;
      } else {
        res = pPKey2->r1;
      }
    }
  }

  //assert( vdbeRecordCompareDebug(nKey1, pKey1, pPKey2, res)
  //       || CORRUPT_DB
  //       || pPKey2->pKeyInfo->db->mallocFailed
  //  );
  return res;
}

//Return a pointer to an sqlite3VdbeRecordCompare() compatible function
//suitable for comparing serialized records to the unpacked record passed
//as the only argument.
U8 *sqlite3VdbeFindCompare(CUnpackedRecord *p)
{
  // varintRecordCompareInt() and varintRecordCompareString() both assume
  //that the size-of-header varint that occurs at the start of each record
  //fits in a single byte (i.e. is 127 or less). varintRecordCompareInt()
  //also assumes that it is safe to overread a buffer by at least the
  //maximum possible legal header size plus 8 bytes. Because there is
  //guaranteed to be at least 74 (but not 136) bytes of padding following each
  //buffer passed to varintRecordCompareInt() this makes it convenient to
  //limit the size of the header to 64 bytes in cases where the first field
  //is an integer.

  //The easiest way to enforce this limit is to consider only records with
  //13 fields or less. If the first field is an integer, the maximum legal
  //header size is (12*5 + 1 + 1) bytes.
  //assert( p->pKeyInfo->aSortFlags!=0 );
  if (p->pKeyInfo->nAllField <= 13) {
    I64 flags = p->aMem[0].flags;
    if (p->pKeyInfo->aSortFlags[0]) {
      if (p->pKeyInfo->aSortFlags[0] & KEYINFO_ORDER_BIGNULL) {
        return &sqlite3VdbeRecordCompare;
      }
      p->r1 = 1;
      p->r2 = -1;
    } else {
      p->r1 = -1;
      p->r2 = 1;
    }
    if (flags & MEM_Int) {
      p->u.i = p->aMem[0].u.i;
      return &vdbeRecordCompareInt;
    }
    if ((flags & (MEM_Real | MEM_IntReal | MEM_Null | MEM_Blob)) == 0 &&
        sqlite3IsBinary(p->pKeyInfo->aColl[0])) {
      //assert( flags & MEM_Str );
      p->u.z = p->aMem[0].z;
      p->n = p->aMem[0].n;
      return &vdbeRecordCompareString;
    }
  }

  return &sqlite3VdbeRecordCompare;
}

//pCur points at an index entry created using the OP_MakeRecord opcode.
//Read the rowid (the last field in the record) and store it in *rowid.
//Return SQLITE_OK if everything works, or an error code otherwise.
//pCur might be pointing to text obtained from a corrupt database file.
//So the content cannot be trusted.  Do appropriate checks on the content.
I32 sqlite3VdbeIdxRowid(Csqlite3 *db, CBtCursor *pCur, I64 *rowid)
{
  I64 nCellKey = 0;
  I64 rc;
  U32 szHdr;  //Size of the header
  U32 typeRowid;  //Serial type of the rowid
  I64 lenRowid;  //Size of the rowid
  CMem m;
  CMem v;

  // Get the size of the index entry.  Only indices entries of less
  //than 2GiB are support - anything large must be database corruption.
  //Any corruption is detected in sqlite3BtreeParseCellPtr(), though, so
  //this code can safely assume that nCellKey is 32-bits
  //assert( sqlite3BtreeCursorIsValid(pCur) );
  nCellKey = sqlite3BtreePayloadSize(pCur);
  //assert( (nCellKey & SQLITE_MAX_U32)==(u64)nCellKey );

  // Read in the complete content of the index entry
  sqlite3VdbeMemInit(&m,db,0);
  rc = sqlite3VdbeMemFromBtreeZeroOffset(pCur,nCellKey & 0xFFFFFFFF,&m);
  if (rc) {
    return rc;
  }

  // The index entry must begin with a header size
  szHdr = *m.z;
  if (szHdr >= 128) {
    sqlite3GetVarint32(m.z,&szHdr);
  }
  //assert( m.n>=0 );
  if (szHdr < 3 || szHdr > (m.n & 0xFFFFFFFF)) {
    goto idx_rowid_corruption;
  }

  // The last field of the index should be an integer - the ROWID.
  //Verify that the last entry really is an integer.
  typeRowid = m.z[(szHdr - 1) & 0xFFFFFFFF];
  if (typeRowid >= 128) {
    sqlite3GetVarint32(&m.z[(szHdr - 1) & 0xFFFFFFFF],&typeRowid);
  }
  if (typeRowid < 1 || typeRowid > 9 || typeRowid == 7) {
    goto idx_rowid_corruption;
  }
  lenRowid = sqlite3SmallTypeSizes[typeRowid];
  if ((m.n & 0xFFFFFFFF) < ((szHdr + lenRowid) & 0xFFFFFFFF)) {
    goto idx_rowid_corruption;
  }

  // Fetch the integer off the end of the index record
  sqlite3VdbeSerialGet(&m.z[((m.n & 0xFFFFFFFF) - lenRowid) & 0xFFFFFFFF],typeRowid,&v);
  *rowid = v.u.i;
  sqlite3VdbeMemReleaseMalloc(&m);
  return SQLITE_OK;

  // Jump here if database corruption is detected after m has been
  //allocated.  Free the m object and return SQLITE_CORRUPT.
idx_rowid_corruption:
  sqlite3VdbeMemReleaseMalloc(&m);
  return sqlite3CorruptError(94259);
}

//Compare the key of the index entry that cursor pC is pointing to against
//the key string in pUnpacked.  Write into *pRes a number
//that is negative, zero, or positive if pC is less than, equal to,
//or greater than pUnpacked.  Return SQLITE_OK on success.
//pUnpacked is either created without a rowid or is truncated so that it
//omits the rowid at the end.  The rowid at the end of the index entry
//is ignored as well.  Hence, this routine only compares the prefixes
//of the keys prior to the final rowid, not the entire key.
I32 sqlite3VdbeIdxKeyCompare(Csqlite3 *db, CVdbeCursor *pC, CUnpackedRecord *pUnpacked, I32 *res)
{
  I64 nCellKey = 0;
  I64 rc;
  CBtCursor *pCur;
  CMem m;

  //assert( pC->eCurType==CURTYPE_BTREE );
  pCur = pC->uc.pCursor;
  //assert( sqlite3BtreeCursorIsValid(pCur) );
  nCellKey = sqlite3BtreePayloadSize(pCur);
  // nCellKey will always be between 0 and 0xffffffff because of the way
  //that btreeParseCellPtr() and sqlite3GetVarint32() are implemented
  if (nCellKey <= 0 || nCellKey > 0x7fffffff) {
    *res = 0;
    return sqlite3CorruptError(94292);
  }
  sqlite3VdbeMemInit(&m,db,0);
  rc = sqlite3VdbeMemFromBtreeZeroOffset(pCur,nCellKey & 0xFFFFFFFF,&m);
  if (rc) {
    return rc;
  }
  *res = sqlite3VdbeRecordCompareWithSkip(m.n,m.z,pUnpacked,0);
  sqlite3VdbeMemReleaseMalloc(&m);
  return SQLITE_OK;
}

//This routine sets the value to be returned by subsequent calls to
//sqlite3_changes() on the database handle 'db'.
U0 sqlite3VdbeSetChanges(Csqlite3 *db, I64 nChange)
{
  //assert( sqlite3_mutex_held(db->mutex) );
  db->nChange = nChange;
  db->nTotalChange += nChange;
}

//Set a flag in the vdbe to update the change counter when it is finalised
//or reset.
U0 sqlite3VdbeCountChanges(CVdbe *v)
{
  v->changeCntOn = 1;
}

//Return true if the aOp[0..nOp-1] program contains an OP_OpenWrite that
//opens a write cursor on the table with root page iRoot in database iDb.
I32 vdbeProgramOpensWriter(CVdbeOp *aOp, I32 nOp, U32 iRoot, I32 iDb)
{
  I64 i;
  for (i = 0; i < nOp; i++) {
    CVdbeOp *pOp = &aOp[i];
    if (pOp->opcode == OP_OpenWrite && (pOp->p5 & OPFLAG_P2ISREG) == 0 && pOp->p3 == iDb &&
        pOp->p2 == SqI32(iRoot)) {
      return 1;
    }
  }
  return 0;
}

//Return true if some statement of database connection db other than
//pExcept is currently running and might write the table with root page
//iRoot in database iDb.  The test looks at the bytecode of each running
//statement and of all of its trigger sub-programs.
I32 sqlite3VdbeOtherWriter(Csqlite3 *db, CVdbe *pExcept, U32 iRoot, I32 iDb)
{
  CVdbe *p;
  for (p = db->pVdbe; p; p = p->pVNext) {
    CSubProgram *pSub;
    if (p == pExcept || p->eVdbeState != VDBE_RUN_STATE || p->readOnly) {
      continue;
    }
    if (vdbeProgramOpensWriter(p->aOp,p->nOp,iRoot,iDb)) {
      return 1;
    }
    for (pSub = p->pProgram; pSub; pSub = pSub->pNext) {
      if (vdbeProgramOpensWriter(pSub->aOp,pSub->nOp,iRoot,iDb)) {
        return 1;
      }
    }
  }
  return 0;
}

//Mark every prepared statement associated with a database connection
//as expired.
//An expired statement means that recompilation of the statement is
//recommend.  Statements expire when things happen that make their
//programs obsolete.  Removing user-defined functions or collating
//sequences, or changing an authorization function are the types of
//things that make prepared statements obsolete.
//If iCode is 1, then expiration is advisory.  The statement should
//be reprepared before being restarted, but if it is already running
//it is allowed to run to completion.
//Internally, this function just sets the Vdbe.expired flag on all
//prepared statements.  The flag is set to 1 for an immediate expiration
//and set to 2 for an advisory expiration.
U0 sqlite3ExpirePreparedStatements(Csqlite3 *db, I32 iCode)
{
  CVdbe *p;
  for (p = db->pVdbe; p; p = p->pVNext) {
    p->expired = iCode + 1;
  }
}

//Expire (urgently, with iCode 0) every prepared statement that is using
//a particular schema (iDb).
U0 sqlite3ExpireStmtsUsingSchema(Csqlite3 *db, I32 iDb, CVdbe *pExcept)
{
  CVdbe *p;
  for (p = db->pVdbe; p; p = p->pVNext) {
    if (p == pExcept) {
      continue;
    }
    if (!((p->btreeMask & ((1 << iDb) & 0xFFFFFFFF)) != 0)) {
      continue;
    }
    p->expired = 1;
  }
}

//Return the database associated with the Vdbe.
Csqlite3 *sqlite3VdbeDb(CVdbe *v)
{
  return v->db;
}

//Return the SQLITE_PREPARE flags for a Vdbe.
U8 sqlite3VdbePrepareFlags(CVdbe *v)
{
  return v->prepFlags;
}

//Return a pointer to an sqlite3_value structure containing the value bound
//parameter iVar of VM v. Except, if the value is an SQL NULL, return
//0 instead. Unless it is NULL, apply affinity aff (one of the SQLITE_AFF_*
//constants) to the value before returning it.
//The returned value must be freed by the caller using sqlite3ValueFree().
CMem *sqlite3VdbeGetBoundValue(CVdbe *v, I32 iVar, U8 aff)
{
  //assert( iVar>0 );
  if (v) {
    CMem *pMem = &v->aVar[iVar - 1];
    //assert( (v->db->flags & SQLITE_EnableQPSG)==0
    //         || (v->db->mDbFlags & DBFLAG_InternalFunc)!=0 );
    if (0 == (pMem->flags & MEM_Null)) {
      CMem *pRet = sqlite3ValueNew(v->db);
      if (pRet) {
        sqlite3VdbeMemCopy(pRet,pMem);
        sqlite3ValueApplyAffinity(pRet,aff,SQLITE_UTF8);
      }
      return pRet;
    }
  }
  return 0;
}

//Configure SQL variable iVar so that binding a new value to it signals
//to sqlite3_reoptimize() that re-preparing the statement may result
//in a better query plan. If parameter bSmallint is true, then the
//statement is only re-prepared if the new value is integer value 0 or 1.
//The v->expmask bit is always set.  expmask means that a reprepare is
//possible.  The v->smimask bit is only set if we want to restrict
//reprepare when the value changes from (0,1) to something else, or from
//something else to (0,1).
U0 sqlite3VdbeReprepareOnBind(CVdbe *v, I32 iVar, I32 bSmallint)
{
  I64 m;
  //assert( iVar>0 );
  //assert( (v->db->flags & SQLITE_EnableQPSG)==0
  //       || (v->db->mDbFlags & DBFLAG_InternalFunc)!=0 );

  if (iVar >= 32) {
    m = 0x80000000;
  } else {
    m = (1 << (iVar - 1)) & 0xFFFFFFFF;
  }
  if (bSmallint) {
    if ((v->expmask & m) == 0) {
      v->smimask |= m;
    }
  } else {
    v->smimask &= ~m & 0xFFFFFFFF;
  }
  v->expmask |= m;

  // smimask is always a subset of expmask
  //assert( (v->smimask & v->expmask) == v->smimask );
}

//Helper function for vdbeIsMatchingIndexKey(). Return true if column
//iCol should be ignored when comparing a record with a record from
//an index on disk. The field should be ignored if:
//  * the corresponding bit in mask is set, and
//  * either:
//      - bIntegrity is false, or
//      - the two Mem values are both real values that differ by
//        BTREE_ULPDISTORTION or fewer ULPs.
I32 vdbeSkipField(U64 mask, I32 iCol, CMem *pMem1, CMem *pMem2, I32 bIntegrity)
{
  U64 sq_t1;
  if (iCol >= SqI32(8*8) || (mask & (1 << iCol)) == 0) {
    return 0;
  }
  if (bIntegrity == 0) {
    return 1;
  }
  if ((pMem1->flags & MEM_Real) && (pMem2->flags & MEM_Real)) {
    U64 m1;
    U64 m2;
    MemCpy(&m1,&pMem1->u.r,8);
    MemCpy(&m2,&pMem2->u.r,8);
    if (m1 < m2) {
      sq_t1 = m2 - m1;
    } else {
      sq_t1 = m1 - m2;
    }
    if (sq_t1 <= BTREE_ULPDISTORTION) {
      return 1;
    }
  }
  return 0;
}

//This function compares the unpacked record with the current key that
//cursor pCur points to. If bInt is false, all fields for which the
//corresponding bit in parameter "mask" is set are ignored. Or, if
//bInt is true, then a difference of BTREE_ULPDISTORTION or fewer ULPs
//in real values is overlooked for fields with the corresponding bit
//set in mask.
//Return the usual less than zero, zero, or greater than zero if the
//remaining fields of the cursor cursor key are less than, equal to or
//greater than those in (*p).
I32 vdbeIsMatchingIndexKey(CBtCursor *pCur, I32 bInt, U64 mask, CUnpackedRecord *p, I32 *piRes)
{
  I64 sq_t1;
  I64 sq_t2;
  U8 *aRec = 0;
  I64 nRec = 0;
  CMem m;
  I64 rc = SQLITE_OK;

  MemSet(&m,0,sizeof(CMem));
  m.enc = p->pKeyInfo->enc;
  m.db = p->pKeyInfo->db;
  nRec = sqlite3BtreePayloadSize(pCur);
  if (nRec > 0x7fffffff) {
    return sqlite3CorruptError(94537);
  }

  // Allocate 5 extra bytes at the end of the buffer. This allows the
  //getVarint32() call below to read slightly past the end of the buffer
  //if the record is corrupt.
  aRec = sqlite3MallocZero((nRec + 5) & 0xFFFFFFFF);
  if (aRec == 0) {
    rc = SQLITE_NOMEM_BKPT;
  } else {
    rc = sqlite3BtreePayload(pCur,0,nRec,aRec);
  }

  if (rc == SQLITE_OK) {
    U32 szHdr = 0;  //Size of record header in bytes
    U32 noreg idxHdr = 0;  //Current index in header

    if (*aRec < 128) {
      szHdr = *aRec;
      sq_t1 = 1;
    } else {
      sq_t1 = sqlite3GetVarint32(aRec,&szHdr);
    }
    idxHdr = sq_t1;
    if (szHdr > 98307) {
      rc = SQLITE_CORRUPT;
    } else {
      I64 res = 0;  //Result of this function call
      U32 noreg idxRec = szHdr;  //Index of next field in record body
      I64 ii = 0;  //Iterator variable

      I64 nCol = p->pKeyInfo->nAllField;
      for (ii = 0; ii < nCol && rc == SQLITE_OK; ii++) {
        U32 iSerial = 0;
        I64 nSerial = 0;

        if (idxHdr >= szHdr) {
          rc = sqlite3CorruptError(94568);
          break;
        }
        if (aRec[idxHdr] < 128) {
          iSerial = aRec[idxHdr];
          sq_t2 = 1;
        } else {
          sq_t2 = sqlite3GetVarint32(&aRec[idxHdr],&iSerial);
        }
        idxHdr += sq_t2;
        nSerial = SqI32(sqlite3VdbeSerialTypeLen(iSerial));
        if (((idxRec + (nSerial & 0xFFFFFFFF)) & 0xFFFFFFFF) > nRec) {
          rc = sqlite3CorruptError(94574);
        } else {
          sqlite3VdbeSerialGet(&aRec[idxRec],iSerial,&m);
          if (vdbeSkipField(mask,ii,&p->aMem[ii],&m,bInt) == 0) {
            res = sqlite3MemCompare(&m,&p->aMem[ii],p->pKeyInfo->aColl[ii]);
            if (res != 0) {
              break;
            }
          }
        }
        idxRec += sqlite3VdbeSerialTypeLen(iSerial);
      }

      *piRes = res;
    }
  }

  sqlite3_free(aRec);
  return rc;
}

//This is called when the record in (*p) should be found in the index
//opened by cursor pCur, but was not. This may happen as part of a DELETE
//operation or an integrity check.
//One reason that an exact match was not found may be the EIIB bug - that
//a text-to-float conversion may have caused a real value in record (*p)
//to be slightly different from its counterpart on disk. This function
//attempts to find the right index record. If it does find the right
//record, it leaves *pCur pointing to it and sets (*pRes) to 0 before
//returning. Otherwise, (*pRes) is set to non-zero and an SQLite error
//code returned.
//The algorithm used to find the correct record is:
//  * Scan up to BTREE_FDK_RANGE entries either side of the current entry.
//    If parameter bIntegrity is false, then all fields that are indexed
//    expressions or virtual table columns are omitted from the comparison.
//    If bIntegrity is true, then small differences in real values in
//    such fields are overlooked, but they are not omitted from the comparison
//    altogether.
//  * If the above fails to find an entry and bIntegrity is false, search
//    the entire index.
I32 sqlite3VdbeFindIndexKey(CBtCursor *pCur, CIndex *pIdx, CUnpackedRecord *p, I32 *pRes,
    I32 bIntegrity)
{
  I64 sq_t1;
  I64 nStep = 0;
  I32 res = 1;
  I64 rc = SQLITE_OK;
  I64 ii = 0;

  // Calculate a mask based on the first 64 columns of the index. The mask
  //bit is set if the corresponding index field is either an expression
  //or a virtual column of the table.
  U64 mask = 0;
  for (ii = 0; TRUE; ii++) {
    if ((pIdx->nColumn | 0) < SqI32(8*8)) {
      sq_t1 = pIdx->nColumn;
    } else {
      sq_t1 = SqI32(8*8);
    }
    if (!(ii < sq_t1)) {
      break;
    }
    I64 iCol = pIdx->aiColumn[ii];
    if (iCol == XN_EXPR || (iCol >= 0 && (pIdx->pTable->aCol[iCol].colFlags & COLFLAG_VIRTUAL))) {
      mask |= 1 << ii;
    }
  }

  // If the mask is 0 at this point, then the index contains no expressions
  //or virtual columns. So do not search for a match - return so that the
  //caller may declare the db corrupt immediately. Or, if mask is non-zero,
  //proceed.
  if (mask != 0) {
    // Move the cursor back BTREE_FDK_RANGE entries. If this hits an EOF,
    //position the cursor at the first entry in the index and set nStep
    //to -1 so that the first loop below scans the entire index. Otherwise,
    //set nStep to BTREE_FDK_RANGE*2 so that the first loop below scans
    //just that many entries.
    for (ii = 0; sqlite3BtreeEof(pCur) == 0 && ii < BTREE_FDK_RANGE; ii++) {
      rc = sqlite3BtreePrevious(pCur,0);
    }
    if (rc == SQLITE_DONE) {
      rc = sqlite3BtreeFirst(pCur,&res);
      nStep = -1;
    } else {
      nStep = BTREE_FDK_RANGE*2;
    }

    // This loop runs at most twice to search for a key with matching PK
    //fields in the index. The second iteration always searches the entire
    //index. The first iteration searches nStep entries starting with the
    //current cursor entry if (nStep>=0), or the entire index if (nStep<0).
    while (sqlite3BtreeCursorIsValidNN(pCur)) {
      for (ii = 0; rc == SQLITE_OK && (ii < nStep || nStep < 0); ii++) {
        rc = vdbeIsMatchingIndexKey(pCur,bIntegrity,mask,p,&res);
        if (res == 0 || rc != SQLITE_OK) {
          break;
        }
        rc = sqlite3BtreeNext(pCur,0);
      }
      if (rc == SQLITE_DONE) {
        rc = SQLITE_OK;
        //assert( res!=0 );
      }
      if (nStep < 0 || rc != SQLITE_OK || res == 0 || bIntegrity) {
        break;
      }

      // The first, non-exhaustive, search failed to find an entry with
      //matching PK fields. So restart for an exhaustive search of the
      //entire index.
      nStep = -1;
      rc = sqlite3BtreeFirst(pCur,&res);
    }
  }

  *pRes = res;
  return rc;
}

//Cause a function to throw an error if it was call from OP_PureFunc
//rather than OP_Function.
//OP_PureFunc means that the function must be deterministic, and should
//throw an error if it is given inputs that would make it non-deterministic.
//This routine is invoked by date/time functions that use non-deterministic
//features such as 'now'.
I32 sqlite3NotPureFunc(Csqlite3_context *pCtx)
{
  CVdbeOp *pOp;

  pOp = pCtx->pVdbe->aOp + pCtx->iOp;
  if (pOp->opcode == OP_PureFunc) {
    U8 *zContext;
    U8 *zMsg;
    if (pOp->p5 & NC_IsCheck) {
      zContext = "a CHECK constraint";
    } else if (pOp->p5 & NC_GenCol) {
      zContext = "a generated column";
    } else {
      zContext = "an index";
    }
    zMsg = sqlite3_mprintf("non-deterministic use of %s() in %s",pCtx->pFunc->zName,zContext);
    sqlite3_result_error(pCtx,zMsg,-1);
    sqlite3_free(zMsg);
    return 0;
  }
  return 1;
}
;;
