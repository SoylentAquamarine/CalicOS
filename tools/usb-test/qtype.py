#!/usr/bin/env python3
# Type text into a QEMU guest through its monitor socket (sendkey), for when TempleOS
# stops in its debugger and SSH is not up:  qtype.py SOCKET 'text'   (\n for Enter)
import socket, sys, time
SHIFT = {'"': 'apostrophe', '(': '9', ')': '0', '%': '5', '_': 'minus', ':': 'semicolon',
         '!': '1', '@': '2', '#': '3', '$': '4', '^': '6', '&': '7', '*': '8', '+': 'equal',
         '{': 'bracket_left', '}': 'bracket_right', '<': 'comma', '>': 'dot', '?': 'slash',
         '|': 'backslash', '~': 'grave_accent'}
PLAIN = {' ': 'spc', '\n': 'ret', ';': 'semicolon', ',': 'comma', '.': 'dot', '/': 'slash',
         '-': 'minus', '=': 'equal', "'": 'apostrophe', '[': 'bracket_left',
         ']': 'bracket_right', '\\': 'backslash', '`': 'grave_accent'}
def key(c):
    if c.isdigit() or ('a' <= c <= 'z'): return c
    if 'A' <= c <= 'Z': return 'shift-' + c.lower()
    if c in SHIFT: return 'shift-' + SHIFT[c]
    return PLAIN[c]
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1])
for c in sys.argv[2].replace('\\n', '\n'):
    s.sendall(('sendkey %s\n' % key(c)).encode()); time.sleep(0.12)
time.sleep(0.5); s.close()
