//Runs in CalicOS for tools/tests/games_vm.py. Each check is counted; a failed one is named once.
I64 gamet_ok=0,gamet_bad=0;
U8 *gamet_log=StrNew("");;

U0 GameTSay(U8 *what,Bool ok)
{
  U8 *st;
  if (ok) {
    gamet_ok++;
    return;
  }
  gamet_bad++;
  if (!StrMatch(what,gamet_log)) {
    st=MStrPrint("%sBAD %s\n",gamet_log,what);
    Free(gamet_log);
    gamet_log=st;
  }
}

U0 GameTEnd(U8 *name)
{
  U8 *st=MStrPrint("%s%s: %d right, %d wrong\n",gamet_log,name,gamet_ok,gamet_bad);
  Free(gamet_log);
  gamet_log=st;
  gamet_ok=gamet_bad=0;
}

#include "::/Home/MinesTest"
GameTEnd("Minesweeper");;
#include "::/Home/CardsTest"
GameTEnd("Solitaire");;
FileWrite("::/Home/GamesT.TXT",gamet_log,StrLen(gamet_log));;
