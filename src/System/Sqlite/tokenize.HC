//tokenize.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 aiClass[256]=
{
 29,28,28,28,28,28,28,28,28,7,7,28,7,7,28,28,28,28,28,28,28,28,28,28,28,28,28,28,28,28,28,28,7,
 15,8,5,4,22,24,8,17,18,21,20,23,11,26,16,3,3,3,3,3,3,3,3,3,3,5,19,12,14,13,6,5,1,1,1,1,1,1,1,1,
 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,2,2,9,28,28,28,2,8,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,
 1,0,2,2,28,10,28,25,28,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,
 27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,
 27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,
 27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,27,30,27,27,27,27,27,
 27,27,27,27,27,27,27,27,27,27,27};

// Make the IdChar function accessible from ctime.c and alter.c
I32 sqlite3IsIdChar(U8 c)
{
  return (sqlite3CtypeMap[c] & 70) != 0;
}

//Return the id of the next token in string (*pz). Before returning, set
//(*pz) to point to the byte following the parsed token.
I32 getToken(U8 **pz)
{
  U8 *z = *pz;
  I32 t;  //Token type to return
  do {
    z += sqlite3GetToken(z,&t);
  } while (t == SQTK_SPACE || t == SQTK_COMMENT);
  if (t == SQTK_ID || t == SQTK_STRING || t == SQTK_JOIN_KW || t == SQTK_WINDOW || t == SQTK_OVER ||
      sqlite3ParserFallback(t) == SQTK_ID) {
    t = SQTK_ID;
  }
  *pz = z;
  return t;
}

//The following three functions are called immediately after the tokenizer
//reads the keywords WINDOW, OVER and FILTER, respectively, to determine
//whether the token should be treated as a keyword or an SQL identifier.
//This cannot be handled by the usual lemon %fallback method, due to
//the ambiguity in some constructions. e.g.
//  SELECT sum(x) OVER ...
//In the above, "OVER" might be a keyword, or it might be an alias for the
//sum(x) expression. If a "%fallback ID OVER" directive were added to
//grammar, then SQLite would always treat "OVER" as an alias, making it
//impossible to call a window-function without a FILTER clause.
//WINDOW is treated as a keyword if:
//  * the following token is an identifier, or a keyword that can fallback
//    to being an identifier, and
//  * the token after than one is TK_AS.
//OVER is a keyword if:
//  * the previous token was TK_RP, and
//  * the next token is either TK_LP or an identifier.
//FILTER is a keyword if:
//  * the previous token was TK_RP, and
//  * the next token is TK_LP.
I32 analyzeWindowKeyword(U8 *z)
{
  I64 t;
  t = getToken(&z);
  if (t != SQTK_ID) {
    return SQTK_ID;
  }
  t = getToken(&z);
  if (t != SQTK_AS) {
    return SQTK_ID;
  }
  return SQTK_WINDOW;
}

I32 analyzeOverKeyword(U8 *z, I32 lastToken)
{
  if (lastToken == SQTK_RP) {
    I64 t = getToken(&z);
    if (t == SQTK_LP || t == SQTK_ID) {
      return SQTK_OVER;
    }
  }
  return SQTK_ID;
}

I32 analyzeFilterKeyword(U8 *z, I32 lastToken)
{
  if (lastToken == SQTK_RP && getToken(&z) == SQTK_LP) {
    return SQTK_FILTER;
  }
  return SQTK_ID;
}

//Return the length (in bytes) of the token that begins at z[0].
//Store the token type in *tokenType before returning.
I64 sqlite3GetToken(U8 *z, I32 *tokenType)
{
  I64 i;
  I64 c;
  switch (aiClass[*z]) {
    // Switch on the character-class of the first byte
    //of the token. See the comment on the CC_ defines
    //above.
    case CC_SPACE:
    {
      for (i = 1; sqlite3CtypeMap[z[i]] & 1; i++) {
      }
      *tokenType = SQTK_SPACE;
      return i;
    }
    case CC_MINUS:
    {
      if (z[1] == '-') {
        for (i = 2; (c = z[i]) != 0 && c != '\n'; i++) {
        }
        *tokenType = SQTK_COMMENT;
        return i;
      } else if (z[1] == '>') {
        *tokenType = SQTK_PTR;
        return 2 + (z[2] == '>');
      }
      *tokenType = SQTK_MINUS;
      return 1;
    }
    case CC_LP:
    {
      *tokenType = SQTK_LP;
      return 1;
    }
    case CC_RP:
    {
      *tokenType = SQTK_RP;
      return 1;
    }
    case CC_SEMI:
    {
      *tokenType = SQTK_SEMI;
      return 1;
    }
    case CC_PLUS:
    {
      *tokenType = SQTK_PLUS;
      return 1;
    }
    case CC_STAR:
    {
      *tokenType = SQTK_STAR;
      return 1;
    }
    case CC_SLASH:
    {
      if (z[1] != '*' || z[2] == 0) {
        *tokenType = SQTK_SLASH;
        return 1;
      }
      for (i = 3,c = z[2]; (c != '*' || z[i] != '/') && (c = z[i]) != 0; i++) {
      }
      if (c) {
        i++;
      }
      *tokenType = SQTK_COMMENT;
      return i;
    }
    case CC_PERCENT:
    {
      *tokenType = SQTK_REM;
      return 1;
    }
    case CC_EQ:
    {
      *tokenType = SQTK_EQ;
      return 1 + (z[1] == '=');
    }
    case CC_LT:
    {
      if ((c = z[1]) == '=') {
        *tokenType = SQTK_LE;
        return 2;
      } else if (c == '>') {
        *tokenType = SQTK_NE;
        return 2;
      } else if (c == '<') {
        *tokenType = SQTK_LSHIFT;
        return 2;
      } else {
        *tokenType = SQTK_LT;
        return 1;
      }
    }
    case CC_GT:
    {
      if ((c = z[1]) == '=') {
        *tokenType = SQTK_GE;
        return 2;
      } else if (c == '>') {
        *tokenType = SQTK_RSHIFT;
        return 2;
      } else {
        *tokenType = SQTK_GT;
        return 1;
      }
    }
    case CC_BANG:
    {
      if (z[1] != '=') {
        *tokenType = SQTK_ILLEGAL;
        return 1;
      } else {
        *tokenType = SQTK_NE;
        return 2;
      }
    }
    case CC_PIPE:
    {
      if (z[1] != '|') {
        *tokenType = SQTK_BITOR;
        return 1;
      } else {
        *tokenType = SQTK_CONCAT;
        return 2;
      }
    }
    case CC_COMMA:
    {
      *tokenType = SQTK_COMMA;
      return 1;
    }
    case CC_AND:
    {
      *tokenType = SQTK_BITAND;
      return 1;
    }
    case CC_TILDA:
    {
      *tokenType = SQTK_BITNOT;
      return 1;
    }
    case CC_QUOTE:
    {
      I64 delim = z[0];
      for (i = 1; (c = z[i]) != 0; i++) {
        if (c == delim) {
          if ((z[i + 1] | 0) == delim) {
            i++;
          } else {
            break;
          }
        }
      }
      if (c == '\'') {
        *tokenType = SQTK_STRING;
        return i + 1;
      } else if (c != 0) {
        *tokenType = SQTK_ID;
        return i + 1;
      } else {
        *tokenType = SQTK_ILLEGAL;
        return i;
      }
    }
    case CC_DOT:
    {
      if (!(sqlite3CtypeMap[z[1]] & 4)) {
        *tokenType = SQTK_DOT;
        return 1;
      }
      // If the next character is a digit, this is a floating point
      //number that begins with ".".  Fall thru into the next case
      // no break
    }
    case CC_DIGIT:
    {
      *tokenType = SQTK_INTEGER;
      if (z[0] == '0' && (z[1] == 'x' || z[1] == 'X') && (sqlite3CtypeMap[z[2]] & 8)) {
        for (i = 3; 1; i++) {
          if ((sqlite3CtypeMap[z[i]] & 8) == 0) {
            if (z[i] == SQLITE_DIGIT_SEPARATOR) {
              *tokenType = SQTK_QNUMBER;
            } else {
              break;
            }
          }
        }
      } else {
        for (i = 0; 1; i++) {
          if ((sqlite3CtypeMap[z[i]] & 4) == 0) {
            if (z[i] == SQLITE_DIGIT_SEPARATOR) {
              *tokenType = SQTK_QNUMBER;
            } else {
              break;
            }
          }
        }
        if (z[i] == '.') {
          if (*tokenType == SQTK_INTEGER) {
            *tokenType = SQTK_FLOAT;
          }
          for (i++; 1; i++) {
            if ((sqlite3CtypeMap[z[i]] & 4) == 0) {
              if (z[i] == SQLITE_DIGIT_SEPARATOR) {
                *tokenType = SQTK_QNUMBER;
              } else {
                break;
              }
            }
          }
        }
        if ((z[i] == 'e' || z[i] == 'E') && ((sqlite3CtypeMap[z[i + 1]] & 4) || ((z[i + 1] == '+' ||
            z[i + 1] == '-') && (sqlite3CtypeMap[z[i + 2]] & 4)))) {
          if (*tokenType == SQTK_INTEGER) {
            *tokenType = SQTK_FLOAT;
          }
          for (i += 2; 1; i++) {
            if ((sqlite3CtypeMap[z[i]] & 4) == 0) {
              if (z[i] == SQLITE_DIGIT_SEPARATOR) {
                *tokenType = SQTK_QNUMBER;
              } else {
                break;
              }
            }
          }
        }
      }
      while ((sqlite3CtypeMap[z[i]] & 70) != 0) {
        *tokenType = SQTK_ILLEGAL;
        i++;
      }
      return i;
    }
    case CC_QUOTE2:
    {
      for (i = 1,c = z[0]; c != ']' && (c = z[i]) != 0; i++) {
      }
      if (c == ']') {
        *tokenType = SQTK_ID;
      } else {
        *tokenType = SQTK_ILLEGAL;
      }
      return i;
    }
    case CC_VARNUM:
    {
      *tokenType = SQTK_VARIABLE;
      for (i = 1; sqlite3CtypeMap[z[i]] & 4; i++) {
      }
      return i;
    }
    case CC_DOLLAR:
    case CC_VARALPHA:
    {
      I64 n = 0;
      *tokenType = SQTK_VARIABLE;
      for (i = 1; (c = z[i]) != 0; i++) {
        if ((sqlite3CtypeMap[c & 0xFF] & 70) != 0) {
          n++;

        } else {
          break;
        }
      }
      if (n == 0) {
        *tokenType = SQTK_ILLEGAL;
      }
      return i;
    }
    case CC_KYWD0:
    {
      if (aiClass[z[1]] > CC_KYWD) {
        i = 1;
        break;
      }
      for (i = 2; aiClass[z[i]] <= CC_KYWD; i++) {
      }
      if ((sqlite3CtypeMap[z[i]] & 70) != 0) {
        // This token started out using characters that can appear in keywords,
        //but z[i] is a character not allowed within keywords, so this must
        //be an identifier instead
        i++;
        break;
      }
      *tokenType = SQTK_ID;
      return keywordCode(z,i,tokenType);
    }
    case CC_X:
    {
      if (z[1] == '\'') {
        *tokenType = SQTK_BLOB;
        for (i = 2; sqlite3CtypeMap[z[i]] & 8; i++) {
        }
        if (z[i] != '\'' || i%2) {
          *tokenType = SQTK_ILLEGAL;
          while (z[i] && z[i] != '\'') {
            i++;
          }
        }
        if (z[i]) {
          i++;
        }
        return i;
      }
      // If it is not a BLOB literal, then it must be an ID, since no
      //SQL keywords start with the letter 'x'.  Fall through
      // no break
    }
    case CC_KYWD:
    case CC_ID:
    {
      i = 1;
      break;
    }
    case CC_BOM:
    {
      if (z[1] == 0xbb && z[2] == 0xbf) {
        *tokenType = SQTK_SPACE;
        return 3;
      }
      i = 1;
      break;
    }
    case CC_NUL:
    {
      *tokenType = SQTK_ILLEGAL;
      return 0;
    }
    default:
    {
      *tokenType = SQTK_ILLEGAL;
      return 1;
    }
  }
  while ((sqlite3CtypeMap[z[i]] & 70) != 0) {
    i++;
  }
  *tokenType = SQTK_ID;
  return i;
}

//Run the parser on the given SQL string.
I32 sqlite3RunParser(CParse *pParse, U8 *zSql)
{
  CToken sq_t1;
  I64 nErr = 0;  //Number of errors encountered
  U8 *pEngine;  //The LEMON-generated LALR(1) parser
  I64 n = 0;  //Length of the next token token
  I32 tokenType;  //type of the next token
  I64 lastTokenParsed = -1;  //type of the previous token
  Csqlite3 *db = pParse->db;  //The database connection
  I64 mxSqlLen;  //Max length of an SQL string
  CParse *pParentParse = 0;  //Outer parse context, if any
  CyyParser sEngine;  //Space to hold the Lemon-generated Parser object

  //assert( zSql!=0 );
  mxSqlLen = db->aLimit[SQLITE_LIMIT_SQL_LENGTH];
  if (db->nVdbeActive == 0) {
    db->u1.isInterrupted = 0;
  }
  pParse->rc = SQLITE_OK;
  pParse->zTail = zSql;

  pEngine = &sEngine;
  sqlite3ParserInit(pEngine,pParse);

  //assert( pParse->pNewTable==0 );
  //assert( pParse->pNewTrigger==0 );
  //assert( pParse->nVar==0 );
  //assert( pParse->pVList==0 );
  pParentParse = db->pParse;
  db->pParse = pParse;
  while (1) {
    n = sqlite3GetToken(zSql,&tokenType);
    mxSqlLen -= n;
    if (mxSqlLen < 0) {
      pParse->rc = SQLITE_TOOBIG;
      pParse->nErr++;
      break;
    }
    if (tokenType >= SQTK_WINDOW) {
      //assert( tokenType==TK_SPACE || tokenType==TK_OVER || tokenType==TK_FILTER
      //           || tokenType==TK_ILLEGAL || tokenType==TK_WINDOW
      //           || tokenType==TK_QNUMBER || tokenType==TK_COMMENT
      //      );

      // SQLITE_OMIT_WINDOWFUNC
      if (SqInterrupted(&db->u1.isInterrupted)) {
        pParse->rc = SQLITE_INTERRUPT;
        pParse->nErr++;
        break;
      }
      if (tokenType == SQTK_SPACE) {
        zSql += n;
        continue;
      }
      if (zSql[0] == 0) {
        // Upon reaching the end of input, call the parser two more times
        //with tokens TK_SEMI and 0, in that order.
        if (lastTokenParsed == SQTK_SEMI) {
          tokenType = 0;
        } else if (lastTokenParsed == 0) {
          break;
        } else {
          tokenType = SQTK_SEMI;
        }
        n = 0;
      } else if (tokenType == SQTK_WINDOW) {
        //assert( n==6 );
        tokenType = analyzeWindowKeyword(&zSql[6]);
      } else if (tokenType == SQTK_OVER) {
        //assert( n==4 );
        tokenType = analyzeOverKeyword(&zSql[4],lastTokenParsed);
      } else if (tokenType == SQTK_FILTER) {
        //assert( n==6 );
        tokenType = analyzeFilterKeyword(&zSql[6],lastTokenParsed);
        // SQLITE_OMIT_WINDOWFUNC
      } else if (tokenType == SQTK_COMMENT && (db->init.busy ||
          (db->flags & SQLITE_Comments) != 0)) {
        // Ignore SQL comments if either (1) we are reparsing the schema or
        //(2) SQLITE_DBCONFIG_ENABLE_COMMENTS is turned on (the default).
        zSql += n;
        continue;
      } else if (tokenType != SQTK_QNUMBER) {
        CToken x;
        x.z = zSql;
        x.n = n & 0xFFFFFFFF;
        sqlite3ErrorMsg(pParse,"unrecognized token: \"%T\"",&x);
        break;
      }
    }
    pParse->sLastToken.z = zSql;
    pParse->sLastToken.n = n & 0xFFFFFFFF;
    MemCpy(&sq_t1,&pParse->sLastToken,sizeof(CToken));
    sqlite3Parser(pEngine,tokenType,&sq_t1);
    lastTokenParsed = tokenType;
    zSql += n;
    //assert( db->mallocFailed==0 || pParse->rc!=SQLITE_OK || startedWithOom );
    if (pParse->rc != SQLITE_OK) {
      break;
    }
  }
  //assert( nErr==0 );

  // YYDEBUG
  sqlite3ParserFinalize(pEngine);

  if (db->mallocFailed) {
    pParse->rc = SQLITE_NOMEM_BKPT;
  }
  if (pParse->zErrMsg || (pParse->rc != SQLITE_OK && pParse->rc != SQLITE_DONE)) {
    if (pParse->zErrMsg == 0) {
      pParse->zErrMsg = sqlite3DbStrDup(db,sqlite3ErrStr(pParse->rc));
    }
    if ((pParse->prepFlags & SQLITE_PREPARE_DONT_LOG) == 0) {
      sqlite3_log(pParse->rc,"%s in \"%s\"",pParse->zErrMsg,pParse->zTail);
    }
    nErr++;
  }
  pParse->zTail = zSql;

  if (pParse->pNewTable && !IN_SPECIAL_PARSE) {
    // If the pParse->declareVtab flag is set, do not delete any table
    //structure built up in pParse->pNewTable. The calling code (see vtab.c)
    //will take responsibility for freeing the Table structure.
    sqlite3DeleteTable(db,pParse->pNewTable);
  }
  if (pParse->pNewTrigger && !IN_RENAME_OBJECT) {
    sqlite3DeleteTrigger(db,pParse->pNewTrigger);
  }
  if (pParse->pVList) {
    sqlite3DbNNFreeNN(db,pParse->pVList);
  }
  db->pParse = pParentParse;
  //assert( nErr==0 || pParse->rc!=SQLITE_OK );
  return nErr;
}
;;
