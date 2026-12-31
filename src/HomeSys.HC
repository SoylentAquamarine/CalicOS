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
    WinToTop(user1);
  }
  "Boot Time:%7.3fs\n",tS;
  XTalk(user1,"Cd;#include \"Once\";\n");
  Silent;	//no output to scrn
  ACInit("/*");
  Silent(OFF); //no output to scrn
}

StartUpTasks;

"\n%s, based on TempleOS V%5.3f\t%D %T\n\n",Define("DD_OS_NAME_VERSION"),sys_os_version,sys_compile_time,sys_compile_time;
