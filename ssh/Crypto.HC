#help_index "Network;Network/SSH"
//Crypto.HC - the arithmetic SSH needs, and nothing else:
//  SHA-256 and SHA-512 (hashes), X25519 (agreeing a secret), Ed25519 (signatures),
//  ChaCha20 and Poly1305 (scrambling and sealing packets).
//
//X25519 and Ed25519 follow TweetNaCl (Bernstein, Lange, Schwabe and others, public domain): small
//and easy to check, if not fast. Numbers mod 2^255-19 are 16 pieces of 16 bits, so every product
//fits in 64 bits. ChaCha20 and Poly1305 follow RFC 8439, Poly1305 in 26-bit pieces ("donna").
//
//HOLYC TRAPS, checked here with parentheses everywhere: << and >> bind tighter than *, and &
//binds tighter than ^, | and +. U64 shifts are done with masks so that the sign never leaks in.
//Tested against Python's cryptography library: see CryptoTest.HC and tools/ssh-vectors.py.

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
U64 sha512_k[80]={
  0x428A2F98D728AE22,0x7137449123EF65CD,0xB5C0FBCFEC4D3B2F,0xE9B5DBA58189DBBC,
  0x3956C25BF348B538,0x59F111F1B605D019,0x923F82A4AF194F9B,0xAB1C5ED5DA6D8118,
  0xD807AA98A3030242,0x12835B0145706FBE,0x243185BE4EE4B28C,0x550C7DC3D5FFB4E2,
  0x72BE5D74F27B896F,0x80DEB1FE3B1696B1,0x9BDC06A725C71235,0xC19BF174CF692694,
  0xE49B69C19EF14AD2,0xEFBE4786384F25E3,0x0FC19DC68B8CD5B5,0x240CA1CC77AC9C65,
  0x2DE92C6F592B0275,0x4A7484AA6EA6E483,0x5CB0A9DCBD41FBD4,0x76F988DA831153B5,
  0x983E5152EE66DFAB,0xA831C66D2DB43210,0xB00327C898FB213F,0xBF597FC7BEEF0EE4,
  0xC6E00BF33DA88FC2,0xD5A79147930AA725,0x06CA6351E003826F,0x142929670A0E6E70,
  0x27B70A8546D22FFC,0x2E1B21385C26C926,0x4D2C6DFC5AC42AED,0x53380D139D95B3DF,
  0x650A73548BAF63DE,0x766A0ABB3C77B2A8,0x81C2C92E47EDAEE6,0x92722C851482353B,
  0xA2BFE8A14CF10364,0xA81A664BBC423001,0xC24B8B70D0F89791,0xC76C51A30654BE30,
  0xD192E819D6EF5218,0xD69906245565A910,0xF40E35855771202A,0x106AA07032BBD1B8,
  0x19A4C116B8D2D0C8,0x1E376C085141AB53,0x2748774CDF8EEB99,0x34B0BCB5E19B48A8,
  0x391C0CB3C5C95A63,0x4ED8AA4AE3418ACB,0x5B9CCA4F7763E373,0x682E6FF3D6B2B8A3,
  0x748F82EE5DEFB2FC,0x78A5636F43172F60,0x84C87814A1F0AB72,0x8CC702081A6439EC,
  0x90BEFFFA23631E28,0xA4506CEBDE82BDE9,0xBEF9A3F7B2C67915,0xC67178F2E372532B,
  0xCA273ECEEA26619C,0xD186B8C721C0C207,0xEADA7DD6CDE0EB1E,0xF57D4F7FEE6ED178,
  0x06F067AA72176FBA,0x0A637DC5A2C898A6,0x113F9804BEF90DAE,0x1B710B35131C471B,
  0x28DB77F523047D84,0x32CAAB7B40C72493,0x3C9EBE0A15C9BEBC,0x431D67C49C100D4C,
  0x4CC5D4BECB3E42B6,0x597F299CFC657E2A,0x5FCB6FAB3AD6FAEC,0x6C44198C4A475817};
U64 sha512_iv[8]={
  0x6A09E667F3BCC908,0xBB67AE8584CAA73B,0x3C6EF372FE94F82B,0xA54FF53A5F1D36F1,
  0x510E527FADE682D1,0x9B05688C2B3E6C1F,0x1F83D9ABFB41BD6B,0x5BE0CD19137E2179};

I64 Le32(U8 *p)
{
  return p[0]|(p[1]<<8)|(p[2]<<16)|(p[3]<<24);
}

U0 Put32Le(U8 *p,I64 v)
{
  p[0]=v; p[1]=v>>8; p[2]=v>>16; p[3]=v>>24;
}

I64 Ror32(I64 x,I64 n)
{//x is 0 to 2^32-1
  return ((x>>n)|(x<<(32-n)))&0xFFFFFFFF;
}

U64 Shr64(U64 x,I64 n)
{//Shift right, filling with zeros whatever the sign bit. n is 1 to 63 (1<<64 is 1, not 0).
  return (x>>n)&((1<<(64-n))-1);
}

U64 Ror64(U64 x,I64 n)
{
  return Shr64(x,n)|(x<<(64-n));
}

//================================ SHA-256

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

//================================ SHA-512

class CSha512
{
  U64 h[8];
  U8 buf[128];
  I64 n,total;
};

U0 Sha512Blk(U64 *h,U8 *p)
{
  U64 w[80],a,b,c,d,e,f,g,hh,t1,t2;
  I64 i,j;
  for (i=0;i<16;i++) {
    w[i]=0;
    for (j=0;j<8;j++)
      w[i]=(w[i]<<8)|p[i*8+j];
  }
  for (i=16;i<80;i++)
    w[i]=(Ror64(w[i-2],19)^Ror64(w[i-2],61)^Shr64(w[i-2],6))+w[i-7]+
	  (Ror64(w[i-15],1)^Ror64(w[i-15],8)^Shr64(w[i-15],7))+w[i-16];
  a=h[0]; b=h[1]; c=h[2]; d=h[3]; e=h[4]; f=h[5]; g=h[6]; hh=h[7];
  for (i=0;i<80;i++) {
    t1=hh+(Ror64(e,14)^Ror64(e,18)^Ror64(e,41))+((e&f)^((~e)&g))+sha512_k[i]+w[i];
    t2=(Ror64(a,28)^Ror64(a,34)^Ror64(a,39))+((a&b)^(a&c)^(b&c));
    hh=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
  }
  h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=hh;
}

U0 Sha512Init(CSha512 *c)
{
  MemCpy(c->h,sha512_iv,8*sizeof(U64));
  c->n=0;
  c->total=0;
}

U0 Sha512Upd(CSha512 *c,U8 *d,I64 len)
{
  I64 k;
  c->total+=len;
  while (len>0) {
    k=MinI64(len,128-c->n);
    MemCpy(c->buf+c->n,d,k);
    c->n+=k; d+=k; len-=k;
    if (c->n==128) {
      Sha512Blk(c->h,c->buf);
      c->n=0;
    }
  }
}

U0 Sha512Fin(CSha512 *c,U8 *out)
{//64 bytes
  U8 pad[256];
  I64 i,bits=c->total*8,padlen;
  if (c->n<112)
    padlen=112-c->n;
  else
    padlen=240-c->n;
  MemSet(pad,0,256);
  pad[0]=0x80;
  for (i=0;i<8;i++)
    pad[padlen+8+i]=bits>>(56-8*i);
  Sha512Upd(c,pad,padlen+16);
  for (i=0;i<64;i++)
    out[i]=c->h[i>>3]>>(56-8*(i&7));	//Low 8 bits only: the sign can't reach them
}

U0 Sha512(U8 *d,I64 len,U8 *out)
{
  CSha512 c;
  Sha512Init(&c);
  Sha512Upd(&c,d,len);
  Sha512Fin(&c,out);
}

//================================ Numbers mod 2^255-19: 16 pieces of 16 bits

I64 gf_0[16]={0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0};
I64 gf_1[16]={1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0};
I64 gf_121665[16]={0xDB41,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0};
I64 gf_d[16]={0x78A3,0x1359,0x4DCA,0x75EB,0xD8AB,0x4141,0x0A4D,0x0070,
	0xE898,0x7779,0x4079,0x8CC7,0xFE73,0x2B6F,0x6CEE,0x5203};
I64 gf_d2[16]={0xF159,0x26B2,0x9B94,0xEBD6,0xB156,0x8283,0x149A,0x00E0,
	0xD130,0xEEF3,0x80F2,0x198E,0xFCE7,0x56DF,0xD9DC,0x2406};
I64 gf_x[16]={0xD51A,0x8F25,0x2D60,0xC956,0xA7B2,0x9525,0xC760,0x692C,
	0xDC5C,0xFDD6,0xE231,0xC0A4,0x53FE,0xCD6E,0x36D3,0x2169};
I64 gf_y[16]={0x6658,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,
	0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666};
I64 gf_i[16]={0xA0B0,0x4A0E,0x1B27,0xC4EE,0xE478,0xAD2F,0x1806,0x2F43,
	0xD7A7,0x3DFB,0x0099,0x2B4D,0xDF0B,0x4FC1,0x2480,0x2B83};

U0 GfSet(I64 *r,I64 *a)
{
  MemCpy(r,a,16*sizeof(I64));
}

U0 GfCar(I64 *o)
{//Carry, so each piece is back near 16 bits
  I64 i,c;
  for (i=0;i<16;i++) {
    o[i]+=1<<16;
    c=o[i]>>16;
    if (i<15)
      o[i+1]+=c-1;
    else
      o[0]+=38*(c-1);
    o[i]-=c<<16;
  }
}

U0 GfSel(I64 *p,I64 *q,I64 b)
{//Swap p and q if b is 1. Same work either way, so the time tells nothing.
  I64 i,t,c=~(b-1);
  for (i=0;i<16;i++) {
    t=c&(p[i]^q[i]);
    p[i]^=t;
    q[i]^=t;
  }
}

U0 GfPack(U8 *o,I64 *n)
{//To 32 bytes, fully reduced
  I64 i,j,b,m[16],t[16];
  GfSet(t,n);
  GfCar(t); GfCar(t); GfCar(t);
  for (j=0;j<2;j++) {
    m[0]=t[0]-0xFFED;
    for (i=1;i<15;i++) {
      m[i]=t[i]-0xFFFF-((m[i-1]>>16)&1);
      m[i-1]&=0xFFFF;
    }
    m[15]=t[15]-0x7FFF-((m[14]>>16)&1);
    b=(m[15]>>16)&1;
    m[14]&=0xFFFF;
    GfSel(t,m,1-b);
  }
  for (i=0;i<16;i++) {
    o[2*i]=t[i]&0xFF;
    o[2*i+1]=(t[i]>>8)&0xFF;
  }
}

U0 GfUnpack(I64 *o,U8 *n)
{
  I64 i;
  for (i=0;i<16;i++)
    o[i]=n[2*i]+(n[2*i+1]<<8);
  o[15]&=0x7FFF;
}

Bool GfNeq(I64 *a,I64 *b)
{
  U8 c[32],d[32];
  GfPack(c,a);
  GfPack(d,b);
  return MemCmp(c,d,32)!=0;
}

I64 GfPar(I64 *a)
{
  U8 d[32];
  GfPack(d,a);
  return d[0]&1;
}

U0 GfAdd(I64 *o,I64 *a,I64 *b)
{
  I64 i;
  for (i=0;i<16;i++)
    o[i]=a[i]+b[i];
}

U0 GfSub(I64 *o,I64 *a,I64 *b)
{
  I64 i;
  for (i=0;i<16;i++)
    o[i]=a[i]-b[i];
}

U0 GfMul(I64 *o,I64 *a,I64 *b)
{//o may be a or b
  I64 i,j,t[31];
  MemSet(t,0,31*sizeof(I64));
  for (i=0;i<16;i++)
    for (j=0;j<16;j++)
      t[i+j]+=a[i]*b[j];
  for (i=0;i<15;i++)
    t[i]+=38*t[i+16];
  MemCpy(o,t,16*sizeof(I64));
  GfCar(o);
  GfCar(o);
}

U0 GfInv(I64 *o,I64 *x)
{//1/x, as x^(p-2)
  I64 c[16],a;
  GfSet(c,x);
  for (a=253;a>=0;a--) {
    GfMul(c,c,c);
    if (a!=2 && a!=4)
      GfMul(c,c,x);
  }
  GfSet(o,c);
}

U0 GfPow2523(I64 *o,I64 *x)
{//x^((p-5)/8), for square roots
  I64 c[16],a;
  GfSet(c,x);
  for (a=250;a>=0;a--) {
    GfMul(c,c,c);
    if (a!=1)
      GfMul(c,c,x);
  }
  GfSet(o,c);
}

//================================ X25519 (RFC 7748)

U0 X25519(U8 *q,U8 *n,U8 *p)
{//q=n*p. All 32 bytes. Our secret n, their point p, the shared secret q.
  U8 z[32];
  I64 x[80],r,i,a[16],b[16],c[16],d[16],e[16],f[16];
  MemCpy(z,n,32);
  z[31]=(n[31]&127)|64;
  z[0]&=248;
  GfUnpack(x,p);
  for (i=0;i<16;i++) {
    b[i]=x[i];
    a[i]=0; c[i]=0; d[i]=0;
  }
  a[0]=1;
  d[0]=1;
  for (i=254;i>=0;i--) {
    r=(z[i>>3]>>(i&7))&1;
    GfSel(a,b,r); GfSel(c,d,r);
    GfAdd(e,a,c); GfSub(a,a,c); GfAdd(c,b,d); GfSub(b,b,d);
    GfMul(d,e,e); GfMul(f,a,a); GfMul(a,c,a); GfMul(c,b,e);
    GfAdd(e,a,c); GfSub(a,a,c); GfMul(b,a,a); GfSub(c,d,f);
    GfMul(a,c,gf_121665); GfAdd(a,a,d); GfMul(c,c,a); GfMul(a,d,f);
    GfMul(d,b,x); GfMul(b,e,e);
    GfSel(a,b,r); GfSel(c,d,r);
  }
  GfInv(c,c);
  GfMul(a,a,c);
  GfPack(q,a);
}

U0 X25519Base(U8 *q,U8 *n)
{//Our public value from our secret
  U8 nine[32];
  MemSet(nine,0,32);
  nine[0]=9;
  X25519(q,n,nine);
}

//================================ Ed25519 (RFC 8032). A point is 4 numbers: X,Y,Z,T.

U0 GeAdd(I64 *p,I64 *q)
{//p+=q. p and q may be the same.
  I64 a[16],b[16],c[16],d[16],t[16],e[16],f[16],g[16],h[16];
  GfSub(a,p+16,p); GfSub(t,q+16,q); GfMul(a,a,t);
  GfAdd(b,p,p+16); GfAdd(t,q,q+16); GfMul(b,b,t);
  GfMul(c,p+48,q+48); GfMul(c,c,gf_d2);
  GfMul(d,p+32,q+32); GfAdd(d,d,d);
  GfSub(e,b,a); GfSub(f,d,c); GfAdd(g,d,c); GfAdd(h,b,a);
  GfMul(p,e,f); GfMul(p+16,h,g); GfMul(p+32,g,f); GfMul(p+48,e,h);
}

U0 GeSwap(I64 *p,I64 *q,I64 b)
{
  I64 i;
  for (i=0;i<4;i++)
    GfSel(p+16*i,q+16*i,b);
}

U0 GePack(U8 *r,I64 *p)
{
  I64 tx[16],ty[16],zi[16];
  GfInv(zi,p+32);
  GfMul(tx,p,zi);
  GfMul(ty,p+16,zi);
  GfPack(r,ty);
  r[31]^=GfPar(tx)<<7;
}

U0 GeMul(I64 *p,I64 *q,U8 *s)
{//p=s*q. q is used up.
  I64 i,b;
  GfSet(p,gf_0); GfSet(p+16,gf_1); GfSet(p+32,gf_1); GfSet(p+48,gf_0);
  for (i=255;i>=0;i--) {
    b=(s[i>>3]>>(i&7))&1;
    GeSwap(p,q,b);
    GeAdd(q,p);
    GeAdd(p,p);
    GeSwap(p,q,b);
  }
}

U0 GeMulBase(I64 *p,U8 *s)
{
  I64 q[64];
  GfSet(q,gf_x); GfSet(q+16,gf_y); GfSet(q+32,gf_1); GfMul(q+48,gf_x,gf_y);
  GeMul(p,q,s);
}

I64 ed_l[32]={0xED,0xD3,0xF5,0x5C,0x1A,0x63,0x12,0x58,0xD6,0x9C,0xF7,0xA2,0xDE,0xF9,0xDE,0x14,
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x10};	//The group order L, little-endian

U0 EdModL(U8 *r,I64 *x)
{//r=x mod L. x is 64 pieces, used up.
  I64 carry,i,j;
  for (i=63;i>=32;i--) {
    carry=0;
    for (j=i-32;j<i-12;j++) {
      x[j]+=carry-16*x[i]*ed_l[j-(i-32)];
      carry=(x[j]+128)>>8;
      x[j]-=carry<<8;
    }
    x[j]+=carry;
    x[i]=0;
  }
  carry=0;
  for (j=0;j<32;j++) {
    x[j]+=carry-(x[31]>>4)*ed_l[j];
    carry=x[j]>>8;
    x[j]&=255;
  }
  for (j=0;j<32;j++)
    x[j]-=carry*ed_l[j];
  for (i=0;i<32;i++) {
    x[i+1]+=x[i]>>8;
    r[i]=x[i]&255;
  }
}

U0 EdReduce(U8 *r)
{//64 bytes in, 32 bytes out (in place)
  I64 x[64],i;
  for (i=0;i<64;i++)
    x[i]=r[i];
  MemSet(r,0,64);
  EdModL(r,x);
}

U0 Ed25519Pub(U8 *pk,U8 *seed)
{//Public key (32 bytes) from the 32-byte secret seed
  U8 d[64];
  I64 p[64];
  Sha512(seed,32,d);
  d[0]&=248; d[31]&=127; d[31]|=64;
  GeMulBase(p,d);
  GePack(pk,p);
  MemSet(d,0,64);
}

U0 Ed25519Sign(U8 *sig,U8 *m,I64 n,U8 *seed,U8 *pk)
{//64-byte signature of n bytes at m
  U8 d[64],h[64],r[64];
  I64 i,j,x[64],p[64];
  CSha512 c;
  Sha512(seed,32,d);
  d[0]&=248; d[31]&=127; d[31]|=64;
  Sha512Init(&c); Sha512Upd(&c,d+32,32); Sha512Upd(&c,m,n); Sha512Fin(&c,r);
  EdReduce(r);
  GeMulBase(p,r);
  GePack(sig,p);
  Sha512Init(&c); Sha512Upd(&c,sig,32); Sha512Upd(&c,pk,32); Sha512Upd(&c,m,n);
  Sha512Fin(&c,h);
  EdReduce(h);
  MemSet(x,0,64*sizeof(I64));
  for (i=0;i<32;i++)
    x[i]=r[i];
  for (i=0;i<32;i++)
    for (j=0;j<32;j++)
      x[i+j]+=h[i]*d[j];
  EdModL(sig+32,x);
  MemSet(d,0,64);
}

Bool GeUnpackNeg(I64 *r,U8 *p)
{//The point -P from its 32 bytes. FALSE if they are no point.
  I64 t[16],chk[16],num[16],den[16],den2[16],den4[16],den6[16];
  GfSet(r+32,gf_1);
  GfUnpack(r+16,p);
  GfMul(num,r+16,r+16); GfMul(den,num,gf_d); GfSub(num,num,r+32); GfAdd(den,r+32,den);
  GfMul(den2,den,den); GfMul(den4,den2,den2); GfMul(den6,den4,den2);
  GfMul(t,den6,num); GfMul(t,t,den);
  GfPow2523(t,t); GfMul(t,t,num); GfMul(t,t,den); GfMul(t,t,den); GfMul(r,t,den);
  GfMul(chk,r,r); GfMul(chk,chk,den);
  if (GfNeq(chk,num))
    GfMul(r,r,gf_i);
  GfMul(chk,r,r); GfMul(chk,chk,den);
  if (GfNeq(chk,num))
    return FALSE;
  if (GfPar(r)==(p[31]>>7))
    GfSub(r,gf_0,r);
  GfMul(r+48,r,r+16);
  return TRUE;
}

Bool Ed25519Verify(U8 *sig,U8 *m,I64 n,U8 *pk)
{//Is sig (64 bytes) a good signature by pk of n bytes at m?
  U8 t[32],h[64];
  I64 p[64],q[64];
  CSha512 c;
  if (sig[63]&0xE0 || !GeUnpackNeg(q,pk))
    return FALSE;
  Sha512Init(&c); Sha512Upd(&c,sig,32); Sha512Upd(&c,pk,32); Sha512Upd(&c,m,n);
  Sha512Fin(&c,h);
  EdReduce(h);
  GeMul(p,q,h);
  GeMulBase(q,sig+32);
  GeAdd(p,q);
  GePack(t,p);
  return !MemCmp(sig,t,32);
}

//================================ ChaCha20 (the original form: 64-bit counter, 64-bit nonce)

U0 ChaQR(I64 *x,I64 a,I64 b,I64 c,I64 d)
{
  x[a]=(x[a]+x[b])&0xFFFFFFFF; x[d]=Ror32(x[d]^x[a],16);
  x[c]=(x[c]+x[d])&0xFFFFFFFF; x[b]=Ror32(x[b]^x[c],20);
  x[a]=(x[a]+x[b])&0xFFFFFFFF; x[d]=Ror32(x[d]^x[a],24);
  x[c]=(x[c]+x[d])&0xFFFFFFFF; x[b]=Ror32(x[b]^x[c],25);
}

U0 ChaCha20(U8 *key,U8 *nonce,I64 ctr,U8 *src,U8 *dst,I64 len)
{//dst=src XOR the stream for key (32 bytes), nonce (8 bytes), starting at 64-byte block ctr.
//Ror32 by 16,20,24,25 is Rol by 16,12,8,7.
  I64 s[16],x[16],i,k;
  U8 blk[64];
  s[0]=0x61707865; s[1]=0x3320646E; s[2]=0x79622D32; s[3]=0x6B206574;
  for (i=0;i<8;i++)
    s[4+i]=Le32(key+4*i);
  s[14]=Le32(nonce);
  s[15]=Le32(nonce+4);
  while (len>0) {
    s[12]=ctr&0xFFFFFFFF;
    s[13]=(ctr>>32)&0xFFFFFFFF;
    MemCpy(x,s,16*sizeof(I64));
    for (i=0;i<10;i++) {
      ChaQR(x,0,4,8,12); ChaQR(x,1,5,9,13); ChaQR(x,2,6,10,14); ChaQR(x,3,7,11,15);
      ChaQR(x,0,5,10,15); ChaQR(x,1,6,11,12); ChaQR(x,2,7,8,13); ChaQR(x,3,4,9,14);
    }
    for (i=0;i<16;i++)
      Put32Le(blk+4*i,x[i]+s[i]);
    k=MinI64(len,64);
    for (i=0;i<k;i++)
      dst[i]=src[i]^blk[i];
    src+=k; dst+=k; len-=k;
    ctr++;
  }
}

//================================ Poly1305

U0 Poly1305(U8 *tag,U8 *m,I64 len,U8 *key)
{//16-byte tag of len bytes at m, with a one-time 32-byte key
  I64 r0,r1,r2,r3,r4,s1,s2,s3,s4,h0=0,h1=0,h2=0,h3=0,h4=0,
	d0,d1,d2,d3,d4,c,g0,g1,g2,g3,g4,f,hibit;
  U8 blk[16];
  r0=Le32(key)&0x3FFFFFF;
  r1=(Le32(key+3)>>2)&0x3FFFF03;
  r2=(Le32(key+6)>>4)&0x3FFC0FF;
  r3=(Le32(key+9)>>6)&0x3F03FFF;
  r4=(Le32(key+12)>>8)&0x00FFFFF;
  s1=r1*5; s2=r2*5; s3=r3*5; s4=r4*5;
  while (len>0) {
    if (len>=16) {
      MemCpy(blk,m,16);
      hibit=1<<24;
      m+=16; len-=16;
    } else {
      MemSet(blk,0,16);
      MemCpy(blk,m,len);
      blk[len]=1;
      hibit=0;
      len=0;
    }
    h0+=Le32(blk)&0x3FFFFFF;
    h1+=(Le32(blk+3)>>2)&0x3FFFFFF;
    h2+=(Le32(blk+6)>>4)&0x3FFFFFF;
    h3+=(Le32(blk+9)>>6)&0x3FFFFFF;
    h4+=(Le32(blk+12)>>8)|hibit;
    d0=(h0*r0)+(h1*s4)+(h2*s3)+(h3*s2)+(h4*s1);
    d1=(h0*r1)+(h1*r0)+(h2*s4)+(h3*s3)+(h4*s2);
    d2=(h0*r2)+(h1*r1)+(h2*r0)+(h3*s4)+(h4*s3);
    d3=(h0*r3)+(h1*r2)+(h2*r1)+(h3*r0)+(h4*s4);
    d4=(h0*r4)+(h1*r3)+(h2*r2)+(h3*r1)+(h4*r0);
    c=d0>>26; h0=d0&0x3FFFFFF;
    d1+=c; c=d1>>26; h1=d1&0x3FFFFFF;
    d2+=c; c=d2>>26; h2=d2&0x3FFFFFF;
    d3+=c; c=d3>>26; h3=d3&0x3FFFFFF;
    d4+=c; c=d4>>26; h4=d4&0x3FFFFFF;
    h0+=c*5; c=h0>>26; h0&=0x3FFFFFF;
    h1+=c;
  }
  c=h1>>26; h1&=0x3FFFFFF; h2+=c;
  c=h2>>26; h2&=0x3FFFFFF; h3+=c;
  c=h3>>26; h3&=0x3FFFFFF; h4+=c;
  c=h4>>26; h4&=0x3FFFFFF; h0+=c*5;
  c=h0>>26; h0&=0x3FFFFFF; h1+=c;
  g0=h0+5; c=g0>>26; g0&=0x3FFFFFF;
  g1=h1+c; c=g1>>26; g1&=0x3FFFFFF;
  g2=h2+c; c=g2>>26; g2&=0x3FFFFFF;
  g3=h3+c; c=g3>>26; g3&=0x3FFFFFF;
  g4=h4+c-(1<<26);
  if (g4>=0) {			//h was at least 2^130-5: take it off
    h0=g0; h1=g1; h2=g2; h3=g3; h4=g4;
  }
  h0=(h0|(h1<<26))&0xFFFFFFFF;
  h1=((h1>>6)|(h2<<20))&0xFFFFFFFF;
  h2=((h2>>12)|(h3<<14))&0xFFFFFFFF;
  h3=((h3>>18)|(h4<<8))&0xFFFFFFFF;
  f=h0+Le32(key+16);		  Put32Le(tag,f);
  f=h1+Le32(key+20)+(f>>32);	  Put32Le(tag+4,f);
  f=h2+Le32(key+24)+(f>>32);	  Put32Le(tag+8,f);
  f=h3+Le32(key+28)+(f>>32);	  Put32Le(tag+12,f);
}
