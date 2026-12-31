//Power.HC - damage.py power: what a power cut leaves. The layer (os_calicos.HC) holds writes back
//in memory; at the stop they are gone, or half of them had just reached the disk (torn). What
//is on the disk then is all that the next start may see. First.HC includes this after VfsShim.

U0 PwCut()
{
  CSqNode *n=sq_os_nodes;
  while (n) {
    if (n->hold_len) {
      if (sh_torn && n->hold_len>1) {
	n->hold_len>>=1;
	n->size=n->hold_pos+n->hold_len;
	if (n->size<n->dsize)
	  n->size=n->dsize;
	SqOsFlush(n);
      }
      n->hold_len=0;
      n->size=n->dsize;
      sq_t_lost++;
    }
    n=n->next;
  }
  sq_os_held=NULL;
}
