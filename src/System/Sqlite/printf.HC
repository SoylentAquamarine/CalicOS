//printf.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 aDigits[33]=
{
 48,49,50,51,52,53,54,55,56,57,65,66,67,68,69,70,48,49,50,51,52,53,54,55,56,57,97,98,99,100,101,
 102,0};
U8 aHex[17]=
{
 48,49,50,51,52,53,54,55,56,57,97,98,99,100,101,102,0};
U8 aPrefix[7]=
{
 45,120,48,0,88,48,0};
Cet_info fmtinfo[25];
U8 sqlite3_str_vappendf_zOrd[9]=
{
 116,104,115,116,110,100,114,100,0};

//Set the StrAccum object to an error mode.
U0 sqlite3StrAccumSetError(Csqlite3_str *p, U8 eError)
{
  //assert( eError==SQLITE_NOMEM || eError==SQLITE_TOOBIG );
  p->accError = eError;
  if (p->mxAlloc) {
    sqlite3_str_reset(p);
  }
  if (eError == SQLITE_TOOBIG) {
    sqlite3ErrorToParser(p->db,eError);
  }
}

//Extra argument values from a PrintfArguments object
I64 getIntArg(CPrintfArguments *p)
{
  if (p->nArg <= p->nUsed) {
    return 0;
  }
  return sqlite3_value_int64(p->apArg[p->nUsed++]);
}

F64 getDoubleArg(CPrintfArguments *p)
{
  if (p->nArg <= p->nUsed) {
    return 0.0;
  }
  return sqlite3_value_double(p->apArg[p->nUsed++]);
}

U8 *getTextArg(CPrintfArguments *p)
{
  if (p->nArg <= p->nUsed) {
    return 0;
  }
  return sqlite3_value_text(p->apArg[p->nUsed++]);
}

//Allocate memory for a temporary buffer needed for printf rendering.
//If the requested size of the temp buffer is larger than the size
//of the output buffer in pAccum, then cause an SQLITE_TOOBIG error.
//Do the size check before the memory allocation to prevent rogue
//SQL from requesting large allocations using the precision or width
//field of the printf() function.
U8 *printfTempBuf(Csqlite3_str *pAccum, I64 n)
{
  U8 *z;
  if (pAccum->accError) {
    return 0;
  }
  if (n > (pAccum->nAlloc | 0) && n > (pAccum->mxAlloc | 0)) {
    sqlite3StrAccumSetError(pAccum,SQLITE_TOOBIG);
    return 0;
  }
  z = sqlite3_malloc(SqI32(n));
  if (z == 0) {
    sqlite3StrAccumSetError(pAccum,SQLITE_NOMEM);
  }
  return z;
}

//Render a string given by "fmt" into the StrAccum object.
U0 sqlite3_str_vappendf(Csqlite3_str *pAccum, U8 *fmt, I64 *ap)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  I64 sq_t5;
  I64 sq_t6;
  U8 *sq_t7;
  I64 sq_t8;
  I64 c;  //Next character in the format string
  U8 *bufpt;  //Pointer to the conversion buffer
  I64 precision;  //Precision of the current field
  I64 length;  //Length of the field
  I64 idx;  //A general purpose loop counter
  I64 width;  //Width of the current field
  I64 flag_leftjustify;  //True if "-" flag is present
  I64 flag_prefix;  //'+' or ' ' or 0 for prefix
  I64 flag_alternateform;  //True if "#" flag is present
  I64 flag_altform2;  //True if "!" flag is present
  I64 flag_zeropad;  //True if field width constant starts with zero
  I64 flag_long;  //1 for the "l" flag, 2 for "ll", 0 by default
  I64 done;  //Loop termination flag
  I64 cThousand;  //Thousands separator for %d and %u
  I64 xtype = etINVALID;  //Conversion paradigm
  I64 bArgList;  //True for SQLITE_PRINTF_SQLFUNC
  I64 prefix;  //Prefix character.  "+" or "-" or " " or '\0'.
  U64 longvalue;  //Value for integer types
  F64 realvalue;  //Value for real types
  Cet_info *infop;  //Pointer to the appropriate info structure
  U8 *zOut;  //Rendering buffer
  I64 nOut;  //Size of the rendering buffer
  U8 *zExtra = 0;  //Malloced memory used by some conversion
  I64 exp;
  I64 e2;  //exponent of real numbers
  I64 flag_dp;  //True if decimal point should be shown
  I64 flag_rtz;  //True if trailing zeros should be removed

  CPrintfArguments *pArgList = 0;  //Arguments for SQLITE_PRINTF_SQLFUNC
  U8 buf[70];  //Conversion buffer

  // pAccum never starts out with an empty buffer that was obtained from
  //malloc().  This precondition is required by the mprintf("%z...")
  //optimization.
  //assert( pAccum->nChar>0 || (pAccum->printfFlags&SQLITE_PRINTF_MALLOCED)==0 );

  bufpt = 0;
  if ((pAccum->printfFlags & SQLITE_PRINTF_SQLFUNC) != 0) {
    pArgList = *SqPtr(ap++)(CPrintfArguments **);
    bArgList = 1;
  } else {
    bArgList = 0;
  }
  for (; (c = *fmt) != 0; ++fmt) {
    if (c != '%') {
      bufpt = fmt;

      fmt = SqStrChr(fmt,'%');
      if (fmt == 0) {
        fmt = bufpt + SqStrLen(bufpt);
      }
      sqlite3StrAppend64(pAccum,bufpt,fmt - bufpt);
      if (*fmt == 0) {
        break;
      }
    }
    if ((c = *++fmt) == 0) {
      sqlite3_str_append(pAccum,"%",1);
      break;
    }
    // Find out what flags are present
    flag_leftjustify = flag_prefix = cThousand = flag_alternateform = flag_altform2 = flag_zeropad = 0;
    done = 0;
    width = 0;
    flag_long = 0;
    precision = -1;
    do {
      switch (c) {
        case '-':
        flag_leftjustify = 1;
        break;
        case '+':
        flag_prefix = '+';
        break;
        case ' ':
        flag_prefix = ' ';
        break;
        case '#':
        flag_alternateform = 1;
        break;
        case '!':
        flag_altform2 = 1;
        break;
        case '0':
        flag_zeropad = 1;
        break;
        case ',':
        cThousand = ',';
        break;
        default:
        done = 1;
        break;
        case 'l':
        {
          flag_long = 1;
          c = *++fmt;
          if (c == 'l') {
            c = *++fmt;
            flag_long = 2;
          }
          done = 1;
          break;
        }
        case '1':
        case '2':
        case '3':
        case '4':
        case '5':
        case '6':
        case '7':
        case '8':
        case '9':
        {
          I64 wx = (c - '0') & 0xFFFFFFFF;
          while ((c = *++fmt) >= '0' && c <= '9') {
            wx = (((((wx*10) & 0xFFFFFFFF) + (c & 0xFFFFFFFF)) & 0xFFFFFFFF) - '0') & 0xFFFFFFFF;
          }
          width = wx & 0x7fffffff;

          if (c != '.' && c != 'l') {
            done = 1;
          } else {
            fmt--;
          }
          break;
        }
        case '*':
        {
          if (bArgList) {
            width = SqI32(getIntArg(pArgList));
          } else {
            width = *SqPtr(ap++)(I32 *);
          }
          if (width < 0) {
            flag_leftjustify = 1;
            if (width >= -0x7FFFFFFF) {
              width = -width;
            } else {
              width = 0;
            }
          }

          if ((c = fmt[1]) != '.' && c != 'l') {
            c = *++fmt;
            done = 1;
          }
          break;
        }
        case '.':
        {
          c = *++fmt;
          if (c == '*') {
            if (bArgList) {
              precision = SqI32(getIntArg(pArgList));
            } else {
              precision = *SqPtr(ap++)(I32 *);
            }
            if (precision < 0) {
              if (precision >= -0x7FFFFFFF) {
                precision = -precision;
              } else {
                precision = -1;
              }
            }
            c = *++fmt;
          } else {
            I64 px = 0;
            while (c >= '0' && c <= '9') {
              px = (((((px*10) & 0xFFFFFFFF) + (c & 0xFFFFFFFF)) & 0xFFFFFFFF) - '0') & 0xFFFFFFFF;
              c = *++fmt;
            }
            precision = px & 0x7fffffff;
          }

          if (c == 'l') {
            --fmt;
          } else {
            done = 1;
          }
          break;
        }
      }
    } while (!done && (c = *++fmt) != 0);

    // Fetch the info entry for the field

    // Fast hash-table lookup
    //assert( ArraySize(fmtinfo)==25 );
    idx = (c & 0xFFFFFFFF)%25;
    if ((fmtinfo[idx].fmttype | 0) == c || (fmtinfo[idx = fmtinfo[idx].iNxt].fmttype | 0) == c) {
      infop = &fmtinfo[idx];
      xtype = infop->type;
    } else {
      infop = &fmtinfo[0];
      xtype = etINVALID;
    }

    //At this point, variables are initialized as follows:

    //  flag_alternateform          TRUE if a '#' is present.
    //  flag_altform2               TRUE if a '!' is present.
    //  flag_prefix                 '+' or ' ' or zero
    //  flag_leftjustify            TRUE if a '-' is present or if the
    //                              field width was negative.
    //  flag_zeropad                TRUE if the width began with 0.
    //  flag_long                   1 for "l", 2 for "ll"
    //  width                       The specified field width.  This is
    //                              always non-negative.  Zero is the default.
    //  precision                   The specified precision.  The default
    //                              is -1.
    //  xtype                       The class of the conversion.
    //  infop                       Pointer to the appropriate info struct.
    //assert( width>=0 );
    //assert( precision>=(-1) );
    switch (xtype) {
      case etPOINTER:
      if (8 == 8) {
        sq_t2 = 2;
      } else {
        if (8 == 8) {
          sq_t1 = 1;
        } else {
          sq_t1 = 0;
        }
        sq_t2 = sq_t1;
      }
      flag_long = sq_t2;
      // no break
      case etORDINAL:
      case etRADIX:
      cThousand = 0;
      // no break
      case etDECIMAL:
      if (infop->flags & FLAG_SIGNED) {
        I64 v;
        if (bArgList) {
          v = getIntArg(pArgList);
        } else if (flag_long) {
          if (flag_long == 2) {
            v = *ap++;
          } else {
            v = *ap++;
          }
        } else {
          v = *SqPtr(ap++)(I32 *);
        }
        if (v < 0) {
          longvalue = ~v;
          longvalue++;
          prefix = '-';
        } else {
          longvalue = v;
          prefix = flag_prefix;
        }
      } else {
        if (bArgList) {
          longvalue = getIntArg(pArgList);
        } else if (flag_long) {
          if (flag_long == 2) {
            longvalue = *SqPtr(ap++)(U64 *);
          } else {
            longvalue = *SqPtr(ap++)(U64 *);
          }
        } else {
          longvalue = *SqPtr(ap++)(U32 *);
        }
        prefix = 0;
      }

      if (longvalue == 0) {
        flag_alternateform = 0;
      }
      if (flag_zeropad) {
        if (flag_alternateform) {
          I64 szPrefix = (infop->flags >> PREFIXOFST) & 3;
          //assert( szPrefix>=0 && szPrefix<=2 );
          width -= szPrefix;
        }
        if (precision < width - (prefix != 0)) {
          precision = width - (prefix != 0);
        }
      }
      if (precision < etBUFSIZE - 10 - etBUFSIZE/3) {
        nOut = etBUFSIZE;
        zOut = buf;
      } else {
        U64 n;
        n = precision + 10;
        if (cThousand) {
          n += precision/3;
        }
        zOut = zExtra = printfTempBuf(pAccum,n);
        if (zOut == 0) {
          return;
        }
        nOut = SqI32(n);
      }
      bufpt = &zOut[nOut - 1];
      if (xtype == etORDINAL) {
        I64 x = SqI32(longvalue%10);
        if (x >= 4 || longvalue/10%10 == 1) {
          x = 0;
        }
        *--bufpt = sqlite3_str_vappendf_zOrd[x*2 + 1];
        *--bufpt = sqlite3_str_vappendf_zOrd[x*2];
      }
      {
        U8 *cset = &aDigits[infop->charset];
        I64 base = infop->base;
        do {
          // Convert to ascii
          *--bufpt = cset[longvalue%base];
          longvalue = longvalue/base;
        } while (longvalue > 0);
      }
      length = &zOut[nOut - 1] - bufpt;
      if (precision > length) {
        // zero pad
        I64 nn = precision - length;
        bufpt -= nn;
        MemSet(bufpt,'0',nn);
        length = precision;
      }
      if (cThousand) {
        nn = (length - 1)/3;  //Number of "," to insert
        I64 ix = (length - 1)%3 + 1;
        I64 ii;
        bufpt -= nn;
        for (ii = 0; nn > 0; ii++) {
          bufpt[ii] = bufpt[ii + nn];
          ix--;
          if (ix == 0) {
            bufpt[++ii] = cThousand;
            nn--;
            ix = 3;
          }
        }
      }
      if (prefix) {
        *--bufpt = prefix;
      }  //Add sign
      if (flag_alternateform && infop->prefix) {
        // Add "0" or "0x"
        U8 *pre;
        pre = &aPrefix[infop->prefix];
        for (; (x = *pre) != 0; pre++) {
          *--bufpt = x;
        }
      }
      length = &zOut[nOut - 1] - bufpt;
      break;
      case etFLOAT:
      case etEXP:
      case etGENERIC:
      {
        CFpDecode s;
        I64 iRound;
        I64 j;
        I64 szBufNeeded;  //Size needed to hold the output

        if (bArgList) {
          realvalue = getDoubleArg(pArgList);
        } else {
          realvalue = *SqPtr(ap++)(F64 *);
        }
        if (precision < 0) {
          precision = 6;
        }  //Set default precision
        if (precision > SQLITE_FP_PRECISION_LIMIT) {
          precision = SQLITE_FP_PRECISION_LIMIT;
        }
        if (xtype == etFLOAT) {
          iRound = SqI32(-precision);
        } else if (xtype == etGENERIC) {
          if (precision == 0) {
            precision = 1;
          }
          iRound = SqI32(precision);
        } else {
          iRound = SqI32(precision + 1);
        }
        if (flag_altform2) {
          sq_t3 = 20;
        } else {
          sq_t3 = 16;
        }
        sqlite3FpDecode(&s,realvalue,iRound,sq_t3);
        if (s.isSpecial) {
          if (s.isSpecial == 2) {
            if (flag_zeropad) {
              bufpt = "null";
              length = 4;
            } else {
              bufpt = "NaN";
              length = 3;
            }
            break;
          } else if (flag_zeropad) {
            s.z[0] = '9';
            s.iDP = 1000;
            s.n = 1;
          } else {
            MemCpy(buf,"-Inf",5);
            bufpt = buf;
            if (s.sign == '-') {
              // no-op
            } else if (flag_prefix) {
              buf[0] = flag_prefix;
            } else {
              bufpt++;
            }
            length = SqStrLen(bufpt);
            break;
          }
        }
        if (s.sign == '-') {
          if (flag_alternateform && !flag_prefix && xtype == etFLOAT && s.iDP <= iRound) {
            // Suppress the minus sign if all of the following are true:
            //  *  The value displayed is zero
            //  *  The '#' flag is used
            //  *  The '+' flag is not used, and
            //  *  The format is %f
            prefix = 0;
          } else {
            prefix = '-';
          }
        } else {
          prefix = flag_prefix;
        }

        exp = s.iDP - 1;

        //If the field type is etGENERIC, then convert to either etEXP
        //or etFLOAT, as appropriate.
        if (xtype == etGENERIC) {
          //assert( precision>0 );
          precision--;
          flag_rtz = !flag_alternateform;
          if (exp < -4 || exp > precision) {
            xtype = etEXP;
          } else {
            precision = precision - exp;
            xtype = etFLOAT;
          }
        } else {
          flag_rtz = flag_altform2;
        }
        if (xtype == etEXP) {
          e2 = 0;
        } else {
          e2 = s.iDP - 1;
        }

        if (e2 > 0) {
          sq_t4 = e2;
        } else {
          sq_t4 = 0;
        }
        szBufNeeded = sq_t4 + precision + width + 10;
        if (cThousand && e2 > 0) {
          szBufNeeded += (e2 + 2)/3;
        }
        if (szBufNeeded + pAccum->nChar >= (pAccum->nAlloc | 0)) {
          if (pAccum->mxAlloc == 0 && pAccum->accError == 0) {
            // Unable to allocate space in pAccum, perhaps because it
            //is coming from sqlite3_snprintf() or similar.  We'll have
            //to render into temporary space and the memcpy() it over.
            bufpt = sqlite3_malloc64(szBufNeeded);
            if (bufpt == 0) {
              sqlite3StrAccumSetError(pAccum,SQLITE_NOMEM);
              return;
            }
            zExtra = bufpt;
          } else if (sqlite3StrAccumEnlarge(pAccum,szBufNeeded) < szBufNeeded) {
            width = length = 0;
            break;
          } else {
            bufpt = pAccum->zText + pAccum->nChar;
          }
        } else {
          bufpt = pAccum->zText + pAccum->nChar;
        }
        zOut = bufpt;

        if (precision > 0) {
          sq_t5 = 1;
        } else {
          sq_t5 = 0;
        }
        flag_dp = sq_t5 | flag_alternateform | flag_altform2;
        // The sign in front of the number
        if (prefix) {
          *bufpt++ = prefix;
        }
        // Digits prior to the decimal point
        j = 0;
        //assert( s.n>0 );
        if (e2 < 0) {
          *bufpt++ = '0';
        } else if (cThousand) {
          for (; e2 >= 0; e2--) {
            if (j < s.n) {
              sq_t6 = s.z[j++];
            } else {
              sq_t6 = '0';
            }
            *bufpt++ = sq_t6;
            if (e2%3 == 0 && e2 > 1) {
              *bufpt++ = ',';
            }
          }
        } else {
          j = e2 + 1;
          if (j > s.n) {
            j = s.n;
          }
          MemCpy(bufpt,s.z,j);
          bufpt += j;
          e2 -= j;
          if (e2 >= 0) {
            MemSet(bufpt,'0',e2 + 1);
            bufpt += e2 + 1;
            e2 = -1;
          }
        }
        // The decimal point
        if (flag_dp) {
          *bufpt++ = '.';
        }
        // "0" digits after the decimal point but before the first
        //significant digit of the number
        if (e2 < -1 && precision > 0) {
          I64 nn2 = -1 - e2;
          if (nn2 > precision) {
            nn2 = SqI32(precision);
          }
          MemSet(bufpt,'0',nn2);
          bufpt += nn2;
          precision -= nn2;
        }
        // Significant digits after the decimal point
        if (precision > 0) {
          nn2 = s.n - j;
          if (nn2 > precision) {
            nn2 = SqI32(precision);
          }
          if (nn2 > 0) {
            MemCpy(bufpt,s.z + j,nn2);
            bufpt += nn2;
            precision -= nn2;
          }
          if (precision > 0 && !flag_rtz) {
            MemSet(bufpt,'0',precision);
            bufpt += precision;
          }
        }
        // Remove trailing zeros and the "." if no digits follow the "."
        if (flag_rtz && flag_dp) {
          while (bufpt[-1] == '0') {
            *--bufpt = 0;
          }
          //assert( bufpt>zOut );
          if (bufpt[-1] == '.') {
            if (flag_altform2) {
              *bufpt++ = '0';
            } else {
              *--bufpt = 0;
            }
          }
        }
        // Add the "eNNN" suffix
        if (xtype == etEXP) {
          exp = s.iDP - 1;
          *bufpt++ = aDigits[infop->charset];
          if (exp < 0) {
            *bufpt++ = '-';
            exp = -exp;
          } else {
            *bufpt++ = '+';
          }
          if (exp >= 100) {
            *bufpt++ = (exp/100 + '0') & 0xFF;  //100's digit
            exp %= 100;
          }
          *bufpt++ = (exp/10 + '0') & 0xFF;  //10's digit
          *bufpt++ = (exp%10 + '0') & 0xFF;  //1's digit
        }

        length = bufpt - zOut;
        //assert( length <= szBufNeeded );
        if (length < width) {
          I64 nPad = width - length;
          if (flag_leftjustify) {
            MemSet(bufpt,' ',nPad);
          } else if (!flag_zeropad) {
            SqMemMove(zOut + nPad,zOut,length);
            MemSet(zOut,' ',nPad);
          } else {
            I64 adj = prefix != 0;
            SqMemMove(zOut + nPad + adj,zOut + adj,length - adj);
            MemSet(zOut + adj,'0',nPad);
          }
          length = width;
        }

        if (zExtra == 0) {
          // The result is being rendered directory into pAccum.  This
          //is the common and fast case
          //assert( pAccum->nChar + length < SMXV(pAccum->nChar) );
          pAccum->nChar += length;
          zOut[length] = 0;
          continue;
        } else {
          // We were unable to render directly into pAccum because we
          //couldn't allocate sufficient memory.  We need to memcpy()
          //the rendering (or some prefix thereof) into the output
          //buffer.
          bufpt[0] = 0;
          bufpt = zExtra;
          break;
        }
      }
      case etSIZE:
      if (!bArgList) {
        **SqPtr(ap++)(I32 **) = pAccum->nChar;
      }
      length = width = 0;
      break;
      case etPERCENT:
      buf[0] = '%';
      bufpt = buf;
      length = 1;
      break;
      case etCHARX:
      if (bArgList) {
        bufpt = getTextArg(pArgList);
        length = 1;
        if (bufpt) {
          buf[0] = c = *bufpt++;
          if ((c & 0xc0) == 0xc0) {
            while (length < 4 && (bufpt[0] & 0xc0) == 0x80) {
              buf[length++] = *bufpt++;
            }
          }
        } else {
          buf[0] = 0;
        }
      } else {
        I64 ch = *SqPtr(ap++)(U32 *);
        length = sqlite3AppendOneUtf8Character(buf,ch);
      }
      if (precision > 1) {
        I64 nPrior = 1;
        width -= precision - 1;
        if (width > 1 && !flag_leftjustify) {
          sqlite3StrAppendchar64(pAccum,width - 1,' ');
          width = 0;
        }
        sqlite3StrAppend64(pAccum,buf,length);
        precision--;
        while (precision > 1) {
          I64 nCopyBytes;
          if (nPrior > precision - 1) {
            nPrior = precision - 1;
          }
          nCopyBytes = length*nPrior;
          if (sqlite3StrAccumEnlargeIfNeeded(pAccum,nCopyBytes)) {
            break;
          }
          sqlite3_str_append(pAccum,&pAccum->zText[pAccum->nChar - nCopyBytes],SqI32(nCopyBytes));
          precision -= nPrior;
          nPrior *= 2;
        }
      }
      bufpt = buf;
      flag_altform2 = 1;
      goto adjust_width_for_utf8;
      case etSTRING:
      case etDYNSTRING:
      if (bArgList) {
        bufpt = getTextArg(pArgList);
        xtype = etSTRING;
      } else {
        bufpt = *SqPtr(ap++)(U8 **);
      }
      if (bufpt == 0) {
        bufpt = "";
      } else if (xtype == etDYNSTRING) {
        if (pAccum->nChar == 0 && pAccum->mxAlloc && width == 0 && precision < 0 &&
            pAccum->accError == 0) {
          // Special optimization for sqlite3_mprintf("%z..."):
          //Extend an existing memory allocation rather than creating
          //a new one.
          //assert( (pAccum->printfFlags&SQLITE_PRINTF_MALLOCED)==0 );
          pAccum->zText = bufpt;
          pAccum->nAlloc = sqlite3DbMallocSize(pAccum->db,bufpt);
          pAccum->nChar = 0x7fffffff & SqI32(SqStrLen(bufpt));
          pAccum->printfFlags |= SQLITE_PRINTF_MALLOCED;
          length = 0;
          break;
        }
        zExtra = bufpt;
      }
      if (precision >= 0) {
        if (flag_altform2) {
          // Set length to the number of bytes needed in order to display
          //precision characters
          U8 *z = bufpt;
          while (precision-- > 0 && z[0]) {
            {
              if (*z++ >= 192) {
                while ((*z & 192) == 128) {
                  z++;
                }
              }
            }
          }
          length = z - bufpt;
        } else {
          for (length = 0; length < precision && bufpt[length]; length++) {
          }
        }
      } else {
        length = SqStrLen(bufpt);
      }
adjust_width_for_utf8:
      if (flag_altform2 && width > 0) {
        // Adjust width to account for extra bytes in UTF-8 characters
        I64 ii2 = length - 1;
        while (ii2 >= 0) {
          if ((bufpt[ii2--] & 0xc0) == 0x80) {
            width++;
          }
        }
      }
      break;
      case etESCAPE_j:  //%j: JSON string literal w/o "..."
      case etESCAPE_J:
      {
        // %J: Generate a JSON string literal
        U8 *escarg;
        I64 i;
        I64 j2;
        I64 px2;
        I64 iStart;

        if (bArgList) {
          escarg = getTextArg(pArgList);
        } else {
          escarg = *SqPtr(ap++)(U8 **);
        }
        iStart = sqlite3_str_length(pAccum);
        if (escarg == 0) {
          if (xtype == etESCAPE_J) {
            sqlite3_str_append(pAccum,"null",4);
          }
        } else {
          if (xtype == etESCAPE_J) {
            sqlite3_str_append(pAccum,"\"",1);
          }
          px2 = precision;
          if (px2 < 0) {
            px2 = 0x7fffffff;
          } else if (flag_altform2) {
            // Convert precision from code-points to bytes
            for (i = 0; i < px2 && escarg[i]; i++) {
              if ((escarg[i] & 0xc0) == 0x80) {
                px2++;
              }
            }
            if (i == px2) {
              while ((escarg[px2] & 0xc0) == 0x80) {
                px2++;
              }
            }
          }
          for (i = j2 = 0; i < px2; i++) {
            if ((ch = escarg[i]) <= 0x1f || ch == '"' || ch == '\\') {
              if (j2 < i) {
                sqlite3StrAppend64(pAccum,&escarg[j2],i - j2);
              }
              j2 = i + 1;
              if (ch == 0) {
                break;
              }
              sqlite3_str_appendchar(pAccum,1,'\\');
              if (ch > 0x1f) {
                sqlite3_str_appendchar(pAccum,1,ch);
              } else if (((1 << ch) & 0xFFFFFFFF & 0x3700) != 0) {
                sq_t7 = "btn?fr";
                ch = sq_t7[ch - 8];
                sqlite3_str_appendchar(pAccum,1,ch);
              } else {
                sqlite3_str_append(pAccum,"u00",3);
                sqlite3_str_appendchar(pAccum,1,aHex[ch >> 4]);
                sqlite3_str_appendchar(pAccum,1,aHex[ch & 0xf]);
              }
            }
          }
          if (j2 < i) {
            sqlite3StrAppend64(pAccum,&escarg[j2],i - j2);
          }
          if (xtype == etESCAPE_J) {
            sqlite3_str_append(pAccum,"\"",1);
          }
        }
        if (width > 0 && sqlite3_str_errcode(pAccum) == SQLITE_OK) {
          I64 n2 = sqlite3_str_length(pAccum) - iStart;
          I64 len = n2;
          U8 *zz;
          if (flag_altform2 && n2 > 0) {
            zz = sqlite3_str_value(pAccum);
            for (i = iStart; zz[i]; i++) {
              if ((zz[i] & 0xc0) == 0x80) {
                len--;
              }
            }
          }
          if (width > len) {
            I64 sp = width - len;
            //assert( sp>0 && sp<=0x7fffffff );
            sqlite3StrAppendchar64(pAccum,SqI32(sp),' ');
            if (!flag_leftjustify && n2 > 0 && sqlite3_str_errcode(pAccum) == 0) {
              zz = sqlite3_str_value(pAccum);
              zz += iStart;
              SqMemMove(zz + sp,zz,n2);
              MemSet(zz,' ',sp);
            }
          }
        }
        continue;
      }
      case etESCAPE_q:  //%q: Escape ' characters
      case etESCAPE_Q:  //%Q: Escape ' and enclose in '...'
      case etESCAPE_w:
      {
        // %w: Escape " characters
        I64 k;
        I64 needQuote = 0;
        I64 q;

        if (bArgList) {
          escarg = getTextArg(pArgList);
        } else {
          escarg = *SqPtr(ap++)(U8 **);
        }
        if (escarg == 0) {
          if (xtype == etESCAPE_Q) {
            escarg = "NULL";
          } else {
            escarg = "(NULL)";
          }
        } else if (xtype == etESCAPE_Q) {
          needQuote = 1;
        }
        if (xtype == etESCAPE_w) {
          q = '"';
          flag_alternateform = 0;
        } else {
          q = '\'';
        }
        // For %q, %Q, and %w, the precision is the number of bytes (or
        //characters if the ! flags is present) to use from the input.
        //Because of the extra quoting characters inserted, the number
        //of output characters may be larger than the precision.
        k = precision;
        for (i = n2 = 0; k != 0 && (ch = escarg[i]) != 0; i++,k--) {
          if (ch == q) {
            n2++;
          }
          if (flag_altform2 && (ch & 0xc0) == 0xc0) {
            while ((escarg[i + 1] & 0xc0) == 0x80) {
              i++;
            }
          }
        }
        if (flag_alternateform) {
          // For %#q, do unistr()-style backslash escapes for
          //all control characters, and for backslash itself.
          //For %#Q, do the same but only if there is at least
          //one control character.
          I64 nBack = 0;
          I64 nCtrl = 0;
          for (k = 0; k < i; k++) {
            if (escarg[k] == '\\') {
              nBack++;
            } else if (escarg[k] <= 0x1f) {
              nCtrl++;
            }
          }
          if (nCtrl || xtype == etESCAPE_q) {
            n2 += nBack + 5*nCtrl;
            if (xtype == etESCAPE_Q) {
              n2 += 10;
              needQuote = 2;
            }
          } else {
            flag_alternateform = 0;
          }
        }
        n2 += i + 3;
        if (n2 > etBUFSIZE) {
          bufpt = zExtra = printfTempBuf(pAccum,n2);
          if (bufpt == 0) {
            return;
          }
        } else {
          bufpt = buf;
        }
        j2 = 0;
        if (needQuote) {
          if (needQuote == 2) {
            MemCpy(&bufpt[j2],"unistr('",8);
            j2 += 8;
          } else {
            bufpt[j2++] = '\'';
          }
        }
        k = i;
        if (flag_alternateform) {
          for (i = 0; i < k; i++) {
            bufpt[j2++] = ch = escarg[i];
            if (ch == q) {
              bufpt[j2++] = ch;
            } else if (ch == '\\') {
              bufpt[j2++] = '\\';
            } else if (ch <= 0x1f) {
              bufpt[j2 - 1] = '\\';
              bufpt[j2++] = 'u';
              bufpt[j2++] = '0';
              bufpt[j2++] = '0';
              if (ch >= 0x10) {
                sq_t8 = '1';
              } else {
                sq_t8 = '0';
              }
              bufpt[j2++] = sq_t8;
              bufpt[j2++] = aHex[ch & 0xf];
            }
          }
        } else {
          for (i = 0; i < k; i++) {
            bufpt[j2++] = ch = escarg[i];
            if (ch == q) {
              bufpt[j2++] = ch;
            }
          }
        }
        if (needQuote) {
          bufpt[j2++] = '\'';
          if (needQuote == 2) {
            bufpt[j2++] = ')';
          }
        }
        bufpt[j2] = 0;
        length = j2;
        goto adjust_width_for_utf8;
      }
      case etTOKEN:
      {
        if ((pAccum->printfFlags & SQLITE_PRINTF_INTERNAL) == 0) {
          return;
        }
        if (flag_alternateform) {
          // %#T means an Expr pointer that uses Expr.u.zToken
          CExpr *pExpr = *SqPtr(ap++)(CExpr **);
          if (pExpr && !((pExpr->flags & 2048) != 0)) {
            sqlite3_str_appendall(pAccum,pExpr->u.zToken);
            sqlite3RecordErrorOffsetOfExpr(pAccum->db,pExpr);
          }
        } else {
          // %T means a Token pointer
          CToken *pToken = *SqPtr(ap++)(CToken **);
          //assert( bArgList==0 );
          if (pToken && pToken->n) {
            sqlite3_str_append(pAccum,pToken->z,SqI32(pToken->n));
            sqlite3RecordErrorByteOffset(pAccum->db,pToken->z);
          }
        }
        length = width = 0;
        break;
      }
      case etSRCITEM:
      {
        CSrcItem *pItem;
        if ((pAccum->printfFlags & SQLITE_PRINTF_INTERNAL) == 0) {
          return;
        }
        pItem = *SqPtr(ap++)(CSrcItem **);
        //assert( bArgList==0 );
        if (pItem->zAlias && !flag_altform2) {
          sqlite3_str_appendall(pAccum,pItem->zAlias);
        } else if (pItem->zName) {
          if (pItem->fg.fixedSchema == 0 && pItem->fg.isSubquery == 0 && pItem->u4.zDatabase != 0) {
            sqlite3_str_appendall(pAccum,pItem->u4.zDatabase);
            sqlite3_str_append(pAccum,".",1);
          }
          sqlite3_str_appendall(pAccum,pItem->zName);
        } else if (pItem->zAlias) {
          sqlite3_str_appendall(pAccum,pItem->zAlias);
        } else if (pItem->fg.isSubquery) {
          // Because of tag-20240424-1
          CSelect *pSel = pItem->u4.pSubq->pSelect;
          //assert( pSel!=0 );
          if (pSel->selFlags & SF_NestedFrom) {
            sqlite3_str_appendf(pAccum,"(join-%u)",pSel->selId);
          } else if (pSel->selFlags & SF_MultiValue) {
            //assert( !pItem->fg.isTabFunc && !pItem->fg.isIndexedBy );
            sqlite3_str_appendf(pAccum,"%u-ROW VALUES CLAUSE",pItem->u1.nRow);
          } else {
            sqlite3_str_appendf(pAccum,"(subquery-%u)",pSel->selId);
          }
        }
        length = width = 0;
        break;
      }
      default:
      {
        //assert( xtype==etINVALID );
        return;
      }
    }  //End switch over the format type
    //The text of the conversion is pointed to by "bufpt" and is
    //"length" characters long.  The field width is "width".  Do
    //the output.  Both length and width are in bytes, not characters,
    //at this point.  If the "!" flag was present on string conversions
    //indicating that width and precision should be expressed in characters,
    //then the values have been translated prior to reaching this point.
    width -= length;
    if (width > 0) {
      if (!flag_leftjustify) {
        sqlite3StrAppendchar64(pAccum,width,' ');
      }
      sqlite3StrAppend64(pAccum,bufpt,length);
      if (flag_leftjustify) {
        sqlite3StrAppendchar64(pAccum,width,' ');
      }
    } else {
      sqlite3StrAppend64(pAccum,bufpt,length);
    }

    if (zExtra) {
      sqlite3DbFree(pAccum->db,zExtra);
      zExtra = 0;
    }
  }  //End for loop over the format string
}

//The z string points to the first character of a token that is
//associated with an error.  If db does not already have an error
//byte offset recorded, try to compute the error byte offset for
//z and set the error byte offset in db.
U0 sqlite3RecordErrorByteOffset(Csqlite3 *db, U8 *z)
{
  CParse *pParse;
  U8 *zText;
  U8 *zEnd;
  //assert( z!=0 );
  if (db == 0) {
    return;
  }
  if (db->errByteOffset != -2) {
    return;
  }
  pParse = db->pParse;
  if (pParse == 0) {
    return;
  }
  zText = pParse->zTail;
  if (zText == 0) {
    return;
  }
  zEnd = &zText[SqStrLen(zText)];
  if (SqU64(SqPtrInt(z)) >= SqPtrInt(zText) && SqU64(SqPtrInt(z)) < SqPtrInt(zEnd)) {
    db->errByteOffset = SqI32(z - zText);
  }
}

//If pExpr has a byte offset for the start of a token, record that as
//as the error offset.
U0 sqlite3RecordErrorOffsetOfExpr(Csqlite3 *db, CExpr *pExpr)
{
  while (pExpr) {
    if ((pExpr->flags & (16384 | 65536)) != 0) {
      return;
    }
    if ((pExpr->flags & (1 | 2)) != 0 || pExpr->w.iOfst <= 0) {
      pExpr = pExpr->pLeft;
    } else {
      break;
    }
  }
  if (pExpr == 0) {
    return;
  }
  if ((pExpr->flags & 0x40000000) != 0) {
    return;
  }
  db->errByteOffset = pExpr->w.iOfst;
}

//Enlarge the memory allocation on a StrAccum object so that it is
//able to accept at least N more bytes of text.
//Return the number of bytes of text that StrAccum is able to accept
//after the attempted enlargement.  The value returned might be zero.
I32 sqlite3StrAccumEnlarge(Csqlite3_str *p, I64 N)
{
  U8 *sq_t1;
  U8 *zNew;
  //assert( p->nChar+N >= p->nAlloc );  //Only called if really needed
  if (p->accError) {
    return 0;
  }
  if (p->mxAlloc == 0) {
    sqlite3StrAccumSetError(p,SQLITE_TOOBIG);
    return SqI32((((p->nAlloc - p->nChar) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF);
  } else {
    U8 *zOld;
    if ((p->printfFlags & 4) != 0) {
      sq_t1 = p->zText;
    } else {
      sq_t1 = 0;
    }
    zOld = sq_t1;
    I64 szNew = p->nChar + N + 1;
    if (szNew + p->nChar <= (p->mxAlloc | 0)) {
      // Force exponential buffer size growth as long as it does not overflow,
      //to avoid having to call this routine too often
      szNew += p->nChar;
    }
    if (szNew > (p->mxAlloc | 0)) {
      sqlite3_str_reset(p);
      sqlite3StrAccumSetError(p,SQLITE_TOOBIG);
      return 0;
    } else {
      p->nAlloc = SqI32(szNew);
    }
    if (p->db) {
      zNew = sqlite3DbRealloc(p->db,zOld,p->nAlloc);
    } else {
      zNew = sqlite3Realloc(zOld,p->nAlloc);
    }
    if (zNew) {
      //assert( p->zText!=0 || p->nChar==0 );
      if (!((p->printfFlags & 4) != 0) && p->nChar > 0) {
        MemCpy(zNew,p->zText,p->nChar);
      }
      p->zText = zNew;
      p->nAlloc = sqlite3DbMallocSize(p->db,zNew);
      p->printfFlags |= SQLITE_PRINTF_MALLOCED;
    } else {
      sqlite3_str_reset(p);
      sqlite3StrAccumSetError(p,SQLITE_NOMEM);
      return 0;
    }
  }
  //assert( N>=0 && N<=0x7fffffff );
  return SqI32(N);
}

I32 sqlite3StrAccumEnlargeIfNeeded(Csqlite3_str *p, I64 N)
{
  if (N + p->nChar >= (p->nAlloc | 0)) {
    sqlite3StrAccumEnlarge(p,N);
  }
  return p->accError;
}

//Append N copies of character c to the given string buffer.
U0 sqlite3_str_appendchar(Csqlite3_str *p, I32 N, U8 c)
{
  if (((p->nChar + N) | 0) >= (p->nAlloc | 0) && SqI32(N = sqlite3StrAccumEnlarge(p,N)) <= 0) {
    return;
  }
  while (N-- > 0) {
    p->zText[p->nChar++] = c;
  }
}

U0 sqlite3StrAppendchar64(Csqlite3_str *p, I64 N, U8 c)
{
  if (p->nChar + N >= (p->nAlloc | 0) && (N = sqlite3StrAccumEnlarge(p,N)) <= 0) {
    return;
  }
  while (N-- > 0) {
    p->zText[p->nChar++] = c;
  }
}

//The StrAccum "p" is not large enough to accept N new bytes of z[].
//So enlarge if first, then do the append.
//This is a helper routine to sqlite3_str_append() that does special-case
//work (enlarging the buffer) using tail recursion, so that the
//sqlite3_str_append() routine can use fast calling semantics.
U0 enlargeAndAppend(Csqlite3_str *p, U8 *z, I32 N)
{
  N = sqlite3StrAccumEnlarge(p,N);
  //assert( z!=0 || N==0 );
  if (N > 0) {
    MemCpy(&p->zText[p->nChar],z,N);
    p->nChar += N;
  }
}

//Append N bytes of text from z to the StrAccum object.  Increase the
//size of the memory allocation for StrAccum if necessary.
U0 sqlite3_str_append(Csqlite3_str *p, U8 *z, I32 N)
{
  //assert( z!=0 || N==0 );
  //assert( p->zText!=0 || p->nChar==0 || p->accError );
  //assert( N>=0 );
  //assert( p->accError==0 || p->nAlloc==0 || p->mxAlloc==0 );
  if (((p->nChar + (N & 0xFFFFFFFF)) & 0xFFFFFFFF) >= p->nAlloc) {
    enlargeAndAppend(p,z,N);
  } else if (N) {
    //assert( p->zText );
    p->nChar += N;
    MemCpy(&p->zText[(p->nChar - (N & 0xFFFFFFFF)) & 0xFFFFFFFF],z,N);
  }
}

U0 sqlite3StrAppend64(Csqlite3_str *p, U8 *z, I64 N)
{
  //assert( z!=0 || N==0 );
  //assert( p->zText!=0 || p->nChar==0 || p->accError );
  //assert( N>=0 );
  //assert( p->accError==0 || p->nAlloc==0 || p->mxAlloc==0 );
  if (p->nChar + N >= (p->nAlloc | 0)) {
    enlargeAndAppend(p,z,SqI32(N));
  } else if (N) {
    //assert( p->zText );
    p->nChar += N;
    MemCpy(&p->zText[p->nChar - N],z,N);
  }
}

//Append the complete text of zero-terminated string z[] to the p string.
U0 sqlite3_str_appendall(Csqlite3_str *p, U8 *z)
{
  sqlite3_str_append(p,z,sqlite3Strlen30(z));
}

//Finish off a string by making sure it is zero-terminated.
//Return a pointer to the resulting string.  Return a NULL
//pointer if any kind of error was encountered.
U8 *strAccumFinishRealloc(Csqlite3_str *p)
{
  U8 *zText;
  //assert( p->mxAlloc>0 && !isMalloced(p) );
  zText = sqlite3DbMallocRaw(p->db,1 + p->nChar);
  if (zText) {
    MemCpy(zText,p->zText,(p->nChar + 1) & 0xFFFFFFFF);
    p->printfFlags |= SQLITE_PRINTF_MALLOCED;
  } else {
    sqlite3StrAccumSetError(p,SQLITE_NOMEM);
  }
  p->zText = zText;
  return zText;
}

U8 *sqlite3StrAccumFinish(Csqlite3_str *p)
{
  if (p->zText) {
    p->zText[p->nChar] = 0;
    if (p->mxAlloc > 0 && !((p->printfFlags & 4) != 0)) {
      return strAccumFinishRealloc(p);
    }
  }
  return p->zText;
}

// Finalize a string created using sqlite3_str_new().
U8 *sqlite3_str_finish(Csqlite3_str *p)
{
  U8 *z;
  if (p != 0 && p != &sqlite3OomStr) {
    z = sqlite3StrAccumFinish(p);
    sqlite3_free(p);
  } else {
    z = 0;
  }
  return z;
}

// Return any error code associated with p
I32 sqlite3_str_errcode(Csqlite3_str *p)
{
  if (p) {
    return p->accError;
  }
  return SQLITE_NOMEM;
}

// Return the current length of p in bytes
I32 sqlite3_str_length(Csqlite3_str *p)
{
  I64 sq_t1;
  if (p) {
    sq_t1 = p->nChar;
  } else {
    sq_t1 = 0;
  }
  return SqI32(sq_t1);
}

// Truncate the text of the string to be no more than N bytes.
U0 sqlite3_str_truncate(Csqlite3_str *p, I32 N)
{
  if (p != 0 && N >= 0 && (N & 0xFFFFFFFF) < p->nChar) {
    p->nChar = N;
    p->zText[p->nChar] = 0;
  }
}

// Return the current value for p
U8 *sqlite3_str_value(Csqlite3_str *p)
{
  if (p == 0 || p->nChar == 0) {
    return 0;
  }
  p->zText[p->nChar] = 0;
  return p->zText;
}

//Reset an StrAccum string.  Reclaim all malloced memory.
U0 sqlite3_str_reset(Csqlite3_str *p)
{
  if ((p->printfFlags & 4) != 0) {
    sqlite3DbFree(p->db,p->zText);
    p->printfFlags &= -5;
  } else if (p == &sqlite3OomStr) {
    return;
  }
  p->nAlloc = 0;
  p->nChar = 0;
  p->zText = 0;
}

//Destroy a dynamically allocate sqlite3_str object and all
//of its content, all in one call.
U0 sqlite3_str_free(Csqlite3_str *p)
{
  if (p != 0 && p != &sqlite3OomStr) {
    sqlite3_str_reset(p);
    sqlite3_free(p);
  }
}

//Initialize a string accumulator.
//p:     The accumulator to be initialized.
//db:    Pointer to a database connection.  May be NULL.  Lookaside
//       memory is used if not NULL. db->mallocFailed is set appropriately
//       when not NULL.
//zBase: An initial buffer.  May be NULL in which case the initial buffer
//       is malloced.
//n:     Size of zBase in bytes.  If total space requirements never exceed
//       n then no memory allocations ever occur.
//mx:    Maximum number of bytes to accumulate.  If mx==0 then no memory
//       allocations will ever occur.
U0 sqlite3StrAccumInit(Csqlite3_str *p, Csqlite3 *db, U8 *zBase, I32 n, I32 mx)
{
  p->zText = zBase;
  p->db = db;
  p->nAlloc = n;
  p->mxAlloc = mx;
  p->nChar = 0;
  p->accError = 0;
  p->printfFlags = 0;
}

// Allocate and initialize a new dynamic string object
Csqlite3_str *sqlite3_str_new(Csqlite3 *db)
{
  I64 sq_t1;
  Csqlite3_str *p = sqlite3_malloc64(sizeof(Csqlite3_str));
  if (p) {
    if (db) {
      sq_t1 = db->aLimit[SQLITE_LIMIT_LENGTH];
    } else {
      sq_t1 = SQLITE_MAX_LENGTH;
    }
    sqlite3StrAccumInit(p,0,0,0,sq_t1);
  } else {
    p = &sqlite3OomStr;
  }
  return p;
}

//Print into memory obtained from sqliteMalloc().  Use the internal
//%-conversion extensions.
U8 *sqlite3VMPrintf(Csqlite3 *db, U8 *zFormat, I64 *ap)
{
  U8 *z;
  U8 zBase[70];
  Csqlite3_str acc;
  //assert( db!=0 );
  sqlite3StrAccumInit(&acc,db,zBase,70,db->aLimit[SQLITE_LIMIT_LENGTH]);
  acc.printfFlags = SQLITE_PRINTF_INTERNAL;
  sqlite3_str_vappendf(&acc,zFormat,ap);
  z = sqlite3StrAccumFinish(&acc);
  if (acc.accError == SQLITE_NOMEM) {
    sqlite3OomFault(db);
  }
  return z;
}

//Print into memory obtained from sqliteMalloc().  Use the internal
//%-conversion extensions.
U8 *sqlite3MPrintf(Csqlite3 *db, U8 *zFormat, ...)
{
  I64 *ap;
  U8 *z;
  ap = argv;
  z = sqlite3VMPrintf(db,zFormat,ap);
  no_warn argc;
  return z;
}

//Print into memory obtained from sqlite3_malloc().  Omit the internal
//%-conversion extensions.
U8 *sqlite3_vmprintf(U8 *zFormat, I64 *ap)
{
  U8 *z;
  U8 zBase[70];
  Csqlite3_str acc;

  sqlite3StrAccumInit(&acc,0,zBase,70,SQLITE_MAX_LENGTH);
  sqlite3_str_vappendf(&acc,zFormat,ap);
  z = sqlite3StrAccumFinish(&acc);
  return z;
}

//Print into memory obtained from sqlite3_malloc()().  Omit the internal
//%-conversion extensions.
U8 *sqlite3_mprintf(U8 *zFormat, ...)
{
  I64 *ap;
  U8 *z;

  ap = argv;
  z = sqlite3_vmprintf(zFormat,ap);
  no_warn argc;
  return z;
}

//sqlite3_snprintf() works like snprintf() except that it ignores the
//current locale settings.  This is important for SQLite because we
//are not able to use a "," as the decimal point in place of "." as
//specified by some locales.
//Oops:  The first two arguments of sqlite3_snprintf() are backwards
//from the snprintf() standard.  Unfortunately, it is too late to change
//this without breaking compatibility, so we just have to live with the
//mistake.
//sqlite3_vsnprintf() is the varargs version.
U8 *sqlite3_vsnprintf(I32 n, U8 *zBuf, U8 *zFormat, I64 *ap)
{
  Csqlite3_str acc;
  if (n <= 0) {
    return zBuf;
  }

  sqlite3StrAccumInit(&acc,0,zBuf,n,0);
  sqlite3_str_vappendf(&acc,zFormat,ap);
  zBuf[acc.nChar] = 0;
  return zBuf;
}

U8 *sqlite3_snprintf(I32 n, U8 *zBuf, U8 *zFormat, ...)
{
  Csqlite3_str acc;
  I64 *ap;
  if (n <= 0) {
    return zBuf;
  }

  sqlite3StrAccumInit(&acc,0,zBuf,n,0);
  ap = argv;
  sqlite3_str_vappendf(&acc,zFormat,ap);
  zBuf[acc.nChar] = 0;
  no_warn argc;
  return zBuf;
}

//This is the routine that actually formats the sqlite3_log() message.
//We house it in a separate routine from sqlite3_log() to avoid using
//stack space on small-stack systems when logging is disabled.
//sqlite3_log() must render into a static buffer.  It cannot dynamically
//allocate memory because it might be called while the memory allocator
//mutex is held.
//sqlite3_str_vappendf() might ask for *temporary* memory allocations for
//certain format characters (%q) or for very large precisions or widths.
//Care must be taken that any sqlite3_log() calls that occur while the
//memory mutex is held do not use these mechanisms.
U0 renderLogMsg(I32 iErrCode, U8 *zFormat, I64 *ap)
{
  Csqlite3_str acc;  //String accumulator
  U8 zMsg[700];  //Complete log message

  sqlite3StrAccumInit(&acc,0,zMsg,700,0);
  sqlite3_str_vappendf(&acc,zFormat,ap);
  sqlite3Config.xLog(sqlite3Config.pLogArg,iErrCode,sqlite3StrAccumFinish(&acc));
}

//Format and write a message to the log if logging is enabled.
U0 sqlite3_log(I32 iErrCode, U8 *zFormat, ...)
{
  I64 *ap;  //Vararg list
  if (sqlite3Config.xLog) {
    ap = argv;
    renderLogMsg(iErrCode,zFormat,ap);
  }
  no_warn argc;
}

//variable-argument wrapper around sqlite3_str_vappendf(). The bFlags argument
//can contain the bit SQLITE_PRINTF_INTERNAL enable internal formats.
U0 sqlite3_str_appendf(Csqlite3_str *p, U8 *zFormat, ...)
{
  I64 *ap;
  ap = argv;
  sqlite3_str_vappendf(p,zFormat,ap);
  no_warn argc;
}

//Increase the reference count of the string by one.
//The input parameter is returned.
U8 *sqlite3RCStrRef(U8 *z)
{
  CRCStr *p = z(CRCStr *);
  //assert( p!=0 );
  p--;
  p->nRCRef++;
  return z;
}

//Decrease the reference count by one.  Free the string when the
//reference count reaches zero.
U0 sqlite3RCStrUnref(U8 *z)
{
  CRCStr *p = z(CRCStr *);
  //assert( p!=0 );
  p--;
  //assert( p->nRCRef>0 );
  if (p->nRCRef >= 2) {
    p->nRCRef--;
  } else {
    sqlite3_free(p);
  }
}

//Create a new string that is capable of holding N bytes of text, not counting
//the zero byte at the end.  The string is uninitialized.
//The reference count is initially 1.  Call sqlite3RCStrUnref() to free the
//newly allocated string.
//This routine returns 0 on an OOM.
U8 *sqlite3RCStrNew(U64 N)
{
  CRCStr *p = sqlite3_malloc64(N + sizeof(CRCStr) + 1);
  if (p == 0) {
    return 0;
  }
  p->nRCRef = 1;
  return (&p[1])(U8 *);
}

//Change the size of the string so that it is able to hold N bytes.
//The string might be reallocated, so return the new allocation.
U8 *sqlite3RCStrResize(U8 *z, U64 N)
{
  CRCStr *p = z(CRCStr *);
  CRCStr *pNew;
  //assert( p!=0 );
  p--;
  //assert( p->nRCRef==1 );
  pNew = sqlite3_realloc64(p,N + sizeof(CRCStr) + 1);
  if (pNew == 0) {
    sqlite3_free(p);
    return 0;
  } else {
    return (&pNew[1])(U8 *);
  }
}
;;
