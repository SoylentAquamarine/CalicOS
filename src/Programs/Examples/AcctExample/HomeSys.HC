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
  "$TX,"82,150",D="DD_CALICOS_LOC"$LOC:";
  CPURep;
}

U0 SrvStartUp()
{//Run each time a srv task is spawned.
  DocTermNew;
  LBts(&Fs->display_flags,DISPLAYf_SHOW);
  WinToTop;
  WinZBufUpdate;
}

CTask *user1,*user2;

U0 StartUpTasks()
{
  user1=User;
  user2=User;
  WinToTop(user1);
  WinTileVert;
  "Boot     Time:%7.3fs\n",tS;
  XTalk(user1,"Cd;#include \"Once\";\n");
  Silent;
  ACInit("/*;!*/Bible.TXT*;!*.TXT"); //No Bible, no uncompressed DD.
  Silent(OFF);
  "AutoComplete Time:%7.3fs\n",tS;
}

if (DrvIsWritable(':')) {
  DelTree("::/Temp/ScrnShots");
  DirMk("::/Temp/ScrnShots");
}

StartUpTasks;

"\n%s, based on TempleOS V%5.3f\t%D %T\n\n",Define("DD_OS_NAME_VERSION"),sys_os_version,sys_compile_time,sys_compile_time;
