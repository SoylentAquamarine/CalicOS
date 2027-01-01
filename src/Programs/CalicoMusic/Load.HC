#help_index "Snd/Music/Apps"

Cd(__DIR__);;
#ifjit	//For programs that use it. It runs in ring 3, in this window
public U0 CalicoMusic(U8 *dirname=NULL)
{//dirname: begin with the songs there
  R3App("::/Programs/CalicoMusic/Run.HC",,,dirname);
}
public U0 JukeBox(U8 *dirname="::/Programs/CalicoMusic/Examples")
{//Play the songs in a folder
  R3App("::/Programs/CalicoMusic/Run.HC",,,dirname);
}
#else
#include "Music"
CCtrl *psm_sliders;
#include "MusicCtrls"
#include "MusicDraw"
extern U8 *JukeBox(Bool load=FALSE);
extern U0 PlaceSet(I64 num);
extern U8 *PlaceRead(U8 *name,I64 *_size);
#include "MusicFile"
#include "JukeBox"
#include "MusicMain"
#endif

#help_index ""
