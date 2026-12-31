#help_index "Network"
//NetWin.HC - what a double-click on the network card in the Hardware window does.
//See src/System/Drivers/HwWin.HC for how a device gets a picture and settings.

U0 NetCardStatus(CHwDev *hw,U8 *st)
{//The line under the picture, at most 14 characters
  if (!net.up || net.hw!=hw)
    StrCpy(st,"off");
  else if (net.ip)
    NetIPSt(st,net.ip);
  else
    StrCpy(st,"no address");
}

U0 NetCardSetup(CHwDev *hw)
{//The card's own menu. ESC in a menu CHOOSES the marked line. So "Close" comes first
//and is marked at the start: ESC then does what people expect.
  I64 choice;
  Bool on;
  U8 st[16];
  CDoc *doc;
  do {
    on=net.up && net.hw==hw;
    doc=DocNew;
    DocPrint(doc,"$$PURPLE$$Network card$$FG$$\n\nCard     %s\n         %s\n",hw->driver->name,
	  hw->note);
    if (on) {
      DocPrint(doc,"State    $$GREEN$$on$$FG$$\n");
      if (net.ip) {
	DocPrint(doc,"Address  %s ",NetIPSt(st,net.ip));
	switch (net_cfg_src) {
	  case NSRC_DHCP:    DocPrint(doc,"(automatic)\n"); break;
	  case NSRC_PRIVATE: DocPrint(doc,"(private)\n"); break;
	  default:	     DocPrint(doc,"(fixed)\n");
	}
      } else
	DocPrint(doc,"Address  none\n");
      if (*net_cfg_msg)
	DocPrint(doc,"$$RED$$%s$$FG$$\n",net_cfg_msg);
      DocPrint(doc,"\n$$MU,\"Close\",LE=6$$\n$$MU,\"Turn off\",LE=1$$\n");
    } else
      DocPrint(doc,"State    off\n\n$$MU,\"Close\",LE=6$$\n$$MU,\"Turn on\",LE=2$$\n");
    DocPrint(doc,"$$MU,\"Address settings\",LE=3$$\n");
    if (on)
      DocPrint(doc,"$$MU,\"Get a new address\",LE=4$$\n$$MU,\"Test the connection\",LE=5$$\n");
    choice=SetMenuRun(doc);	//In this window, like the other settings
    switch (choice) {
      case 1:
	NetDown;
	break;
      case 2:
	PopUp("WinTallNew;WinTitle(\"Network\");\"Starting the network...\n\";NetUp;",Fs);
	break;
      case 3:
	NetSetup;
	break;
      case 4:
	PopUp("WinTallNew;WinTitle(\"Network\");\"Asking for an address...\n\";NetRenew;",Fs);
	break;
      case 5:				//The gateway is the nearest machine that should answer
	if (net.gate)
	  PopUpPrint("WinTallNew;WinTitle(\"Network\");NetPing(\"%s\");\"\n\";PressAKey;",NetIPSt(st,net.gate));
	else
	  PopUpOk("There is no gateway to test with.");
	break;
      default:
	choice=6;
    }
  } while (choice!=6);
}

CHwDev *NetFirstCard()
{//The card in use, or else the first one with a driver
  CHwDev *hw=hw_dev_head.next;
  if (net.up)
    return net.hw;
  while (hw!=&hw_dev_head) {
    if (hw->driver && hw->driver->net_start)
      return hw;
    hw=hw->next;
  }
  return NULL;
}

U0 NetSetPic(CDC *dc,I64 x,I64 y,I64)
{//For the Settings folder: three machines on one wire. Green when on.
  I64 i,c=DKGRAY;
  if (net.up && net.ip)
    c=GREEN;
  IcwBox(dc,x+10,y+20,44,3,c);
  IcwBox(dc,x+31,y+14,3,8,c);
  IcwBox(dc,x+10,y+20,3,6,c);
  IcwBox(dc,x+51,y+20,3,6,c);
  for (i=0;i<3;i++) {
    IcwBox(dc,x+i*21,y+((i+1)&1)*25,22,14,BLACK);
    IcwBox(dc,x+2+i*21,y+2+((i+1)&1)*25,18,10,LTCYAN);
  }
}

U0 NetSetStatus(U8 *st,I64)
{
  CHwDev *hw=NetFirstCard;
  if (hw)
    NetCardStatus(hw,st);
  else
    StrCpy(st,"no card");
}

U0 NetSetOpen(I64)
{
  CHwDev *hw=NetFirstCard;
  if (hw)
    NetCardSetup(hw);
  else
    PopUpOk("No network card with a driver.");
}

//================================ Beside the clock (Settings/Tray.HC)

Bool net_tray_cable=TRUE;
F64 net_tray_looked=-1;

Bool NetTrayThere()
{//Only while a card works and the network is on
  return net.up && net.hw;
}

U0 NetTrayLook()
{//Is the cable in? The driver asks the card, so once in two seconds is enough.
  U8 st[512];
  if (tS-net_tray_looked<2 && tS>=net_tray_looked) return;
  net_tray_looked=tS;
  net_tray_cable=TRUE;	//Some drivers can't tell
  if (net.hw->driver->net_status) {
    *st=0;
    (*net.hw->driver->net_status)(net.hw,st);
    if (StrMatch("link down",st) || StrMatch("no link",st) || StrMatch("no cable",st)) net_tray_cable=FALSE;
  }
}

U0 NetTrayPic(CDC *dc,I64 x,I64 y)
{//Two computers on a wire. Gray without an address, crossed out without a cable.
  I64 i,c=TH_BUTTON_TEXT;
  NetTrayLook;
  if (!net_tray_cable || !net.ip) c=TH_GRAY_TEXT;
  for (i=0;i<2;i++) {
    ThRect(dc,x+i*8,y+1+i*5,10,7,c);
    ThRect(dc,x+1+i*8,y+2+i*5,8,5,TH_WINDOW);
    ThRect(dc,x+3+i*8,y+8+i*5,4,1,c);
  }
  ThRect(dc,x+4,y+9,1,5,c);
  ThRect(dc,x+4,y+14,9,1,c);
  if (!net_tray_cable)
    for (i=0;i<7;i++) {
      ThRect(dc,x+11+i,y+i,2,1,RED);
      ThRect(dc,x+17-i,y+i,2,1,RED);
    }
}

U0 NetTrayTip(U8 *st)
{
  U8 ip[32];
  if (!net_tray_cable) StrCpy(st,"Network: no cable");
  else if (!net.ip) StrCpy(st,"Network: no address yet");
  else StrPrint(st,"Network: connected, %s",NetIPSt(ip,net.ip));
}

U0 NetTrayInit()
{
  CTrayIcon *t=TrayAdd("Network");
  if (!t) return;
  t->pic=&NetTrayPic;
  t->tip=&NetTrayTip;
  t->title="Network";
  t->cmd="NetSetOpen(0);";
  t->there=&NetTrayThere;
}

U0 NetWinInit()
{//Hook into every network driver.
  CHwDriver *d=hw_driver_head.next;
  while (d!=&hw_driver_head) {
    if (d->net_start) {
      if (d->status!=&NetCardStatus)
	d->net_status=d->status;
      d->status=&NetCardStatus;
      d->setup=&NetCardSetup;
    }
    d=d->next;
  }
  NetTrayInit;
  SettingAdd("Network","On and off, address, name servers",&NetSetPic,&NetSetOpen,&NetSetStatus);
}
NetWinInit;
