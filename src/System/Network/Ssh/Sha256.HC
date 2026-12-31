//Sha256.HC - a checksum that nobody can aim at. For SSH, updates and what programs are allowed
I64 sha256_k[64]={
  0x428A2F98,0x71374491,0xB5C0FBCF,0xE9B5DBA5,0x3956C25B,0x59F111F1,0x923F82A4,0xAB1C5ED5,
  0xD807AA98,0x12835B01,0x243185BE,0x550C7DC3,0x72BE5D74,0x80DEB1FE,0x9BDC06A7,0xC19BF174,
  0xE49B69C1,0xEFBE4786,0x0FC19DC6,0x240CA1CC,0x2DE92C6F,0x4A7484AA,0x5CB0A9DC,0x76F988DA,
  0x983E5152,0xA831C66D,0xB00327C8,0xBF597FC7,0xC6E00BF3,0xD5A79147,0x06CA6351,0x14292967,
  0x27B70A85,0x2E1B2138,0x4D2C6DFC,0x53380D13,0x650A7354,0x766A0ABB,0x81C2C92E,0x92722C85,
  0xA2BFE8A1,0xA81A664B,0xC24B8B70,0xC76C51A3,0xD192E819,0xD6990624,0xF40E3585,0x106AA070,
  0x19A4C116,0x1E376C08,0x2748774C,0x34B0BCB5,0x391C0CB3,0x4ED8AA4A,0x5B9CCA4F,0x682E6FF3,
  0x748F82EE,0x78A5636F,0x84C87814,0x8CC70208,0x90BEFFFA,0xA4506CEB,0xBEF9A3F7,0xC67178F2};
I64 sha256_iv[8]={
  0x6A09E667,0xBB67AE85,0x3C6EF372,0xA54FF53A,0x510E527F,0x9B05688C,0x1F83D9AB,0x5BE0CD19};

I64 Ror32(I64 x,I64 n)
{//x is 0 to 2^32-1
  return ((x>>n)|(x<<(32-n)))&0xFFFFFFFF;
}

class CSha256
{
  I64 h[8];
  U8 buf[64];
  I64 n,total;
};

U0 Sha256Blk(I64 *h,U8 *p)
{
  I64 w[64],i,a,b,c,d,e,f,g,hh,t1,t2;
  for (i=0;i<16;i++)
    w[i]=(p[4*i]<<24)|(p[4*i+1]<<16)|(p[4*i+2]<<8)|p[4*i+3];
  for (i=16;i<64;i++)
    w[i]=(w[i-16]+(Ror32(w[i-15],7)^Ror32(w[i-15],18)^(w[i-15]>>3))+w[i-7]+
	  (Ror32(w[i-2],17)^Ror32(w[i-2],19)^(w[i-2]>>10)))&0xFFFFFFFF;
  a=h[0]; b=h[1]; c=h[2]; d=h[3]; e=h[4]; f=h[5]; g=h[6]; hh=h[7];
  for (i=0;i<64;i++) {
    t1=(hh+(Ror32(e,6)^Ror32(e,11)^Ror32(e,25))+((e&f)^((~e)&g))+sha256_k[i]+w[i])&0xFFFFFFFF;
    t2=((Ror32(a,2)^Ror32(a,13)^Ror32(a,22))+((a&b)^(a&c)^(b&c)))&0xFFFFFFFF;
    hh=g; g=f; f=e; e=(d+t1)&0xFFFFFFFF; d=c; c=b; b=a; a=(t1+t2)&0xFFFFFFFF;
  }
  h[0]=(h[0]+a)&0xFFFFFFFF; h[1]=(h[1]+b)&0xFFFFFFFF;
  h[2]=(h[2]+c)&0xFFFFFFFF; h[3]=(h[3]+d)&0xFFFFFFFF;
  h[4]=(h[4]+e)&0xFFFFFFFF; h[5]=(h[5]+f)&0xFFFFFFFF;
  h[6]=(h[6]+g)&0xFFFFFFFF; h[7]=(h[7]+hh)&0xFFFFFFFF;
}

U0 Sha256Init(CSha256 *c)
{
  MemCpy(c->h,sha256_iv,8*sizeof(I64));
  c->n=0;
  c->total=0;
}

U0 Sha256Upd(CSha256 *c,U8 *d,I64 len)
{
  I64 k;
  c->total+=len;
  while (len>0) {
    k=MinI64(len,64-c->n);
    MemCpy(c->buf+c->n,d,k);
    c->n+=k; d+=k; len-=k;
    if (c->n==64) {
      Sha256Blk(c->h,c->buf);
      c->n=0;
    }
  }
}

U0 Sha256Fin(CSha256 *c,U8 *out)
{//32 bytes
  U8 pad[128];
  I64 i,bits=c->total*8,padlen;
  if (c->n<56)
    padlen=56-c->n;
  else
    padlen=120-c->n;
  MemSet(pad,0,128);
  pad[0]=0x80;
  for (i=0;i<8;i++)
    pad[padlen+i]=bits>>(56-8*i);
  Sha256Upd(c,pad,padlen+8);
  for (i=0;i<32;i++)
    out[i]=c->h[i>>2]>>(24-8*(i&3));
}

U0 Sha256(U8 *d,I64 len,U8 *out)
{
  CSha256 c;
  Sha256Init(&c);
  Sha256Upd(&c,d,len);
  Sha256Fin(&c,out);
}
;
