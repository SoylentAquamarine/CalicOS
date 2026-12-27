//Wdt.HC - the AMD chipset watchdog (FCH, "efch_mmio" as in Linux's sp5100_tco), for tests that
//may hang the machine: arm it, run the test, stop it. If the test hangs, the watchdog resets
//the machine and it boots the installed kernel again by itself.
//  ExeFile("C:/Home/Wdt.HC");  WdtArm(120);  ...test...  WdtStop;   WdtRep; shows the state.
//Checked on the HP 26 Dec 2026: counts in seconds, resets on expiry, and boots back unattended.
//Control register bits: 0 run, 1 fired (cleared by writing 1), 2 power off instead of reset,
//3 disabled by firmware, 7 trigger (reload the count). Count register: seconds left.

#define WDT_PHYS	0xFEB00000	//Decoded while PM register 0 bit 7 is set (it is on the HP)

U32 *wdt_reg=MmioMap(WDT_PHYS,8);

public U0 WdtRep()
{
  "Watchdog control %08X (run %d, fired %d, power-off %d, disabled %d), %d s left\n",
	wdt_reg[0],wdt_reg[0]&1,wdt_reg[0]>>1&1,wdt_reg[0]>>2&1,wdt_reg[0]>>3&1,wdt_reg[1];
}

public Bool WdtArm(I64 sec)
{//Reset the machine in sec seconds unless WdtStop comes first. FALSE if it can't.
  U32 v=wdt_reg[0];
  if (v&8)
    return FALSE;			//Disabled by the firmware
  wdt_reg[0]=v;				//A fired bit still set is written back as 1: that clears it
  v=wdt_reg[0]&~6;			//Not fired, and reset rather than power off
  wdt_reg[0]=v&~1;			//Stopped while the count changes
  wdt_reg[1]=sec;
  wdt_reg[0]=v|1;			//Run
  wdt_reg[0]=v|1|0x80;			//Load the count: must be a separate write
  return (wdt_reg[0]&3)==1;
}

public U0 WdtStop()
{
  wdt_reg[0]=wdt_reg[0]&~3;		//Stop; leave fired as it is
}
