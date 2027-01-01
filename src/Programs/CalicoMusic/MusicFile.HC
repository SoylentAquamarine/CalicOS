U0 PsmNoteDel(PsmNote *tmpn)
{
  Free(tmpn->word);
  Free(tmpn);
}

PsmNote *PsmNoteCopy(PsmNote *tmpn)
{
  PsmNote *tmpn1=MAllocIdent(tmpn);
  if (tmpn->word)
    tmpn1->word=StrNew(tmpn->word);
  else
    tmpn1->word=NULL;
  return tmpn1;
}

U0 PsmSongDel(PsmNote *head)
{
  PsmNote *tmpn,*tmpn1;
  tmpn=head->next;
  while (tmpn!=head) {
    tmpn1=tmpn->next;
    PsmNoteDel(tmpn);
    tmpn=tmpn1;
  }
  QueInit(head);
}

U0 PsmCutToClip()
{
  PsmNote *tmpn,*tmpn1;
  PsmSongDel(&psm.clip);
  tmpn=psm.head.next;
  while (tmpn!=&psm.head) {
    tmpn1=tmpn->next;
    if (tmpn->flags&PSMF_SEL) {
      if (psm.cur_note==tmpn)
	psm.cur_note=tmpn->next;
      QueRem(tmpn);
      tmpn->flags&=~PSMF_SEL;
      QueIns(tmpn,psm.clip.last);
    }
    tmpn=tmpn1;
  }
}

U0 PsmPasteClip()
{
  PsmNote *tmpn,*tmpn1;
  tmpn=psm.clip.next;
  while (tmpn!=&psm.clip) {
    tmpn1=PsmNoteCopy(tmpn);
    QueIns(tmpn1,psm.cur_note->last);
    tmpn=tmpn->next;
  }
}

U0 PsmCopyToClip()
{
  PsmNote *tmpn,*tmpn1;
  PsmSongDel(&psm.clip);
  tmpn=psm.head.next;
  while (tmpn!=&psm.head) {
    if (tmpn->flags&PSMF_SEL) {
      tmpn->flags&=~PSMF_SEL;
      tmpn1=PsmNoteCopy(tmpn);
      QueIns(tmpn1,psm.clip.last);
    }
    tmpn=tmpn->next;
  }
}

PsmNote *PsmFindNote(I64 x,I64)
{
  PsmNote *tmpn=psm.head.next;
  PsmRecalcNoteXY;
  x+=PSM_NOTE_SPACING/2;
  while (x>tmpn->next->x && tmpn!=&psm.head)
    tmpn=tmpn->next;
  return tmpn;
}

U8 *PsmMusicSetOctave(U8 *st,I64 *psm_octave)
{
  while ('0'<=*st<='9')
    *psm_octave=*st++ -'0';
  return st;
}

U8 *PsmMusicSetNoteLen(U8 *st,F64 *psm_duration)
{
  Bool cont=TRUE;
  do {
    switch (*st++) {
      case 'w': *psm_duration=4.0;  break;
      case 'h': *psm_duration=2.0;  break;
      case 'q': *psm_duration=1.0;  break;
      case 'e': *psm_duration=0.5;  break;
      case 's': *psm_duration=0.25; break;
      case 't': *psm_duration=2.0* *psm_duration/3.0;	break;
      case '.': *psm_duration=1.5* *psm_duration;	break;
      default:
	st--;
	cont=FALSE;
    }
  } while (cont);
  return st;
}

U0 PsmLoadSongStr(U8 *st,I64 *psm_octave,F64 *psm_duration)
{
  PsmNote *tmpn,*tmpn1;
  I64 note,i=0;
  while (*st) {
    tmpn=CAlloc(sizeof(PsmNote));
    while (*st && !('A'<=*st<='G') && *st!='R') {
      if (*st=='M') {
	tmpn1=CAlloc(sizeof(PsmNote));
	tmpn1->type=PSMT_METER;
	st++;
	if ('1'<=*st<='9')
	  tmpn1->meter_top=*st++-'0';
	else
	  tmpn1->meter_top=4;
	if (*st=='/')
	  st++;
	if ('1'<=*st<='9')
	  tmpn1->meter_bottom=*st++-'0';
	else
	  tmpn1->meter_bottom=4;
	PsmSetWidth(tmpn1);
	QueIns(tmpn1,psm.head.last);
      }
      while (*st=='(') {
	Bts(&tmpn->flags,PSMf_TIE);
	st++;
      }
      st=PsmMusicSetOctave(st,psm_octave);
      st=PsmMusicSetNoteLen(st,psm_duration);
    }
    if (!*st) {
      PsmNoteDel(tmpn);
      break;
    }
    note=*st++-'A';
    if (note<7) {
      note=music.note_map[note];
      if (*st=='b') {
	Bts(&tmpn->flags,PSMf_FLAT);
	note--;
	st++;
	if (note<0) //Ab
	  note=11;
	else if (note==2) //Cb
	  *psm_octave-=1;
      } else if (*st=='#') {
	Bts(&tmpn->flags,PSMf_SHARP);
	note++;
	st++;
	if (note>11) //G#
	  note=0;
	else if (note==3) //B#
	  *psm_octave+=1;
      }
      tmpn->ona=Note2Ona(note,*psm_octave);
    } else
      tmpn->ona=0;
    if (*psm_duration<=2*.25/3)
      i=0;
    else if (*psm_duration<=.25)
      i=1;
    else if (*psm_duration<=2*.5/3)
      i=2;
    else if (*psm_duration<=.5)
      i=3;
    else if (*psm_duration<=2.0/3)
      i=4;
    else if (*psm_duration<=.5*1.5)
      i=5;
    else if (*psm_duration<=1.0)
      i=6;
    else if (*psm_duration<=1.5)
      i=7;
    else if (*psm_duration<=2.0)
      i=8;
    else if (*psm_duration<=3.0)
      i=9;
    else if (*psm_duration<=4.0)
      i=10;
    else
      i=11;
    tmpn->duration=i;
    tmpn->type=PSMT_NOTE;
    PsmSetWidth(tmpn);
    QueIns(tmpn,psm.cur_note->last);
  }
}

//A song file is a Calico C source, perhaps with pictures in it. Only its notes, words and speed are read
//here. What it does besides that is for the program that plays it: see JukeBox.HC
#define PST_END		0
#define PST_IDENT	1
#define PST_STR		2
#define PST_NUM		3
class PsmLex
{
  U8 *st,*end;
  U8 *str;	//PST_STR: the text, maybe with zeros in it, and two behind it
  F64 num;
  U8 id[64];
};

U8 PsmLexChar(PsmLex *l)
{//One letter of a text between quotes
  U8 ch=*l->st++;
  I64 i;
  if (ch=='$$' && *l->st=='$$') l->st++;
  if (ch!='\\' || l->st>=l->end) return ch;
  ch=*l->st++;
  switch (ch) {
    case '0': return 0;
    case 'n': return '\n';
    case 't': return '\t';
    case 'r': return '\r';
    case 'd': return '$$';
    case 'x':
    case 'X':
      ch=0;
      for (i=0;i<2 && Bt(char_bmp_hex_numeric,*l->st);i++) {
	ch=ch<<4+(*l->st&15);
	if (*l->st++>'9') ch+=9;
      }
  }
  return ch;
}

I64 PsmLexNext(PsmLex *l)
{//The next word, text, number or sign
  U8 *dst;
  I64 n;
  Bool again=TRUE;
  while (again) {
    again=FALSE;
    while (l->st<l->end && *l->st<=CH_SPACE && *l->st) l->st++;
    if (l->st>=l->end || !*l->st) return PST_END;	//Behind a zero there are only pictures
    if (*l->st=='/' && l->st[1]=='/') {
      while (*l->st && *l->st!='\n') l->st++;
      again=TRUE;
    } else if (*l->st=='/' && l->st[1]=='*') {
      l->st+=2;
      while (*l->st && (*l->st!='*' || l->st[1]!='/')) l->st++;
      if (*l->st) l->st+=2;
      again=TRUE;
    } else if (*l->st=='$$') {	//A color, a picture
      l->st++;
      while (*l->st && *l->st!='$$') l->st++;
      if (*l->st) l->st++;
      again=TRUE;
    }
  }
  if (Bt(char_bmp_alpha,*l->st)) {
    for (n=0;Bt(char_bmp_alpha_numeric,*l->st);l->st++)
      if (n<63) l->id[n++]=*l->st;
    l->id[n]=0;
    return PST_IDENT;
  }
  if ('0'<=*l->st<='9' || *l->st=='.' && '0'<=l->st[1]<='9') {
    dst=l->st;
    l->num=Str2F64(l->st,&dst);
    if (dst<=l->st) dst=l->st+1;
    l->st=dst;
    return PST_NUM;
  }
  if (*l->st=='\'') {
    l->st++;
    while (*l->st && *l->st!='\'') PsmLexChar(l);
    if (*l->st) l->st++;
    return '\'';
  }
  if (*l->st=='"') {//Texts one after another are one
    dst=l->str;
    while (*l->st=='"') {
      l->st++;
      while (*l->st && *l->st!='"') *dst++=PsmLexChar(l);
      if (*l->st) l->st++;
      while (*l->st && *l->st<=CH_SPACE) l->st++;
    }
    *dst++=0;
    *dst=0;
    return PST_STR;
  }
  return *l->st++;
}

PsmLex *PsmLexNew(U8 *buf,I64 size)
{//buf has a zero behind it
  PsmLex *l=CAlloc(sizeof(PsmLex));
  l->st=buf;
  l->end=buf+size;
  l->str=MAlloc(size+2);
  return l;
}
U0 PsmLexDel(PsmLex *l)
{
  Free(l->str);
  Free(l);
}

F64 PsmSongTime(U8 *buf,I64 size)
{//How long it plays once, in seconds
  PsmLex *l=PsmLexNew(buf,size);
  F64 res=0,tempo=2.5,d=1.0;
  I64 t;
  U8 *st;
  while (t=PsmLexNext(l))
    if (t==PST_IDENT)
      if (!StrCmp(l->id,"Play")) {
	if (PsmLexNext(l)=='(' && PsmLexNext(l)==PST_STR)
	  for (st=l->str;*st;) {
	    t=*st;
	    st=PsmMusicSetNoteLen(st,&d);
	    if (*st==t) {
	      if ('A'<=t<='G' || t=='R') res+=d/tempo;
	      if (*st) st++;
	    }
	  }
      } else if (!StrCmp(l->id,"music") && PsmLexNext(l)=='.' && PsmLexNext(l)==PST_IDENT &&
	    !StrCmp(l->id,"tempo") && PsmLexNext(l)=='=' && PsmLexNext(l)==PST_NUM && l->num>0.1)
	tempo=l->num;
  PsmLexDel(l);
  return res;
}

U0 PsmLoadSong(U8 *buf,I64 size,I64 *psm_octave,F64 *psm_duration)
{
  U8 *st;
  PsmNote *tmpn;
  PsmLex *l=PsmLexNew(buf,size);
  I64 t;
  psm.incomplete=StrFind("incomplete",buf)!=NULL;
  t=PsmLexNext(l);
  while (t) {
    if (t==PST_IDENT && !StrCmp(l->id,"Play")) {
      if ((t=PsmLexNext(l))=='(' && (t=PsmLexNext(l))==PST_STR) {
	tmpn=psm.head.last;
	PsmLoadSongStr(l->str,psm_octave,psm_duration);
	if ((t=PsmLexNext(l))==',' && (t=PsmLexNext(l))==PST_STR) {
	  st=l->str;
	  do {
	    do tmpn=tmpn->next;
	    while (tmpn!=&psm.head && tmpn->type==PSMT_METER);
	    if (tmpn!=&psm.head)
	      tmpn->word=StrNew(st);
	    st+=StrLen(st)+1;
	  } while (*st && tmpn!=&psm.head);
	  t=PsmLexNext(l);
	}
      }
    } else if (t==PST_IDENT && !StrCmp(l->id,"music")) {
      if ((t=PsmLexNext(l))=='.' && (t=PsmLexNext(l))==PST_IDENT) {
	st=NULL;
	if (!StrCmp(l->id,"tempo")) st="tempo";
	else if (!StrCmp(l->id,"stacatto_factor")) st="stacatto";
	t=PsmLexNext(l);
	if (st && t=='=' && (t=PsmLexNext(l))==PST_NUM) {
	  if (*st=='t') {
	    music.tempo=l->num-0.0005;
	    tempo_state.tempo=Round(TEMPO_RANGE*(music.tempo-0.5)/4.4);
	  } else {
	    music.stacatto_factor=l->num-0.0005;
	    tempo_state.stacatto=
		  Round(TEMPO_RANGE*(music.stacatto_factor-0.12)/0.88);
	  }
	  t=PsmLexNext(l);
	}
      }
    } else
      t=PsmLexNext(l);
  }
  PsmLexDel(l);
}

U8 *PsmCvtSong()
{
  PsmNote *tmpn;
  U8 *st,*src,*dst;
  I64 i,ona,note,octave,last_octave,last_duration;

  i=0;
  tmpn=psm.head.next;
  last_octave=I64_MIN;
  last_duration=-1;
  while (tmpn!=&psm.head) {
    dst=&tmpn->ascii;
    if (tmpn->type==PSMT_METER) {
      *dst++='M';
      *dst++=tmpn->meter_top+'0';
      *dst++='/';
      *dst++=tmpn->meter_bottom+'0';
    } else {
      if (tmpn->ona) {
	ona=tmpn->ona;
	if (Bt(&tmpn->flags,PSMf_SHARP))
	  ona--;
	if (Bt(&tmpn->flags,PSMf_FLAT))
	  ona++;
	octave=Ona2Octave(ona);
	note  =Ona2Note  (ona);
	note=music.note_map[*LstSub(note,psm_note_lst)-'A'];
      }
      if (Bt(&tmpn->flags,PSMf_TIE))
	*dst++='(';
      if (octave!=last_octave && tmpn->ona) {
	*dst++=octave+'0';
	last_octave=octave;
      }
      if (tmpn->duration!=last_duration) {
	src=LstSub(tmpn->duration,psm_duration_lst);
	*dst++=src[0];
	if (src[1])
	  *dst++=src[1];
	last_duration=tmpn->duration;
      }
      if (tmpn->ona) {
	src=LstSub(note,psm_note_lst);
	*dst++=src[0];
	if (src[1])
	  *dst++=src[1];
	else if (Bt(&tmpn->flags,PSMf_FLAT))
	  *dst++='b';
	else if (Bt(&tmpn->flags,PSMf_SHARP))
	  *dst++='#';
      } else
	*dst++='R';
    }
    *dst++=0;
    i+=StrLen(tmpn->ascii);
    tmpn=tmpn->next;
  }

  st=MAlloc(i+1);
  dst=st;
  tmpn=psm.head.next;
  while (tmpn!=&psm.head) {
    StrCpy(dst,tmpn->ascii);
    dst+=StrLen(tmpn->ascii);
    tmpn=tmpn->next;
  }
  *dst++=0;
  return st;
}

U8 *psm_out=NULL;	//The text of a song that is saved
I64 psm_out_len,psm_out_max;
U0 PsmOut(U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv),*buf;
  I64 n=StrLen(st);
  if (psm_out_len+n+1>psm_out_max) {
    psm_out_max=2*(psm_out_len+n)+4096;
    buf=MAlloc(psm_out_max);
    MemCpy(buf,psm_out,psm_out_len);
    Free(psm_out);
    psm_out=buf;
  }
  MemCpy(psm_out+psm_out_len,st,n+1);
  psm_out_len+=n;
  Free(st);
}

U0 PsmOutWords(PsmNote *tmpn,PsmNote *end)
{//The words of these notes, one for each
  U8 *st,*ptr;
  PsmOut("\",\n\t\t\"");
  while (tmpn!=end) {
    if (tmpn->type!=PSMT_METER) {
      if (tmpn->word) {
	st=MStrPrint("%Q",tmpn->word);
	for (ptr=st;*ptr;ptr++)
	  if (*ptr==CH_SHIFT_SPACE) *ptr=CH_SPACE;
	PsmOut("%s\\0",st);
	Free(st);
      } else
	PsmOut(" \\0");
    }
    tmpn=tmpn->next;
  }
}

U0 PsmSongText()
{//The song as a Calico C source, in psm_out
  Bool has_words=FALSE;
  PsmNote *tmpn,*tmpn1;
  F64 measure_len=4,two_measure_left=2*measure_len;

  Free(PsmCvtSong); //set tmpn->ascii;
  psm_out_len=0;
  music.tempo=4.4*tempo_state.tempo/TEMPO_RANGE+0.5;
  music.stacatto_factor=0.88*tempo_state.stacatto/TEMPO_RANGE+0.12;

  for (tmpn=psm.head.next;tmpn!=&psm.head;tmpn=tmpn->next)
    if (PsmHasWords(tmpn->word)) has_words=TRUE;
  if (psm.incomplete)
    PsmOut("//0 incomplete\n");
  else if (has_words)
    PsmOut("//0 has words\n");
  else
    PsmOut("//0 no nothing\n");

  PsmOut("U0 Song()\n"
	"{\n"
	"  Fs->task_end_cb=&SndTaskEndCB;\n"
	"  MusicSettingsRst;\n"
	"  music.tempo=%6.3f;\n"
	"  music.stacatto_factor=%6.3f;\n"
	"  try {\n"
	"    while (!ScanKey) {\n"
	"\tPlay(\"",music.tempo+0.0005,music.stacatto_factor+0.0005);

  tmpn=psm.head.next;
  tmpn1=tmpn;
  has_words=FALSE;
  while (tmpn!=&psm.head) {
    PsmOut("%s",tmpn->ascii);
    if (PsmHasWords(tmpn->word)) has_words=TRUE;
    if (tmpn->type==PSMT_METER) {
      measure_len=tmpn->meter_top*4.0/tmpn->meter_bottom;
      two_measure_left=0;
    } else
      two_measure_left-=psm_durations[tmpn->duration];
    tmpn=tmpn->next;
    if (two_measure_left<0.001 && tmpn!=&psm.head) {
      if (has_words)
	PsmOutWords(tmpn1,tmpn);
      PsmOut("\");\n"
	    "\tPlay(\"");
      two_measure_left=2*measure_len;
      tmpn1=tmpn;
      has_words=FALSE;
    }
  }
  if (has_words)
    PsmOutWords(tmpn1,tmpn);
  PsmOut("\");\n"
	"    }\n"
	"  } catch\n"
	"    PutExcept;\n"
	"  Snd;\n"
	"}\n"
	"\n"
	"Song;\n");
}

U8 *PsmSaveSong(U8 *filename)
{//Ask for a name and save. The name, filename if it wasn't saved
  U8 *st,*name,*buf;
  I64 num;
  Bool okay=FALSE,ask=TRUE;
  PsmSongText;
  if (!filename) filename=StrNew("Tmp.HC");
  if (psm_place>0) {	//The system asks where
    if (num=PickSave(filename,psm_place)) {
      okay=PickWrite(num,psm_out,psm_out_len);
      name=CAlloc(STR_LEN);
      PickInfo(num,name);
      PickClose(num);
    } else
      ask=FALSE;
  } else {
    st=MStrPrint("~/CalicoMusic/%s",filename);
    name=PopUpFileName(st);
    Free(st);
    if (name && *name) {
      if (st=StrLastOcc(name,"/")) st++;
      else st=name;
      buf=ExtDft(st,"HC");
      Free(name);
      name=buf;
      if (StrICmp(name,filename) && FileFind(name) &&
	    R3Pick("There is a song with this name already.\n\n",NULL,"Replace it\nDon't save\n"))
	ask=FALSE;
      else
	okay=FileWrite(name,psm_out,psm_out_len);
    } else
      ask=FALSE;
  }
  if (okay) {
    Free(filename);
    filename=name;
    psm.saved=TRUE;
    if (psm_place<0) psm_place=0;
  } else if (ask)
    PopUpOk("The song couldn't be saved.\nA name has letters, numbers and . - _ in it.\n");
  return filename;
}
