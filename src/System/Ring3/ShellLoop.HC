//ShellLoop.HC - the program behind a command line in ring 3: it runs one line after another. The
//system compiles each and puts it behind this one. See docs/ring3/COMMAND-LINE.md
#include "ShellLib"
U0 R3ShellLoop()
{//The system also starts here again after a line that crashed
  I64 (*line)(),type;
  F64 t0;
  Bool okay;
  Fs->next_except=Fs->last_except=&Fs->next_except;
  r3_in_picture=FALSE;	//It may have been in the middle of one, and its draw_it may be what crashed
  while (Fs->next_settings) SettingsPop;
  Fs->draw_it=NULL;
  while (line=R3Sys(R3S_LINE)) {
    type=R3Sys(R3S_LINE,1);
    okay=TRUE;
    t0=tS;
    try
      Fs->answer=(*line)();
    catch {
      Fs->catch_except=TRUE;
      okay=FALSE;
      "$$RED$$Stopped: '%c'$$FG$$\n",Fs->except_ch;
    }
    if (okay) {//As CmdLinePmt does it
      Fs->answer_time=tS-t0;
      if (type&~1!=RT_I0) {
	if (type==RT_F64)
	  "%8.6fs ansf=%15.7g\n",Fs->answer_time,Fs->answer;
	else
	  "%8.6fs ans=0x%08X=%d\n",Fs->answer_time,Fs->answer,Fs->answer;
      } else {
	"%8.6fs\n",Fs->answer_time;
	Fs->answer=0;
      }
    }
  }
  R3Exit;
}
R3ShellLoop;
;
