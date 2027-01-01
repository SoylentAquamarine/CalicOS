//Power.HC - Control Panel > Power: what the power button does, how long the shutdown box waits,
//and when the screen goes dark. Adam/ShutDown.HC reads the three numbers each time it needs them
//(::/etc/Settings.TXT: power_button, shut_secs, blank_minutes). See docs/SHUTDOWN.md.
//Sleep, hibernate and closing a lid are not here: CalicOS can't suspend yet.

U0 SetPowerPic(CDC *dc,I64 x,I64 y,I64)
{//The sign on a power button: a ring, open at the top, with a bar in it
  IcwBox(dc,x+18,y+8,28,28,BLACK);
  IcwBox(dc,x+22,y+12,20,20,WHITE);
  IcwBox(dc,x+27,y+4,10,12,WHITE);
  IcwBox(dc,x+30,y+2,4,18,RED);
}

U0 SetPowerStatus(U8 *st,I64)
{
  StrPrint(st,"%z, %d s",SetNum("power_button",0,0,3),"Button shuts down\0Button restarts\0Button asks\0Button off\0",
	SetNum("shut_secs",5,0,30));
}

U0 SetPowerOpen(I64)
{
  CDoc *doc;
  I64 choice,btn,secs,blank;
  U8 dark[32],*can;
  do {
    btn=SetNum("power_button",0,0,3);
    secs=SetNum("shut_secs",5,0,30);
    blank=SetNum("blank_minutes",0,0,120);
    if (blank) StrPrint(dark,"%d minutes",blank);
    else StrCpy(dark,"never");
    PowerLook;
    if (pw_btn_on) can="its power button is watched";
    else can="its power button can't be read here";
    doc=SetMenu("Power","When the power button is pressed   %z\n"
	  "The shutdown box waits             %d seconds\n"
	  "Dark screen when nothing is touched  %s\n\n"
	  "A short press of the power button is meant. Holding it for four seconds always\n"
	  "switches the computer off at once, and nothing is saved then.\n"
	  "This computer: %s.\n",
	  btn,"shut down\0restart\0ask\0do nothing\0",secs,dark,can);
    DocPrint(doc,"$$MU,\"Power button: shut down\",LE=1$$\n$$MU,\"Power button: restart\",LE=2$$\n"
	  "$$MU,\"Power button: ask what to do\",LE=3$$\n$$MU,\"Power button: do nothing\",LE=4$$\n"
	  "$$MU,\"Wait longer before shutting down\",LE=5$$\n$$MU,\"Wait shorter\",LE=6$$\n"
	  "$$MU,\"Dark screen later\",LE=7$$\n$$MU,\"Dark screen sooner\",LE=8$$\n"
	  "$$MU,\"Never a dark screen\",LE=9$$\n$$MU,\"Normal settings\",LE=10$$\n");
    choice=SetMenuRun(doc);
    switch (choice) {
      case 1: SetNumPut("power_button",0); break;
      case 2: SetNumPut("power_button",1); break;
      case 3: SetNumPut("power_button",2); break;
      case 4: SetNumPut("power_button",3); break;
      case 5: SetNumPut("shut_secs",MinI64(30,secs+1)); break;
      case 6: SetNumPut("shut_secs",MaxI64(0,secs-1)); break;
      case 7:
	if (!blank) SetNumPut("blank_minutes",1);
	else if (blank<10) SetNumPut("blank_minutes",blank+1);
	else SetNumPut("blank_minutes",MinI64(120,blank+5));
	break;
      case 8:
	if (blank>10) SetNumPut("blank_minutes",blank-5);
	else if (blank>1) SetNumPut("blank_minutes",blank-1);
	break;
      case 9: SetNumPut("blank_minutes",0); break;
      case 10:
	SetNumPut("power_button",0);
	SetNumPut("shut_secs",5);
	SetNumPut("blank_minutes",0);
	break;
    }
  } while (choice);
}

SettingAdd("Power","Power button, shutdown wait, dark screen",&SetPowerPic,&SetPowerOpen,&SetPowerStatus);
