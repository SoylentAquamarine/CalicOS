#!/bin/bash
# Copy one file to CalicOS over SSH (it has no scp/sftp):
#   tools/calicos-put.sh LOCAL_FILE C:/Home/Name.HC [host]      (host: templeos, or templeos-qemu)
# Sends hex in 2000-byte pieces to DST minus extension + ".new", checks SHA-256 on the CalicOS
# side (ssh/Crypto.HC must be loaded, as it is when SSH runs), then keeps the old file as
# ".old" and moves the new one in place. Nothing is replaced unless the hashes match.
# Run from Git Bash. Traps found on the way: ssh in a read loop eats the loop's input (-n);
# Calico C rejects longer literals; ssh started from Windows Python turns " into \".
set -euo pipefail
src=$1 dst=$2 host=${3:-templeos}
base=${dst%.*}; new=$base.new; old=$base.old
# ssh exits 255 when the connection fails (the MacBook sometimes resets one): the command did
# not run, so try again. Any other failure stops the copy.
t() { local i r; for i in 1 2 3 4 5 6; do r=0; ssh -n -o BatchMode=yes -o ConnectTimeout=15 "$host" "$1" || r=$?; [ $r -ne 255 ] && return $r; echo "retry $i: connection failed" >&2; sleep $((i*3)); done; return 255; }
t 'U0 CalicOSPut(U8 *h,I64 first)
{
  I64 n=StrLen(h)/2,i,old=0,a,b;
  U8 *p=NULL,*o;
  if (!first)
    p=FileRead("'"$new"'",&old);
  o=MAlloc(old+n+1);
  if (p)
    MemCpy(o,p,old);
  for (i=0;i<n;i++) {
    a=h[2*i];
    b=h[2*i+1];
    if (a>=0x61) a-=0x61-10; else a-=0x30;
    if (b>=0x61) b-=0x61-10; else b-=0x30;
    o[old+i]=(a<<4)|b;
  }
  FileWrite("'"$new"'",o,old+n);
  Free(p);
  Free(o);
}
U0 CalicOSSha(U8 *name)
{
  I64 n,i;
  U8 *f=FileRead(name,&n),h[32];
  Sha256(f,n,h);
  for (i=0;i<32;i++)
    "%02x",h[i];
  "\n";
  Free(f);
}' >/dev/null
first=1
size=$(stat -c %s "$src")
for ((k=0; k<size; k+=2000)); do
  hex=$(od -An -v -tx1 -j $k -N 2000 "$src" | tr -d ' \n')  # not tail|head: with pipefail, tail's SIGPIPE ended the script on large files
  t "CalicOSPut(\"$hex\",$first);" >/dev/null
  first=0
done
want=$(sha256sum "$src" | cut -c1-64)
got=$(t "CalicOSSha(\"$new\");" | tail -1 | tr -d '\r ')
[ "$got" = "$want" ] || { echo "HASH MISMATCH ($got, want $want): $new left, $dst unchanged"; exit 1; }
t "if (FileFind(\"$dst\")) Copy(\"$dst\",\"$old\");Move(\"$new\",\"$dst\");" >/dev/null
echo "$dst: $size bytes, sha256 $want"
