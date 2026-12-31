//Mod.HC - plays MOD music, made for the Amiga: short recordings, and patterns that say when to play
//them, how high and how loud. Whole numbers only. Written for CalicOS from the format's description.
//
//A song is a list of patterns, a pattern is 64 rows, a row has 4 bytes for each channel: which
//recording, its period (how long each sample lasts: smaller is higher), and an effect with a number.
//A row lasts a few ticks (F: 6 at first). Effects change something at each tick.

#define MOD_CH		32
#define MOD_CLOCK	3546895	//A European Amiga: samples a second = this / period

class CModSmp
{
  I8	*data;
  I64	len,loop,loop_len,	//loop_len 0: plays once
	fine,vol;
};

class CModCh
{
  CModSmp *smp,*ins;	//What sounds, and what the next note will use
  I64	pos,step,		//In the recording, and how far each time: 32 bits after the point
	period,target,		//target: where effect 3 slides to
	vol,out_vol,pan,	//out_vol: with tremolo. pan: 0 left, 256 right
	slide,offset,		//Numbers that effects 3 and 9 remember
	vib_pos,vib_speed,vib_depth,vib_wave,
	trem_pos,trem_speed,trem_depth,trem_wave,
	loop_row,loop_n,	//E6
	note,eff,num,		//This row
	fine;
  Bool	on,first,pad[6];	//first: before its first turn around the loop
};

class CMod
{
  U8	*buf;
  I64	size;
  U8	title[24];
  I64	chs,songs,pats,		//Channels; patterns in the song; different ones in the file
	low,high,		//Limits of the period
	order,row,tick,speed,bpm,
	left,rest,		//Frames until the next tick, and what doesn't make a whole frame
	jump_order,jump_row,	//-1: none
	delay,			//EE: the row again
	frames;			//Made so far
  U8	*orders,*rows,seen[1024];//seen: one bit a row, to notice a song that starts over
  Bool	end,pad[7];
  CModSmp smp[32];
  CModCh ch[MOD_CH];
};

//65536 times 2 to the power -n/12: n half notes higher
I64 mod_semi[16]={65536,61858,58386,55109,52016,49097,46341,43740,41285,38968,36781,34716,
  32768,30929,29193,27554};
//The same for -n/96: fine tuning 0-7, then -8 to -1
I64 mod_fine[16]={65536,65065,64596,64132,63670,63212,62757,62306,
  69433,68933,68438,67945,67456,66971,66489,66011};
U8 mod_sine[32]={0,24,49,74,97,120,141,161,180,197,212,224,235,244,250,253,
  255,253,250,244,235,224,212,197,180,161,141,120,97,74,49,24};

I64 ModW(U8 *p)
{//Two bytes, the high one first, counting pairs
  return (p[0]*256+p[1])*2;
}

I64 ModChannels(U8 *t)
{//From the four letters at 1080. 0: not a song that we know
  if (!MemCmp(t,"M.K.",4) || !MemCmp(t,"M!K!",4) || !MemCmp(t,"FLT4",4)) return 4;
  if (!MemCmp(t,"CD81",4) || !MemCmp(t,"OCTA",4)) return 8;
  if ('1'<=t[0]<='9' && !MemCmp(t+1,"CHN",3)) return t[0]-'0';
  if ('1'<=t[0]<='3' && '0'<=t[1]<='9' && t[2]=='C' && (t[3]=='H' || t[3]=='N')) {
    if ((t[0]-'0')*10+t[1]-'0'<=MOD_CH) return (t[0]-'0')*10+t[1]-'0';
  }
  return 0;
}

U0 ModStart(CMod *m)
{//From the beginning
  I64 i;
  MemSet(m->ch,0,sizeof(CModCh)*MOD_CH);
  for (i=0;i<m->chs;i++)
    if (i&3==0 || i&3==3) m->ch[i].pan=64;	//The Amiga: 1 and 4 left, 2 and 3 right. Not so far here
    else m->ch[i].pan=192;
  MemSet(m->seen,0,1024);
  m->order=m->row=m->tick=m->left=m->rest=m->delay=m->frames=0;
  m->speed=6;
  m->bpm=125;
  m->jump_order=m->jump_row=-1;
  m->end=FALSE;
}

CMod *ModOpen(U8 *src,I64 size)
{//Makes its own copy. NULL: not a MOD file. Every number in it is checked here or where it is used.
  CMod *m;
  CModSmp *s;
  I64 i,chs,pos,n,per;
  U8 *h;
  if (size<1084) return NULL;
  if (!(chs=ModChannels(src+1080))) return NULL;
  n=src[950];
  if (n<1 || n>128) return NULL;
  m=CAlloc(sizeof(CMod));
  m->chs=chs;
  m->songs=n;
  for (i=0;i<128;i++)
    if (src[952+i]<128) m->pats=MaxI64(m->pats,src[952+i]+1);
  m->size=MaxI64(size,1084+m->pats*256*chs);	//Missing patterns are silent
  m->buf=CAlloc(m->size+1);
  MemCpy(m->buf,src,size);
  for (i=0;i<20;i++)
    if (CH_SPACE<=src[i]<0x7F) m->title[i]=src[i];
    else m->title[i]=CH_SPACE;
  i=19;
  while (i>=0 && m->title[i]==CH_SPACE) m->title[i--]=0;
  m->orders=m->buf+952;
  m->rows=m->buf+1084;
  pos=1084+m->pats*256*chs;
  for (i=0;i<31;i++) {
    h=m->buf+20+i*30;
    s=&m->smp[i+1];
    s->data=m->buf+pos;
    s->len=ClampI64(ModW(h+22),0,m->size-pos);
    pos+=s->len;
    s->fine=h[24]&15;
    s->vol=MinI64(h[25],64);
    s->loop=ModW(h+26);
    s->loop_len=ModW(h+28);
    if (s->loop_len<=2 || s->loop>=s->len) s->loop=s->loop_len=0;
    else s->loop_len=MinI64(s->loop_len,s->len-s->loop);
  }
  m->low=113;
  m->high=856;
  for (i=0;i<m->pats*64*chs;i++) {
    per=(m->rows[i*4]&15)*256+m->rows[i*4+1];
    if (per && (per<113 || per>856)) {	//Made with a newer program
      m->low=28;
      m->high=3424;
    }
  }
  ModStart(m);
  return m;
}

U0 ModDel(CMod *m)
{
  if (m) {
    Free(m->buf);
    Free(m);
  }
}

I64 ModTuned(I64 period,I64 fine)
{
  return (period*mod_fine[fine&15]+32768)>>16;
}

U0 ModStep(CModCh *c,I64 period)
{
  if (period>0) c->step=((MOD_CLOCK<<32)/period)/SND_RATE;
  else c->step=0;
}

U0 ModNote(CMod *m,CModCh *c)
{//Start the recording at this row's note
  if (!c->note || !c->ins) return;
  c->smp=c->ins;
  c->period=MaxI64(1,ModTuned(c->note,c->fine));	//The limits are only for sliding
  c->pos=0;
  c->first=TRUE;
  if (c->eff==9) c->pos=(c->offset*256)<<32;
  c->on=TRUE;
  if (c->vib_wave<4) c->vib_pos=0;
  if (c->trem_wave<4) c->trem_pos=0;
}

U0 ModAgain(CModCh *c)
{//E9: the same recording from its beginning
  if (c->smp) {
    c->pos=0;
    c->on=c->first=TRUE;
  }
}

I64 ModWave(I64 wave,I64 pos)
{//-255 to 255, one turn in 64 steps
  I64 v;
  pos&=63;
  if (wave&3==0) v=mod_sine[pos&31];
  else if (wave&3==1) {
    v=(pos&31)*8;
    if (pos>=32) v=255-v;
  } else
    v=255;
  if (pos>=32) return -v;
  return v;
}

I64 ModPart(I64 v,I64 shift)
{//v divided by a power of two, toward zero. (Calico C's / rounds down when the divisor is a constant
//power of two, and toward zero when it is a variable.)
  if (v<0) return -(-v>>shift);
  return v>>shift;
}

U0 ModSlideVol(CModCh *c,I64 num)
{
  if (num>>4) c->vol=MinI64(64,c->vol+(num>>4));
  else c->vol=MaxI64(0,c->vol-(num&15));
}

U0 ModSlideTo(CModCh *c)
{
  if (!c->target || !c->period) return;
  if (c->period<c->target) c->period=MinI64(c->target,c->period+c->slide);
  else c->period=MaxI64(c->target,c->period-c->slide);
}

U0 ModExtra(CMod *m,CModCh *c,I64 k,I64 n)
{//Effects E0-EF at the start of a row
  switch (k) {
    case 1:
      c->period=MaxI64(m->low,c->period-n);
      break;
    case 2:
      c->period=MinI64(m->high,c->period+n);
      break;
    case 4:
      c->vib_wave=n;
      break;
    case 5:
      c->fine=n;
      break;
    case 6:
      if (!n) c->loop_row=m->row;
      else {
	if (!c->loop_n) c->loop_n=n;
	else c->loop_n--;
	if (c->loop_n) {
	  m->jump_order=m->order;
	  m->jump_row=c->loop_row;
	  for (k=c->loop_row;k<=m->row;k++) Btr(m->seen,m->order*64+k);
	}
      }
      break;
    case 7:
      c->trem_wave=n;
      break;
    case 9:
      if (n && !c->note) ModAgain(c);
      break;
    case 8:
      c->pan=n*17;
      break;
    case 10:
      c->vol=MinI64(64,c->vol+n);
      break;
    case 11:
      c->vol=MaxI64(0,c->vol-n);
      break;
    case 12:
      if (!n) c->vol=0;
      break;
    case 14:
      if (!m->delay) m->delay=n+1;
      break;
  }
}

U0 ModRow(CMod *m)
{//Tick 0: read the row
  I64 i,pat=m->orders[m->order],s,n;
  U8 *p;
  CModCh *c;
  if (Bts(m->seen,m->order*64+m->row)) {	//Been here: the song starts over
    m->end=TRUE;
    return;
  }
  for (i=0;i<m->chs;i++) {
    c=&m->ch[i];
    if (pat<m->pats) {
      p=m->rows+((pat*64+m->row)*m->chs+i)*4;
      s=(p[0]&0xF0)+(p[2]>>4);
      c->note=(p[0]&15)*256+p[1];
      c->eff=p[2]&15;
      c->num=p[3];
    } else
      s=c->note=c->eff=c->num=0;
    n=c->num;
    if (1<=s<=31) {
      c->ins=&m->smp[s];
      c->vol=c->ins->vol;
      c->fine=c->ins->fine;
    }
    if (c->eff==9 && n) c->offset=n;
    if (c->eff==14 && n>>4==5) c->fine=n&15;
    if (c->eff==3 || c->eff==5) {
      if (c->note) c->target=MaxI64(1,ModTuned(c->note,c->fine));
      if (c->eff==3 && n) c->slide=n;
      if (!c->on) ModNote(m,c);			//Nothing to slide from
    } else if (!(c->eff==14 && n>>4==13 && n&15))	//ED: later
      ModNote(m,c);
    switch (c->eff) {
      case 4:
	if (n>>4) c->vib_speed=n>>4;
	if (n&15) c->vib_depth=n&15;
	break;
      case 7:
	if (n>>4) c->trem_speed=n>>4;
	if (n&15) c->trem_depth=n&15;
	break;
      case 8:
	c->pan=MinI64(256,n+(n>>7));
	break;
      case 11:
	m->jump_order=n;
	m->jump_row=0;
	break;
      case 12:
	c->vol=MinI64(64,n);
	break;
      case 13:
	if (m->jump_order<0) m->jump_order=m->order+1;
	m->jump_row=(n>>4)*10+(n&15);
	if (m->jump_row>63) m->jump_row=0;
	break;
      case 14:
	ModExtra(m,c,n>>4,n&15);
	break;
      case 15:
	if (n>=32) m->bpm=n;
	else if (n) m->speed=n;
	else {				//F00: the end
	  m->jump_order=m->songs;
	  m->jump_row=0;
	}
	break;
    }
  }
}

U0 ModEffects(CMod *m,CModCh *c)
{//Ticks 1 and on, and tick 0 of a row that EE plays again
  I64 n=c->num;
  switch (c->eff) {
    case 1:
      c->period=MaxI64(m->low,c->period-n);
      break;
    case 2:
      c->period=MinI64(m->high,c->period+n);
      break;
    case 3:
      ModSlideTo(c);
      break;
    case 5:
      ModSlideTo(c);
      ModSlideVol(c,n);
      break;
    case 6:
    case 10:
      ModSlideVol(c,n);
      break;
    case 14:
      if (n>>4==9 && n&15) {
	if (m->tick%(n&15)==0) ModAgain(c);
      } else if (n>>4==12 && m->tick==n&15) c->vol=0;
      else if (n>>4==13 && n&15 && m->tick==n&15) ModNote(m,c);
      break;
  }
}

U0 ModTick(CMod *m)
{//The next tick: a new row, or the effects of this one
  I64 i,per;
  CModCh *c;
  Bool moving=TRUE;			//Not at a row's first tick
  if (!m->tick && !m->delay) {
    ModRow(m);
    moving=FALSE;
  } else
    for (i=0;i<m->chs;i++) ModEffects(m,&m->ch[i]);
  if (m->end) return;
  for (i=0;i<m->chs;i++) {
    c=&m->ch[i];
    per=c->period;
    c->out_vol=c->vol;
    if (!c->eff && c->num) {			//Three notes in turn sound as a chord
      if (m->tick%3==1) per=(per*mod_semi[c->num>>4])>>16;
      else if (m->tick%3==2) per=(per*mod_semi[c->num&15])>>16;
    } else if (moving && (c->eff==4 || c->eff==6)) {
      per+=ModPart(ModWave(c->vib_wave,c->vib_pos)*c->vib_depth,7);
      c->vib_pos=(c->vib_pos+c->vib_speed)&63;
    } else if (moving && c->eff==7) {
      c->out_vol=ClampI64(c->vol+ModPart(ModWave(c->trem_wave,c->trem_pos)*c->trem_depth,6),0,64);
      c->trem_pos=(c->trem_pos+c->trem_speed)&63;
    }
    ModStep(c,per);
  }
  m->rest+=SND_RATE*5/2;		//The beat: 125 is 50 ticks a second
  m->left=m->rest/m->bpm;
  m->rest%=m->bpm;
  if (++m->tick>=m->speed) {
    m->tick=0;
    if (m->delay && --m->delay) return;		//The same row for another turn
    if (m->jump_order>=0) {
      m->order=m->jump_order;
      m->row=m->jump_row;
    } else if (++m->row>=64) {
      m->row=0;
      m->order++;
    }
    m->jump_order=m->jump_row=-1;
    if (m->order>=m->songs) m->end=TRUE;	//After what is still to be heard
  }
}

I64 ModEndOf(CModCh *c)
{//Where the recording turns back or ends. One that repeats from its start is first heard whole
  CModSmp *s=c->smp;
  if (!s->loop_len || c->first && !s->loop) return s->len;
  return s->loop+s->loop_len;
}

U0 ModSkip(CModCh *c,I64 n)
{//What ModAdd does, without the sound: for going to another place in the song
  CModSmp *s=c->smp;
  I64 i,end;
  if (!c->on || !s || !c->step || n<1) return;
  end=ModEndOf(c);
  i=(c->pos+c->step*(n-1))>>32;		//The last one that would be heard
  c->pos+=c->step*n;
  if (i>=end) {
    if (!s->loop_len) c->on=FALSE;
    else {
      i=c->pos>>32;
      c->pos=((s->loop+(i-end)%s->loop_len)<<32)+(c->pos&0xFFFFFFFF);
      c->first=FALSE;
    }
  }
}

U0 ModAdd(CModCh *c,I64 *mix,I64 n)
{//Add n frames of one channel to mix: left, right, ...
  CModSmp *s=c->smp;
  I64 i,v,next,end,vol_l=c->out_vol*(256-c->pan),vol_r=c->out_vol*c->pan;
  if (!c->on || !s || !c->step) return;
  end=ModEndOf(c);
  while (n-->0) {
    i=c->pos>>32;
    if (i>=end) {
      if (!s->loop_len) {
	c->on=FALSE;
	return;
      }
      i=s->loop+(i-end)%s->loop_len;
      c->first=FALSE;
      end=s->loop+s->loop_len;
      c->pos=(i<<32)+(c->pos&0xFFFFFFFF);
    }
    v=s->data[i];
    if (i+1<end) next=s->data[i+1];
    else if (s->loop_len) next=s->data[s->loop];
    else next=0;
    v=v*256+(((next-v)*((c->pos>>17)&0x7FFF))>>7);	//Between two samples: a straight line
    *mix+=v*vol_l;
    mix++;
    *mix+=v*vol_r;
    mix++;
    c->pos+=c->step;
  }
}

#define MOD_BLK	512
I64 mod_mix[MOD_BLK*2];

I64 ModMake(CMod *m,I16 *dst,I64 frames)
{//The next frames as sound: 16 bits, left and right. Fewer than asked: the song is over.
//dst NULL: only count, for the length and for going to another place.
  I64 done=0,n,i,gain=2048/m->chs;
  while (done<frames) {
    if (!m->left) {
      if (m->end) return done;
      ModTick(m);
      if (!m->left) return done;
    }
    n=MinI64(MinI64(m->left,frames-done),MOD_BLK);
    if (dst) {
      MemSet(mod_mix,0,n*16);
      for (i=0;i<m->chs;i++) ModAdd(&m->ch[i],mod_mix,n);
      for (i=0;i<n*2;i++) *dst++=ClampI64((mod_mix[i]*gain)>>24,-32768,32767);
    } else
      for (i=0;i<m->chs;i++) ModSkip(&m->ch[i],n);
    done+=n;
    m->left-=n;
    m->frames+=n;
  }
  return done;
}

I64 ModLength(CMod *m)
{//In frames. Starts it over.
  I64 n;
  ModStart(m);
  while (ModMake(m,NULL,65536)==65536 && m->frames<SND_RATE*3600);
  n=m->frames;
  ModStart(m);
  return n;
}
