//Place this file in /Home and change
//anything you want.

U0 UserStartUp()
{//Run each time a user a spawned
  DocTermNew;
  Type("::/System/Help/Start.DD");
  LBts(&Fs->display_flags,DISPLAYf_SHOW);
  WinToTop;
  WinZBufUpdate;
  Dir;
}

U0 SrvStartUp()
{//Run each time a srv task is spawned.
  DocTermNew;
  LBts(&Fs->display_flags,DISPLAYf_SHOW);
  WinToTop;
  WinZBufUpdate;
}

U0 BootLogoDraw(CTask *task,CDC *dc)
{//CalicOS start-up screen. Once.HC removes it if the desktop can't start.
  I64 w=task->pix_width,h=task->pix_height,x=w/2-90,y=h/2-32,i;
  dc->color=CYAN;
  GrRect(dc,0,0,w,h);
  dc->color=DKGRAY;
  GrRect(dc,x+4,y+4,180,64);
  dc->color=LTGRAY;
  GrRect(dc,x,y,180,64);
  dc->color=BLUE;
  GrRect(dc,x+2,y+2,176,14);
  dc->color=WHITE;
  GrPrint(dc,x+8,y+5,"CalicOS");
  dc->color=BLACK;
  GrPrint(dc,x+8,y+28,"Starting");
  for (i=0;i<ToI64(tS*3)%8;i++)
    GrPrint(dc,x+72+i*8,y+28,".");
  GrPrint(dc,x+8,y+46,"SHIFT: show messages");
}

U0 StartUpTasks()
{
  CTask *user1,*user2;
  user1=User;
  if (sys_boot_blk==2 || sys_boot_blk==3) {
    user2=User;
    WinToTop(user1);
    WinTileVert;
  } else {
    WinBorder(OFF,user1);
    WinHorz(0,TEXT_COLS-1,user1);
    WinVert(0,TEXT_ROWS-1,user1);
    user1->draw_it=&BootLogoDraw;
    WinToTop(user1);
  }
  "Boot Time:%7.3fs\n",tS;
  XTalk(user1,"Cd;#include \"Once\";\n");
  Silent;	//no output to scrn
  ACInit("/*");
  Silent(OFF); //no output to scrn
}

StartUpTasks;

"\nCalicOS V0.1.0, based on TempleOS V%5.3f\t%D %T\n\n",sys_os_version,sys_compile_time,sys_compile_time;
