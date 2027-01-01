// CalicOS's compiler in an ordinary Linux process: no virtual machine, no start of the system. Started by host.py.
//   host KERNEL COMPILER SRC OUT FILE.HC...
// KERNEL and COMPILER are unpacked binaries, loaded at 2 MB and 4 MB. SRC is the src folder, OUT takes what programs write.
// The kernel's own code makes the task and the symbol tables. Memory, files, the keyboard and the screen are the C functions
// below, written over the kernel's. CLI, STI and ports are skipped (the process may not use them), so this tests the
// compiler and plain code, no drivers and nothing that waits for another task. Free() does nothing.
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <signal.h>
#include <ucontext.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <asm/prctl.h>
typedef int64_t I; typedef uint8_t B;
static long sc(long n,long a,long b,long c,long d){long r;register long r10 asm("r10")=d;asm volatile("syscall":"=a"(r):"a"(n),"D"(a),"S"(b),"d"(c),"r"(r10):"rcx","r11","memory");return r;}
static void ws(const char*s){long n=0;while(s[n])n++;sc(SYS_write,1,(long)s,n,0);}
static void hx(uint64_t v){char b[20];int i=18;b[19]=0;do{b[i--]="0123456789ABCDEF"[v&15];v>>=4;}while(v);ws(b+i+1);}
B *K=(B*)0x200000,*C=(B*)0x400000; B*heap=(B*)0x10000000,*hp;
struct sym{char*n;I v;}; struct sym S[4000]; int ns;
I find(char*n){for(int i=0;i<ns;i++)if(!strcmp(S[i].n,n))return S[i].v;fprintf(stderr,"no %s\n",n);exit(3);}
static void whr(uint64_t a){I best=0;char*n="?";for(int i=0;i<ns;i++)if(S[i].v<=(I)a&&S[i].v>best){best=S[i].v;n=S[i].n;}hx(a);ws(" ");ws(n);ws("+");hx(a-best);ws("\n");}
static void bt(uint64_t bp){for(int i=0;i<14&&bp>0x10000&&bp<0x60000000;i++){whr(((uint64_t*)bp)[1]);bp=((uint64_t*)bp)[0];}}
static void hnd(int s,siginfo_t*si,void*u){ucontext_t*c=u;greg_t*g=c->uc_mcontext.gregs;B*p=(B*)g[REG_RIP];
 if(s==SIGSEGV&&(uint64_t)p>0x100000&&(uint64_t)p<0x60000000){
  if(*p==0xFA||*p==0xFB||*p==0xEC||*p==0xEE||*p==0xED||*p==0xEF){if(*p==0xEC||*p==0xED)g[REG_RAX]=0;g[REG_RIP]++;return;}
  if(*p==0xE4||*p==0xE5||*p==0xE6||*p==0xE7){g[REG_RIP]+=2;return;}
  if(*p==0x66&&(p[1]==0xED||p[1]==0xEF)){g[REG_RIP]+=2;return;}}
 ws("SIGNAL ");hx(s);ws(" addr ");hx((uint64_t)si->si_addr);ws(" at ");whr(g[REG_RIP]);bt(g[REG_RBP]);sc(SYS_exit_group,9,0,0,0);}
I c_malloc(I n,I t,I x){B*p=hp+16;*(I*)(p-8)=n;hp=(B*)(((I)p+n+15)&~15);return(I)p;}
I c_free(I p,I b,I c){return 0;}
I c_msize(I p,I b,I c){return p?*(I*)(p-8):0;}
I c_puts(I p,I b,I c){ws((char*)p);return 0;}
I c_putkey(I c,I b,I d){char s[2]={c,0};if(c&255)ws(s);return 0;}
I c_putchars(I c,I b,I d){char s[9]={0};memcpy(s,&c,8);ws(s);return 0;}
I c_abs(I p,I b,I c){char*s=(char*)p;I n=0;while(s[n])n++;char*r=(char*)c_malloc(n+1,0,0);for(I i=0;i<=n;i++)r[i]=s[i];return(I)r;}
I c_zero(I p,I b,I c){return 0;}
I c_root(I p,I b,I c){return c_abs((I)"/",0,0);}
I c_let(I p,I b,I c){return 'C';}
I c_one(I p,I b,I c){return 1;}
uint64_t lastbp;I c_throw(I p,I b,I c){ws("throw ");char s[9]={0};*(I*)s=p;ws(s);ws("\n");bt(lastbp);sc(SYS_exit_group,7,0,0,0);return 0;}
I c_panic(I p,I b,I c){ws("PANIC ");ws(p>0x1000?(char*)p:"");ws("\n");bt(lastbp);sc(SYS_exit_group,8,0,0,0);return 0;}
const char*SRC,*OUT; int verbose;
static void cat(char*d,const char*a,const char*b){while(*a)*d++=*a++;while(*b)*d++=*b++;*d=0;}
static long op(char*f){long fd=sc(SYS_open,(long)f,0,0,0);return fd;}
// C:/Temp is OUT; other names are looked for in SRC, then beside the compiler, then the kernel (relative #include).
static void nm(const char*n,char*p){if(n[0]&&n[1]==':')n+=2;int i=0;while(n[i]){p[i]=n[i];i++;}p[i]=0;if(i>2&&p[i-2]=='.'&&p[i-1]=='Z')p[i-2]=0;}
static int pre(const char*a,const char*b){while(*b)if(*a++!=*b++)return 0;return 1;}
I c_fread(I name,I sz,I at){char p[600],q[600],f[1200];nm((char*)name,p);long fd=-1;const char*b=p;for(char*x=p;*x;x++)if(*x=='/')b=x+1;
 if(pre(p,"/Temp/")){cat(f,OUT,p+5);fd=op(f);}
 if(fd<0){cat(f,SRC,*p=='/'?"":"/");cat(q,f,p);fd=op(q);}
 if(fd<0){cat(f,SRC,"/System/Compiler/");cat(q,f,b);fd=op(q);}
 if(fd<0){cat(f,SRC,"/System/Kernel/");cat(q,f,b);fd=op(q);}
 if(fd<0){ws("host: no file ");ws(p);ws("\n");}
 if(sz)*(I*)sz=0;if(at)*(I*)at=0;if(fd<0)return 0;
 long len=sc(SYS_lseek,fd,0,2,0);sc(SYS_lseek,fd,0,0,0);B*r=(B*)c_malloc(len+8,0,0);sc(SYS_read,fd,(long)r,len,0);sc(SYS_close,fd,0,0,0);if(sz)*(I*)sz=len;return(I)r;}
I c_fwrite(I name,I buf,I size){char p[600],f[1200];nm((char*)name,p);char*b=p;for(char*x=p;*x;x++)if(*x=='/')b=x+1;cat(f,OUT,"/");char g[1200];cat(g,f,b);
 long fd=sc(SYS_open,(long)g,577,0644,0);if(fd<0){ws("host: can't write ");ws(g);ws("\n");return 0;}sc(SYS_write,fd,buf,size,0);sc(SYS_close,fd,0,0,0);return 1;}
#define W(nm,pop) void w_##nm();asm("w_" #nm ": push %rbp; mov %rsp,%rbp; mov %rbp,lastbp(%rip); push %rsi;push %rdi;push %r10;push %r11;push %rbx;push %r12; mov 16(%rbp),%rdi;mov 24(%rbp),%rsi;mov 32(%rbp),%rdx; mov %rsp,%r12; and $-16,%rsp; cld; call c_" #nm "; mov %r12,%rsp; pop %r12;pop %rbx;pop %r11;pop %r10;pop %rdi;pop %rsi;pop %rbp; ret $" #pop);
W(malloc,16)W(free,8)W(msize,8)W(puts,8)W(putkey,16)W(putchars,8)W(abs,16)W(zero,0)W(one,16)W(root,24)W(let,8)W(panic,0)W(throw,16)W(fread,24)W(fwrite,40)
void patch(char*n,void*f){B*p=(B*)find(n);p[0]=0x48;p[1]=0xB8;memcpy(p+2,&f,8);p[10]=0xFF;p[11]=0xE0;}
uint64_t myfs;I lowsp=0x0FFFF000;int infs;
I go(I f,int n,I*a);
asm("go: push %rbx;push %rbp;push %r12;push %r13;push %r14;push %r15; mov %rsp,%r15; mov lowsp(%rip),%rsp; push %r15; mov %rsp,%rbp; mov %rsp,%r14; mov %rdi,%rax; movslq %esi,%rcx; 1: test %rcx,%rcx; jz 2f; dec %rcx; push (%rdx,%rcx,8); jmp 1b; 2: call *%rax; mov $0x0FFFEFF8,%rsp; mov %rbp,%rsp; pop %rsp; pop %r15;pop %r14;pop %r13;pop %r12;pop %rbp;pop %rbx; ret");
I TASK,CPU;
I call(I f,int n,...){I a[8];va_list v;__builtin_va_start(v,n);for(int i=0;i<n;i++)a[i]=__builtin_va_arg(v,I);
 sc(SYS_arch_prctl,ARCH_SET_GS,CPU,0,0);sc(SYS_arch_prctl,ARCH_SET_FS,TASK,0,0);I r=go(f,n,a);sc(SYS_arch_prctl,ARCH_SET_FS,myfs,0,0);return r;}
B*load(char*fn,B*at){FILE*f=fopen(fn,"rb");size_t n=fread(at,1,0x200000,f);fclose(f);B*mb=at+32,*p=at+*(I*)(at+16);
 while(*p){int t=*p++;uint32_t i=*(uint32_t*)p;p+=4;char*s=(char*)p;p+=strlen(s)+1;
  if(t==16||t==17){S[ns].n=s;S[ns++].v=t==17?i:(I)(mb+i);}
  else if(t==20){if(at==K)for(uint32_t j=0;j<i;j++)*(uint32_t*)(mb+((uint32_t*)p)[j])+=(uint32_t)(I)mb;p+=4*i;}
  else if(t==21||t==22)p+=4+4*i;else if(t==23||t==24)p+=8+4*i;}
 return mb;}
int main(int ac,char**av){
 if(ac<6){fprintf(stderr,"host KERNEL COMPILER SRC OUT FILE.HC...\n");return 2;}SRC=av[3];OUT=av[4];
 setvbuf(stdout,0,_IONBF,0);
 if(mmap((void*)0x100000,0x5FF00000,7,MAP_PRIVATE|MAP_ANONYMOUS|MAP_FIXED_NOREPLACE|MAP_NORESERVE,-1,0)==MAP_FAILED){perror("mmap");return 1;}
 hp=heap;B*kb=load(av[1],K);int kn=ns;
 stack_t ss={.ss_sp=malloc(1<<16),.ss_size=1<<16};sigaltstack(&ss,0);
 struct sigaction sa={0};sa.sa_sigaction=hnd;sa.sa_flags=SA_SIGINFO|SA_ONSTACK|SA_NODEFER;for(int s=4;s<12;s++)if(s!=9)sigaction(s,&sa,0);
 sc(SYS_arch_prctl,ARCH_GET_FS,(long)&myfs,0,0);
 patch("_MALLOC",w_malloc);patch("_FREE",w_free);patch("_MSIZE",w_msize);patch("_MSIZE2",w_msize);patch("PutS",w_puts);patch("PutKey",w_putkey);patch("PutChars",w_putchars);
 patch("FileRead",w_fread);patch("FileWrite",w_fwrite);patch("Panic",w_panic);patch("LogPut",w_zero);patch("FileNameAbs",w_abs);patch("DirNameAbs",w_abs);patch("Cd",w_one);patch("DirFile",w_root);patch("Let2Let",w_let);patch("Drv2Let",w_let);patch("Dbg",w_panic);patch("_SYS_HLT",w_panic);
 if(getenv("HOST_THROW"))patch("throw",w_throw); //Where does it throw from
 I area=0x100000;asm volatile("fninit; fxsave (%0)"::"r"(area):"memory");
 extern I adam_off,cpu_off; 
 //CSysFixedArea: CFPU init_fpu_mmx (512), CCPU boot_cpu (256), CTask adam
 CPU=area+512;TASK=area+512+256;
 *(I*)TASK=TASK;*(uint32_t*)(TASK+8)=0x536B7354; 
 call(find("CPUStructInit"),3,(I)0,CPU,TASK);
 I hc=c_malloc(0x3000,0,0);*(uint32_t*)(hc+8)=0x56536348; *(I*)(TASK+32)=hc;*(I*)(TASK+40)=hc;
 call(find("TaskInit"),2,TASK,(I)0x10000);
 I at=find("adam_task");*(I*)at=TASK;
{I*bp=(I*)c_malloc(8192,0,0);for(int i=0;i<1024;i++)bp[i]=0;for(int i=1;i<8;i++)bp[i]=1<<24;
 for(int i=0;i<ns;i++)if(!strcmp(S[i].n,"SYS_CODE_BP")||!strcmp(S[i].n,"SYS_DATA_BP")||!strcmp(S[i].n,"sys_code_bp")||!strcmp(S[i].n,"sys_data_bp")){*(I*)S[i].v=(I)bp;}}
 call(find("SysGlblsInit"),0);
 B*kt=K+*(I*)(K+16);
 call(find("LoadPass1"),3,(I)kt,(I)kb,(I)5);
 call(find("SysDefinesLoad"),0);
 B*cb=load(av[2],C);B*ct=C+*(I*)(C+16);
 call(find("LoadPass1"),3,(I)ct,(I)cb,(I)0);
 call(find("LoadPass2"),3,(I)ct,(I)cb,(I)0);
 *(uint32_t*)find("SYS_RUN_LEVEL")|=1<<18; //RLf_ADAM_SERVER: an error in a source is an exception, no panic
 for(int i=5;i<ac;i++){FILE*f=fopen(av[i],"rb");char*b=(char*)c_malloc(1<<25,0,0);size_t n=fread(b,1,(1<<25)-1,f);fclose(f);
  I r=call(find("ExePutS"),4,(I)b,c_abs((I)av[i],0,0),(I)0,(I)0);}
}
