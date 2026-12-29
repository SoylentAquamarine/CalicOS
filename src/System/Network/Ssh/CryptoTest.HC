//CryptoTest.HC - runs Crypto.HC on fixed inputs and writes the results as hex to Dev/Out.TXT.
//tools/ssh-vectors.py works out the same results with Python's cryptography library and compares.
Cd(__DIR__);;
#include "Crypto"

U8 *ct_out=CAlloc(65536);

U0 CtHex(U8 *name,U8 *d,I64 n)
{
  I64 i;
  CatPrint(ct_out,"%s ",name);
  for (i=0;i<n;i++)
    CatPrint(ct_out,"%02X",d[i]);
  CatPrint(ct_out,"\n");
}

U0 CtFill(U8 *d,I64 n,I64 seed)
{
  I64 i;
  for (i=0;i<n;i++)
    d[i]=(i*seed+seed*3+1)&0xFF;
}

U0 CryptoTest()
{
  U8 m[1000],h[64],k1[32],k2[32],p1[32],p2[32],s[32],sig[64],key[32],non[8],out[150];
  F64 t0;
  Sha256("",0,h);		CtHex("sha256_empty",h,32);
  Sha256("abc",3,h);		CtHex("sha256_abc",h,32);
  CtFill(m,1000,7);
  Sha256(m,1000,h);		CtHex("sha256_1000",h,32);
  Sha256(m,119,h);		CtHex("sha256_119",h,32);
  Sha512("",0,h);		CtHex("sha512_empty",h,64);
  Sha512("abc",3,h);		CtHex("sha512_abc",h,64);
  Sha512(m,1000,h);		CtHex("sha512_1000",h,64);
  Sha512(m,239,h);		CtHex("sha512_239",h,64);

  CtFill(k1,32,5); CtFill(k2,32,9);
  t0=tS;
  X25519Base(p1,k1);
  CatPrint(ct_out,"time_x25519_ms %d\n",ToI64((tS-t0)*1000));
  X25519Base(p2,k2);		CtHex("x25519_pub1",p1,32); CtHex("x25519_pub2",p2,32);
  X25519(s,k1,p2);		CtHex("x25519_shared",s,32);

  CtFill(k1,32,11);
  t0=tS;
  Ed25519Pub(p1,k1);		CtHex("ed_pub",p1,32);
  CtFill(m,100,13);
  Ed25519Sign(sig,m,100,k1,p1);	CtHex("ed_sig",sig,64);
  CatPrint(ct_out,"time_ed_pub_sign_ms %d\n",ToI64((tS-t0)*1000));
  t0=tS;
  CatPrint(ct_out,"ed_verify_good %d\n",Ed25519Verify(sig,m,100,p1));
  CatPrint(ct_out,"time_ed_verify_ms %d\n",ToI64((tS-t0)*1000));
  m[5]^=1;
  CatPrint(ct_out,"ed_verify_bad %d\n",Ed25519Verify(sig,m,100,p1));

  CtFill(key,32,17); CtFill(non,8,19); CtFill(m,150,23);
  ChaCha20(key,non,1,m,out,150);	CtHex("chacha_150",out,150);
  CtFill(key,32,29); CtFill(m,100,31);
  Poly1305(h,m,100,key);	CtHex("poly_100",h,16);
  Poly1305(h,m,32,key);		CtHex("poly_32",h,16);
  Poly1305(h,m,0,key);		CtHex("poly_0",h,16);
  m[0]=0xFF; MemSet(m,0xFF,100);
  Poly1305(h,m,100,key);	CtHex("poly_ff",h,16);
}

try
  CryptoTest;
catch {
  CatPrint(ct_out,"EXCEPTION\n");
  Fs->catch_except=TRUE;
}
FileWrite("C:/Home/Dev/Out.TXT",ct_out,StrLen(ct_out));
