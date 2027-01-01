#define PSMR_FLAT		-8
#define PSMR_SHARP		-7
#define PSMR_TIE		-6
#define PSMR_REST		-5
#define PSMR_INS_NOTE		-4
#define PSMR_DELETE_NOTE	-3
#define PSMR_SET_WORD		-2

I64 PopUpDuration()
{//One of PSMR_, a duration, or PSM_DURATIONS_NUM for nothing
  U8 *st=StrNew("Set Word\nToggle Sharp\nToggle Flat\nToggle Tie\nMake Rest\nInsert Note\nDelete Note\n"),*st2;
  I64 i;
  for (i=0;i<PSM_DURATIONS_NUM;i++) {
    st2=MStrPrint("%s%7.5f\n",st,psm_durations[i]);
    Free(st);
    st=st2;
  }
  i=R3Pick("Change this note\n\n",NULL,st);
  Free(st);
  if (i<0) return PSM_DURATIONS_NUM;
  switch (i) {
    case 0: return PSMR_SET_WORD;
    case 1: return PSMR_SHARP;
    case 2: return PSMR_FLAT;
    case 3: return PSMR_TIE;
    case 4: return PSMR_REST;
    case 5: return PSMR_INS_NOTE;
    case 6: return PSMR_DELETE_NOTE;
  }
  return i-7;
}

U0 PsmRightClick(I64 x,I64 y)
{
  U8 *st,*st2;
  PsmNote *tmpn,*tmpn1;
  I64 i;
  psm.cur_note=tmpn=PsmFindNote(x,y);
  if (tmpn!=&psm.head) {
    i=PopUpDuration;
    if (0<=i<PSM_DURATIONS_NUM) {
      if (tmpn->type==PSMT_NOTE)
	tmpn->duration=i;
    } else {
      switch (i) {
	case PSMR_REST:
	  if (tmpn->type==PSMT_NOTE)
	    tmpn->ona=0;
	  break;
	case PSMR_SHARP:
	  if (tmpn->type==PSMT_NOTE && tmpn->ona) {
	    if (Btr(&tmpn->flags,PSMf_FLAT))
	      tmpn->ona++;
	    if (Btc(&tmpn->flags,PSMf_SHARP))
	      tmpn->ona--;
	    else
	      tmpn->ona++;
	  }
	  break;
	case PSMR_FLAT:
	  if (tmpn->type==PSMT_NOTE && tmpn->ona) {
	    if (Btr(&tmpn->flags,PSMf_SHARP))
	      tmpn->ona--;
	    if (Btc(&tmpn->flags,PSMf_FLAT))
	      tmpn->ona++;
	    else
	      tmpn->ona--;
	  }
	  break;
	case PSMR_TIE:
	  if (tmpn->type==PSMT_NOTE)
	    Btc(&tmpn->flags,PSMf_TIE);
	  break;
	case PSMR_SET_WORD:
	  if (tmpn->type==PSMT_NOTE) {
	    if (PsmHasWords(tmpn->word))
	      st2=MStrPrint("Word, instead of \"%Q\":\n",tmpn->word);
	    else
	      st2=StrNew("Word:\n");
	    st=R3AskNum(st2);	//One line
	    Free(st2);
	    Free(tmpn->word);
	    if (*st)
	      tmpn->word=MStrPrint("%q",st);
	    else
	      tmpn->word=StrNew(" ");
	    Free(st);
	  }
	  break;
	case PSMR_INS_NOTE:
	  tmpn1=PsmNoteCopy(tmpn);
	  QueIns(tmpn1,tmpn);
	  break;
	case PSMR_DELETE_NOTE:
	  psm.cur_note=tmpn->next;
	  QueRem(tmpn);
	  PsmNoteDel(tmpn);
	  break;
      }
    }
    PsmSetWidth(psm.cur_note);
  }
}

U0 PsmLeftClickPickNoteBox(I64 duration)
{
  I64 o,n,msg_code,arg1,arg2;
  PsmNote *tmpn,*tmpn1;
  do {
    msg_code=GetMsg(&arg1,&arg2,1<<MSG_MS_L_UP|1<<MSG_MS_MOVE);
    if (msg_code==MSG_MS_MOVE) {
      DrawDC2;
      DrawNote(psm.dc2,arg1,arg2,duration);
    }
  } while (msg_code!=MSG_MS_L_UP);
  if (arg2<13*FONT_HEIGHT) {
    if (arg1>psm.head.last->x)
      tmpn1=psm.head.last;
    else if (arg1<psm.head.next->x)
      tmpn1=&psm.head;
    else
      tmpn1=PsmFindNote(arg1-PSM_NOTE_SPACING/2,arg2);
    tmpn=CAlloc(sizeof(PsmNote));
    tmpn->type=PSMT_NOTE;
    //Keep four pixels per pitch even when dragging above the staff.
    arg2=(arg2>>2)-15;
    n=arg2%7;
    o=4+arg2/-7;
    if (n<0) {
      n+=7;
      o++;
    }
    n=psm_note_inverse_map[n];
    if (n<3)
      o--;
    tmpn->ona=Note2Ona(n,o);
    tmpn->duration=duration;
    PsmSetWidth(tmpn);
    QueIns(tmpn,tmpn1);
    psm.cur_note=tmpn->next;
  }
  DrawDC2;
}

U0 PsmLeftClickPickMeterBox(I64 top,I64 bottom)
{
  I64 msg_code,arg1,arg2;
  PsmNote *tmpn,*tmpn1;
  do {
    msg_code=GetMsg(&arg1,&arg2,1<<MSG_MS_L_UP|1<<MSG_MS_MOVE);
    if (msg_code==MSG_MS_MOVE) {
      DrawDC2;
      DrawTimeSignature(psm.dc2,arg1,arg2,top,bottom);
    }
  } while (msg_code!=MSG_MS_L_UP);
  if (arg2<13*FONT_HEIGHT) {
    if (arg1>=psm.head.x)
      tmpn1=psm.head.last;
    else if (arg1<psm.head.next->x)
      tmpn1=&psm.head;
    else
      tmpn1=PsmFindNote(arg1-PSM_NOTE_SPACING/2,arg2);
    tmpn=CAlloc(sizeof(PsmNote));
    tmpn->type=PSMT_METER;
    tmpn->meter_top=top;
    tmpn->meter_bottom=bottom;
    PsmSetWidth(tmpn);
    QueIns(tmpn,tmpn1);
    psm.cur_note=tmpn->next;
  }
  DrawDC2;
}

U0 PsmLeftClickStaffPtr(I64 x,I64 y)
{
  PsmNote *tmpn,*tmpn1;
  I64 o,n,msg_code,arg1,arg2,n_original,o_original;
  psm.cur_note=tmpn=PsmFindNote(x,y);
  if (tmpn!=&psm.head) {
    if (tmpn->type==PSMT_NOTE) {
      o_original=Ona2Octave(tmpn->ona);
      n_original=Ona2Note  (tmpn->ona);
      do {
	msg_code=GetMsg(&arg1,&arg2,1<<MSG_MS_L_UP|1<<MSG_MS_MOVE);
	if (msg_code==MSG_MS_L_UP) {
	  tmpn1=PsmFindNote(arg1,arg2);
	  if (tmpn1==&psm.head || tmpn1==tmpn)
	    goto move_note;
	  else {
	    Free(tmpn1->word);
	    tmpn1->word=tmpn->word;
	    tmpn->word=NULL;
	    tmpn->ona=Note2Ona(n_original,o_original);
	  }
	} else {
move_note:
	  arg2=(arg2>>2)-15;
	  n=arg2%7;
	  o=4+arg2/-7;
	  if (n<0) {
	    n+=7;
	    o++;
	  }
	  n=psm_note_inverse_map[n];
	  if (n<3)
	    o--;
	  tmpn->ona=Note2Ona(n,o);
	}
      } while (msg_code!=MSG_MS_L_UP);
      PsmSetWidth(tmpn);
    }
  }
}

U0 PsmLeftClickStaffBox(I64 x,I64 y)
{
  I64 msg_code,arg1,arg2;
  do {
    msg_code=GetMsg(&arg1,&arg2,1<<MSG_MS_L_UP|1<<MSG_MS_MOVE);
    DrawDC2;
    psm.dc2->color=ROPF_DITHER+WHITE<<16+BLACK;
    GrBorder(psm.dc2,x,y,arg1,arg2);
    if (msg_code==MSG_MS_L_UP) {
      if (x>arg1) SwapI64(&x,&arg1);
      PsmMarkSel(x,arg1,TRUE);
    }
  } while (msg_code!=MSG_MS_L_UP);
  DrawDC2;
}

U0 PsmLeftClick(I64 x,I64 y)
{
  I64 duration,top,bottom;
  if (y<13*FONT_HEIGHT) {
    if (psm.tool==PSMTT_PTR_TOOL)
      PsmLeftClickStaffPtr(x,y);
    else
      PsmLeftClickStaffBox(x,y);
  } else {
    duration=PsmGetPickNoteBoxDuration(x,y);
    if (0<=duration<PSM_DURATIONS_NUM)
      PsmLeftClickPickNoteBox(duration);
    else if (PsmGetPickMeterBox(x,y,&top,&bottom))
      PsmLeftClickPickMeterBox(top,bottom);
    else if (PsmGetPickToolBox(x,y))
      DrawDC2;
  }
}

U8 PsmCvtDuration(F64 d)
{
  F64 d1,d2;
  I64 j;
  for (j=0;j<PSM_DURATIONS_NUM;j++) {
    d1=psm_durations[j];
    d2=psm_durations[j+1];
    if (d<d1*d2/(d1+d2))
      return j;
  }
  return 0;
}

#define PSM_KEYS_NUM	20
class PsmKey
{
  U8 x,w,h,ascii;
};

#define PSM_W_W	16
#define PSM_W_H	36
#define PSM_B_W	8
#define PSM_B_H	20

PsmKey psm_kbd[PSM_KEYS_NUM]={
  { 2*PSM_W_W-4,PSM_B_W,PSM_B_H,'e' },
  { 3*PSM_W_W-4,PSM_B_W,PSM_B_H,'r' },
  { 4*PSM_W_W-4,PSM_B_W,PSM_B_H,'t' },
  { 6*PSM_W_W-4,PSM_B_W,PSM_B_H,'u' },
  { 7*PSM_W_W-4,PSM_B_W,PSM_B_H,'i' },
  { 9*PSM_W_W-4,PSM_B_W,PSM_B_H,'p' },
  {10*PSM_W_W-4,PSM_B_W,PSM_B_H,'[' },
  {11*PSM_W_W-4,PSM_B_W,PSM_B_H,']' },

  { 0*PSM_W_W,PSM_W_W,PSM_W_H,'a' },
  { 1*PSM_W_W,PSM_W_W,PSM_W_H,'s' },
  { 2*PSM_W_W,PSM_W_W,PSM_W_H,'d' },
  { 3*PSM_W_W,PSM_W_W,PSM_W_H,'f' },
  { 4*PSM_W_W,PSM_W_W,PSM_W_H,'g' },
  { 5*PSM_W_W,PSM_W_W,PSM_W_H,'h' },
  { 6*PSM_W_W,PSM_W_W,PSM_W_H,'j' },
  { 7*PSM_W_W,PSM_W_W,PSM_W_H,'k' },
  { 8*PSM_W_W,PSM_W_W,PSM_W_H,'l' },
  { 9*PSM_W_W,PSM_W_W,PSM_W_H,';' },
  {10*PSM_W_W,PSM_W_W,PSM_W_H,'\'' },
  {11*PSM_W_W,PSM_W_W,PSM_W_H,'\n'},
};


U0 PsmHelp()
{//Help.DD is a document, and a program can't open one: Help on This Program in the menu does that
  PopUpOk("The keyboard is an organ: press its letter keys, or click on the picture.\n"
	"The red button records, the green one plays. Esc saves and ends, Shift-Esc only ends.\n"
	"1 to 7 choose the octave, Enter changes the marked note, . begins a new song.\n\n"
	"The whole page: Help on This Program, in the menu at the top of the window.\n");
}

U8 PsmKeyAt(I64 x,I64 y)
{//The letter for this place on the keyboard's picture, or 0
  I64 i;
  PsmKey *o;
  y-=PSM_KBD_Y;
  if (0<=y<PSM_W_H) {
    x-=16;
    for (i=0;i<PSM_KEYS_NUM;i++) {
      o=&psm_kbd[i];
      if (o->x<=x<o->x+o->w && y<o->h) return o->ascii;
    }
  }
  return 0;
}

Bool PsmOnSliders(I64 x,I64 y)
{//A click for the library: it moves the sliders
  return psm_sliders->left<=x<=psm_sliders->right && psm_sliders->top<=y<=psm_sliders->bottom;
}

U0 PsmReset(I64 *_octave,F64 *_duration)
{//No notes
  *_duration=1.0;
  *_octave=4;
  PsmSongDel(&psm.head);
  psm.cur_note=&psm.head;
  psm.scrn_x=0;
}

U8 *PsmOpen(U8 *filename,I64 *_octave,F64 *_duration)
{//Choose one in the JukeBox. Its name; filename if none was chosen
  U8 *name=JukeBox(TRUE),*buf;
  I64 size;
  if (name) {
    if (buf=PlaceRead(name,&size)) {
      PsmReset(_octave,_duration);
      PsmLoadSong(buf,size,_octave,_duration);
      Free(buf);
      psm.record=FALSE;
      psm.cur_note=psm.head.next;
      Free(filename);
      filename=StrNew(name);
      if (size=StrLen(name))
	if (size>2 && !StrICmp(name+size-2,".Z")) filename[size-2]=0;
    } else
      PopUpOk("The song couldn't be read.\n");
    Free(name);
  }
  return filename;
}

U0 PsmPickPlace()
{
  I64 num;
  switch (R3Pick("Where are the songs?\n\n",NULL,
	"Your own, in ~/Ring3/Files/CalicoMusic\nThe examples that come with it\nAnother folder\n")) {
    case 0: num=0; break;
    case 1: num=PSM_EXAMPLES; break;
    case 2:
      if (!(num=PickFolder)) return;
      break;
    default:
      return;
  }
  PlaceSet(num);
}

#define PSMF_CD		1
#define PSMF_INCOMPLETE	2

U0 CalicoMusic()
{
  Bool is_null=TRUE,was_null=TRUE,was_playing,more=TRUE;
  I64 arg1,arg2,msg_code=0,ona=0,last_ona=0,
	psm_octave=4,timeout_val,timeout_val2,num;
  U8 *filename=NULL,*st,mouse_key=0;
  PsmNote *tmpn;
  F64 psm_duration=1.0,d,evt_time=tS,note_down_time=tS;
  CCtrl *c=TempoNew;
  SettingsPush; //See $LK,"SettingsPush",A="MN:SettingsPush"$

  psm_sliders=c;
  MusicSettingsRst;
  tempo_state.tempo=Round(TEMPO_RANGE*(music.tempo-0.5)/4.4);
  tempo_state.stacatto=Round(TEMPO_RANGE*(music.stacatto_factor-0.12)/0.88);

  MemSet(&psm,0,sizeof(PsmCtrl));
  psm.head.next=psm.head.last=&psm.head;
  psm.clip.next=psm.clip.last=&psm.clip;
  psm.cur_note=&psm.head;
  psm.dc2=gr.dc;

  MenuPush(
	"File {"
	"  New(,'.');"
	"  ChgDir(MSG_CMD,1);"
	"  Open(,CH_CTRLO);"
	"  SaveAs(,CH_CTRLA);"
	"  Abort(,CH_SHIFT_ESC);"
	"  Exit(,CH_ESC);"
	"}"
	"Edit {"
	"  Cut(,CH_CTRLX);"
	"  Copy(,CH_CTRLC);"
	"  Paste(,CH_CTRLV);"
	"  RightMenu(,'\n');"
	"  BackSpace(,CH_BACKSPACE);"
	"  DeleteNote(,,SC_DELETE);"
	"  ClearSong(,'.');"
	"  Left(,,SC_CURSOR_LEFT);"
	"  Right(,,SC_CURSOR_RIGHT);"
	"  GoBegin(,,0x4CB0000044B);"
	"  GoEnd(,,0x4CD0000044D);"
	"}"
	"Song {"
	"  Play(,'x');"
	"  Record(,'z');"
	"  MarkIncomplete(MSG_CMD,2);"
	"}"
	"Snd {"
	"  Octave1(,'1');"
	"  Octave2(,'2');"
	"  Octave3(,'3');"
	"  Octave4(,'4');"
	"  Octave5(,'5');"
	"  Octave6(,'6');"
	"  Octave7(,'7');"
	"}"
	"Help {"
	"  Help(,,SC_F1);"
	"}"
	);

  WinTitle("Calico Music");
  AutoComplete;
  WinBorder(ON);	//The standard frame, with the program's menus
  WinMax;
  R3Sys(R3S_WIN,R3W_CLICKS,TRUE);
  PsmMenu(psm_octave);
  Fs->draw_it=&DrawIt;
  if (num=PickGiven) {	//JukeBox() in Load.HC: a folder with songs
    PlaceSet(num);
    filename=PsmOpen(filename,&psm_octave,&psm_duration);
    PsmMenu(psm_octave);
  }

  try {
    while (more) {
      was_playing=FALSE;
mo_start:
      msg_code=GetMsg(&arg1,&arg2,1<<MSG_KEY_DOWN|1<<MSG_KEY_UP|
	    1<<MSG_MS_L_DOWN|1<<MSG_MS_L_UP|1<<MSG_MS_R_UP|1<<MSG_CMD);
mo_got_msg:
      if (was_playing || psm.row>=Fs->win_height-2)
	PsmMenu(psm_octave);
      if (msg_code==MSG_MS_L_DOWN) {//The buttons and the keyboard's picture are keys too
	num=PsmBttn(arg1,arg2);
	if (num>=0 || (mouse_key=PsmKeyAt(arg1,arg2))) {
	  msg_code=MSG_KEY_DOWN;
	  arg1=arg2=0;
	  switch (num) {
	    case 0:  arg2=SCF_CTRL|SC_CURSOR_LEFT;	break;
	    case 1:  arg1='x';	break;
	    case 2:  arg1='z';	break;
	    case 3:  arg2=SCF_CTRL|SC_CURSOR_RIGHT;	break;
	    default: arg1=mouse_key;
	  }
	}
      } else if (msg_code==MSG_MS_L_UP && mouse_key) {
	msg_code=MSG_KEY_UP;
	arg1=mouse_key;
	arg2=mouse_key=0;
      }

      ona=Note2Ona(3,psm_octave+1); //C
      is_null=TRUE;
      switch (msg_code) {
	case MSG_CMD:
	  switch (arg1) {
	    case PSMF_CD:
	      PsmPickPlace;
	      break;
	    case PSMF_INCOMPLETE:
	      psm.incomplete=!psm.incomplete;
	      break;
	  }
	  PsmMenu(psm_octave);
	  break;
	case MSG_KEY_DOWN:
	  evt_time=tS;
	  if ('0'<=arg1<='9') {
	    psm_octave=arg1-'0';
	    PsmMenu(psm_octave);
	  } else {
	    switch (arg1) {
	      start:
		case 'a':	ona-=8;		break;
		case 's':	ona-=7;		break;
		case 'e':	ona-=6;		break;
		case 'd':	ona-=5;		break;
		case 'r':	ona-=4;		break;
		case 'f':	ona-=3;		break;
		case 't':	ona-=2;		break;
		case 'g':	ona--;		break;
		case 'h':			break;
		case 'u':	ona++;		break;
		case 'j':	ona+=2;		break;
		case 'i':	ona+=3;		break;
		case 'k':	ona+=4;		break;
		case 'l':	ona+=5;		break;
		case 'p':	ona+=6;		break;
		case ';':	ona+=7;		break;
		case '[':	ona+=8;		break;
		case '\'':	ona+=9;		break;
		case ']':	ona+=10;	break;
		case CH_SPACE:	ona=0;		break;
	      end:
		is_null=FALSE;
		break;

	      case 0:
		switch (arg2.u8[0]) {
		  case SC_CURSOR_LEFT:
		    if (arg2&SCF_CTRL) {
		      while (psm.cur_note->last!=&psm.head) {
			psm.cur_note=psm.cur_note->last;
			if (psm.cur_note!=&psm.head)
			  LBEqu(&psm.cur_note->flags,PSMf_SEL,arg2&SCF_SHIFT);
		      }
		    } else {
		      if (psm.cur_note->last!=&psm.head) {
			psm.cur_note=psm.cur_note->last;
			if (psm.cur_note!=&psm.head)
			  LBEqu(&psm.cur_note->flags,PSMf_SEL,arg2&SCF_SHIFT);
		      }
		    }
		    break;
		  case SC_CURSOR_RIGHT:
		    if (arg2&SCF_CTRL) {
		      while (psm.cur_note!=&psm.head) {
			if (psm.cur_note!=&psm.head)
			  LBEqu(&psm.cur_note->flags,PSMf_SEL,arg2&SCF_SHIFT);
			psm.cur_note=psm.cur_note->next;
		      }
		    } else {
		      if (psm.cur_note!=&psm.head) {
			if (psm.cur_note!=&psm.head)
			  LBEqu(&psm.cur_note->flags,PSMf_SEL,arg2&SCF_SHIFT);
			psm.cur_note=psm.cur_note->next;
		      }
		    }
		    break;
		  case SC_DELETE:
		    if (arg2&SCF_SHIFT)
		      PsmCutToClip;
		    else {
		      tmpn=psm.cur_note;
		      psm.cur_note=tmpn->next;
		      if (tmpn!=&psm.head) {
			QueRem(tmpn);
			PsmNoteDel(tmpn);
		      }
		    }
		    break;
		  case SC_INS:
		    if (arg2&SCF_SHIFT)
		      PsmPasteClip;
		    else if (arg2&SCF_CTRL)
		      PsmCopyToClip;
		    break;
		  case SC_F1:
		    PsmHelp;
		    PsmMenu(psm_octave);
		    break;
		}
		break;
	      case CH_CTRLO:
		filename=PsmOpen(filename,&psm_octave,&psm_duration);
		PsmMenu(psm_octave);
		break;
	      case CH_CTRLA:
		filename=PsmSaveSong(filename);
		PsmMenu(psm_octave);
		break;
	      case CH_CTRLC:
		PsmCopyToClip;
		break;
	      case CH_CTRLV:
		PsmPasteClip;
		break;
	      case CH_CTRLX:
		PsmCutToClip;
		break;
	      case '.':
		Free(filename);
		filename=NULL;
		PsmReset(&psm_octave,&psm_duration);
		PsmMenu(psm_octave);
		break;
	      case '\n':
		if (psm.cur_note!=&psm.head)
		  PsmRightClick(psm.cur_note->x,psm.cur_note->y);
		break;
	      case 'x':
		if (was_playing)
		  break;
		psm.playing=TRUE;
		PsmMenu(psm_octave);
		tmpn=psm.cur_note;
		while (tmpn!=&psm.head) {
		  if (tmpn->type!=PSMT_METER) {
		    timeout_val=cnts.jiffies;
		    msg_code=ScanMsg(&arg1,&arg2,1<<MSG_KEY_DOWN|
			  1<<MSG_MS_L_DOWN|1<<MSG_MS_R_UP|1<<MSG_CMD);
		    if (msg_code==MSG_MS_L_DOWN && PsmOnSliders(arg1,arg2))
		      msg_code=0;	//The speed can be changed while it plays
		    if (msg_code) {
		      Snd;
		      psm.playing=FALSE;
		      was_playing=TRUE;
		      goto mo_got_msg;
		    }
		    psm.cur_note=tmpn;
		    psm.scrn_x+=tmpn->x-0.33*GR_WIDTH;
		    if (PsmHasWords(tmpn->word))
		      PsmPrint(tmpn->word);
		    Snd(tmpn->ona);

		    music.tempo=4.4*tempo_state.tempo/TEMPO_RANGE+0.5;
		    music.stacatto_factor=
			  0.88*tempo_state.stacatto/TEMPO_RANGE+0.12;
		    d=JIFFY_FREQ*psm_durations[tmpn->duration]/music.tempo;
		    if (Bt(&tmpn->flags,PSMf_TIE)) {
		      timeout_val+=d;
		      timeout_val2=timeout_val;
		    } else {
		      timeout_val+=d*music.stacatto_factor;
		      timeout_val2=timeout_val+
			    d*(1.0-music.stacatto_factor);
		    }
		    SleepUntil(timeout_val);
		    Snd;
		    SleepUntil(timeout_val2);
		  }
		  tmpn=tmpn->next;
		}
		psm.cur_note=&psm.head;
		psm.scrn_x+=psm.cur_note->x-GR_WIDTH/2;
		psm.playing=FALSE;
		PsmMenu(psm_octave);
		Snd;
		break;
	      case CH_BACKSPACE:
		tmpn=psm.cur_note->last;
		if (tmpn!=&psm.head) {
		  QueRem(tmpn);
		  PsmNoteDel(tmpn);
		}
		if (psm.col) {
		  "%c",CH_BACKSPACE;
		  psm.col--;
		}
		break;
	      case 'z':
		if (psm.record)
		  psm.record=FALSE;
		else {
		  psm.record=TRUE;
		  psm_duration=1.0;
		  psm_octave=4;
		  psm.scrn_x=0;
		}
		PsmMenu(psm_octave);
		break;
	      case CH_ESC:
		if (psm.head.next!=&psm.head) filename=PsmSaveSong(filename);
	      case CH_SHIFT_ESC:
		more=FALSE;
		break;
	    }
	  }
	  break;
	case MSG_KEY_UP:
	  evt_time=tS;
	  break;
	case MSG_MS_L_DOWN:
	  if (!PsmOnSliders(arg1,arg2)) PsmLeftClick(arg1,arg2);
	  break;
	case MSG_MS_R_UP:
	  if (arg2<PSM_KBD_Y+5*FONT_HEIGHT) PsmRightClick(arg1,arg2);
      }
      if (is_null)
	ona=0;
      if (ona!=last_ona || is_null!=was_null) {
	if (!ona) {
	  if (is_null)
	    st="";
	  else
	    st="R";
	} else
	  st=LstSub(Ona2Note(ona),psm_note_lst);
	Snd(ona);
	if (psm.record && more) {
	  if (!was_null) {
	    music.tempo=4.4*tempo_state.tempo/TEMPO_RANGE+0.5;
	    music.stacatto_factor=0.88*tempo_state.stacatto/TEMPO_RANGE+0.12;
	    tmpn->duration=PsmCvtDuration(
		  music.tempo*(evt_time-note_down_time));
	    PsmSetWidth(tmpn);
	    QueIns(tmpn,psm.cur_note->last);
	  }
	  if (!is_null) {
	    note_down_time=tS;
	    tmpn=CAlloc(sizeof(PsmNote));
	    tmpn->type=PSMT_NOTE;
	    tmpn->ona=ona;
	    if (st[1]=='#')
	      Bts(&tmpn->flags,PSMf_SHARP);
	  }
	}
	last_ona=ona;
	was_null=is_null;
	PsmPrint(st);
      }
    }
  } catch
    PutExcept;
  SongStop;
  PsmSongDel(&psm.head);
  PsmSongDel(&psm.clip);
  TempoDel(c);
  DCFill;
  DocClear;
  SettingsPop;
  MenuPop;
}
