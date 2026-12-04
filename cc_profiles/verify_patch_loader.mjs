#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA om-emu verifier for the Track E v2 SD PATCH.BIN loader (notes/22),
// E-M5 II (0x1180) fw 4.1.
// Executes the linked loader bytes (patch_loader.s) inside the loader image
// (stock E-M5 II 4.1 + resident loader in the sec1->sec2 gap + HLS trigger,
// mapped writable at both the cached 0x60.. and uncached 0xa0.. aliases) against a simulated SD card, and checks that:
//   * a valid PATCH.BIN turns the image into the E-M5 II port image byte-for-byte
//     (plus the resident loader), chains into hls_hook and
//     loads LOOKS.BIN on the SAME half-press, frees its buffer, restores PSW
//     and every callee-saved register;
//   * every malformed / mismatched / out-of-window PATCH.BIN, missing file,
//     OOM, short read, non-half-press event and second half-press leaves the
//     image byte-identical and resumes stock.
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LOADER_IMG = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/00_0100_40300020.loader.patched.bin'));
const CAD_IMG = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/00_0100_40300020.cc.patched.bin'));
const PATCH = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/patch_loader/E118MOD/PATCH.BIN'));
const LOOKS = fs.readFileSync(path.join(ROOT, 'caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN'));

const MANIFEST = JSON.parse(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/patch_loader/manifest.json'), 'utf8'));
const PL_STATE = parseInt(MANIFEST.pl_state, 16);
const PL_BASE = parseInt(MANIFEST.pl_main[0], 16), PL_LEN = MANIFEST.pl_main[1];
const BASE = 0x60021020;
// After a rejected half-press the only byte that may change is the loader's state (1 = done-stock).
const LATCHED = Buffer.from(LOADER_IMG); LATCHED[PL_STATE - BASE] = 1;
const BSS_LATCH = 0xa1c18afb, BSS_PACK_PTR = 0xa1c18afc;
const HLS_SITE = 0x606cd4a8, HLS_RESUME = 0x606cd4af, EV_HALF = 0x02000100;
const GAP_LO = 0x603f8800;
const PATCH_PATH = 'C:\\E118MOD\\PATCH.BIN', LOOKS_PATH = 'C:\\E118MOD\\LOOKS.BIN';
const FW = {
  WAIT_EVENT: [0x602d4211, 0xf0, 0x54], PHYALLOC: [0x60023452, 0x00, 0x04],
  PHYFREE: [0x60023491, 0x00, 0x04], FOPEN: [0x6058c531, 0x00, 0x04],
  FREAD: [0x6058c6c3, 0xf0, 0x18], FSIZE: [0x6058ce3b, 0xf0, 0x2c], FCLOSE: [0x6058c53a, 0xb0, 0x10],
};
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
const HEAP = [0xa15d2000, 0xa15da000];   // successive phyalloc results (uncached)
const SP0 = 0x61a00000;
const SENT = { d2: 0x22222222, d3: 0x33333333, a2: 0x61a00800, a3: 0x61a00900, psw: 0x0800 };

const GREEN = '\x1b[32m', RED = '\x1b[31m', RST = '\x1b[0m';
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? GREEN + 'PASS' : RED + 'FAIL'}${RST}] ${name}${detail ? ' ' + detail : ''}`);
}

// Expected post-apply image: E-M5 II port image + resident loader (state = 2 applied).
const EXPECT = Buffer.from(CAD_IMG);
LOADER_IMG.copy(EXPECT, PL_BASE - BASE, PL_BASE - BASE, PL_BASE - BASE + PL_LEN);
EXPECT[PL_STATE - BASE] = 2;

let imgOff = 0;
function setup(img) {
  M.initMemory(64 << 20);
  imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(img, imgOff);
  M.markDirty(imgOff, img.length);
  const end = (BASE + img.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: end - 0x60020000, kind: M.K_RAM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'img_u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_RAM, off: M.DRAM_OFF + 0x20000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
}
const image = () => Buffer.from(M.U8.subarray(imgOff, imgOff + LOADER_IMG.length));
const cstr = (a) => { const o = []; for (let i = 0; i < 128; i++) { const b = M.ld8((a + i) >>> 0); if (!b) break; o.push(b); } return Buffer.from(o).toString('latin1'); };
const norm = (pc) => (pc >= 0x60000000 && pc < 0xc0000000) ? (((pc & 0x1fffffff) | 0x60000000) >>> 0) : pc;

function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  }
  C.R[C.PC] = M.ld32((sp + frame) >>> 0) | 0;
  C.R[C.SP] = (sp + frame) | 0;
}

// One HLS Wait_Event return, starting at `entry` (the site, or the shared entry).
function runEvent({ entry = HLS_SITE, event = EV_HALF, sd = {}, oom = false, fopenFail = false, shortRead = false, sizeHi = 0, fsizeOverride = null } = {}) {
  C.resetCpu(2000000);
  C.R[C.PC] = entry | 0; C.R[C.SP] = SP0 | 0; C.R[C.PSW] = SENT.psw;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0; C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;
  const calls = []; let heapN = 0; const live = new Set(); let fp = null, fault = null, steps = 0, minIE = 1, uncachedExec = 0;
  const FPH = 0x61e09000;
  while (steps < 2000000) {
    const rawPc = C.R[C.PC] >>> 0;
    if (rawPc >= 0xa0000000 && rawPc < 0xc0000000) uncachedExec++;
    const pc = norm(rawPc);
    if (pc === HLS_RESUME) break;
    if (!(C.R[C.PSW] & 0x800)) minIE = 0;
    const fw = Object.entries(FW).find(([, v]) => v[0] === pc);
    if (fw) {
      const [name, [, mask, frame]] = fw;
      if (name === 'WAIT_EVENT') { calls.push(name); C.R[D0] = event | 0; }
      else if (name === 'FSIZE') {
        const p = cstr(C.R[A0] >>> 0); calls.push(`FSIZE ${p}`);
        if (!(p in sd)) C.R[D0] = -1;
        else { M.st32(C.R[A1] >>> 0, sizeHi); M.st32(C.R[D0] >>> 0, fsizeOverride ?? sd[p].length); C.R[D0] = 0; }
      } else if (name === 'PHYALLOC') {
        const sz = C.R[D0] >>> 0; calls.push(`PHYALLOC ${sz}`);
        if (oom || sz > 16384 || heapN >= HEAP.length) C.R[A0] = 0;
        else { const b = HEAP[heapN++]; live.add(b); C.R[A0] = b | 0; }
      } else if (name === 'PHYFREE') {
        const b = C.R[A0] >>> 0; calls.push(`PHYFREE ${b.toString(16)}`);
        if (!live.delete(b)) { fault = `bad free ${b.toString(16)}`; break; }
      } else if (name === 'FOPEN') {
        const p = cstr(C.R[A0] >>> 0), m = cstr(C.R[A1] >>> 0); calls.push(`FOPEN ${p}`);
        if (fopenFail || !(p in sd) || m !== 'r') C.R[A0] = 0; else { fp = p; C.R[A0] = FPH | 0; }
      } else if (name === 'FREAD') {
        const buf = C.R[A0] >>> 0, sz = C.R[D0] >>> 0, cnt = C.R[D1] >>> 0; calls.push('FREAD');
        if (!fp || (C.R[A1] >>> 0) !== FPH || sz !== 1) C.R[D0] = 0;
        else {
          const data = sd[fp].subarray(0, Math.min(cnt, sd[fp].length) - (shortRead ? 1 : 0));
          for (let i = 0; i < data.length; i++) M.st8((buf + i) >>> 0, data[i]);
          C.R[D0] = data.length | 0;
        }
      } else if (name === 'FCLOSE') { calls.push('FCLOSE'); fp = null; C.R[D0] = 0; }
      simRet(mask, frame);
      continue;
    }
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @${(C.R[C.PC] >>> 0).toString(16)}`; break; }
    steps++;
  }
  const regsOk = norm(C.R[C.PC] >>> 0) === HLS_RESUME && (C.R[C.SP] >>> 0) === SP0 &&
    (C.R[D0] >>> 0) === (event >>> 0) && (C.R[D2] >>> 0) === SENT.d2 && (C.R[D3] >>> 0) === SENT.d3 &&
    (C.R[A2] >>> 0) === SENT.a2 && (C.R[A3] >>> 0) === SENT.a3 && (C.R[C.PSW] & 0x800) === 0x800;
  return { fault, steps, regsOk, calls, live, minIE, uncachedExec, resumedUncached: (C.R[C.PC] >>> 0) >= 0xa0000000 };
}

// ---- PATCH.BIN mutation helpers ------------------------------------------
function recs(blob) {
  const out = []; let p = 32;
  for (let i = 0; i < blob.readUInt16LE(6); i++) {
    const dst = blob.readUInt32LE(p), len = blob.readUInt16LE(p + 4), flags = blob.readUInt16LE(p + 6);
    out.push({ p, dst, len, flags });
    p = (p + 8 + (flags ? len : 2 * len) + 3) & ~3;
  }
  return out;
}
function fixCrc(b) {
  const crc = zlib.crc32(b.subarray(20), zlib.crc32(b.subarray(0, 16)));
  b.writeUInt32LE(crc >>> 0, 16); return b;
}
function mut(f, crc = true) { const b = Buffer.from(PATCH); f(b); return crc ? fixCrc(b) : b; }
const R = recs(PATCH);
const firstHook = R.find((r) => r.flags === 0);
const sec1 = R.find((r) => r.dst === 0x603f8128);

console.log('== Track E v2 SD PATCH.BIN loader (E-M5 II 4.1) — om-emu real-ISA verification ==');
console.log(`  PATCH.BIN ${PATCH.length} B, ${R.length} records; LOOKS.BIN ${LOOKS.length} B`);

// ---- 1. happy path --------------------------------------------------------
setup(LOADER_IMG);
let r = runEvent({ sd: { [PATCH_PATH]: PATCH, [LOOKS_PATH]: LOOKS } });
const img1 = image();
let ndiff = 0; for (let i = 0; i < img1.length; i++) if (img1[i] !== EXPECT[i]) ndiff++;
check('valid PATCH.BIN: no fault, stock resume, SP/d0/d2/d3/a2/a3 + PSW.IE restored', !r.fault && r.regsOk, r.fault ?? `${r.steps} steps`);
check('valid PATCH.BIN: image == E-M5 II port Tier 2 image byte-for-byte (+ resident loader, state=2)', ndiff === 0, `${ndiff} bytes differ`);
check('apply ran with PSW.IE masked', r.minIE === 0);
check('no instruction fetched through the uncached 0xa0.. alias (v1 crash suspect)', r.uncachedExec === 0, `${r.uncachedExec} uncached fetches`);
check('PATCH buffer freed; LOOKS.BIN buffer kept & published on the SAME half-press',
  !r.live.has(HEAP[0]) && r.live.has(HEAP[1]) && (M.ld32(BSS_PACK_PTR) >>> 0) === HEAP[1] && M.ld8(BSS_LATCH) === 1,
  `pack_ptr=0x${(M.ld32(BSS_PACK_PTR) >>> 0).toString(16)} calls=${r.calls.filter((c) => !c.startsWith('F')).join(',')}`);
check('call order: PATCH read/validated -> freed -> chained LOOKS load',
  r.calls.join('|') === ['WAIT_EVENT', `FSIZE ${PATCH_PATH}`, 'PHYALLOC 8192', `FOPEN ${PATCH_PATH}`, 'FREAD', 'FCLOSE',
    `PHYFREE ${HEAP[0].toString(16)}`, `FSIZE ${LOOKS_PATH}`, 'PHYALLOC 8192', `FOPEN ${LOOKS_PATH}`, 'FREAD', 'FCLOSE'].join('|'),
  r.calls.join(' > '));

// 1b. following events run the port hls_hook (fresh site) and via a stale site copy
const afterApply = image();
r = runEvent({ sd: { [PATCH_PATH]: PATCH, [LOOKS_PATH]: LOOKS } });
check('next half-press via rewritten site: hls_hook latch set -> no file I/O, clean resume',
  !r.fault && r.regsOk && r.calls.join() === 'WAIT_EVENT' && image().equals(afterApply));
r = runEvent({ entry: PL_BASE, sd: { [PATCH_PATH]: PATCH } });
check('stale I-cache site (jmp 0x60404000): resident loader state=2 forwards to hls_hook -> clean resume',
  !r.fault && r.regsOk && r.calls.join() === 'WAIT_EVENT' && image().equals(afterApply), r.fault ?? '');

// ---- 2. rejections: image must stay byte-identical, stock resume ----------
function firstDiff(a, b) {
  const d = []; for (let i = 0; i < a.length && d.length < 4; i++) if (a[i] !== b[i]) d.push(`0x${(BASE + i).toString(16)}:${a[i].toString(16)}!=${b[i].toString(16)}`);
  return d.join(' ');
}
function reject(name, opts) {
  setup(LOADER_IMG);
  const res = runEvent(opts);
  const same = image().equals(LATCHED);
  const leak = res.live.size === 0;
  check(`reject: ${name}`, !res.fault && res.regsOk && same && leak && M.ld32(BSS_PACK_PTR) === 0 && !res.resumedUncached,
    res.fault ?? (same ? (leak ? '' : 'buffer leaked') : `IMAGE MODIFIED ${firstDiff(image(), LATCHED)}`));
  return res;
}
const sdP = (b) => ({ sd: { [PATCH_PATH]: b, [LOOKS_PATH]: LOOKS } });
{ // positive control: re-CRC'd mutation of an unchecked reserved byte must still apply,
  // proving the rejections below fail on their own rule, not on a broken CRC helper.
  setup(LOADER_IMG);
  const res = runEvent(sdP(mut((b) => { b[24] = 0x5a; })));
  check('control: reserved-byte edit + recomputed CRC is accepted and applied',
    !res.fault && res.regsOk && image().equals(EXPECT));
}
reject('no PATCH.BIN on card', { sd: { [LOOKS_PATH]: LOOKS } });
reject('payload bit flip (CRC mismatch)', sdP(mut((b) => { b[sec1.p + 100] ^= 1; }, false)));
reject('bad magic', sdP(mut((b) => { b[0] ^= 0xff; })));
reject('version 2', sdP(mut((b) => { b.writeUInt16LE(2, 4); })));
reject('wrong fw id (other body / fw)', sdP(mut((b) => { b.writeUInt32LE(0x11804000, 8); })));
reject('size field != file size', sdP(mut((b) => { b.writeUInt32LE(b.length - 4, 12); })));
reject('count = 0', sdP(mut((b) => { b.writeUInt16LE(0, 6); })));
reject('count + 1 (truncated records)', sdP(mut((b) => { b.writeUInt16LE(R.length + 1, 6); })));
reject('count - 1 (trailing bytes)', sdP(mut((b) => { b.writeUInt16LE(R.length - 1, 6); })));
reject('hook orig[] != RAM (different firmware)', sdP(mut((b) => { b[firstHook.p + 8] ^= 0xff; })));
reject('hook retargeted into the loader gap', sdP(mut((b) => { b.writeUInt32LE(PL_BASE + 0x10, firstHook.p); })));
reject('hook retargeted into gap start', sdP(mut((b) => { b.writeUInt32LE(GAP_LO, firstHook.p); })));
reject('hook retargeted outside block 0', sdP(mut((b) => { b.writeUInt32LE(0x61200000, firstHook.p); })));
reject('hook len 17 (> 16)', sdP(mut((b) => { b.writeUInt16LE(17, firstHook.p + 4); })));
reject('cave record outside any cave', sdP(mut((b) => { b.writeUInt32LE(0x60500000, sec1.p); })));
reject('cave record crossing cave end', sdP(mut((b) => { b.writeUInt32LE(0x603f8800 - sec1.len + 4, sec1.p); })));
reject('cave record dst+len wraps 2^32', sdP(mut((b) => { b.writeUInt32LE(0xfffffff8, sec1.p); })));
reject('unknown record flags', sdP(mut((b) => { b.writeUInt16LE(2, firstHook.p + 6); })));
reject('shared entry not hls_hook (first byte changed)', sdP(mut((b) => { b[sec1.p + 8] ^= 0xff; })));
reject('shared entry record missing (sec1 record moved +4)', sdP(mut((b) => { b.writeUInt32LE(0x603f812c, sec1.p); })));
reject('file larger than 8 KiB', { ...sdP(PATCH), fsizeOverride: 8193 });
reject('file smaller than minimum', { ...sdP(PATCH), fsizeOverride: 40 });
reject('size_hi != 0', { ...sdP(PATCH), sizeHi: 1 });
reject('scheap_phyalloc OOM', { ...sdP(PATCH), oom: true });
reject('fopen fails', { ...sdP(PATCH), fopenFail: true });
reject('short read', { ...sdP(PATCH), shortRead: true });
setup(CAD_IMG);
{ // PATCH.BIN against the Caduceus image itself (site already hls_hook): loader never runs; hls_hook does.
  const res = runEvent({ sd: { [PATCH_PATH]: PATCH, [LOOKS_PATH]: LOOKS } });
  check('Caduceus-only image ignores PATCH.BIN (site is hls_hook, not the loader)',
    !res.fault && res.regsOk && !res.calls.some((c) => c.includes('PATCH')) && image().equals(CAD_IMG));
}

// ---- 3. latch / event gating ----------------------------------------------
setup(LOADER_IMG);
r = runEvent({ event: 0x04030020, ...sdP(PATCH) });
check('non-half-press event: no file I/O, latch untouched, image unchanged',
  !r.fault && r.regsOk && r.calls.join() === 'WAIT_EVENT' && M.ld8(PL_STATE) === 0 && image().equals(LOADER_IMG));
r = runEvent({ sd: { [LOOKS_PATH]: LOOKS } });
const r2 = runEvent(sdP(PATCH));
check('one shot: after a failed first half-press, later PATCH.BIN is ignored until power-off',
  !r2.fault && r2.regsOk && r2.calls.join() === 'WAIT_EVENT' && image().equals(LATCHED));

const pass = results.filter(Boolean).length;
console.log('================================================================');
console.log(`${pass}/${results.length} checks passed  ${pass === results.length ? GREEN + 'PATCH LOADER OM-EMU VERIFIED' : RED + 'FAILURES'}${RST}`);
process.exit(pass === results.length ? 0 : 1);
