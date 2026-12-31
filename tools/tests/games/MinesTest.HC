//Runs in CalicOS for tools/tests/games_vm.py: Minesweeper's rules, without its window.
#include "::/Games/Minesweeper/Mines"

U0 MinesTest()
{
  CMines *m=CAlloc(sizeof(CMines));
  I64 size,game,i,j,n,all,first,laid,list[8],before;
  for (size=0;size<3;size++) {
    for (game=0;game<300;game++) {
      MinesNew(m,size);
      all=m->w*m->h;
      first=RandU32%all;
      if (!game) first=0;		//The corners too
      if (game==1) first=all-1;
      MinesFlag(m,(first+all/2)%all);
      GameTSay("a flag before the first click",m->flags==1 && m->state==MN_NEW);
      MinesFlag(m,(first+all/2)%all);
      MinesClick(m,first);
      GameTSay("the first click is safe",m->state!=MN_LOST && m->look[first]==MN_OPEN);
      GameTSay("nothing next to it",!m->near[first]);
      laid=0;
      for (i=0;i<all;i++) {
	laid+=m->mine[i];
	n=MinesAround(m,i,list);
	for (j=0;j<n;j++) {
	  if (m->look[i]==MN_OPEN && !m->near[i])
	    GameTSay("empty fields open their neighbors",m->look[list[j]]==MN_OPEN);
	}
	if (m->look[i]==MN_OPEN)
	  GameTSay("only safe fields open",!m->mine[i]);
      }
      GameTSay("the right number of mines",laid==m->mines);
      if (game&1) {			//Lose: a flag protects, then step on it
	for (i=0;!m->mine[i];i++);
	MinesFlag(m,i);
	MinesClick(m,i);
	GameTSay("a flag protects",m->state==MN_PLAY);
	MinesFlag(m,i);
	MinesClick(m,i);
	GameTSay("a mine ends it",m->state==MN_LOST && m->hit==i);
	before=m->opened;
	for (i=0;i<all;i++)
	  MinesClick(m,i);
	GameTSay("nothing opens after the end",m->opened==before);
      } else {				//Win: flag all the mines, then use the numbers
	for (i=0;i<all;i++)
	  if (m->mine[i])
	    MinesFlag(m,i);
	for (i=0;i<all && m->state==MN_PLAY;i++)
	  if (!m->mine[i] && m->look[i]==MN_OPEN && m->near[i]) {
	    before=m->opened;
	    MinesClick(m,i);
	    GameTSay("an open number is safe with right flags",m->state!=MN_LOST);
	    n=MinesAround(m,i,list);
	    for (j=0;j<n;j++)
	      GameTSay("and opens the rest",m->look[list[j]]!=MN_CLOSED);
	  }
	for (i=0;i<all;i++)
	  if (!m->mine[i])
	    MinesOpen(m,i);
	GameTSay("won",m->state==MN_WON && m->opened==all-m->mines && m->flags==m->mines);
      }
    }
  }
  Free(m);
}
MinesTest;
