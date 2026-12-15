#!/usr/bin/env node
// Emulator verification for the distance-bar HUD (cc_profiles/build/hud_dof/hud_dof_L6h.bin, notes/29 §13).
// Firmware calls are stubs that record what the HUD asks for; the HUD's code runs on om-emu's real ISA, and the
// bar bitmaps it writes are decoded and checked pixel by pixel against the reference scale.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.dirname(HERE);
const M = await import(pathToFileURL(path.join(REPO, 'om-emu/emu/src/core/mem.mjs')).href);
const C = await import(pathToFileURL(path.join(REPO, 'om-emu/emu/src/core/cpu.mjs')).href);
const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;

const IMG = fs.readFileSync(path.join(HERE, 'build/hud_dof/hud_dof_L6h.bin'));
const INC = fs.readFileSync(path.join(HERE, 'hud_bar_data.inc'), 'utf8');
const eq = (n) => Number(new RegExp(`\\.equ\\s+${n},\\s*(-?\\d+)`).exec(INC)[1]);
const SPAN = eq('SPAN'), INF_X = eq('INF_X'), BW = eq('BW'), L0 = eq('L0'), LSPAN = eq('LSPAN');
const FRAC = /log_frac:[^\n]*\n\s*\.byte\s+([^\n]+)/.exec(INC)[1].split(',').map(Number);
const BASE = 0x60021020, HOOK_ENTRY = 0x60d94af0, RESUME = 0x60bb43e3, PACK_PTR = 0xa1c18afc;
const SYMS = {
  EVENT_FILTER: 0x60cec1d1, GetGScreen: 0x60bdc5f1, GPanel_GetChild: 0x60bb9838, CreateInstance: 0x60bdc608,
  GPanel_AddChild: 0x60bb9761, GControl_OnCreate: 0x60bbb0c3, GetEffFocalHalfMm: 0x60175c01, PROP_GET: 0x60076bc6,
  AvToF256: 0x605d5d9d, SetVisible: 0x60cd8f7c, SetText8013: 0x60bef5d0, SetHandle: 0x60bf0827, PHYALLOC: 0x60023452,
};
const LENS_FLAG = 0xa1c00364;                 // u16 per lens, read by 0x60147f84: 0 = no electronic lens
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, P = 0xa1700000, GSCR = 0x619bf8dc, BUF = 0xa1d00000;
const S = 7360, PANEL = 0x61a80000, H_BAR = 12;
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? ' ' + detail : ''}`);
}
const readUtf16 = (a) => { let s = ''; for (let i = 0; i < 64; i++) { const c = M.ld16((a + 2 * i) >>> 0); if (!c) break; s += String.fromCharCode(c); } return s; };

// reference scale (tools/make_hud_bar_data.py)
function pos(s) {
  if (s === 0xffffffff) return INF_X;
  if (!s) return 0;
  const m = 31 - Math.clz32(s), f = Number((BigInt(s) << 5n >> BigInt(m)) & 31n), L = 32 * m + FRAC[f];
  return L < L0 ? 0 : Math.min(SPAN, Math.floor((L - L0) * SPAN / LSPAN));
}
function dof(s, fl2, n256) {                 // the HUD's integer DoF in mm: [near, far or -1]
  const hf = Math.floor(fl2 * fl2 * 4267 / n256), H = hf + (fl2 >> 1);
  if (s === 0xffffffff) return [H, -1];
  const near = Number(BigInt(s) * BigInt(hf) / BigInt(H + s - fl2));
  if (s >= H) return [near, -1];
  const num = BigInt(s) * BigInt(hf);
  if ((num >> 32n) >= BigInt(H - s)) return [near, -1];
  return [near, Number(num / BigInt(H - s))];
}
function decodeRle(addr) {                   // fmt 0x03 bitmap -> {w, h, px}
  const head = M.ld32(addr) >>> 0, h = (head & 0xfff) + 1, w = ((head >> 12) & 0xfff) + 1;
  if (head >>> 24 !== 3) return null;
  const px = []; let o = addr + 4;
  while (px.length < w * h) {
    const lo = BigInt(M.ld32(o) >>> 0), hi = BigInt(M.ld32(o + 4) >>> 0); o += 8;
    const word = lo | hi << 32n;
    for (let k = 0; k < 6 && px.length < w * h; k++) {
      const code = Number((word >> BigInt(10 * k)) & 0x3ffn);
      for (let r = 0; r <= (code & 3); r++) px.push(code >> 2);
    }
  }
  return { w, h, px: px.slice(0, w * h) };
}
function expected(xf, xn, xr) {
  const px = [];
  for (let y = 0; y < H_BAR; y++) for (let x = 0; x < BW; x++) {
    const d = x - xf + 2;                     // focus box: white xf-1..xf+2, black sides, rows 3..8
    if (d >= 0 && d < 6 && y >= 3 && y <= H_BAR - 4) px.push(d === 0 || d === 5 ? 16 : 4);
    else if (y === 2 || y === H_BAR - 3) px.push(16);
    else if (y > 2 && y < H_BAR - 3) px.push(x >= xn && x <= xr ? 51 : 17);
    else px.push(0);
  }
  return px;
}

let mem;
function setup(pack, opts = {}) {
  M.initMemory(96 << 20);
  const ramOff = M.DRAM_OFF + 0x1500000;
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  for (const [name, lo, size, off] of [['sec2', 0x60620000, 0x40000, 0x2600000], ['sec2u', 0xa0620000, 0x40000, 0x2600000], ['sec2b', 0x605f0000, 0x30000, 0x2800000], ['sec4', 0x60d80000, 0x40000, 0x2640000],
    ['sec4u', 0xa0d80000, 0x40000, 0x2640000], ['gui_vt', 0x60e00000, 0x100000, 0x2700000],
    ['lens', 0x60140000, 0x20000, 0x2900000]]) {   // stock lens_info_get 0x6014ff1b and its flag test 0x60147f84 run for real
    const c = (lo & 0x1fffffff | 0x60000000) - BASE;
    M.addRegion({ name, base: lo, size, kind: M.K_ROM, off: M.DRAM_OFF + off });
    M.U8.set(IMG.subarray(c, c + size), M.DRAM_OFF + off);
  }
  M.markDirty(M.DRAM_OFF, 0x3500000);
  M.st32(PACK_PTR, pack ? P : 0);
  M.st16(0x615f7be0, 10);
  M.st32(0xa1c00608, 0xa1c00640);
  M.st16(LENS_FLAG, 1);                                           // electronic lens connected
  M.st32(0xa1c00640 + 12, opts.dist ?? 270);
  for (let i = 0; i < 8192; i += 4) M.st32(P + i, 0x20334142);   // camera: P holds old heap bytes
  mem = { snap: () => Buffer.from(M.U8.subarray(ramOff + (P - 0xa1500000), ramOff + (P - 0xa1500000) + 8192)) };
}
function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  C.R[C.PC] = M.ld32((sp + frame) >>> 0) | 0;
  C.R[C.SP] = (sp + frame) | 0;
}
const retBare = () => { C.R[C.PC] = C.R[C.MDR] | 0; };
const REC = 0x61900000, SP0 = 0x61a00000;
let nextWidget = 0x61b00100;
const children = new Map(), widgetId = new Map();

function runEvent(code, state = {}) {
  M.st32(REC, code);
  if (state.panelId !== undefined) M.st16(0x615f7be0, state.panelId);
  if (state.lensNull !== undefined) M.st32(0xa1c00608, state.lensNull ? 0 : 0xa1c00640);
  if (state.connected !== undefined) M.st16(LENS_FLAG, state.connected ? 1 : 0);
  if (state.dist !== undefined) M.st32(0xa1c00640 + 12, state.dist);
  const panelPtr = state.panelPtr ?? PANEL;
  M.st32(panelPtr, 0x60eb5ba0);
  M.st32(GSCR + 412, panelPtr);
  C.resetCpu(200000);
  C.R[C.SP] = SP0 | 0; C.R[C.PC] = HOOK_ENTRY | 0; C.R[A3] = REC | 0;
  C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0; C.R[A2] = 0x12345678 | 0;
  const log = { created: [], texts: {}, handles: {}, visible: {}, gui: 0, alloc: 0, seq: [] };
  let fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== RESUME) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === SYMS.EVENT_FILTER) { M.st32(REC, 0); C.R[D0] = 7; simRet(0xb0, 168); continue; }
    if (pc === SYMS.GetGScreen) { C.R[A0] = GSCR | 0; retBare(); continue; }
    if (pc === SYMS.GPanel_GetChild) { C.R[A0] = (children.get(`${C.R[A0] >>> 0}:${C.R[D0] >>> 0}`) ?? 0) | 0; simRet(0, 0); continue; }
    if (pc === SYMS.CreateInstance) {
      log.gui++;
      const desc = C.R[A1] >>> 0, rp = M.ld32((desc + 4) >>> 0), w = nextWidget;
      nextWidget += 0x100;
      log.created.push({ cls: C.R[D0] >>> 0, id: M.ld16((desc + 2) >>> 0), rect: [0, 2, 4, 6].map((k) => M.ld16(rp + k)), w, parent: C.R[D1] >>> 0 });
      widgetId.set(w, M.ld16((desc + 2) >>> 0));
      C.R[A0] = w | 0; simRet(0xb0, 24); continue;
    }
    if (pc === SYMS.GPanel_AddChild) { log.gui++; children.set(`${C.R[A0] >>> 0}:${widgetId.get(C.R[A1] >>> 0)}`, C.R[A1] >>> 0); simRet(0x20, 8); continue; }
    if (pc === SYMS.GControl_OnCreate) { log.gui++; simRet(0, 0); continue; }
    if (pc === SYMS.GetEffFocalHalfMm) { C.R[D0] = state.fl2 ?? 38; simRet(0x20, 8); continue; }
    if (pc === SYMS.PROP_GET) { C.R[D0] = state.av ?? 392; simRet(0xc0, 12); continue; }
    if (pc === SYMS.AvToF256) { C.R[D0] = state.n256 ?? ((C.R[D0] >>> 0) === 1194 ? 1280 : 435); simRet(0, 4); continue; }
    if (pc === SYMS.SetText8013) { log.gui++; log.texts[C.R[A0] >>> 0] = readUtf16(C.R[A1] >>> 0); simRet(0, 0); continue; }
    if (pc === SYMS.SetHandle) {
      log.gui++;
      const h = C.R[A1] >>> 0, rec = M.ld32(h) >>> 0, bm = M.ld32((rec + 16) >>> 0) >>> 0;
      log.handles[C.R[A0] >>> 0] = { entry: C.R[D0] & 0xff, h, rec, w: M.ld16(rec + 2), hgt: M.ld16(rec + 4), size: M.ld32(rec + 12) >>> 0, img: decodeRle(bm) };
      log.seq.push({ op: 'handle', wid: C.R[A0] >>> 0, ...log.handles[C.R[A0] >>> 0] });
      C.R[A0] = 0; simRet(0, 0); continue;
    }
    if (pc === SYMS.SetVisible) { log.gui++; log.visible[C.R[A0] >>> 0] = C.R[D0] >>> 0; log.seq.push({ op: 'vis', wid: C.R[A0] >>> 0, v: C.R[D0] >>> 0 }); simRet(0xe0, 16); continue; }
    if (pc === SYMS.PHYALLOC) { log.alloc++; log.allocSize = C.R[D0] >>> 0; C.R[A0] = BUF | 0; simRet(0, 4); continue; }
    (globalThis.TR ??= []).push(pc); if (globalThis.TR.length > 40) globalThis.TR.shift();
    try { C.step(); } catch (e) { fault = `${e?.message ?? e} at pc ${(C.R[C.PC] >>> 0).toString(16)} after ${globalThis.TR.slice(-12).map((x) => x.toString(16)).join(" ")}`; break; }
    if (++steps > 3000000) { fault = 'step limit'; break; }
  }
  const kept = (C.R[D2] >>> 0) === 0x22334455 && (C.R[D3] >>> 0) === 0x55667788 && (C.R[A2] >>> 0) === 0x12345678 &&
    (C.R[A3] >>> 0) === REC && (C.R[C.SP] >>> 0) === SP0 && (C.R[D0] >>> 0) === 7;
  return { fault, kept, log };
}
function barErr(r, w, xf, xn, xr) {
  const hnd = r.log.handles[w];
  if (r.fault) return r.fault;
  if (!hnd || !hnd.img) return 'no bar bitmap';
  if (hnd.w !== BW || hnd.hgt !== H_BAR || hnd.img.w !== BW || hnd.img.h !== H_BAR) return `size ${hnd.w}x${hnd.hgt}`;
  const want = expected(xf, xn, xr), got = hnd.img.px, bad = want.findIndex((v, i) => v !== got[i]);
  return bad < 0 ? '' : `pixel ${bad % BW},${Math.floor(bad / BW)}: ${got[bad]} != ${want[bad]} (xf ${xf} xn ${xn} xr ${xr})`;
}
function barFor(r, w, s, fl2, n256) {
  const [near, far] = dof(s, fl2, n256);
  return barErr(r, w, pos(s), pos(near), far < 0 ? INF_X : pos(far));
}

console.log('== Distance-bar HUD (hud_dof_L6h.bin) om-emu verification ==');
const st = (o) => M.ld32((P + S + o) >>> 0) >>> 0;

setup(false);
const b0 = mem.snap();
const r1 = runEvent(0xf001);
check('1. before LOOKS.BIN: no writes, no calls, registers kept', r1.fault === null && r1.kept && r1.log.gui === 0 && mem.snap().equals(b0));

setup(true);
const b1 = mem.snap();
const r2a = runEvent(0xf001, { panelId: 3 }), r2b = runEvent(0x9718);
check('2. other panel or event: fast exit, only the saved event code written',
  r2a.fault === null && r2a.kept && r2a.log.gui === 0 && r2b.fault === null && r2b.kept && r2b.log.gui === 0 &&
  [...mem.snap()].every((v, i) => v === b1[i] || (i >= S + 68 && i < S + 72)));

setup(true, { dist: 3660 });
const b2 = mem.snap();
const r3 = runEvent(0xf001, { dist: 3660, fl2: 38, av: 1194 });
const W = r3.log.created.map((c) => c.w);
const labels = ['0', '5', '1', '2', '5', '5', '10', '30'];   // 0.5, 1, 2.5, 5, 10, 30
check('3. state zeroed and marked; one 8192-B buffer; 12 widgets (bar, ∞ over m, two ".", 8 labels) on Panel 10, IDs 496-507',
  r3.fault === null && r3.kept && st(120) === 0x42445548 && r3.log.alloc === 1 && r3.log.allocSize === 8192 && st(84) === BUF &&
  r3.log.created.length === 12 && r3.log.created.every((c, k) => c.id === 496 + k && c.parent === PANEL && st(4 + 4 * k) === c.w) &&
  r3.log.created[0].cls === 0x8003 && r3.log.created[1].cls === 0x8003 && r3.log.created[2].cls === 0x8003 && r3.log.created[3].cls === 0x8003 && r3.log.created.slice(4).every((c) => c.cls === 0x8013),
  r3.fault ?? '');
const dot = r3.log.handles[W[2]]?.img, dot2 = r3.log.handles[W[3]]?.img, inf = r3.log.handles[W[1]];
const cx = (k) => r3.log.created[k].rect[0];
const dotPx = [17,16,16,16,17, 16,5,4,5,16, 16,4,4,4,16, 16,5,4,5,16, 17,16,16,16,17].join();
check('3b. labels 0 5 1 2 5 5 10 30 set once (0.5, 1, 2.5, 5, 10, 30); ∞-over-m and both "." = our static records, each "." between its digits',
  labels.every((t, k) => r3.log.texts[W[4 + k]] === t) && inf?.w === eq('INF_W') && inf?.img?.w === eq('INF_W') && inf?.img?.h === eq('INF_H') &&
  dot?.px.join() === dotPx && dot2?.px.join() === dotPx && dot.w === 5 && dot.h === 5 &&
  cx(4) + 12 <= cx(2) + 1 && cx(2) + 5 <= cx(5) && cx(7) + 12 <= cx(3) + 1 && cx(3) + 5 <= cx(8),
  JSON.stringify(dot && { w: dot.w, h: dot.h, px: dot.px.join('') }));
const e3 = barFor(r3, W[0], 3660, 38, 1280);
check('3c. 3660 mm @ 19 mm f/5.0: bar bitmap 400x12 pixel-exact; all 12 shown', !e3 && W.every((w) => r3.log.visible[w] === 1) && st(72) === 4, e3);
// the bar's first image is our 1 x 1 transparent placeholder (not stock image 1147, the mode letter P), set at
// creation, before the render's handle and before anything is shown
const barSeq = r3.log.seq.filter((e) => e.wid === W[0]), firstVis = r3.log.seq.findIndex((e) => e.op === 'vis');
const ph = barSeq[0], phAt = r3.log.seq.indexOf(ph);
check('3d. bar created on a 1x1 transparent placeholder, then render\'s handle; both before any widget is shown',
  ph?.op === 'handle' && ph.w === 1 && ph.hgt === 1 && ph.img?.w === 1 && ph.img?.h === 1 && ph.img.px.every((c) => c === 0) &&
  barSeq[1]?.op === 'handle' && barSeq[1].w === BW && phAt < firstVis && r3.log.seq.indexOf(barSeq[1]) < firstVis,
  JSON.stringify(barSeq.slice(0, 2).map((e) => e.op === 'handle' ? { w: e.w, h: e.hgt, clear: e.img?.px?.every((c) => c === 0) } : e)));

const r4 = runEvent(0xf001, { dist: 3660, fl2: 38, av: 1194 });
check('4. unchanged: no calls', r4.fault === null && r4.kept && r4.log.gui === 0 && r4.log.alloc === 0);

const r5 = runEvent(0xf001, { dist: 1000, fl2: 50, av: 392 });
const e5 = barFor(r5, W[0], 1000, 50, 435);
check('5. 1 m @ 25 mm f/1.7: the other buffer (new handle), pixel-exact',
  !e5 && r5.log.handles[W[0]] && r5.log.handles[W[0]].h !== r3.log.handles[W[0]].h, e5);

const cases = [[250, 38, 435], [500, 24, 435], [2000, 50, 1280], [8000, 34, 2048], [30000, 38, 1280], [100000, 38, 1280],
  [0xffffffff, 38, 1280], [400, 200, 1024], [12000, 120, 4096]];
const bad = [];
for (const [s, fl2, n] of cases) {
  const r = runEvent(0xf001, { dist: s, fl2, av: 1000 + s % 7, n256: n });
  const e = barFor(r, W[0], s, fl2, n);
  if (e) bad.push(`${s} mm fl2 ${fl2} N ${n}: ${e}`);
}
check('6. nine more cases (0.25 m .. infinity, 12-100 mm, f/1.7-f/16): pixel-exact', bad.length === 0, bad.join('; '));

const r6 = runEvent(0xf001, { dist: 5000, fl2: 38, av: 77, n256: 0 });
const e6 = barErr(r6, W[0], pos(5000), pos(5000), pos(5000));
check('6b. aperture unknown: focus mark only, no DoF span', !e6, e6);

const r7 = runEvent(0xf001, { lensNull: true });
check('7. no lens record: all 12 hidden', r7.fault === null && r7.kept && W.every((w) => r7.log.visible[w] === 0));

const r7b = runEvent(0xf001, { lensNull: false, dist: 2000, fl2: 38, av: 1194 });
const e7b = barFor(r7b, W[0], 2000, 38, 1280);
check('7b. electronic lens back: bar drawn and all 12 shown', r7b.fault === null && r7b.kept && !e7b && W.every((w) => r7b.log.visible[w] === 1), r7b.fault ?? e7b);
const r7c = runEvent(0xf001, { connected: false, dist: 2000, fl2: 38, av: 1194 });
check('7c. manual lens (connection flag 0, stale record with a distance): all 12 hidden, nothing drawn',
  r7c.fault === null && r7c.kept && W.every((w) => r7c.log.visible[w] === 0) && !r7c.log.handles[W[0]], r7c.fault ?? '');
const r7d = runEvent(0xf001, { connected: false, dist: 3000, fl2: 50, av: 392 });
check('7d. manual lens, focus/zoom/aperture words change: still no calls', r7d.fault === null && r7d.kept && r7d.log.gui === 0, r7d.fault ?? '');
const r7e = runEvent(0xf001, { connected: true, dist: 3000, fl2: 50, av: 392 });
const e7e = barFor(r7e, W[0], 3000, 50, 435);
check('7e. electronic lens reattached: bar drawn again, all 12 shown', r7e.fault === null && r7e.kept && !e7e && W.every((w) => r7e.log.visible[w] === 1), r7e.fault ?? e7e);

const r8 = runEvent(0xf001, { lensNull: false, dist: 1450, fl2: 38, av: 1194, panelPtr: 0x61a90000 });
const e8 = r8.log.created.length === 12 ? barFor(r8, r8.log.created[0].w, 1450, 38, 1280) : 'not created';
check('8. new panel elsewhere: 12 fresh widgets, no new buffer, bar drawn', r8.kept && !e8 && r8.log.alloc === 0, e8);
children.clear();
const r8b = runEvent(0xf001, { dist: 1450, fl2: 38, av: 1194, panelPtr: 0x61a90000 });
check('8b. new panel at the same address: detected via child 496, fresh widgets', r8b.fault === null && r8b.kept && r8b.log.created.length === 12);

const after = mem.snap(), outside = [];
for (let i = 0; i < 8192; i++) if (after[i] !== b2[i] && (i < S || i >= S + 124)) outside.push(i);
check('9. P writes strictly inside P+7360..7483', outside.length === 0, outside.slice(0, 4).join());

const pass = results.filter(Boolean).length;
console.log(`\n${pass}/${results.length} HUD checks passed`);
process.exit(pass === results.length ? 0 : 1);
