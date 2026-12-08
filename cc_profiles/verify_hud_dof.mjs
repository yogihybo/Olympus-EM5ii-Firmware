#!/usr/bin/env node
// Emulator verification for cc_profiles/build/hud_dof/hud_dof_L6h.bin: the focus / DoF HUD (notes/29 §11).
// Firmware calls are stubs that record what the HUD asks for; the HUD's own code runs on om-emu's real ISA.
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
const HUDBIN_PATH = path.join(REPO, 'firmware/hud/HUD.BIN');
const HUDBIN = fs.existsSync(HUDBIN_PATH) ? fs.readFileSync(HUDBIN_PATH) : null;
const BASE = 0x60021020, HOOK_ENTRY = 0x60d94af0, RESUME = 0x60bb43e3, PACK_PTR = 0xa1c18afc;
const SYMS = {
  EVENT_FILTER: 0x60cec1d1, GetGScreen: 0x60bdc5f1, GPanel_GetChild: 0x60bb9838, CreateInstance: 0x60bdc608,
  GPanel_AddChild: 0x60bb9761, GControl_OnCreate: 0x60bbb0c3, GetEffFocalHalfMm: 0x60175c01, PROP_GET: 0x60076bc6,
  AvToF256: 0x605d5d9d, SetVisible: 0x60cd8f7c, SetText8013: 0x60bef5d0, SetHandle: 0x60bf0827, SetIndex: 0x60bf05cb,
  FSIZE: 0x6058ce3b, PHYALLOC: 0x60023452, PHYFREE: 0x60023491, FOPEN: 0x6058c531, FREAD: 0x6058c6c3, FCLOSE: 0x6058c53a,
};
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, P = 0xa1700000, GSCR = 0x619bf8dc, BUF = 0xa1d00000;   // clear of the lens record at 0xa1c00608
const S = 7360, PANEL = 0x61a80000;
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? ' ' + detail : ''}`);
}
const readUtf16 = (a) => { let s = ''; for (let i = 0; i < 64; i++) { const c = M.ld16((a + 2 * i) >>> 0); if (!c) break; s += String.fromCharCode(c); } return s; };

let mem, hudFile = HUDBIN;
function setup(pack, opts = {}) {
  M.initMemory(96 << 20);
  const ramOff = M.DRAM_OFF + 0x1500000;
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  for (const [name, lo, size, off] of [['sec2', 0x60640000, 0x20000, 0x2600000], ['sec4', 0x60d80000, 0x40000, 0x2640000],
    ['gui_vt', 0x60e00000, 0x100000, 0x2700000]]) {
    M.addRegion({ name, base: lo, size, kind: M.K_ROM, off: M.DRAM_OFF + off });
    M.U8.set(IMG.subarray(lo - BASE, lo - BASE + size), M.DRAM_OFF + off);
  }
  M.markDirty(M.DRAM_OFF, 0x3500000);
  M.st32(PACK_PTR, pack ? P : 0);
  M.st16(0x615f7be0, 10);
  M.st32(0xa1c00608, 0xa1c00640);
  M.st32(0xa1c00640 + 12, opts.dist ?? 270);
  for (let i = 0; i < 8192; i += 4) M.st32(P + i, 0x5a5a5a5a);
  for (let i = S; i < S + 72; i += 4) M.st32(P + i, 0x20334142);   // camera: old heap bytes, not zeros
  hudFile = opts.noFile ? null : HUDBIN;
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
  if (state.dist !== undefined) M.st32(0xa1c00640 + 12, state.dist);
  const panelPtr = state.panelPtr ?? PANEL;
  M.st32(panelPtr, 0x60eb5ba0);
  M.st32(GSCR + 412, panelPtr);
  C.resetCpu(200000);
  C.R[C.SP] = SP0 | 0; C.R[C.PC] = HOOK_ENTRY | 0; C.R[A3] = REC | 0;
  C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0; C.R[A2] = 0x12345678 | 0;
  const log = { created: [], digits: {}, index: {}, handles: {}, visible: {}, gui: 0, files: [] };
  let fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== RESUME) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === SYMS.EVENT_FILTER) { M.st32(REC, 0); C.R[D0] = 7; simRet(0xb0, 168); continue; }
    if (pc === SYMS.GetGScreen) { C.R[A0] = GSCR | 0; retBare(); continue; }
    if (pc === SYMS.GPanel_GetChild) { log.getChild = (log.getChild ?? 0) + 1; C.R[A0] = (children.get(`${C.R[A0] >>> 0}:${C.R[D0] >>> 0}`) ?? 0) | 0; simRet(0, 0); continue; }
    if (pc === SYMS.CreateInstance) {
      log.gui++;
      const desc = C.R[A1] >>> 0, rp = M.ld32((desc + 4) >>> 0), w = nextWidget;
      nextWidget += 0x100;
      log.created.push({ cls: C.R[D0] >>> 0, id: M.ld16((desc + 2) >>> 0), rect: [0, 2, 4, 6].map((k) => M.ld16(rp + k)), w, desc, parent: C.R[D1] >>> 0 });
      widgetId.set(w, M.ld16((desc + 2) >>> 0));
      C.R[A0] = w | 0; simRet(0xb0, 24); continue;
    }
    if (pc === SYMS.GPanel_AddChild) { log.gui++; children.set(`${C.R[A0] >>> 0}:${widgetId.get(C.R[A1] >>> 0)}`, C.R[A1] >>> 0); simRet(0x20, 8); continue; }
    if (pc === SYMS.GControl_OnCreate) { log.gui++; simRet(0, 0); continue; }
    if (pc === SYMS.GetEffFocalHalfMm) { C.R[D0] = state.fl2 ?? 38; simRet(0x20, 8); continue; }
    if (pc === SYMS.PROP_GET) { C.R[D0] = state.av ?? 392; simRet(0xc0, 12); continue; }
    if (pc === SYMS.AvToF256) { C.R[D0] = (C.R[D0] >>> 0) === 1194 ? 1280 : 435; simRet(0, 4); continue; }
    if (pc === SYMS.SetText8013) { log.gui++; log.digits[C.R[A0] >>> 0] = readUtf16(C.R[A1] >>> 0); simRet(0, 0); continue; }
    if (pc === SYMS.SetHandle) { log.gui++; (log.handles[C.R[A0] >>> 0] ??= {})[C.R[D0] & 0xff] = C.R[A1] >>> 0; C.R[A0] = 0; simRet(0, 0); continue; }
    if (pc === SYMS.SetIndex) { log.gui++; log.index[C.R[A0] >>> 0] = C.R[D0] & 0xff; simRet(0, 0); continue; }
    if (pc === SYMS.SetVisible) { log.gui++; log.visible[C.R[A0] >>> 0] = C.R[D0] >>> 0; simRet(0xe0, 16); continue; }
    if (pc === SYMS.FSIZE) {
      log.files.push('fsize:' + (() => { let s = ''; for (let i = 0; i < 40; i++) { const c = M.ld8((C.R[A0] + i) >>> 0); if (!c) break; s += String.fromCharCode(c); } return s; })());
      if (hudFile) { M.st32(C.R[A1] >>> 0, 0); M.st32(C.R[D0] >>> 0, hudFile.length); C.R[D0] = 0; } else C.R[D0] = -1;
      simRet(0xf0, 0x2c); continue;
    }
    if (pc === SYMS.PHYALLOC) { log.files.push('alloc:' + (C.R[D0] >>> 0)); C.R[A0] = BUF | 0; simRet(0, 4); continue; }
    if (pc === SYMS.PHYFREE) { log.files.push('free'); simRet(0, 4); continue; }
    if (pc === SYMS.FOPEN) { log.files.push('open'); C.R[A0] = 0x1234; simRet(0, 4); continue; }
    if (pc === SYMS.FREAD) {
      const dst = C.R[A0] >>> 0, n = C.R[D1] >>> 0;
      for (let i = 0; i < n; i++) M.st8((dst + i) >>> 0, hudFile[i]);
      log.files.push('read:' + n); C.R[D0] = n; simRet(0xf0, 0x18); continue;
    }
    if (pc === SYMS.FCLOSE) { log.files.push('close'); simRet(0xb0, 0x10); continue; }
    try { C.step(); } catch (e) { fault = `${e?.message ?? e} at pc ${(C.R[C.PC] >>> 0).toString(16)}`; break; }
    if (++steps > 200000) { fault = 'step limit'; break; }
  }
  const kept = (C.R[D2] >>> 0) === 0x22334455 && (C.R[D3] >>> 0) === 0x55667788 && (C.R[A2] >>> 0) === 0x12345678 &&
    (C.R[A3] >>> 0) === REC && (C.R[C.SP] >>> 0) === SP0 && (C.R[D0] >>> 0) === 7;
  return { fault, kept, log };
}

console.log('== FD / DoF HUD (hud_dof_L6h.bin, image items + HUD.BIN) om-emu verification ==');
if (!HUDBIN) { console.log('firmware/hud/HUD.BIN missing: run python -I tools/make_hud_bin.py'); process.exit(1); }
const st = (o) => M.ld32((P + S + o) >>> 0) >>> 0;

setup(false);
const b0 = mem.snap();
const r1 = runEvent(0xf001);
check('1. before LOOKS.BIN: no writes, no calls, registers kept', r1.fault === null && r1.kept && r1.log.gui === 0 && !r1.log.files.length && mem.snap().equals(b0));

setup(true);
const b1 = mem.snap();
const r2a = runEvent(0xf001, { panelId: 3 }), r2b = runEvent(0x9718);
check('2. other panel or event: fast exit, only the saved event code written',
  r2a.fault === null && r2a.kept && r2a.log.gui === 0 && r2b.fault === null && r2b.kept && r2b.log.gui === 0 && !r2b.log.files.length &&
  [...mem.snap()].every((v, i) => v === b1[i] || (i >= S + 44 && i < S + 48)));
const r2c = runEvent(0xf001, { panelId: 10 });
check('2c. first live-view tick zeroes the state block and marks it "HUDS"', r2c.fault === null && M.ld32((P + S + 68) >>> 0) >>> 0 === 0x53445548);

setup(true, { noFile: true });
const r0 = runEvent(0xf001), r0b = runEvent(0xf001);
check('2b. no HUD.BIN: tried once, nothing created, no further file calls', r0.fault === null && r0.kept && r0.log.created.length === 0 &&
  r0.log.files.length === 1 && r0b.log.files.length === 0 && r0b.log.created.length === 0 && st(64) === 2);

setup(true, { dist: 270 });
const b2 = mem.snap();
const r3 = runEvent(0xf001, { dist: 270, fl2: 38, av: 392 });
const n = HUDBIN.readUInt32LE(4), W = r3.log.created.map((c) => c.w), hdl = (i) => (BUF + 8 + 4 * i) >>> 0;
const fixups = [...Array(n).keys()].every((i) => {
  const rec = (BUF + 8 + 4 * n + 20 * i) >>> 0;
  return M.ld32(hdl(i)) >>> 0 === rec && M.ld32((rec + 16) >>> 0) >>> 0 === (BUF + HUDBIN.readUInt32LE(8 + 4 * n + 20 * i + 16)) >>> 0;
});
const want = [[0x8003, 496, [100, 233, 64, 22]], [0x8013, 497, [100, 254, 72, 24]], [0x8003, 498, [100, 275, 64, 22]],
  [0x8003, 499, [100, 307, 64, 22]], [0x8013, 500, [100, 328, 72, 24]], [0x8003, 501, [100, 349, 64, 22]]];
const made = r3.log.created.length === 6 && want.every(([cls, id, rect], k) => {
  const c = r3.log.created[k];
  return c.cls === cls && c.id === id && c.rect.join() === rect.join() && c.parent === PANEL && st(4 + 4 * k) === c.w;
});
const H = r3.log.handles;
const handlesOk = H[W[0]]?.[0] === hdl(0) && H[W[3]]?.[0] === hdl(1) && [0, 1, 2, 3, 4].every((k) => H[W[2]]?.[k] === hdl(2 + k) && H[W[5]]?.[k] === hdl(2 + k)) &&
  !H[W[1]] && !H[W[4]];
check('3. HUD.BIN loaded once (fsize, alloc 4096, open, read, close), records and handle words fixed up',
  r3.fault === null && r3.kept && r3.log.files.join() === `fsize:C:\\E118MOD\\HUD.BIN,alloc:4096,open,read:${HUDBIN.length},close` && fixups && st(60) === BUF && st(64) === 1);
check('3b. six widgets (image / digits / image x 2), IDs 496-501, layout; handles: FD, DoF, units mm..inf', made && handlesOk);
check('3c. 270 mm @ 19 mm f/1.7: "27.0" cm (index 1), DoF "9" mm (index 0), all shown',
  r3.log.digits[W[1]] === '27.0' && r3.log.index[W[2]] === 1 && r3.log.digits[W[4]] === '9' && r3.log.index[W[5]] === 0 &&
  W.every((w) => r3.log.visible[w] === 1) && st(48) === 4, JSON.stringify([r3.log.digits, r3.log.index]));

const r4 = runEvent(0xf001, { dist: 270, fl2: 38, av: 392 });
check('4. unchanged: no file, create, text, index or visibility calls', r4.fault === null && r4.kept && r4.log.gui === 0 && !r4.log.files.length);

const r5 = runEvent(0xf001, { dist: 3660, fl2: 38, av: 1194 });
check('5. 3660 mm @ 19 mm f/5.0: "3.66" m, DoF "12.9" m', r5.fault === null && r5.log.digits[W[1]] === '3.66' && r5.log.index[W[2]] === 2 &&
  r5.log.digits[W[4]] === '12.9' && r5.log.index[W[5]] === 2, JSON.stringify([r5.log.digits, r5.log.index]));

const r6 = runEvent(0xf001, { dist: 0xffffffff, fl2: 38, av: 1194 });
check('6. infinity: empty value, "inf" unit (index 4) for FD and DoF', r6.fault === null && r6.log.digits[W[1]] === '' && r6.log.index[W[2]] === 4 &&
  r6.log.digits[W[4]] === '' && r6.log.index[W[5]] === 4);

const cases = [[99, '99', 0], [250, '25.0', 1], [999, '99.9', 1], [1404, '1.40', 2], [9995, '10.0', 2], [12345, '12.3', 2], [450400, '450', 2],
  [999500, '1.00', 3], [1234567, '1.23', 3], [4294967294, '4290', 3]];
const bad = [];
for (const [mm, v, u] of cases) {
  const r = runEvent(0xf001, { dist: mm, fl2: 38, av: 1194 });
  if (r.fault || r.log.digits[W[1]] !== v || r.log.index[W[2]] !== u) bad.push(`${mm}: ${JSON.stringify([r.log.digits[W[1]], r.log.index[W[2]]])} ${r.fault ?? ''}`);
}
check('6b. formatting as fenykl (99 mm .. 4290 km) with the unit index', bad.length === 0, bad.join('; '));

const r7 = runEvent(0xf001, { lensNull: true });
check('7. no lens: all six hidden', r7.fault === null && r7.kept && W.every((w) => r7.log.visible[w] === 0));

const r8 = runEvent(0xf001, { lensNull: false, dist: 1450, fl2: 38, av: 1194, panelPtr: 0x61a90000 });
check('8. new panel elsewhere: six fresh widgets with handles, no new file load', r8.fault === null && r8.kept && r8.log.created.length === 6 &&
  !r8.log.files.length && r8.log.handles[r8.log.created[2].w]?.[4] === hdl(6) && r8.log.digits[r8.log.created[1].w] === '1.45');
children.clear();
const r8b = runEvent(0xf001, { dist: 1450, fl2: 38, av: 1194, panelPtr: 0x61a90000 });
check('8b. new panel at the same address: detected via child 496, fresh widgets', r8b.fault === null && r8b.kept && r8b.log.created.length === 6);

const after = mem.snap(), outside = [];
for (let i = 0; i < 8192; i++) if (after[i] !== b2[i] && (i < S || i >= S + 72)) outside.push(i);
check('9. P writes strictly inside P+7360..7431', outside.length === 0, outside.slice(0, 4).join());

const pass = results.filter(Boolean).length;
console.log(`\n${pass}/${results.length} HUD checks passed`);
process.exit(pass === results.length ? 0 : 1);
