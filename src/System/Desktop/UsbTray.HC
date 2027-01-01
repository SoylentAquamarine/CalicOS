//UsbTray.HC - the USB stick beside the clock, and taking it out safely. Loaded by Classic.HC.
//
//The icon is there while a stick is, but not for the one CalicOS runs from. Click it, then Eject:
//what still waits is written, the drives go, and it says when the stick can come out.

#define UST_W		260
#define UST_H		84

#define UST_NONE	0
#define UST_ASKED	1	//The desktop's task is at it
#define UST_OUT		2	//It can come out
#define UST_BUSY	3	//Refused: a file is in use, or the stick didn't answer

I64 ust_state=UST_NONE,ust_let=0;	//ust_let: the stick the state is about

Bool UsbEjected(I64 l)
{
  CDrv *dv;
  if (!l) return FALSE;
  dv=blkdev.let_to_drv[l-'A'];
  if (dv->dv_signature==DRV_SIGNATURE_VAL && dv->bd->flags&BDF_EJECTED)
    return TRUE;	//The flag itself doesn't fit in a Bool
  return FALSE;
}

Bool UstUnsure(I64 l)
{//A stick that never confirmed that it has put down what was written: Kernel/BlkDev/DskUsb.HC, UsbFlush
  CDrv *dv;
  if (!l) return FALSE;
  dv=blkdev.let_to_drv[l-'A'];
  if (dv->dv_signature==DRV_SIGNATURE_VAL && dv->bd->flags&BDF_FLUSH_UNSURE)
    return TRUE;
  return FALSE;
}

Bool UsbTrayThere()
{
  I64 i,l=UsbLet;
  CDrv *dv,*d;
  if (!l) {				//Taken out: the next one starts anew
    ust_state=UST_NONE;
    return FALSE;
  }
  dv=blkdev.let_to_drv[l-'A'];
  if (dv->dv_signature!=DRV_SIGNATURE_VAL) return FALSE;
  for (i=0;i<DRVS_NUM;i++) {
    d=&blkdev.drvs[i];
    if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==dv->bd && Drv2Let(d)==blkdev.boot_drv_let)
      return FALSE;
  }
  return TRUE;
}

U0 UsbTrayPic(CDC *dc,I64 x,I64 y)
{//A stick, upright, 18 by 16. Gray once it can come out
  I64 c=TH_BUTTON_TEXT;
  if (UsbEjected(UsbLet)) c=TH_GRAY_TEXT;
  ThRect(dc,x+6,y,7,5,c);
  ThRect(dc,x+7,y+1,5,4,TH_WINDOW);
  ThRect(dc,x+8,y+2,1,2,c);
  ThRect(dc,x+10,y+2,1,2,c);
  ThRect(dc,x+4,y+5,11,10,c);
  ThRect(dc,x+5,y+6,9,8,TH_WINDOW);
  ThRect(dc,x+9,y+8,1,4,c);
  ThRect(dc,x+8,y+9,3,1,c);
}

U0 UsbTrayLets(U8 *st)
{//"L:" or "L: M:"
  I64 i,l=UsbLet;
  CDrv *dv,*d;
  U8 one[8];
  *st=0;
  if (!l) return;
  dv=blkdev.let_to_drv[l-'A'];
  for (i=0;i<DRVS_NUM;i++) {
    d=blkdev.let_to_drv[i];
    if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==dv->bd && StrLen(st)<24) {
      StrPrint(one," %C:",'A'+i);
      CatPrint(st,one);
    }
  }
}

U0 UsbTrayTip(U8 *st)
{
  U8 l[32];
  UsbTrayLets(l);
  if (UsbEjected(UsbLet)) {
    if (UstUnsure(UsbLet)) StrCpy(st,"The USB stick can come out in half a minute");
    else StrCpy(st,"You can take the USB stick out");
  } else
    StrPrint(st,"USB stick%s",l);
}

U0 UsbTrayPanel(CDC *dc,I64 x,I64 y)
{
  U8 st[64],l[32],*say="";
  I64 c=TH_BUTTON_TEXT;
  Bool out=UsbEjected(UsbLet);
  UsbTrayLets(l);
  StrPrint(st,"USB stick%s",l);
  if (out) StrCpy(st,"USB stick");
  WFPrint(dc,x+10,y+8,st,UST_W-20);
  if (out) {
    if (UstUnsure(UsbLet)) say="It can come out in half a minute";
    else say="You can take it out now";
  }
  else if (ust_state==UST_ASKED) say="Writing what is left...";
  else if (ust_state==UST_BUSY) say=disk_why;
  WFPrint(dc,x+10,y+UST_H-22,say,UST_W-20);
  if (out || ust_state==UST_ASKED) c=TH_GRAY_TEXT;
  ThRect(dc,x+10,y+30,70,24,TH_BUTTON);
  WFBevel(dc,x+10,y+30,70,24);
  WFPrint(dc,x+10+(70-GrSmoothLen("Eject",FALSE))/2,y+34,"Eject",70,c);
}

U0 UsbTrayMs(I64 x,I64 y,Bool first)
{
  if (first && 10<=x<80 && 30<=y<54 && ust_state!=UST_ASKED && !UsbEjected(UsbLet)) {
    ust_let=UsbLet;
    ust_state=UST_ASKED;
  }
}

U0 UsbTraySave()
{//In the desktop's task, after the click
  Bool ok=FALSE;
  I64 i;
  if (ust_state!=UST_ASKED) return;
  try {
    for (i=0;i<10 && !ok;i++) {//Someone may be reading it just now: that is over in a moment
      if (i) Sleep(200);
      if (ust_let && ust_let==UsbLet) ok=DiskOffline(ust_let,TRUE);
      if (!ok && StrNCmp(disk_why,"In use by",9)) break;
    }
  } catch
    Fs->catch_except=TRUE;
  if (ok) {
    ust_state=UST_OUT;
    SysLog("USB stick %C: ejected\n",ust_let);
  } else {
    ust_state=UST_BUSY;
    SysLog("USB stick %C: not ejected: %s\n",ust_let,disk_why);
  }
}

U0 UsbTrayInit()
{
  CTrayIcon *t=TrayAdd("USB stick");
  if (!t) return;
  t->pic=&UsbTrayPic;
  t->tip=&UsbTrayTip;
  t->save=&UsbTraySave;
  t->pw=UST_W;
  t->ph=UST_H;
  t->panel_draw=&UsbTrayPanel;
  t->panel_ms=&UsbTrayMs;
  t->there=&UsbTrayThere;
}
UsbTrayInit;
