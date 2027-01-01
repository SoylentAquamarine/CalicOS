//Says it in a window when a disk can't be written any more: it refused to put down what was written
//(Kernel/BlkDev/DskDrv.HC, DrvFlush). Files on it can still be read. Also, once, when a USB stick never confirms
//that it has put down what was written (Kernel/BlkDev/DskUsb.HC, UsbFlush).
U0 DiskWatchTask(I64)
{
  I64 i;
  CDrv *dv;
  CBlkDev *bd,*told[DRVS_NUM],*unsure[DRVS_NUM];
  U8 *st;
  MemSet(told,0,sizeof(told));
  MemSet(unsure,0,sizeof(unsure));
  if (sys_boot_blk!=2 && sys_boot_blk!=3)	//Else there is no desktop
    for (i=0;i<120 && !desktop_drawn;i++)	//It would cover the window. A minute at most: it may never come
      Sleep(500);
  Sleep(1000);
  while (TRUE) {
    for (i=0;i<DRVS_NUM;i++) {
      dv=&blkdev.drvs[i];
      if (dv->dv_signature==DRV_SIGNATURE_VAL && (bd=dv->bd) && bd->flags&BDF_FLUSH_FAILED) {
	if (told[bd-blkdev.blkdevs]!=bd) {
	  told[bd-blkdev.blkdevs]=bd;
	  st=MStrPrint("Drive %C can't be written any more.\n\n"
		"The disk reported an error while something was\nsaved. To keep your files safe, CalicOS writes\n"
		"nothing more to this disk. You can still read it.\n\n"
		"Save open work to another drive. Then restart.\nIf this comes again, the disk may be failing.\n",bd->first_drv_let);
	  PopUpOk(st);
	  Free(st);
	}
      } else if (dv->dv_signature==DRV_SIGNATURE_VAL && (bd=dv->bd) && bd->flags&BDF_FLUSH_UNSURE && unsure[bd-blkdev.blkdevs]!=bd) {
	unsure[bd-blkdev.blkdevs]=bd;
	st=MStrPrint("Drive %C doesn't confirm that it has stored\nwhat was saved. You can go on using it.\n\n"
	      "Before you pull it out, shut the computer down\nand wait half a minute.\n",bd->first_drv_let);
	PopUpOk(st);
	Free(st);
      }
    }
    for (i=0;i<DRVS_NUM;i++)
      if (told[i] && !(told[i]->flags&BDF_FLUSH_FAILED)) told[i]=NULL;	//Another stick by now
    for (i=0;i<DRVS_NUM;i++)
      if (unsure[i] && !(unsure[i]->flags&BDF_FLUSH_UNSURE)) unsure[i]=NULL;
    Sleep(2000);
  }
}
Spawn(&DiskWatchTask,NULL,"DiskWatch");
