// C volume, two 512-byte buffers in sector order. See docs/UPDATE-SWAP.md.
#define SR_SIZE 512
#define SR_FIRST 16
#define SR_SECOND 24
#define SR_MAGIC 0x544f4c53
#define SR_VERSION 1
#define SR_OFF_MAGIC 0
#define SR_OFF_VERSION 4
#define SR_OFF_SEQ 8
#define SR_OFF_SERIAL 16
#define SR_OFF_ACTIVE 20
#define SR_OFF_TRIAL 21
#define SR_OFF_STATE 22
#define SR_OFF_PAD 23
#define SR_OFF_ATTEMPT 24
#define SR_OFF_A 28
#define SR_OFF_B 44
#define SR_ID_SIZE 16
#define SR_OFF_RESERVED 60
#define SR_OFF_CRC 508
#define SR_NONE 0
#define SR_A 1
#define SR_B 2
#define SR_SETTLED 0
#define SR_WANTED 1
#define SR_STARTED 2
#define SR_LEFT 0
#define SR_RIGHT 1
#define SR_LEGACY 2
#define SR_DAMAGED 3
#define SR_MARK 4
#define SR_INIT 1
#define SR_WANT 2
#define SR_START 3
#define SR_SUCCESS 4
#define SR_FAIL 5
#define SR_BACK 6
#define SR_DROP 7
#define SR_CANCEL 8

// Reflected IEEE CRC-32. Keep the shift operand positive even on bit 31.
U64i SlotCRC(U8 *p)
{
  U64i i,j,c=0xFFFFFFFF;
  for (i=0;i<SR_OFF_CRC;i++) {
    c=c^p[i];
    for (j=0;j<8;j++)
      if (c&1)
        c=(c>>1)^0xEDB88320;
      else
        c=c>>1;
  }
  return c^0xFFFFFFFF;
}

U64i SlotZero(U8 *p,U64i n)
{
  U64i i;
  for (i=0;i<n;i++)
    if (p[i]) return 0;
  return 1;
}

U64i SlotKnown(U8 *p,U64i slot)
{// A zero ID means no complete system is available there.
  if (slot==SR_A) return !SlotZero(p+SR_OFF_A,SR_ID_SIZE);
  return !SlotZero(p+SR_OFF_B,SR_ID_SIZE);
}

U64i SlotCheck(U8 *p,U32i serial)
{// A good checksum alone cannot make an impossible boot plan safe.
  U64i a=p[SR_OFF_ACTIVE],t=p[SR_OFF_TRIAL],s=p[SR_OFF_STATE];
  if (*(p+SR_OFF_MAGIC)(U32i *)!=SR_MAGIC ||
      *(p+SR_OFF_VERSION)(U32i *)!=SR_VERSION ||
      !*(p+SR_OFF_SEQ)(U64i *) ||
      *(p+SR_OFF_SERIAL)(U32i *)!=serial ||
      *(p+SR_OFF_CRC)(U32i *)!=SlotCRC(p)) return 0;
  if (p[SR_OFF_PAD] ||
      !SlotZero(p+SR_OFF_RESERVED,SR_OFF_CRC-SR_OFF_RESERVED)) return 0;
  if (a!=SR_A && a!=SR_B) return 0;
  if (!SlotKnown(p,a)) return 0;
  if (s==SR_SETTLED) return t==SR_NONE;
  if (s!=SR_WANTED && s!=SR_STARTED) return 0;
  if (t!=SR_A+SR_B-a || !*(p+SR_OFF_ATTEMPT)(U32i *)) return 0;
  return SlotKnown(p,t);
}

U64i SlotChoose(U8 *l,U8 *r,U32i serial)
{// Compare high bytes first so the sign bit cannot change the order.
  U64i i;
  if (SlotCheck(l,serial)) {
    if (!SlotCheck(r,serial)) return SR_LEFT;
    i=SR_OFF_SEQ+8;
    while (i>SR_OFF_SEQ) {
      i--;
      if (l[i]>r[i]) return SR_LEFT;
      if (l[i]<r[i]) return SR_RIGHT;
    }
    for (i=0;i<SR_SIZE;i++)
      if (l[i]!=r[i]) return SR_DAMAGED;
    return SR_LEFT;
  }
  if (SlotCheck(r,serial)) return SR_RIGHT;
  // The second copy is first written after a good first one. So with one still
  // empty no update was ever begun, and the other is an INIT the power cut short.
  if (SlotZero(l,SR_SIZE) || SlotZero(r,SR_SIZE)) return SR_LEGACY;
  return SR_DAMAGED;
}

U64i SlotOverwrite(U8 *l,U8 *r,U32i serial)
{// SR_DAMAGED forbids writes. Initialize the left copy first.
  U64i which=SlotChoose(l,r,serial);
  if (which==SR_DAMAGED) return SR_DAMAGED;
  if (which==SR_LEFT) return SR_RIGHT;
  return SR_LEFT;
}

U64i SlotBoot(U8 *l,U8 *r,U32i serial)
{// Only this invocation may enter the trial, after persisting START.
  U64i which=SlotChoose(l,r,serial);
  U8 *p=l;
  if (which==SR_DAMAGED) return SR_NONE;
  if (which==SR_LEGACY) return SR_A;
  if (which==SR_RIGHT) p=r;
  if (p[SR_OFF_STATE]==SR_WANTED) return p[SR_OFF_TRIAL]|SR_MARK;
  return p[SR_OFF_ACTIVE];
}

// out is separate scratch space. On zero discard it, even if partly filled.
// Only INIT and WANT take a slot and a pointer to 16 nonzero-as-a-group bytes.
U64i SlotNext(U8 *l,U8 *r,U32i serial,U64i action,U64i slot,U8 *build,U8 *out)
{
  U64i which=SlotChoose(l,r,serial),i,a,t,s,other,pos,seq,attempt;
  U8 *p=l;
  if (which==SR_DAMAGED) return 0;
  if (action==SR_INIT || action==SR_WANT) {
    if (!build || SlotZero(build,SR_ID_SIZE)) return 0;
  } else if (slot || build) return 0;

  if (which==SR_LEGACY) {
    if (action!=SR_INIT || slot!=SR_A) return 0;
    for (i=0;i<SR_SIZE;i++) out[i]=0;
    *(out+SR_OFF_MAGIC)(U32i *)=SR_MAGIC;
    *(out+SR_OFF_VERSION)(U32i *)=SR_VERSION;
    *(out+SR_OFF_SEQ)(U64i *)=1;
    *(out+SR_OFF_SERIAL)(U32i *)=serial;
    out[SR_OFF_ACTIVE]=SR_A;
    for (i=0;i<SR_ID_SIZE;i++) out[SR_OFF_A+i]=build[i];
  } else {
    if (which==SR_RIGHT) p=r;
    seq=*(p+SR_OFF_SEQ)(U64i *);
    if (seq==0xFFFFFFFFFFFFFFFF) return 0;
    for (i=0;i<SR_SIZE;i++) out[i]=p[i];
    *(out+SR_OFF_SEQ)(U64i *)=seq+1;
    a=p[SR_OFF_ACTIVE];
    t=p[SR_OFF_TRIAL];
    s=p[SR_OFF_STATE];
    other=SR_A+SR_B-a;
    pos=SR_OFF_A;
    if (other==SR_B) pos=SR_OFF_B;
    if (action==SR_WANT && s==SR_SETTLED && slot==other &&
        SlotZero(p+pos,SR_ID_SIZE)) {
      // Leave room for START and a terminal decision.
      if (seq==0xFFFFFFFFFFFFFFFE || seq==0xFFFFFFFFFFFFFFFD) return 0;
      attempt=*(p+SR_OFF_ATTEMPT)(U32i *);
      if (attempt==0xFFFFFFFF) return 0;
      *(out+SR_OFF_ATTEMPT)(U32i *)=attempt+1;
      for (i=0;i<SR_ID_SIZE;i++) out[pos+i]=build[i];
      out[SR_OFF_TRIAL]=slot;
      out[SR_OFF_STATE]=SR_WANTED;
    } else if (action==SR_START && s==SR_WANTED) {
      out[SR_OFF_STATE]=SR_STARTED;
    } else if ((action==SR_SUCCESS || action==SR_FAIL) && s==SR_STARTED) {
      if (action==SR_SUCCESS)
        out[SR_OFF_ACTIVE]=t;
      else
        for (i=0;i<SR_ID_SIZE;i++) out[pos+i]=0;
      out[SR_OFF_TRIAL]=SR_NONE;
      out[SR_OFF_STATE]=SR_SETTLED;
    } else if (action==SR_CANCEL && s==SR_WANTED) {
      // The try was never begun, or could not begin. Its folder counts as empty.
      for (i=0;i<SR_ID_SIZE;i++) out[pos+i]=0;
      out[SR_OFF_TRIAL]=SR_NONE;
      out[SR_OFF_STATE]=SR_SETTLED;
    } else if ((action==SR_BACK || action==SR_DROP) && s==SR_SETTLED &&
               !SlotZero(p+pos,SR_ID_SIZE)) {
      // DROP retires the previous system before its folder is overwritten.
      if (action==SR_BACK)
        out[SR_OFF_ACTIVE]=other;
      else
        for (i=0;i<SR_ID_SIZE;i++) out[pos+i]=0;
    } else return 0;
  }
  *(out+SR_OFF_CRC)(U32i *)=SlotCRC(out);
  return 1;
}
