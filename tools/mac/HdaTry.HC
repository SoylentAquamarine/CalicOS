//HdaTry.HC - try another HDA.HC without a new system. Until the next restart only: nothing on the
//disk is changed, and a restart brings the installed driver back.
//Put the new driver at C:/Temp/HdaNew.HC and this file at C:/Temp/HdaTry.HC, then over SSH:
//  Adam("#include \"C:/Temp/HdaTry.HC\";");
//It must be Adam's: the driver's functions and its feeder task stay after the SSH session.
//Then look with HdaLook.HC, and run the sound test.
//Once per start: a second time works, but leaves the old driver's memory (about 20 KB) behind.
#include "C:/Temp/HdaNew.HC"

U0 HdaTry()
{
  CHwDev *hw=sound_dev;
  CHwDriver *old,*d=hw_driver_head.last;	//Added a moment ago by HdaInit in HdaNew.HC
  if (!hw || StrCmp(hw->driver->name,"HDA") || StrCmp(d->name,"HDA") || d==hw->driver) {
    "HdaTry: not done, HDA doesn't run here or the new driver didn't load\n";
    return;
  }
  SoundStop;			//The old driver stops its stream and its task, with its own functions
  old=hw->driver;
  for (hw=hw_dev_head.next;hw!=&hw_dev_head;hw=hw->next)
    if (hw->driver==old) hw->driver=d;
  if (SoundStart)
    "HdaTry: the new driver runs: %s\n",hda_diag;
  else
    "HdaTry: the new driver didn't start: %s\n",hda_diag;
}
HdaTry;
