#!/usr/bin/env node
// Emulator verification for cc_profiles/build/hud_dof/hud_dof_L6h.bin (stacked FD & DoF HUD overlay).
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
const BASE = 0x60021020;
const HOOK_ENTRY = 0x60d94af0;
const RESUME = 0x60bb43e3;
const PACK_PTR = 0xa1c18afc;

const SYMS = {
  EVENT_FILTER: 0x60cec1d1,
  GetGScreen: 0x60bdc5f1,
  GPanel_GetChild: 0x60bb9838,
  CreateInstance: 0x60bdc608,
  GPanel_AddChild: 0x60bb9761,
  GControl_OnCreate: 0x60bbb0c3,
  GetEffFocalHalfMm: 0x60175c01,
  PROP_GET: 0x60076bc6,
  AvToF256: 0x605d5d9d,
  TEXT_SETTER: 0x60bf4071,
  SetVisible: 0x60cd8f7c,
};

const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, P = 0xa1700000;
const GSCR = 0x619bf8dc;
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? ' ' + detail : ''}`);
}

function readUtf16(addr) {
  let s = '';
  for (let i = 0; i < 64; i++) {
    const ch = M.ld16((addr + 2 * i) >>> 0);
    if (ch === 0) break;
    s += String.fromCharCode(ch);
  }
  return s;
}

let mem;
function setup(pack, opts = {}) {
  M.initMemory(96 << 20);
  const ramOff = M.DRAM_OFF + 0x1500000, imgOff = M.DRAM_OFF + 0x2600000;
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'sec4_rom', base: 0x60d80000, size: 0x40000, kind: M.K_ROM, off: imgOff });
  M.markDirty(M.DRAM_OFF, 0x3500000);
  M.U8.set(IMG.subarray(0x60d80000 - BASE, 0x60dc0000 - BASE), imgOff);
  // the GUI vtables (Panel 10 0x60eb5ba0): read-only, so the panel's real Invalidate slot is used
  const vtOff = M.DRAM_OFF + 0x2700000;
  M.addRegion({ name: 'gui_vt', base: 0x60e00000, size: 0x100000, kind: M.K_ROM, off: vtOff });
  M.U8.set(IMG.subarray(0x60e00000 - BASE, 0x60f00000 - BASE), vtOff);

  M.st32(PACK_PTR, pack ? P : 0);
  M.st16(0x615f7be0, opts.panelId ?? 10);
  M.st32(0xa1c00608, opts.lensNull ? 0 : 0xa1c00640);
  if (!opts.lensNull) M.st32(0xa1c00640 + 12, opts.dist ?? 270);

  for (let i = 0; i < 8192; i += 4) M.st32(P + i, 0x5a5a5a5a);
  for (let i = 7360; i < 7424; i += 4) M.st32(P + i, 0);
  mem = { snap: () => Buffer.from(M.U8.subarray(ramOff + (P - 0xa1500000), ramOff + (P - 0xa1500000) + 8192)) };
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

function retBare() {
  C.R[C.PC] = C.R[C.MDR] | 0;
}

const REC = 0x61900000, SP0 = 0x61a00000;
let nextWidget = 0x61b00100;
const children = new Map();          // `${panel}:${id}` -> widget, as GPanel_AddChild attached them
const widgetId = new Map();

function runEvent(code, state = {}) {
  M.st32(REC, code);
  if (state.panelId !== undefined) M.st16(0x615f7be0, state.panelId);
  if (state.lensNull !== undefined) M.st32(0xa1c00608, state.lensNull ? 0 : 0xa1c00640);
  if (state.dist !== undefined) M.st32(0xa1c00640 + 12, state.dist);

  const panelPtr = state.panelPtr ?? 0x61a80000;
  if (panelPtr) M.st32(panelPtr, state.panelVtable ?? 0x60eb5ba0);
  M.st32(GSCR + 412, panelPtr);                 // GScreen current panel (camera: Panel 10 here)

  C.resetCpu(200000);
  C.R[C.SP] = SP0 | 0;
  C.R[C.PC] = HOOK_ENTRY | 0;
  C.R[A3] = REC | 0;
  C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0; C.R[A2] = 0x12345678 | 0;

  const log = { created: [], texts: {}, visible: {}, guiCalls: 0 };
  let fault = null, steps = 0;

  while ((C.R[C.PC] >>> 0) !== RESUME) {
    const pc = C.R[C.PC] >>> 0;
    // the real filter may consume the record: clear it so the hook must use the code saved before the call
    if (pc === SYMS.EVENT_FILTER) { M.st32(REC, 0); C.R[D0] = 7; simRet(0xb0, 168); continue; }
    if (pc === SYMS.GetGScreen) { C.R[A0] = GSCR | 0; retBare(); continue; }
    if (pc === SYMS.GPanel_GetChild) {
      log.guiCalls++;
      const par = C.R[A0] >>> 0, cid = C.R[D0] >>> 0;
      C.R[A0] = (children.get(`${par}:${cid}`) ?? 0) | 0;
      simRet(0, 0); continue;
    }
    if (pc === SYMS.CreateInstance) {
      log.guiCalls++;
      const cls = C.R[D0] >>> 0, desc = C.R[A1] >>> 0;
      const id = M.ld16((desc + 2) >>> 0);
      const rp = M.ld32((desc + 4) >>> 0);
      const rect = [M.ld16(rp), M.ld16(rp + 2), M.ld16(rp + 4), M.ld16(rp + 6)];
      const w = nextWidget;
      nextWidget += 0x100;
      log.created.push({ cls, id, rect, w, desc });
      widgetId.set(w, id);
      C.R[A0] = w | 0;
      simRet(0xb0, 24); continue;
    }
    if (pc === SYMS.GPanel_AddChild) {
      log.guiCalls++;
      children.set(`${C.R[A0] >>> 0}:${widgetId.get(C.R[A1] >>> 0)}`, C.R[A1] >>> 0);
      simRet(0x20, 8); continue;
    }
    if (pc === SYMS.GControl_OnCreate) { log.guiCalls++; C.R[D0] = 1; simRet(0, 0); continue; }
    if (pc === SYMS.GetEffFocalHalfMm) { C.R[D0] = state.fl2 ?? 38; simRet(0x20, 8); continue; }
    if (pc === SYMS.PROP_GET) { C.R[D0] = state.av ?? 392; simRet(0xc0, 12); continue; }
    if (pc === SYMS.AvToF256) {
      const av = C.R[D0] >>> 0;
      C.R[D0] = av === 1194 ? 1280 : 435;
      simRet(0, 4); continue;
    }
    if (pc === SYMS.TEXT_SETTER) {
      log.guiCalls++;
      log.texts[C.R[A0] >>> 0] = readUtf16(C.R[A1] >>> 0);
      simRet(0xf0, 24); continue;
    }
    if (pc === 0x60bef5d0) {                       // digit widget (0x8013) SetText, vtable +0x240
      log.guiCalls++;
      (log.digits ??= {})[C.R[A0] >>> 0] = readUtf16(C.R[A1] >>> 0);
      simRet(0, 0); continue;
    }
    if (pc === SYMS.SetVisible) {
      log.guiCalls++;
      log.visible[C.R[A0] >>> 0] = C.R[D0] >>> 0;
      simRet(0xe0, 16); continue;
    }
    try { C.step(); } catch (e) { fault = e.message; break; }
    if (++steps > 80000) { fault = 'step limit'; break; }
  }

  const kept = (C.R[D2] >>> 0) === 0x22334455 && (C.R[D3] >>> 0) === 0x55667788 &&
    (C.R[A2] >>> 0) === 0x12345678 && (C.R[A3] >>> 0) === REC &&
    (C.R[C.SP] >>> 0) === SP0 && (C.R[D0] >>> 0) === 7;
  return { fault, kept, log, steps };
}

console.log('== FD / DoF HUD, hybrid (hud_dof_L6h.bin) om-emu verification ==');
const S = 7360, PANEL = 0x61a80000;
const st = (o) => M.ld32((P + S + o) >>> 0) >>> 0;

setup(false);
const b0 = mem.snap();
const r1 = runEvent(0xf001);
check('1. before LOOKS.BIN: no writes, no GUI calls, regs/d0/SP preserved',
  r1.fault === null && r1.kept && r1.log.guiCalls === 0 && mem.snap().equals(b0));

setup(true);
const b1 = mem.snap();
const r2a = runEvent(0xf001, { panelId: 3 });
const r2b = runEvent(0x9718, { panelId: 10 });
check('2. non-LV panel or other event: fast exit, only the saved event code written',
  r2a.fault === null && r2a.kept && r2a.log.guiCalls === 0 && r2b.fault === null && r2b.kept && r2b.log.guiCalls === 0 &&
  [...mem.snap()].every((v, i) => v === b1[i] || (i >= S + 44 && i < S + 48)));

setup(true, { dist: 270 });
const b2 = mem.snap();
const r3 = runEvent(0xf001, { dist: 270, fl2: 38, av: 392 });
const W = r3.log.created.map((c) => c.w);
const want3 = [[0x8010, 496, [100, 200, 72, 32]], [0x8013, 497, [100, 232, 72, 33]], [0x8013, 498, [100, 265, 72, 33]],
  [0x8010, 499, [100, 300, 72, 32]], [0x8013, 500, [100, 332, 72, 33]], [0x8013, 501, [100, 365, 72, 33]]];
const made = r3.log.created.length === 6 && want3.every(([cls, id, rect], k) => {
  const c = r3.log.created[k];
  return c.cls === cls && c.id === id && c.rect.join() === rect.join() && st(4 + 4 * k) === c.w;
});
const digitDesc = r3.log.created.filter((c) => c.cls === 0x8013).every((c) =>
  M.ld32((c.desc + 8) >>> 0) === 1 && M.ld16((c.desc + 16) >>> 0) === 2 && M.ld16((c.desc + 20) >>> 0) === 0x27);
check('3. 270 mm @ 19 mm f/1.7: 2 labels + 4 digit widgets (IDs 496-501, layout), "FD"/"DoF" once, 27.0 cm / 9 mm, shown',
  r3.fault === null && r3.kept && made && digitDesc && st(0) === PANEL &&
  r3.log.texts[W[0]] === 'FD' && r3.log.texts[W[3]] === 'DoF' &&
  r3.log.digits?.[W[1]] === '27.0' && r3.log.digits?.[W[2]] === 'cm' &&
  r3.log.digits?.[W[4]] === '9' && r3.log.digits?.[W[5]] === 'mm' &&
  W.every((w) => r3.log.visible[w] === 1) && st(48) === 4, JSON.stringify(r3.log.digits));

const r4 = runEvent(0xf001, { dist: 270, fl2: 38, av: 392 });
check('4. unchanged optics: no create, no text, no visibility calls',
  r4.fault === null && r4.kept && r4.log.created.length === 0 && !r4.log.digits &&
  Object.keys(r4.log.texts).length === 0 && Object.keys(r4.log.visible).length === 0);

const r5 = runEvent(0xf001, { dist: 3660, fl2: 38, av: 1194 });
check('5. camera point 3660 mm @ 19 mm f/5.0: 3.66 m, DoF 12.9 m; labels not set again',
  r5.fault === null && r5.kept && r5.log.digits?.[W[1]] === '3.66' && r5.log.digits?.[W[2]] === 'm' &&
  r5.log.digits?.[W[4]] === '12.9' && r5.log.digits?.[W[5]] === 'm' && Object.keys(r5.log.texts).length === 0,
  JSON.stringify(r5.log.digits));

const r6a = runEvent(0xf001, { dist: 5000, fl2: 38, av: 1194 });
const r6b = runEvent(0xf001, { dist: 0xffffffff, fl2: 38, av: 1194 });
check('6. hyperfocal (5.00 m, DoF inf) and infinity (inf / inf), empty unit',
  r6a.fault === null && r6b.fault === null && r6a.log.digits?.[W[1]] === '5.00' && r6a.log.digits?.[W[4]] === 'inf' &&
  r6a.log.digits?.[W[5]] === '' && r6b.log.digits?.[W[1]] === 'inf' && r6b.log.digits?.[W[2]] === '' &&
  r6b.log.digits?.[W[4]] === 'inf');

const fmtCases = [[99, '99', 'mm'], [250, '25.0', 'cm'], [999, '99.9', 'cm'], [1404, '1.40', 'm'], [9995, '10.0', 'm'],
  [12345, '12.3', 'm'], [450400, '450', 'm'], [999500, '1.00', 'km'], [1234567, '1.23', 'km'], [4294967294, '4290', 'km']];
const fmtBad = [];
for (const [mm, v, u] of fmtCases) {
  const r = runEvent(0xf001, { dist: mm, fl2: 38, av: 1194 });
  if (r.fault || r.log.digits?.[W[1]] !== v || r.log.digits?.[W[2]] !== u) fmtBad.push(`${mm}: ${JSON.stringify(r.log.digits)} ${r.fault ?? ''}`);
}
check('6b. FD formatting as fenykl (99 mm .. 4290 km, rounding and carry)', fmtBad.length === 0, fmtBad.join('; '));

const r7 = runEvent(0xf001, { lensNull: true });
check('7. no lens: all six widgets hidden', r7.fault === null && r7.kept && W.every((w) => r7.log.visible[w] === 0));

const r8 = runEvent(0xf001, { lensNull: false, dist: 1450, fl2: 38, av: 1194, panelPtr: 0x61a90000 });
check('8. Panel 10 recreated elsewhere: six fresh widgets, 1.45 m',
  r8.fault === null && r8.kept && r8.log.created.length === 6 && r8.log.digits?.[r8.log.created[1].w] === '1.45' &&
  r8.log.created.every((c) => r8.log.visible[c.w] === 1));

children.clear();
const r8b = runEvent(0xf001, { dist: 1450, fl2: 38, av: 1194, panelPtr: 0x61a90000 });
check('8b. new panel at the same address: detected via child 496, fresh widgets',
  r8b.fault === null && r8b.kept && r8b.log.created.length === 6);

const after = mem.snap();
const outside = [];
for (let i = 0; i < 8192; i++) if (after[i] !== b2[i] && (i < S || i >= S + 60)) outside.push(i);
check('9. P writes strictly inside P+7360..7419 (ROM mapped K_ROM)', outside.length === 0, outside.slice(0, 4).join());

const pass = results.filter(Boolean).length;
console.log(`\n${pass}/${results.length} HUD checks passed`);
process.exit(pass === results.length ? 0 : 1);
