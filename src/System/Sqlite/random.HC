//random.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3PrngType sqlite3Prng;
Csqlite3PrngType sqlite3SavedPrng;
U32 sqlite3_randomness_chacha20_init[4]=
{
 0x61707865,0x3320646e,0x79622d32,0x6b206574};

U0 chacha_block(U32 *out, U32 *in)
{
  I64 i;
  U32 x[16];
  MemCpy(x,in,64);
  for (i = 0; i < 10; i++) {
    x[0] += x[4];
    x[12] ^= x[0];
    x[12] = ((x[12] << 16) & 0xFFFFFFFF) | (x[12] >> (32 - 16));
    x[8] += x[12];
    x[4] ^= x[8];
    x[4] = ((x[4] << 12) & 0xFFFFFFFF) | (x[4] >> (32 - 12));
    x[0] += x[4];
    x[12] ^= x[0];
    x[12] = ((x[12] << 8) & 0xFFFFFFFF) | (x[12] >> (32 - 8));
    x[8] += x[12];
    x[4] ^= x[8];
    x[4] = ((x[4] << 7) & 0xFFFFFFFF) | (x[4] >> (32 - 7));
    x[1] += x[5];
    x[13] ^= x[1];
    x[13] = ((x[13] << 16) & 0xFFFFFFFF) | (x[13] >> (32 - 16));
    x[9] += x[13];
    x[5] ^= x[9];
    x[5] = ((x[5] << 12) & 0xFFFFFFFF) | (x[5] >> (32 - 12));
    x[1] += x[5];
    x[13] ^= x[1];
    x[13] = ((x[13] << 8) & 0xFFFFFFFF) | (x[13] >> (32 - 8));
    x[9] += x[13];
    x[5] ^= x[9];
    x[5] = ((x[5] << 7) & 0xFFFFFFFF) | (x[5] >> (32 - 7));
    x[2] += x[6];
    x[14] ^= x[2];
    x[14] = ((x[14] << 16) & 0xFFFFFFFF) | (x[14] >> (32 - 16));
    x[10] += x[14];
    x[6] ^= x[10];
    x[6] = ((x[6] << 12) & 0xFFFFFFFF) | (x[6] >> (32 - 12));
    x[2] += x[6];
    x[14] ^= x[2];
    x[14] = ((x[14] << 8) & 0xFFFFFFFF) | (x[14] >> (32 - 8));
    x[10] += x[14];
    x[6] ^= x[10];
    x[6] = ((x[6] << 7) & 0xFFFFFFFF) | (x[6] >> (32 - 7));
    x[3] += x[7];
    x[15] ^= x[3];
    x[15] = ((x[15] << 16) & 0xFFFFFFFF) | (x[15] >> (32 - 16));
    x[11] += x[15];
    x[7] ^= x[11];
    x[7] = ((x[7] << 12) & 0xFFFFFFFF) | (x[7] >> (32 - 12));
    x[3] += x[7];
    x[15] ^= x[3];
    x[15] = ((x[15] << 8) & 0xFFFFFFFF) | (x[15] >> (32 - 8));
    x[11] += x[15];
    x[7] ^= x[11];
    x[7] = ((x[7] << 7) & 0xFFFFFFFF) | (x[7] >> (32 - 7));
    x[0] += x[5];
    x[15] ^= x[0];
    x[15] = ((x[15] << 16) & 0xFFFFFFFF) | (x[15] >> (32 - 16));
    x[10] += x[15];
    x[5] ^= x[10];
    x[5] = ((x[5] << 12) & 0xFFFFFFFF) | (x[5] >> (32 - 12));
    x[0] += x[5];
    x[15] ^= x[0];
    x[15] = ((x[15] << 8) & 0xFFFFFFFF) | (x[15] >> (32 - 8));
    x[10] += x[15];
    x[5] ^= x[10];
    x[5] = ((x[5] << 7) & 0xFFFFFFFF) | (x[5] >> (32 - 7));
    x[1] += x[6];
    x[12] ^= x[1];
    x[12] = ((x[12] << 16) & 0xFFFFFFFF) | (x[12] >> (32 - 16));
    x[11] += x[12];
    x[6] ^= x[11];
    x[6] = ((x[6] << 12) & 0xFFFFFFFF) | (x[6] >> (32 - 12));
    x[1] += x[6];
    x[12] ^= x[1];
    x[12] = ((x[12] << 8) & 0xFFFFFFFF) | (x[12] >> (32 - 8));
    x[11] += x[12];
    x[6] ^= x[11];
    x[6] = ((x[6] << 7) & 0xFFFFFFFF) | (x[6] >> (32 - 7));
    x[2] += x[7];
    x[13] ^= x[2];
    x[13] = ((x[13] << 16) & 0xFFFFFFFF) | (x[13] >> (32 - 16));
    x[8] += x[13];
    x[7] ^= x[8];
    x[7] = ((x[7] << 12) & 0xFFFFFFFF) | (x[7] >> (32 - 12));
    x[2] += x[7];
    x[13] ^= x[2];
    x[13] = ((x[13] << 8) & 0xFFFFFFFF) | (x[13] >> (32 - 8));
    x[8] += x[13];
    x[7] ^= x[8];
    x[7] = ((x[7] << 7) & 0xFFFFFFFF) | (x[7] >> (32 - 7));
    x[3] += x[4];
    x[14] ^= x[3];
    x[14] = ((x[14] << 16) & 0xFFFFFFFF) | (x[14] >> (32 - 16));
    x[9] += x[14];
    x[4] ^= x[9];
    x[4] = ((x[4] << 12) & 0xFFFFFFFF) | (x[4] >> (32 - 12));
    x[3] += x[4];
    x[14] ^= x[3];
    x[14] = ((x[14] << 8) & 0xFFFFFFFF) | (x[14] >> (32 - 8));
    x[9] += x[14];
    x[4] ^= x[9];
    x[4] = ((x[4] << 7) & 0xFFFFFFFF) | (x[4] >> (32 - 7));
  }
  for (i = 0; i < 16; i++) {
    out[i] = (x[i] + in[i]) & 0xFFFFFFFF;
  }
}

//Return N random bytes.
U0 sqlite3_randomness(I32 N, U8 *pBuf)
{
  U8 *zBuf = pBuf;

  // The "wsdPrng" macro will resolve to the pseudo-random number generator
  //state vector.  If writable static data is unsupported on the target,
  //we have to locate the state vector at run-time.  In the more common
  //case where writable static data is supported, wsdPrng can refer directly
  //to the "sqlite3Prng" state vector declared above.

  if (N <= 0 || pBuf == 0) {
    sqlite3Prng.s[0] = 0;
    return;
  }

  // Initialize the state of the random number generator once,
  //the first time this routine is called.
  if (sqlite3Prng.s[0] == 0) {
    Csqlite3_vfs *pVfs = sqlite3_vfs_find(0);
    MemCpy(&sqlite3Prng.s[0],sqlite3_randomness_chacha20_init,16);
    if (pVfs == 0) {
      MemSet(&sqlite3Prng.s[4],0,44);
    } else {
      sqlite3OsRandomness(pVfs,44,(&sqlite3Prng.s[4])(U8 *));
    }
    sqlite3Prng.s[15] = sqlite3Prng.s[12];
    sqlite3Prng.s[12] = 0;
    sqlite3Prng.n = 0;
  }

  //assert( N>0 );
  while (1) {
    // exit by break
    if (N <= (sqlite3Prng.n | 0)) {
      MemCpy(zBuf,&sqlite3Prng.out[sqlite3Prng.n - N],N);
      sqlite3Prng.n -= N;
      break;
    }
    if (sqlite3Prng.n > 0) {
      MemCpy(zBuf,sqlite3Prng.out,sqlite3Prng.n);
      N -= sqlite3Prng.n;
      zBuf += sqlite3Prng.n;
    }
    sqlite3Prng.s[12]++;
    chacha_block((&sqlite3Prng.out[0])(U32 *),sqlite3Prng.s);
    sqlite3Prng.n = 64;
  }
}

U0 sqlite3PrngSaveState()
{
  MemCpy(&sqlite3SavedPrng,&sqlite3Prng,sizeof(Csqlite3PrngType));
}

U0 sqlite3PrngRestoreState()
{
  MemCpy(&sqlite3Prng,&sqlite3SavedPrng,sizeof(Csqlite3PrngType));
}
;;
