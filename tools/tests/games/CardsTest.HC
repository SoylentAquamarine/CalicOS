//Runs in CalicOS for tools/tests/games_vm.py: Solitaire's rules, without its window.
#include "::/Games/Solitaire/Cards"

U0 CardsWhole(CSol *s)
{//Each card exactly once, face-up cards in rows in order, the piles put away in order
  I64 i,j,n=0,seen=0,c,d;
  CSolPile *p;
  for (i=0;i<SO_PILES;i++) {
    p=&s->t.p[i];
    for (j=0;j<p->n;j++) {
      c=p->card[j];
      n++;
      seen|=1<<(c&63);
      if (i==SO_STOCK)
	GameTSay("the stock is face down",!(c&SO_UP));
      else if (i<SO_ROW)
	GameTSay("open piles are face up",c&SO_UP);
      if (SO_HOME<=i<SO_ROW)
	GameTSay("put away in order",SolRank(c)==j && SolSuit(c)==SolSuit(p->card[0]));
      if (i>=SO_ROW && j && p->card[j-1]&SO_UP) {
	d=p->card[j-1];
	GameTSay("rows go down, red on black",c&SO_UP && SolRank(d)==SolRank(c)+1 &&
	      (SolSuit(c)^SolSuit(d))&1);
      }
    }
    if (i>=SO_ROW && p->n)
      GameTSay("a row ends face up",p->card[p->n-1]&SO_UP);
  }
  GameTSay("52 different cards",n==52 && seen==0xFFFFFFFFFFFFF);
}

U0 CardsTest()
{
  CSol *s=CAlloc(sizeof(CSol));
  CSolTable *first=MAlloc(sizeof(CSolTable));
  I64 game,i,j,k,to,wins=0,quiet,had;
  s->undo=CAlloc(SO_UNDO*sizeof(CSolTable));
  for (game=0;game<400;game++) {
    SolDeal(s,game&1);
    CardsWhole(s);
    GameTSay("24 cards left to turn over",s->t.p[SO_STOCK].n==24);
    MemCpy(first,&s->t,sizeof(CSolTable));
    quiet=0;
    while (quiet<60 && !s->won) {	//Play: home first, then rows that turn a card over, then the stock
      had=s->moves;
      SolAllAway(s);
      for (i=SO_WASTE;i<SO_PILES && !s->won;i++)
	if (i==SO_WASTE || i>=SO_ROW) {
	  k=s->t.p[i].n-1;
	  if (i>=SO_ROW)
	    for (k=0;k<s->t.p[i].n && !(s->t.p[i].card[k]&SO_UP);k++);
	  for (to=SO_ROW;to<SO_PILES;to++)
	    if ((i==SO_WASTE || k) && SolPut(s,i,k,to))
	      break;
	}
      if (s->moves==had) {
	quiet++;
	SolNext(s);
      } else
	quiet=0;
      CardsWhole(s);
    }
    if (s->won) {
      wins++;
      GameTSay("nothing moves after the end",!SolCanTake(s,SO_HOME,12));
    } else if (s->undo_n<SO_UNDO) {
      while (s->undo_n)
	SolUndo(s);
      GameTSay("undo goes back to the first deal",!MemCmp(first,&s->t,sizeof(CSolTable)));
    }
  }
  GameTSay("some games are won",wins>10);
  GameTSay("and not all",wins<390);
  Free(first);
  Free(s->undo);
  Free(s);
}
CardsTest;
