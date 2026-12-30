# Usage: python3 tools/qtype.py TEXT ~/images/qsweep/LABEL/mon.sock
# key() is also used by tools/qemu/smoke.py.
import sys,socket,time
m={' ':'spc','\n':'ret',';':'semicolon',':':'shift-semicolon','"':'shift-apostrophe',"'":'apostrophe','(':'shift-9',')':'shift-0',',':'comma','.':'dot','/':'slash','\\':'backslash','%':'shift-5','_':'shift-minus','-':'minus','=':'equal','+':'shift-equal','*':'shift-8','&':'shift-7','!':'shift-1','<':'shift-comma','>':'shift-dot','[':'bracket_left',']':'bracket_right','{':'shift-bracket_left','}':'shift-bracket_right','#':'shift-3'}
def key(c):
    """The QEMU monitor's sendkey name for character c."""
    if c in m: return m[c]
    if c.isupper(): return 'shift-'+c.lower()
    return c
def main():
    s=socket.socket(socket.AF_UNIX);s.connect(sys.argv[2]);time.sleep(.2);s.recv(4096)
    for c in sys.argv[1]:
        s.send(('sendkey '+key(c)+'\n').encode());time.sleep(0.25)
    time.sleep(.3)
if __name__=='__main__':
    main()
