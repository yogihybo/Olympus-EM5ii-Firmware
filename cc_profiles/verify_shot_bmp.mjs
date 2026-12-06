#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Emulator checks for shot_bmp.s (notes/27 §6): run the routine in om-emu over real camera memory
// (a 16-dump capture: live-view frame A, the three OSD planes, palettes, GPI state), with
// scheap_phyalloc / fileif_* simulated, and compare the BMP byte for byte with a reference
// implementation of the same algorithm. Also: the name probe, the failure paths, and that the routine
// writes nothing outside its own buffers and stack.
//   node cc_profiles/verify_shot_bmp.mjs [capture dir] [--png out.png] [--cave]
// --cave: run the RAM test 1 build instead (shot_try + shot_bmp at 0x6064a680, notes/27 §6a) and also
// check shot_try: Fn2 set to Off calls shot_bmp, every other event goes on to AP_POST unchanged.
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const args = process.argv.slice(2);
const pngOut = args.includes('--png') ? args[args.indexOf('--png') + 1] : null;
const CAVE = args.includes('--cave');
const SRC = args.find((a, i) => !a.startsWith('--') && args[i - 1] !== '--png')
  ?? path.join(ROOT, 'firmware/drv_20261206/lv');

const B = (f) => path.join(ROOT, 'cc_profiles/build/shot', f);
const readSym = (f) => Object.fromEntries(fs.readFileSync(B(f), 'utf8').trim().split('\n')
  .map((l) => l.trim().split(/\s+/)).map(([a, , n]) => [n, parseInt(a, 16)]));
const sym = readSym(CAVE ? 'cave_entry.sym' : 'shot.sym');
const CODE = fs.readFileSync(B(CAVE ? 'cave_entry.bin' : 'shot.bin'));
const CAVE_BASE = 0x6064a680, IMG_BASE = 0x60600000, IMG_SIZE = 0x00100000;
const caveSym = CAVE ? readSym('cave.sym') : null;
const CAVE_CODE = CAVE ? fs.readFileSync(B('cave.bin')) : null;
const trySym = CAVE ? readSym('try.sym') : null;
const IMG2_CODE = CAVE ? fs.readFileSync(B('img2.bin')) : null;
// display window registers (simulated; the camera's values are what RAM test 3 shows): img1 at (0,0) 720 x 480,
// img2 at (448,112) 256 x 256, stride 16 x 64
const REGS = { 0x9c0000a4: (0 << 16) | 720, 0x9c0000a8: (0 << 16) | 479, 0x9c0000ac: 480,
  0x9c0000b0: (448 << 16) | 256, 0x9c0000b4: (112 << 16) | 367, 0x9c0000b8: 256, 0x9c000054: 16 };
const I2BUF = 0xba340000, I2_ADDR = 0xba3481c0;
const TRY_CODE = CAVE ? fs.readFileSync(B('try.bin')) : null;
const AP_POST = 0x605f63d0, SETTING_GET = 0x602d6bc4, KEY_STATE = 0x60188537;
const FW = { PHYALLOC: 0x60023452, PHYFREE: 0x60023491, FOPEN: 0x6058c531, FWRITE: 0x6058c5b7,
  FCLOSE: 0x6058c53a, FSIZE: 0x6058ce3b };
const LV_A = 0xbe47d3c0, PAL = 0x618c5600, GPI = 0x615e8500;
const PLANES = { '2': 0xbfcec800, '3': 0xbfd6fc00, '4': 0xbfdf3000, '5': 0xbfe76400, '6': 0xbfef9800, '7': 0xbff7cc00 };
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, VR_BASE = 0xbe000000, VR_SIZE = 0x02000000;
const HEAP = 0x61c00000, SP0 = 0x61a00000;

const read = (n, dir = SRC) => fs.existsSync(path.join(dir, n)) ? fs.readFileSync(path.join(dir, n)) : null;
const FILL = path.join(ROOT, 'firmware/drv_20261206/lv');      // frames missing from a capture: stand-ins
const cap = {};
for (const n of ['J', 'K', 'P', 'S', 'L', 'M', 'N', 'O', 'Q', 'R', ...Object.keys(PLANES)]) cap[n] = read(n) ?? read(n, FILL);
cap.X = read('X');                                               // the img2 buffer, when the capture has it
const FRAMES = { 0xbe47d3c0: ['L', 'M'], 0xbe871bc0: ['N', 'O'], 0xbec663c0: ['Q', 'R'] };
const frame = (a) => FRAMES[a] && cap[FRAMES[a][0]] && cap[FRAMES[a][1]] ? Buffer.concat([cap[FRAMES[a][0]], cap[FRAMES[a][1]]]) : Buffer.alloc(1843200);

const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? ' ' + detail : ''}`);
}

function setup(state) {
  M.initMemory(128 << 20);
  const ramOff = M.DRAM_OFF + 0x1500000, vrOff = M.DRAM_OFF + 0x3000000;
  M.addRegion({ name: 'ram', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'vram', base: VR_BASE, size: VR_SIZE, kind: M.K_RAM, off: vrOff });
  const imgOff = M.DRAM_OFF + 0x5100000, mmioOff = M.DRAM_OFF + 0x5300000, i2Off = M.DRAM_OFF + 0x5400000;
  M.addRegion({ name: 'disp', base: 0x9c000000, size: 0x10000, kind: M.K_RAM, off: mmioOff });
  M.addRegion({ name: 'img2buf', base: I2BUF, size: 0x200000, kind: M.K_RAM, off: i2Off });
  M.markDirty(mmioOff, 0x10000); M.markDirty(i2Off, 0x200000);
  M.addRegion({ name: 'img', base: IMG_BASE, size: IMG_SIZE, kind: M.K_ROM, off: imgOff });
  M.markDirty(ramOff, RAM_SIZE); M.markDirty(vrOff, VR_SIZE); M.markDirty(imgOff, IMG_SIZE);
  const to = (a) => (a >>> 0) >= 0x9c000000 && (a >>> 0) < 0x9c010000 ? mmioOff + (a - 0x9c000000)
    : (a >>> 0) >= I2BUF && (a >>> 0) < I2BUF + 0x200000 ? i2Off + (a - I2BUF)
    : (a >>> 0) >= VR_BASE ? vrOff + (a - VR_BASE)
    : (a >>> 0) >= RAM_BASE + 0x40000000 ? ramOff + (a - RAM_BASE - 0x40000000)
    : (a >>> 0) < RAM_BASE ? imgOff + (a - IMG_BASE) : ramOff + (a - RAM_BASE);
  const put = (a, b) => M.U8.set(b, to(a));
  put(0x61f00000, CODE);
  if (CAVE) { put(CAVE_BASE, CAVE_CODE); put(trySym.shot_try, TRY_CODE); put(caveSym.img2_setup, IMG2_CODE); }
  for (const [a, v] of Object.entries(REGS)) { const b = Buffer.alloc(4); b.writeUInt32LE(v >>> 0); put(Number(a), b); }
  if (cap.X) put(I2_ADDR, cap.X);
  for (const a of Object.keys(FRAMES)) put(Number(a), frame(Number(a)));
  put(0xa1c1cd00, cap.J);
  put(0xa1c1ab00, cap.K);
  put(PAL, cap.P);
  const s = Buffer.from(cap.S);
  if (state) state(s);
  put(GPI, s);
  for (const [k, a] of Object.entries(PLANES)) put(a, cap[k]);
  return { to, slice: (a, n) => Buffer.from(M.U8.subarray(to(a), to(a) + n)) };
}

function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  }
  const nsp = (sp + frame) >>> 0;
  C.R[C.PC] = M.ld32(nsp) | 0;
  C.R[C.SP] = nsp | 0;
}
const cstr = (a) => { let s = ''; for (let i = 0; i < 64; i++) { const c = M.ld8((a + i) >>> 0); if (!c) break; s += String.fromCharCode(c); } return s; };

function run({ existing = new Set(), allocFail = 0, fopenFail = false, writeShortAt = -1, state = null } = {}) {
  const mem = setup(state);
  const snapshot = (a, n) => mem.slice(a, n);
  const watch = [[LV_A, 1843200 * 3], [PAL, 2048], [GPI, 512], [0xa1c1ab00, 256], [0xa1c1cd00, 256], ...Object.values(PLANES).map((a) => [a, 537600])];
  const before = watch.map(([a, n]) => snapshot(a, n));
  C.resetCpu(50000);
  C.R[C.SP] = SP0 | 0;
  C.R[C.PC] = sym._start | 0;
  for (const r of [D2, D3, A2, A3]) C.R[r] = (0x11110000 + r) | 0;
  const out = [], opened = [], probes = [], allocs = [], freed = [];
  let heap = HEAP, fault = null, steps = 0, allocN = 0, writes = 0, closed = 0;
  while ((C.R[C.PC] >>> 0) !== sym.shot_done) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === FW.PHYALLOC) {
      allocN++;
      const n = C.R[D0] >>> 0;
      if (allocN === allocFail || n > 16384) C.R[A0] = 0; else { C.R[A0] = heap | 0; allocs.push([heap, n]); heap += 0x10000; }
      simRet(0, 4); continue;
    }
    if (pc === FW.PHYFREE) { freed.push(C.R[A0] >>> 0); simRet(0, 4); continue; }
    if (pc === FW.FSIZE) {
      const name = cstr(C.R[A0] >>> 0); probes.push(name);
      C.R[D0] = existing.has(name) ? 0 : 0x0e01; simRet(0xf0, 0x2c); continue;
    }
    if (pc === FW.FOPEN) {
      opened.push([cstr(C.R[A0] >>> 0), cstr(C.R[A1] >>> 0)]);
      C.R[A0] = fopenFail ? 0 : 0x1234; simRet(0, 4); continue;
    }
    if (pc === FW.FWRITE) {
      const a = C.R[A0] >>> 0, n = (C.R[D0] >>> 0) * (C.R[D1] >>> 0);
      if ((C.R[A1] >>> 0) !== 0x1234) { fault = 'fwrite on a wrong handle'; break; }
      out.push(mem.slice(a, n));
      C.R[D0] = writes === writeShortAt ? n - 1 : n;
      writes++; simRet(0xf0, 0x18); continue;
    }
    if (pc === FW.FCLOSE) { closed++; simRet(0xb0, 0x10); continue; }
    try { C.step(); } catch (e) { fault = e.message; break; }
    if (++steps > 400e6) { fault = 'step limit'; break; }
  }
  const regsOk = [D2, D3, A2, A3].every((r) => (C.R[r] >>> 0) === ((0x11110000 + r) >>> 0)) && (C.R[C.SP] >>> 0) === SP0;
  const untouched = watch.every(([a, n], i) => snapshot(a, n).equals(before[i]));
  return { fault, steps, result: C.R[D0] >>> 0, regsOk, untouched, out: Buffer.concat(out), opened, probes,
    allocs, freed, closed, writes };
}

// ---- reference implementation (same algorithm as shot_bmp.s) ----
const ALPHA = Array.from({ length: 64 }, (_, a) => Math.min(255, Math.round(a * 255 / 31)));
function palTable(off, count, extra = 0) {
  const t = [];
  for (let i = 0; i < count; i++) {
    const [r, g, b, a5] = cap.P.subarray(off + 4 * i, off + 4 * i + 4);
    const a = (i === 0 || i === count - 1 || a5 === 0) ? 0 : ALPHA[Math.min(a5, 63)];
    t.push([r, g, b, a]);
  }
  for (let i = 0; i < extra; i++) {   // plane 0: 32 more entries after the 32, opaque
    const o = off + 4 * count + 4 * i;
    t.push([cap.P[o], cap.P[o + 1], cap.P[o + 2], 255]);
  }
  return t;
}
function reference(S) {
  const hide = S.readUInt16LE(0x78), K = cap.K, en = cap.J.readUInt32LE(8);
  const byAddr = Object.fromEntries(Object.entries(PLANES).map(([n, a]) => [a, n]));
  const shown = { 2: K.readUInt32LE(0x70), 1: K.readUInt32LE(0x74), 0: K.readUInt32LE(0x78) };
  const planes = [[1, 0x0001, palTable(0x535, 32)], [2, 0x0010, palTable(0x135, 256)], [0, 0x0100, palTable(0x5b5, 32, 32)]]
    .map(([p, bit, tab]) => [hide & bit || !shown[p] ? null : cap[byAddr[shown[p]]], tab]);
  const img2 = K.readUInt32LE(0x54);
  let lvA = en & 0x10 && [0xbe47d3c0, 0xbe871bc0, 0xbec663c0].includes(img2) ? img2 : K.readUInt32LE(0x50);
  if (!lvA) lvA = LV_A;
  const lv = frame(lvA);
  let ov = null;
  if (en & 0x10 && img2 && ![0xbe47d3c0, 0xbe871bc0, 0xbec663c0].includes(img2) && cap.X && img2 === I2_ADDR) {
    const x0 = (REGS[0x9c0000b0] >>> 16) - (REGS[0x9c0000a4] >>> 16), y0 = (REGS[0x9c0000b4] >>> 16) - (REGS[0x9c0000a8] >>> 16);
    ov = { x0, y0, x1: x0 + (REGS[0x9c0000b0] & 0xffff), y1: y0 + (REGS[0x9c0000b8] & 0xffff), pitch: REGS[0x9c000054] * 64 };
  }
  console.log(`  reference: layers 0x${en.toString(16)}, live view 0x${lvA.toString(16)}, OSD ${[2, 1, 0].map((p) => byAddr[shown[p]]).join('/')}`);
  const hdr = Buffer.from('424d36d20f000000000036000000280000' + '00d0020000e0010000010018000000000000d20f00130b0000130b00000000000000000000', 'hex');
  const img = Buffer.alloc(720 * 480 * 3);
  const div255 = (t) => (t + 1 + (t >> 8)) >> 8;
  const clamp = (v) => (v < 0 ? 0 : v > 255 ? 255 : v);
  for (let y = 0; y < 480; y++) {
    const sy = y, orow = (479 - y) * 2160;
    for (let x = 0; x < 720; x++) {
      const g = y * 3840 + (x & ~1) * 2;
      const u = lv[g + 1] - 128, v = lv[g + 3] - 128, Y = lv[g + (x & 1 ? 2 : 0)];
      let rgb = [clamp(Y + ((91881 * v) >> 16)), clamp(Y + ((-22554 * u - 46802 * v) >> 16)), clamp(Y + ((116130 * u) >> 16))];
      if (ov && y >= ov.y0 && y < ov.y1 && x >= ov.x0 && x < ov.x1) {
        const o = (y - ov.y0) * ov.pitch + (x - ov.x0) * 4;
        const [A, Bb, G, R] = cap.X.subarray(o, o + 4);
        if (A === 255) rgb = [R, G, Bb];
        else if (A) rgb = rgb.map((d, c) => div255(d * 255 + ([R, G, Bb][c] - d) * A + 127));
      }
      const sx = x;
      for (const [buf, tab] of planes) {
        if (!buf) continue;
        const idx = buf[sy * 896 + sx];
        const e = idx < tab.length ? tab[idx] : [255, 0, 255, 255];
        const a = e[3];
        if (a === 0) continue;
        rgb = a === 255 ? e.slice(0, 3) : rgb.map((d, c) => div255(d * 255 + (e[c] - d) * a + 127));
      }
      img[orow + 3 * x] = rgb[2]; img[orow + 3 * x + 1] = rgb[1]; img[orow + 3 * x + 2] = rgb[0];
    }
  }
  const h = Buffer.from(hdr);
  if (ov) { h.writeUInt16LE(ov.x0 & 0xffff, 6); h.writeUInt16LE(ov.y0 & 0xffff, 8); }
  return Buffer.concat([h, img]);
}

function png(file, bmp) {
  const w = 720, h = 480, raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) {
    raw[y * (w * 3 + 1)] = 0;
    const src = 54 + (h - 1 - y) * w * 3;
    for (let x = 0; x < w; x++) {
      raw[y * (w * 3 + 1) + 1 + 3 * x] = bmp[src + 3 * x + 2];
      raw[y * (w * 3 + 1) + 2 + 3 * x] = bmp[src + 3 * x + 1];
      raw[y * (w * 3 + 1) + 3 + 3 * x] = bmp[src + 3 * x];
    }
  }
  const crcT = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = (b) => { let c = 0xffffffff; for (const x of b) c = crcT[(c ^ x) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (t, d) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([l, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  fs.writeFileSync(file, Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
}

console.log(CAVE ? `== RAM test 1 build: shot_try + shot_bmp at 0x${CAVE_BASE.toString(16)} (${CAVE_CODE.length} B, image region read-only) ==`
  : `== shot_bmp in om-emu (${path.relative(ROOT, SRC)}, ${CODE.length} B of code and tables) ==`);
const t0 = Date.now();
const r = run();
const ref = reference(cap.S);
console.log(`  (${(r.steps / 1e6).toFixed(1)} M steps, ${((Date.now() - t0) / 1000).toFixed(1)} s)`);
check('runs to the end: result 0, registers and sp restored', r.fault === null && r.result === 0 && r.regsOk, JSON.stringify([r.fault, r.result]));
check('one file C:\\SHOT0000.BMP opened with mode "w", closed once', r.opened.length === 1 && r.opened[0][0] === 'C:\\SHOT0000.BMP' && r.opened[0][1] === 'w' && r.closed === 1, JSON.stringify(r.opened));
check('81 writes: the 54-byte header, then 80 strips of 12,960 B', r.writes === 81 && r.out.length === 1036854);
let diff = -1;
for (let i = 0; i < ref.length; i++) if (r.out[i] !== ref[i]) { diff = i; break; }
check('BMP identical to the reference implementation (1,036,854 B)', diff === -1 && r.out.length === ref.length, diff >= 0 ? `first difference at byte ${diff}` : '');
check('one heap buffer (the 12,960-B strip) allocated and freed; tables and row copies on the stack', r.allocs.length === 1 && r.allocs[0][1] === 12960 && r.freed.length === 1 && r.freed[0] === r.allocs[0][0]);
check('live view, palettes, GPI state and all six OSD buffers unchanged', r.untouched);
if (pngOut) { png(pngOut, r.out); console.log(`  wrote ${pngOut}`); }

const ex = new Set(Array.from({ length: 11 }, (_, i) => `C:\\SHOT${String(i).padStart(4, '0')}.BMP`));
const rn = run({ existing: ex, writeShortAt: 0 });
check('names 0000..0010 taken: opens SHOT0011 (digit carry), probes 12 names', rn.opened[0]?.[0] === 'C:\\SHOT0011.BMP' && rn.probes.length === 12, JSON.stringify([rn.opened, rn.probes.length]));
check('header write short: result 5, file closed, the buffer freed', rn.result === 5 && rn.closed === 1 && rn.freed.length === 1 && rn.regsOk);
const r1 = run({ allocFail: 1 });
check('strip buffer allocation fails: result 1, no file opened', r1.result === 1 && r1.opened.length === 0 && r1.regsOk);
const r4 = run({ fopenFail: true });
check('fopen fails: result 4, nothing written, the buffer freed', r4.result === 4 && r4.writes === 0 && r4.freed.length === 1 && r4.regsOk);
const r6 = run({ writeShortAt: 1 });
check('first strip write short: result 6, file closed, the buffer freed', r6.result === 6 && r6.closed === 1 && r6.freed.length === 1 && r6.regsOk);

if (CAVE) {
  // shot_try (RAM test 2): entered from hls_exit with d0 = event, a2 = the HLS out pointer; ends at AP_POST
  function tryRun(event, fn, held = true) {
    setup(null);
    const SP = 0x61a00000;
    C.resetCpu(50000);
    C.R[C.SP] = SP | 0; C.R[C.PC] = trySym.shot_try | 0;
    C.R[D0] = event | 0; C.R[A2] = 0x615dee30 | 0; C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0; C.R[A3] = 0x9abcdef0 | 0;
    let shots = 0, fault = null, steps = 0;
    const gets = [], keys = [];
    while ((C.R[C.PC] >>> 0) !== AP_POST) {
      const pc = C.R[C.PC] >>> 0;
      if (pc === SETTING_GET) { gets.push(C.R[D0] >>> 0); C.R[D0] = fn; simRet(0, 4); continue; }
      if (pc === KEY_STATE) { keys.push(C.R[D0] >>> 0); C.R[D0] = held ? 0 : 1; simRet(0xe0, 24); continue; }
      if (pc === caveSym.shot_bmp) { shots++; C.R[D0] = 0; simRet(0xf0, 0x40); continue; }
      try { C.step(); } catch (e) { fault = e.message; break; }
      if (++steps > 10000) { fault = 'step limit'; break; }
    }
    const kept = (C.R[D0] >>> 0) === (event >>> 0) && (C.R[A2] >>> 0) === 0x615dee30 && (C.R[C.SP] >>> 0) === SP &&
      (C.R[D2] >>> 0) === 0x22334455 && (C.R[D3] >>> 0) === 0x55667788 && (C.R[A3] >>> 0) === 0x9abcdef0;
    return { fault, shots, gets, keys, kept };
  }
  const MAP = [[0x000b, 0x2f], [0x1209, 0x31], [0x120a, 0x30], [0x1224, 0x23b], [0x1225, 0x23c], [0x1227, 0x23d],
    [0x2004, 0x36], [0x2005, 0x37], [0x2202, 0x38]];
  let each = true;
  for (const [k, s] of MAP) {
    const r = tryRun(0x02000000 | k, 0x3d1);
    each &&= r.fault === null && r.shots === 1 && r.gets.join() === String(s) && r.keys.join() === String(k) && r.kept;
  }
  check('shot_try: each of the 9 buttons set to Screenshot (0x3d1) and held: its setting read, key checked, one shot, d0 a2 d2 d3 a3 sp kept', each);
  const off = tryRun(0x02001209, 0x7d0), other = tryRun(0x0200000b, 0x8c7);
  check('shot_try: Fn2 on Off or Fn1 on AEL/AFL: no shot, key not checked, everything kept',
    off.shots === 0 && off.keys.length === 0 && off.kept && other.shots === 0 && other.keys.length === 0 && other.kept);
  const q = tryRun(0x02001209, 0x3d1, false);
  check('shot_try: a queued press (key no longer held): no shot, everything kept', q.fault === null && q.shots === 0 && q.keys.length === 1 && q.kept);
  let others = true;
  for (const ev of [0x02000100, 0x0200abcd, 0x02011209, 0x02021209, 0x00001209, 0x01001209, 0]) {
    const o = tryRun(ev, 0x3d1);
    others &&= o.fault === null && o.shots === 0 && (ev === 0x02000100 || ev === 0x0200abcd ? true : o.gets.length === 0) && o.gets.length === 0 && o.kept;
  }
  check('shot_try: half-press, an unknown key, releases, values and other events: no setting read, no shot', others);
}

const pass = results.filter(Boolean).length;
console.log(`\n${pass}/${results.length} shot_bmp checks passed`);
process.exit(pass === results.length ? 0 : 1);
