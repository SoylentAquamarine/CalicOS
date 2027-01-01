//Battery.HC - how full the battery is, and its icon beside the clock (Settings/Tray.HC).
//
//Where the numbers come from depends on the computer. BatRead asks the source and fills in bat_*;
//everything below it only looks at those. Today there is one source: the SMC, the small controller
//in every Intel Mac. Other laptops need ACPI, which will be a second source.
//
//The SMC answers questions with a name of four letters, on two ports. The way to ask is known from
//Linux's applesmc driver. We only ever ask; we never set anything.

#define SMC_DATA	0x300
#define SMC_CMD		0x304	//Writing: a command. Reading: the status
#define SMC_READ	0x10
#define SMCS_DATA	1	//A byte is there to be read
#define SMCS_FULL	2	//It can't take a byte now
#define SMCS_BUSY	4	//In the middle of a command

#define BAT_NONE	0
#define BAT_SMC		1

I64 bat_src=BAT_NONE;
I64 bat_pct=-1,bat_min=-1;	//Percent; minutes left, -1 unknown
Bool bat_mains=FALSE;		//The charger is in

Bool SmcWait(I64 mask,I64 want)
{//Until those bits of the status are as wanted, for a fifth of a second at most
  F64 end=tS+0.2;
  do {
    if (InU8(SMC_CMD)&mask==want) return TRUE;
    Busy(20);
  } while (tS<end);
  return FALSE;
}

Bool SmcPut(I64 port,I64 b)
{
  if (!SmcWait(SMCS_FULL,0)) return FALSE;
  if (port==SMC_DATA && !SmcWait(SMCS_BUSY,SMCS_BUSY)) return FALSE;
  OutU8(port,b);
  return TRUE;
}

Bool SmcAsk(U8 *key,U8 *buf,I64 len)
{//The value of key, len bytes. FALSE: it has none, or didn't answer
  I64 i;
  if (!SmcPut(SMC_CMD,SMC_READ)) return FALSE;
  for (i=0;i<4;i++)
    if (!SmcPut(SMC_DATA,key[i])) return FALSE;
  if (!SmcPut(SMC_DATA,len)) return FALSE;
  for (i=0;i<len;i++) {
    if (!SmcWait(SMCS_DATA|SMCS_BUSY,SMCS_DATA|SMCS_BUSY)) return FALSE;
    buf[i]=InU8(SMC_DATA);
  }
  for (i=0;i<16;i++) {			//Some send more than was asked for
    Busy(20);
    if (!(InU8(SMC_CMD)&SMCS_DATA)) break;
    InU8(SMC_DATA);
  }
  return SmcWait(SMCS_BUSY,0);
}

I64 SmcNum(U8 *key,I64 len)
{//A number of one or two bytes, the high one first. -1: none
  U8 b[4];
  if (!SmcAsk(key,b,len)) return -1;
  if (len==1) return b[0];
  return b[0]<<8+b[1];
}

I64 BatPct(I64 left,I64 full)
{//-1 if that can't be
  if (left<0 || full<1 || left>full+full/10) return -1;
  return MinI64(100,(left*100+full/2)/full);
}

Bool BatSmcRead()
{/*BNum batteries, BATP runs on battery, B0FC full (mAh), B0RM what remains, B0AC current (mA,
negative while it empties), BRSC percent. Some models send B0RM with the low byte first: BRSC
says which way is right, and without it the way that is possible at all.*/
  I64 full,left,turned,now,pct,pct2,say;
  if (SmcNum("BNum",1)<1) return FALSE;
  full=SmcNum("B0FC",2);
  left=SmcNum("B0RM",2);
  if (full<1 || left<0) return FALSE;
  turned=(left&255)<<8+left>>8;
  pct=BatPct(left,full);
  pct2=BatPct(turned,full);
  say=SmcNum("BRSC",2);
  if (say>100) say>>=8;
  if (pct<0 || pct2>=0 && 0<=say<=100 && AbsI64(pct2-say)<AbsI64(pct-say)) {
    pct=pct2;
    left=turned;
  }
  if (pct<0) return FALSE;
  bat_mains=SmcNum("BATP",1)==0;
  now=SmcNum("B0AC",2);
  if (now>=0x8000) now=0x10000-now;	//Its size only: BATP says which way
  if (!bat_mains && now>50) bat_min=left*60/now;
  else bat_min=-1;
  bat_pct=pct;
  return TRUE;
}

Bool BatRead()
{
  if (bat_src==BAT_SMC) return BatSmcRead;
  return FALSE;
}

U0 BatWatch(I64)
{//The "Battery" task. Three failures in a row: no icon, rather than an old number
  I64 bad=0;
  while (TRUE) {
    if (BatRead) bad=0;
    else if (++bad>=3) bat_pct=-1;
    Sleep(10000);
  }
}

Bool BatTrayThere()
{
  return bat_pct>=0;
}

U0 BatTrayPic(CDC *dc,I64 x,I64 y)
{//Lying down, 18 by 16. Red when nearly empty, a plug's flash while the charger is in
  I64 i,c=TH_BUTTON_TEXT,fill=TH_BUTTON_TEXT;
  if (bat_pct<=10 && !bat_mains) fill=RED;
  ThRect(dc,x,y+3,16,10,c);
  ThRect(dc,x+1,y+4,14,8,TH_WINDOW);
  ThRect(dc,x+16,y+6,2,4,c);
  if (bat_pct>0)
    ThRect(dc,x+2,y+5,MaxI64(1,(bat_pct*12+50)/100),6,fill);
  if (bat_mains)
    for (i=0;i<5;i++) {
      ThRect(dc,x+9-i,y+1+i,3,1,YELLOW);
      ThRect(dc,x+10-i,y+7+i,3,1,YELLOW);
    }
  if (bat_mains) ThRect(dc,x+5,y+6,7,1,YELLOW);
}

U0 BatTrayTip(U8 *st)
{
  if (bat_mains) StrPrint(st,"Battery: %d%%, plugged in",bat_pct);
  else if (0<=bat_min<100*60)
    StrPrint(st,"Battery: %d%%, %d h %d min left",bat_pct,bat_min/60,bat_min%60);
  else StrPrint(st,"Battery: %d%%",bat_pct);
}

U0 BatIcon()
{
  CTrayIcon *t=TrayAdd("Battery");
  if (!t) return;
  t->pic=&BatTrayPic;
  t->tip=&BatTrayTip;
  t->there=&BatTrayThere;
  Spawn(&BatWatch,NULL,"Battery");
}

U0 BatInit()
{//Only a Mac is asked: it has Apple's keyboard and trackpad inside, and something answers there
  if (UsbMaker(0x05AC) && InU8(SMC_CMD)!=0xFF) bat_src=BAT_SMC;
  if (!bat_src || !BatRead) return;
  LogPut(LP_BATTERY,LL_DETAIL,"%d%%",bat_pct);
  BatIcon;
}
BatInit;
