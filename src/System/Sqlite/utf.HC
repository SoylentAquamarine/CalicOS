//utf.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 sqlite3Utf8Trans1[64]=
{
 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0x10,0x11,0x12,
 0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f,0x00,0x01,0x02,0x03,0x04,0x05,
 0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x00,
 0x01,0x02,0x03,0x00,0x01,0x00,0x00};

//Write a single UTF8 character whose value is v into the
//buffer starting at zOut.  zOut must be sized to hold at
//least four bytes.  Return the number of bytes needed
//to encode the new character.
I32 sqlite3AppendOneUtf8Character(U8 *zOut, U32 v)
{
  if (v < 0x00080) {
    zOut[0] = v & 0xff;
    return 1;
  }
  if (v < 0x00800) {
    zOut[0] = 0xc0 + ((v >> 6) & 0x1f);
    zOut[1] = 0x80 + (v & 0x3f);
    return 2;
  }
  if (v < 0x10000) {
    zOut[0] = 0xe0 + ((v >> 12) & 0x0f);
    zOut[1] = 0x80 + ((v >> 6) & 0x3f);
    zOut[2] = 0x80 + (v & 0x3f);
    return 3;
  }
  zOut[0] = 0xf0 + ((v >> 18) & 0x07);
  zOut[1] = 0x80 + ((v >> 12) & 0x3f);
  zOut[2] = 0x80 + ((v >> 6) & 0x3f);
  zOut[3] = 0x80 + (v & 0x3f);
  return 4;
}

U32 sqlite3Utf8Read(U8 **pz)
{
  I64 c;

  // Same as READ_UTF8() above but without the zTerm parameter.
  //For this routine, we assume the UTF8 string is always zero-terminated.
  c = *(*pz)++;
  if (c >= 0xc0) {
    c = sqlite3Utf8Trans1[(c - 0xc0) & 0xFFFFFFFF];
    while ((**pz & 0xc0) == 0x80) {
      c = (((c << 6) & 0xFFFFFFFF) + (0x3f & *(*pz)++)) & 0xFFFFFFFF;
    }
    if (c < 0x80 || (c & 0xFFFFF800) == 0xD800) {
      c = 0xFFFD;
    }
  }
  return c;
}

//Read a single UTF8 character out of buffer z[], but reading no
//more than n characters from the buffer.  z[] is not zero-terminated.
//Return the number of bytes used to construct the character.
//Invalid UTF8 might generate a strange result.  No effort is made
//to detect invalid UTF8.
//At most 4 bytes will be read out of z[].  The return value will always
//be between 1 and 4.
I32 sqlite3Utf8ReadLimited(U8 *z, I32 n, U32 *piOut)
{
  I64 c;
  I64 i = 1;
  //assert( n>0 );
  c = z[0];
  if (c >= 0xc0) {
    c = sqlite3Utf8Trans1[(c - 0xc0) & 0xFFFFFFFF];
    if (n > 4) {
      n = 4;
    }
    while (i < n && (z[i] & 0xc0) == 0x80) {
      c = (((c << 6) & 0xFFFFFFFF) + (0x3f & z[i])) & 0xFFFFFFFF;
      i++;
    }
  }
  *piOut = c;
  return i;
}

//pZ is a UTF-8 encoded unicode string. If nByte is less than zero,
//return the number of unicode characters in pZ up to (but not including)
//the first 0x00 byte. If nByte is not less than zero, return the
//number of unicode characters in the first nByte of pZ (or up to
//the first 0x00, whichever comes first).
I32 sqlite3Utf8CharLen(U8 *zIn, I32 nByte)
{
  I64 r = 0;
  U8 *z = zIn;
  U8 *zTerm;
  if (nByte >= 0) {
    zTerm = &z[nByte];
  } else {
    zTerm = 0x7FFFFFFFFFFFFFFF;
  }
  //assert( z<=zTerm );
  while (*z != 0 && z < zTerm) {
    {
      if (*z++ >= 192) {
        while ((*z & 192) == 128) {
          z++;
        }
      }
    }
    r++;
  }
  return r;
}
;;
