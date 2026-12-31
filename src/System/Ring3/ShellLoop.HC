//ShellLoop.HC - the program behind a command line in ring 3: it runs one line after another. The
//system compiles each and puts it behind this one. See docs/ring3/COMMAND-LINE.md
U0 R3ShellLoop()
{
  U0 (*line)();
  while (line=R3Sys(R3S_LINE)) {
    try
      (*line)();
    catch {
      Fs->catch_except=TRUE;
      Fs->draw_it=NULL;
      "$$RED$$Stopped: '%c'$$FG$$\n",Fs->except_ch;
    }
  }
}
R3ShellLoop;
;
