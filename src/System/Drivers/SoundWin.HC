#help_index "Devices;Sound"
//SoundWin.HC - sound settings, in the Settings folder and on the sound card in Hardware.

U0 SoundUse()
{
  sound_volume=SetNum("volume",100,0,100);
  sound_mute=SetNum("mute",0,0,1);
  if (sound_mute || !SetNum("beeps",1,0,1)) Mute(TRUE);	//Muted: the old beeps too
  else Mute(FALSE);
}

U0 SoundMenu(I64)
{
  I64 choice,v;
  CDoc *doc;
  U8 *beeps,*muted;
  do {
    if (!SetNum("beeps",1,0,1))
      beeps="off";
    else
      beeps="on";
    muted="";
    if (sound_mute) muted=", muted";
    if (sound_dev)
      doc=SetMenu("Sound","Card    %s\n        %s\nVolume  %d%%%s\nBeeps   %s\n",
	    sound_dev->driver->name,sound_dev->note,sound_volume,muted,beeps);
    else
      doc=SetMenu("Sound","Card    none with a driver\nBeeps   %s\n",beeps);
    if (sound_dev)
      DocPrint(doc,"$$MU,\"Louder\",LE=1$$\n$$MU,\"Quieter\",LE=2$$\n$$MU,\"Play a test tone\",LE=3$$\n"
	    "$$MU,\"Mute everything, or not\",LE=5$$\n");
    DocPrint(doc,"$$MU,\"Beeps from old programs on or off\",LE=4$$\n");
    choice=SetMenuRun(doc);
    switch (choice) {
      case 1: SetNumPut("volume",MinI64(100,sound_volume+10)); break;
      case 2: SetNumPut("volume",MaxI64(0,sound_volume-10)); break;
      case 4: SetNumPut("beeps",!SetNum("beeps",1,0,1)); break;
      case 5: SetNumPut("mute",!sound_mute); break;
    }
    SoundUse;
    if (1<=choice<=3) {
      v=SoundTone(440.0);
      Sleep(400);
      if (v>=0)
	SoundOff(v);
    }
  } while (choice);
}

U0 SoundCardSetup(CHwDev *)
{
  SoundMenu(0);
}

U0 SoundPic(CDC *dc,I64 x,I64 y,I64)
{//A loudspeaker, with more waves when it is louder
  I64 i;
  IcwBox(dc,x+8,y+13,10,14,BLACK);
  for (i=0;i<14;i++)
    IcwBox(dc,x+18+i,y+13-i*11/14,1,14+i*22/14,BLACK);
  IcwBox(dc,x+9,y+14,8,12,LTGRAY);
  for (i=0;i<12;i++)
    IcwBox(dc,x+18+i,y+14-i*11/14,1,12+i*22/14,DKGRAY);
  for (i=0;i<3;i++)
    if (sound_volume>i*33) {
      IcwBox(dc,x+37+i*8,y+14-i*4,3,12+i*8,BLUE);
      IcwBox(dc,x+35+i*8,y+12-i*4,3,3,BLUE);
      IcwBox(dc,x+35+i*8,y+25+i*4,3,3,BLUE);
    }
}

U0 SoundStatus(U8 *st,I64)
{
  if (sound_dev && sound_mute)
    StrCpy(st,"muted");
  else if (sound_dev)
    StrPrint(st,"%d%%",sound_volume);
  else
    StrCpy(st,"beeps only");
}

//================================ Beside the clock (Settings/Tray.HC)

Bool SndTrayThere()
{
  return sound_dev!=NULL;
}

U0 SndTrayPic(CDC *dc,I64 x,I64 y)
{//A small loudspeaker, more waves when it is louder, crossed out when muted
  I64 i,c=TH_BUTTON_TEXT;
  if (sound_mute) c=TH_GRAY_TEXT;
  ThRect(dc,x,y+5,4,6,c);
  for (i=0;i<5;i++)
    ThRect(dc,x+4+i,y+4-i,1,8+2*i,c);
  if (sound_mute) {
    for (i=0;i<7;i++) {
      ThRect(dc,x+11+i,y+5+i,2,1,RED);
      ThRect(dc,x+17-i,y+5+i,2,1,RED);
    }
  } else
    for (i=0;i<3;i++)
      if (sound_volume>i*33) {
	ThRect(dc,x+11+i*3,y+5-i,1,6+i*2,c);
	ThRect(dc,x+10+i*3,y+4-i,1,1,c);
	ThRect(dc,x+10+i*3,y+11+i,1,1,c);
      }
}

U0 SndTrayTip(U8 *st)
{
  if (sound_mute) StrPrint(st,"Sound: muted (%d%%)",sound_volume);
  else StrPrint(st,"Sound: %d%%",sound_volume);
}

#define STP_W	56
#define STP_H	150
#define STP_Y	26	//The slider's track, 100 dots: one for each percent
U0 SndTrayPanel(CDC *dc,I64 x,I64 y)
{
  U8 st[16];
  I64 ty=y+STP_Y;
  StrPrint(st,"%d%%",sound_volume);
  WFPrint(dc,x+(STP_W-GrSmoothLen(st,FALSE))/2,y+4,st,STP_W);
  ThRect(dc,x+STP_W/2-2,ty,4,100,TH_SHADOW);
  if (!sound_mute)
    ThRect(dc,x+STP_W/2-2,ty+100-sound_volume,4,sound_volume,TH_SELECT);
  ThRect(dc,x+STP_W/2-12,ty+100-sound_volume-4,24,9,TH_BUTTON);
  WFBevel(dc,x+STP_W/2-12,ty+100-sound_volume-4,24,9);
  ThRect(dc,x+6,y+STP_H-17,11,11,TH_SHADOW);
  ThRect(dc,x+7,y+STP_H-16,9,9,TH_WINDOW);
  if (sound_mute) ThRect(dc,x+9,y+STP_H-14,5,5,TH_WINDOW_TEXT);
  WFPrint(dc,x+20,y+STP_H-20,"Mute",STP_W);
}

Bool snd_tray_drag=FALSE;
U0 SndTrayMs(I64,I64 y,Bool first)
{
  if (first) {
    snd_tray_drag=y<STP_Y+110;
    if (!snd_tray_drag) sound_mute=!sound_mute;
  }
  if (snd_tray_drag) {
    sound_volume=ClampI64(STP_Y+100-y,0,100);
    sound_mute=FALSE;
  }
}

U0 SndTrayWheel(I64 n)
{
  sound_volume=ClampI64(sound_volume-n*5,0,100);	//Away from you is less: louder
  sound_mute=FALSE;
}

U0 SndTraySave()
{//In the desktop's task, after the button was let go or the wheel turned
  I64 v;
  SetNumPut("volume",sound_volume);
  SetNumPut("mute",sound_mute);
  SoundUse;
  if (!sound_mute) {
    v=SoundTone(660.0);
    Sleep(120);
    if (v>=0) SoundOff(v);
  }
}

U0 SndTrayInit()
{
  CTrayIcon *t=TrayAdd("Sound");
  if (!t) return;
  t->pic=&SndTrayPic;
  t->tip=&SndTrayTip;
  t->title="Sound";
  t->cmd="SoundMenu(0);";
  t->wheel=&SndTrayWheel;
  t->save=&SndTraySave;
  t->pw=STP_W;
  t->ph=STP_H;
  t->panel_draw=&SndTrayPanel;
  t->panel_ms=&SndTrayMs;
  t->there=&SndTrayThere;
}

U0 SoundWinInit()
{
  CHwDriver *d=hw_driver_head.next;
  SoundUse;
  while (d!=&hw_driver_head) {
    if (d->snd_start)
      d->setup=&SoundCardSetup;
    d=d->next;
  }
  SettingAdd("Sound","Volume, beeps, test tone",&SoundPic,&SoundMenu,&SoundStatus);
  SndTrayInit;
}
SoundWinInit;
