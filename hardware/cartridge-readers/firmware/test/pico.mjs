// Runs the finished program file on a simulated RP2040. The wiring between the Pico and the slot
// is read from KiCad's netlist of the schematic, so a wrong wire shows up here.
// Needs: npm i rp2040js (1.4.4), and its demo/bootrom.ts saved here as bootrom.mjs with the type removed.
// rp2040js 1.4.4 sends paired USB packets in the wrong order; the copy used here was patched to join them first.
// Run: node pico.mjs cartreader.uf2 atari2600.net 2600   (the .net file: kicad-cli sch export netlist)
import { Simulator, RP2040, GPIOPinState } from 'rp2040js';
import { bootromB1 } from './bootrom.mjs';
import fs from 'fs';
const [,, uf2, netfile, board, imgfile] = process.argv;
const t = fs.readFileSync(netfile, 'utf8'); const netOf = {};
for (const m of t.matchAll(/\(net \(code "\d+"\) \(name "([^"]*)"\)([\s\S]*?)(?=\n    \(net |$)/g))
  for (const n of m[2].matchAll(/\(node \(ref "([^"]+)"\) \(pin "([^"]+)"\)/g)) netOf[n[1] + '.' + n[2]] = m[1];
const PAD = {4:2,5:3,6:4,7:5,9:6,10:7,11:8,12:9,14:10,15:11,16:12,17:13,19:14,20:15,21:16,22:17,24:18,25:19,26:20,27:21,29:22};
const sim = new Simulator(), cpu = sim.rp2040; cpu.loadBootrom(bootromB1);
const f = fs.readFileSync(uf2); for (let i = 0; i < f.length; i += 512) { const a = f.readUInt32LE(i + 12), n = f.readUInt32LE(i + 16); if (f.readUInt32LE(i + 8) & 1) continue; cpu.flash.set(f.subarray(i + 32, i + 32 + n), a - 0x10000000); }
// ---- net levels
const lev = { '/GND': 0, '/USB5V': 1, '/3V3': 1, '/CART5V': 1 }; const L = n => lev[n] ?? 1;   // pulled up unless driven
const regs = ['U1', 'U2', 'U3'].filter(u => netOf[u + '.14']).map(u => ({ u, sh: 0, out: 0 }));
const Q = [15, 1, 2, 3, 4, 5, 6, 7]; let mcu = {};
const S = p => L(netOf['J1.' + p]);
// ---- the cartridge
let seed = 7; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) >> 16 & 255;
const size = board === '2600' ? 0x2000 : 0x4000, rom = Uint8Array.from({ length: size }, rnd); let bank = 0;
if (board === '2600') for (const b of [0, 0x1000]) rom.fill(0xEA, b + 0xFF4, b + 0xFFC);
const A26 = [8,7,6,5,4,3,2,1,22,21,19,20,18], D26 = [9,10,11,13,14,15,16,17];               // contact numbers, A0.. and D0..
const AC = ['Y','X','W','V','U','T','S','R','P','N','M','L','K','J'], DC = [21,20,19,18,17,16,15,14];
const B = {   // contact names copied from the pinout pages, not from readers.py
  2600: { a: A26, d: D26, out: a => { if (!(a & 0x1000)) return -1; a &= 0xFFF; if (a === 0xFF8) bank = 0; if (a === 0xFF9) bank = 1; return rom[bank * 0x1000 + a]; }, skip: 0 },
  c64: { a: AC, d: DC, out: a => !S(11) ? rom[a & 0x1FFF] : !S('B') ? rom[0x2000 | a & 0x1FFF] : -1, skip: 0x50, sense: [0, 0] },
  vic20: { a: ['B','C','D','E','F','H','J','K','L','M','N','P','R','S'], d: [2,3,4,5,6,7,8,9], out: a => !S(12) ? rom[a & 0x1FFF] : !S(13) ? rom[0x2000 | a & 0x1FFF] : -1, skip: 2 },   // 6000 and A000
  atari8bit: { a: [5,4,3,2,'C','D','E','F','H','J','P','N','K'], d: [10,9,8,'L',6,7,11,'M'], out: a => !S(1) ? rom[a & 0x1FFF] : !S(12) ? rom[0x2000 | a & 0x1FFF] : -1, skip: 16, sense: [1, 1] } }[board];
const D = B.d;
function cart() { let a = 0; B.a.forEach((p, i) => a |= S(p) << i); return B.out(a); }
let fights = 0;
function settle() {
  for (const r of regs) for (let i = 0; i < 8; i++) { const n = netOf[r.u + '.' + Q[i]]; if (n) lev[n] = L(netOf[r.u + '.13']) ? 1 : r.out >> i & 1; }
  const d = cart(), off = L(netOf['U4.19']), dir = L(netOf['U4.1']);
  D.forEach((p, i) => { lev[netOf['J1.' + p]] = d < 0 ? 1 : d >> i & 1; });
  if (!off && !dir && d >= 0) fights++;
  if (!off && dir) for (let i = 0; i < 8; i++) { const from = netOf['U4.' + (2 + i)], to = netOf['U4.' + (18 - i)];
    for (const k in PAD) if (netOf['U5.' + k] === to) cpu.gpio[PAD[k]].setInputValue(!!L(from)); }
}
for (const k in PAD) { const g = PAD[k], n = netOf['U5.' + k]; const pin = cpu.gpio[g];
  if (n === '/GND') pin.setInputValue(false); else if (!n || n.startsWith('unconnected') || n === '/BUTTON') pin.setInputValue(true); if (n === '/SENSE0') pin.setInputValue(!!B.sense[0]); if (n === '/SENSE1') pin.setInputValue(!!B.sense[1]);
  pin.addListener(s => { if (s !== GPIOPinState.High && s !== GPIOPinState.Low) return; const v = s === GPIOPinState.High ? 1 : 0, was = lev[n]; if (!n || was === v) return; lev[n] = v;
    if (n === '/SCK' && v) { const q = regs.map(r => L(netOf[r.u + '.14'])); regs.forEach((r, i) => r.sh = (r.sh << 1 | q[i]) & 255); regs.forEach(r => { const x = netOf[r.u + '.9']; if (x) lev[x] = r.sh >> 7; }); }
    else if (n === '/LATCH' && v) { regs.forEach(r => r.out = r.sh); settle(); }
    else if (n === '/ADDR_OFF' || n === '/DATA_OFF' || n === '/DATA_IN') settle(); }); }
cpu.adc.channelValues[0] = 2.5 / 3.3 * 4096;
// ---- the computer at the other end of the USB cable
const usb = cpu.usbCtrl; let step = 0, inbuf = [], outq = [], waitOut = null, want = 0, done = null; const log = [];
const setup = (rt, rq, v, i, l) => usb.sendSetupPacket(Uint8Array.from([rt, rq, v & 255, v >> 8, i & 255, i >> 8, l & 255, l >> 8]));
usb.onUSBEnabled = () => usb.resetDevice(); usb.onResetReceived = () => setup(0, 5, 1, 0, 0);
let ctl = [];
usb.onEndpointWrite = (ep, b) => {
  if (ep === 0) {
    ctl.push(...b);
    if (step === 0 && !b.length) { step = 1; ctl = []; setup(0x80, 6, 0x100, 0, 18); }
    else if (step === 1 && ctl.length >= 18) { step = 2; log.push('device ' + Buffer.from(ctl).toString('hex')); ctl = []; setup(0x80, 6, 0x200, 0, 32); }
    else if (step === 2 && ctl.length >= 32) { step = 3; log.push('config ' + Buffer.from(ctl).toString('hex')); ctl = []; setup(0, 9, 1, 0, 0); }
    else if (step === 3 && !b.length) { step = 4; session(); }
  } else if (ep === 1) { inbuf.push(...b); if (inbuf.length >= want && done) { const d = done; done = null; d(); } }
};
const push = () => { if (waitOut !== null && outq.length) { const n = outq.shift(); waitOut = null; usb.endpointReadDone(1, n); } };
usb.onEndpointRead = (ep, n) => { if (ep === 1) { waitOut = n; push(); } };
let tag = 1;
const cmd = (cb, len) => new Promise(r => { const c = Buffer.alloc(31); c.writeUInt32LE(0x43425355, 0); c.writeUInt32LE(tag++, 4); c.writeUInt32LE(len, 8); c[12] = 0x80; c[14] = cb.length; Buffer.from(cb).copy(c, 15);
  inbuf = []; want = len + 13; done = () => { if (inbuf[want - 1]) { console.log('command failed', cb); process.exit(1); } r(Buffer.from(inbuf.slice(0, len))); }; outq.push(new Uint8Array(c)); push(); });
const rd = (lba, n) => cmd([0x28, 0, lba >> 24 & 255, lba >> 16 & 255, lba >> 8 & 255, lba & 255, 0, 0, n, 0], n * 512);
async function session() {
  const secs = (sim.clock.nanos / 1e9).toFixed(2);
  console.log('stick appeared after', secs, 's.', log[0]);
  console.log('it calls itself:', (await cmd([0x12, 0, 0, 0, 36, 0], 36)).subarray(8, 36).toString());
  const cap = await cmd([0x25, 0, 0, 0, 0, 0, 0, 0, 0, 0], 8); console.log('blocks', cap.readUInt32BE(0) + 1, 'of', cap.readUInt32BE(4));
  const mbr = await rd(0, 1), p = mbr.readUInt32LE(454), bs = await rd(p, 1), data = p + bs.readUInt16LE(14) + 2 * bs.readUInt32LE(36), dir = await rd(data, 1);
  if (process.env.DBG) for (const a of process.env.DBG.split(',')) { const o = parseInt(a, 16) - 0x20000000; console.log(a, Buffer.from(cpu.sram.slice(o, o + 16)).toString('hex'), Buffer.from(cpu.sram.slice(o + 440, o + 512)).toString('hex')); }
  if (process.env.DBG) console.log('part', p, 'bs', bs.subarray(0,48).toString('hex'), 'data', data, dir.subarray(0,96).toString('hex'), 'adc', cpu.adc.channelValues[0]);
  let ok = false, total = Buffer.alloc(0);
  for (let i = 32; dir[i]; i += 32) { const name = dir.toString('latin1', i, i + 11), n = dir.readUInt32LE(i + 28), c = dir.readUInt16LE(i + 26); let b = Buffer.alloc(0);
    while (b.length < n) b = Buffer.concat([b, await rd(data + c - 2 + b.length / 512, Math.min(16, Math.ceil((n - b.length) / 512)))]); b = b.subarray(0, n);
    if (name.startsWith('INFO')) console.log(b.toString()); else { const r = b.subarray(B.skip); total = Buffer.concat([total, r]); const same = Buffer.compare(total, Buffer.from(rom)) === 0; ok = same; console.log(name, n, 'bytes, same as the ROM:', same); } }
  console.log(ok && !fights ? 'PASS' : 'FAIL', 'fights', fights); process.exit(ok && !fights ? 0 : 1);
}
cpu.core.PC = 0x10000000; settle(); sim.execute();
setTimeout(() => { console.log('gave up; step', step, 'at', sim.clock.nanos / 1e9, 's', log); process.exit(2); }, 280000);
