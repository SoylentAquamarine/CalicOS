//PadWin.HC - Settings > Game controllers: what is plugged in, and whether its stick and buttons work.

#define PDW_ROW	110

U0 PadPic(CDC *dc,I64 x,I64 y,I64)
{//A joystick with one button
  IcwBox(dc,x+14,y+26,36,14,BLACK);
  IcwBox(dc,x+15,y+27,34,12,DKGRAY);
  IcwBox(dc,x+29,y+8,6,20,BLACK);
  IcwBox(dc,x+30,y+9,3,18,DKGRAY);
  IcwBox(dc,x+27,y+4,10,8,BLACK);
  IcwBox(dc,x+18,y+29,6,5,LTRED);
}

I64 PadNum()
{
  I64 i,n=0;
  for (i=0;i<PAD_MAX;i++)
    if (pads[i].on) n++;
  return n;
}

U0 PadStatus(U8 *st,I64)
{
  I64 n=PadNum;
  if (!n) StrCpy(st,"None plugged in");
  else if (n==1) StrCpy(st,"1 plugged in");
  else StrPrint(st,"%d plugged in",n);
}

U0 PadDraw(CTask *task,CDC *dc)
{
  I64 i,j,x,y=8,bx,by,n=0;
  U8 st[64];
  CPad *p;
  dc->color=WHITE;
  GrRect(dc,0,0,task->pix_width,task->pix_height);
  for (i=0;i<PAD_MAX;i++) {
    p=&pads[i];
    if (p->on && y+PDW_ROW<=task->pix_height) {
      n++;
      if (p->name[0]) StrPrint(st,"%d.  %s",i+1,p->name);
      else StrPrint(st,"%d.  Game controller %04X:%04X",i+1,p->id>>16,p->id&0xFFFF);
      GrSmooth(dc,10,y,st,BLACK,TRUE);
//The stick: a square with a dot, and the cross or stick as a direction beside it
      IcwBox(dc,10,y+22,66,66,BLACK);
      IcwBox(dc,11,y+23,64,64,LTGRAY);
      x=11+((p->ax[0]+32768)*56)/65536;
      j=23+((p->ax[1]+32768)*56)/65536;
      if (!(p->axes&1)) x=39;
      if (!(p->axes&2)) j=51;
      IcwBox(dc,x,y+j,8,8,RED);
      j=LTGRAY; if (p->dir&PADF_UP) j=RED;
      IcwBox(dc,100,y+26,14,18,j);
      j=LTGRAY; if (p->dir&PADF_DOWN) j=RED;
      IcwBox(dc,100,y+66,14,18,j);
      j=LTGRAY; if (p->dir&PADF_LEFT) j=RED;
      IcwBox(dc,80,y+48,18,14,j);
      j=LTGRAY; if (p->dir&PADF_RIGHT) j=RED;
      IcwBox(dc,116,y+48,18,14,j);
      for (j=0;j<p->btn_n;j++) {
	bx=150+(j%10)*26;
	by=y+24+(j/10)*22;
	IcwBox(dc,bx,by,23,19,BLACK);
	StrPrint(st,"%d",j+1);
	if (Bt(&p->btns,j)) {
	  IcwBox(dc,bx+1,by+1,21,17,RED);
	  GrSmooth(dc,bx+4,by+2,st,WHITE,FALSE);
	} else {
	  IcwBox(dc,bx+1,by+1,21,17,LTGRAY);
	  GrSmooth(dc,bx+4,by+2,st,BLACK,FALSE);
	}
      }
      y+=PDW_ROW;
    }
  }
  if (!n) {
    GrSmooth(dc,10,10,"No game controller found.",BLACK,TRUE);
    GrSmooth(dc,10,34,"Plug in a joystick, a gamepad, or an adapter",BLACK,FALSE);
    GrSmooth(dc,10,50,"for old controllers.",BLACK,FALSE);
    GrSmooth(dc,10,74,"Experimental. Xbox controllers don't work yet.",DKGRAY,FALSE);
  } else if (y+18<task->pix_height)
    GrSmooth(dc,10,y,"Move the stick and press the buttons. Experimental.",DKGRAY,FALSE);
}

U0 PadOpen(I64)
{//Stays until Esc or the X
  I64 a1,a2;
  U8 *old=Fs->draw_it;
  Fs->draw_it=&PadDraw;
  do GetMsg(&a1,&a2,1<<MSG_KEY_DOWN);
  while (a1!=CH_ESC && a1!=CH_SHIFT_ESC);
  Fs->draw_it=old;
}

SettingAdd("Controllers","Joysticks and gamepads",&PadPic,&PadOpen,&PadStatus);
