#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA om-emu verifier for the E-M5 II (0x1180, fw 4.1) Caduceus-port SD
// plugin layer (cc_stub.s .plug, notes/22) at ABI v2 (notes/35 §4): header +
// init + handler table, pl_dispatch fan-out, api_alloc. The firmware image is
// mapped READ-ONLY (K_ROM) on both the cached and uncached aliases, so any
// store into the loaded image faults the run (upstream E-P7 test 7a lesson).
// Heap blocks are writable RAM.
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const IMG = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/00_0100_40300020.cc.patched.bin'));
const MAN = JSON.parse(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/manifest.json'), 'utf8'));
const PLUGIN = fs.readFileSync(path.join(ROOT, 'plugin/build/PLUGIN.BIN'));
const LOOKS = fs.readFileSync(path.join(ROOT, 'caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN'));

const BASE = 0x60021020;
const BSS_LATCH = 0xa1c18afb, BSS_PACK_PTR = 0xa1c18afc;
const HLS_SITE = 0x606cd4a8, HLS_RESUME = 0x606cd4af, EV_HALF = 0x02000100;
const PL_API = parseInt(MAN.symbols.pl_api, 16);
const PL_DISPATCH = parseInt(MAN.symbols.pl_dispatch, 16);
const API_ALLOC = parseInt(MAN.symbols.api_alloc, 16);
const LOOKS_PATH = 'C:\\E118MOD\\LOOKS.BIN', PLUGIN_PATH = 'C:\\E118MOD\\PLUGIN.BIN';
const FW = {
  WAIT_EVENT: [0x602d4211, 0xf0, 0x54], PHYALLOC: [0x60023452, 0x00, 0x04], PHYFREE: [0x60023491, 0x00, 0x04],
  FOPEN: [0x6058c531, 0x00, 0x04], FREAD: [0x6058c6c3, 0xf0, 0x18], FSIZE: [0x6058ce3b, 0xf0, 0x2c],
  FCLOSE: [0x6058c53a, 0xb0, 0x10], PROP_GET: [0x60076bc6, 0xc0, 0x0c],
  NOTIFY: [0x602e7599, 0x00, 0x04],   // api_rec_Notify_Rec_Mode_Change (ap_post, notes/24)
};
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
const HEAP = [0xa15d2000, 0xa15d6000, 0xa15da000];  // P (LOOKS), B (plugin), alloc-scratch
const SP0 = 0x61a00000;
const SENT = { d2: 0x22222222, d3: 0x33333333, a2: 0x61a00800, a3: 0x61a00900 };
const PIC_MODE = 9;
// v2 hello plugin (plugin/test_plugin.s, linked at 0x40 == header size, so
// label == file offset): result at 0xd4, result2 at 0xe4, init at 0x40.
const RAN_OFF = 0xd4, RAN2_OFF = 0xe4, INIT_OFF = 0x40;
const SENTINEL = 0x61a01000;            // fake return PC for direct pl_dispatch calls
const SENTINEL2 = 0x61a01004;           // fake return PC for the api_alloc thunk
const GREEN = '\x1b[32m', RED = '\x1b[31m', RST = '\x1b[0m';
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? GREEN + 'PASS' : RED + 'FAIL'}${RST}] ${name}${detail ? ' ' + detail : ''}`);
}

function setup() {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(IMG, imgOff);
  M.markDirty(imgOff, IMG.length);
  const end = (BASE + IMG.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'img_u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
}
const cstr = (a) => { const o = []; for (let i = 0; i < 128; i++) { const b = M.ld8((a + i) >>> 0); if (!b) break; o.push(b); } return Buffer.from(o).toString('latin1'); };
function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0; let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  C.R[C.PC] = M.ld32((sp + frame) >>> 0) | 0; C.R[C.SP] = (sp + frame) | 0;
}

function run({ event = EV_HALF, sd = {}, oom = false, fopenFail = false, shortRead = null } = {}) {
  C.resetCpu(3000000);
  C.R[C.PC] = HLS_SITE | 0; C.R[C.SP] = SP0 | 0; C.R[C.PSW] = 0x800;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0; C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;
  const calls = []; let heapN = 0; const live = new Set(); let fp = null, fault = null, steps = 0;
  let pluginEntered = null, propArgs = null, uncachedExec = 0;
  const FPH = 0x61e09000;
  while (steps < 3000000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === HLS_RESUME) break;
    if (pc >= 0xa0000000 && pc < 0xc0000000) uncachedExec++;
    for (const b of HEAP) if (pc === ((b - 0x40000000) >>> 0) + INIT_OFF) pluginEntered = { at: pc, a0: C.R[A0] >>> 0, d0: C.R[D0] >>> 0 };
    const fw = Object.entries(FW).find(([, v]) => v[0] === pc);
    if (fw) {
      const [name, [, mask, frame]] = fw;
      if (name === 'WAIT_EVENT') { calls.push(name); C.R[D0] = event | 0; }
      else if (name === 'FSIZE') {
        const p = cstr(C.R[A0] >>> 0); calls.push(`FSIZE ${p}`);
        if (!(p in sd)) C.R[D0] = -1;
        else { M.st32(C.R[A1] >>> 0, 0); M.st32(C.R[D0] >>> 0, sd[p].length); C.R[D0] = 0; }
      } else if (name === 'PHYALLOC') {
        const sz = C.R[D0] >>> 0; calls.push(`PHYALLOC ${sz}`);
        if ((oom && heapN === 1) || sz > 16384 || heapN >= HEAP.length) C.R[A0] = 0;
        else { const b = HEAP[heapN++]; live.add(b); C.R[A0] = b | 0; }
      } else if (name === 'PHYFREE') {
        const b = C.R[A0] >>> 0; calls.push(`PHYFREE ${b.toString(16)}`);
        if (!live.delete(b)) { fault = `bad free ${b.toString(16)}`; break; }
      } else if (name === 'FOPEN') {
        const p = cstr(C.R[A0] >>> 0), m = cstr(C.R[A1] >>> 0); calls.push(`FOPEN ${p}`);
        if ((fopenFail && p === PLUGIN_PATH) || !(p in sd) || m !== 'r') C.R[A0] = 0; else { fp = p; C.R[A0] = FPH | 0; }
      } else if (name === 'FREAD') {
        const buf = C.R[A0] >>> 0, sz = C.R[D0] >>> 0, cnt = C.R[D1] >>> 0; calls.push('FREAD');
        if (!fp || (C.R[A1] >>> 0) !== FPH || sz !== 1) C.R[D0] = 0;
        else {
          const n = Math.min(cnt, sd[fp].length) - (shortRead === fp ? 1 : 0);
          for (let i = 0; i < n; i++) M.st8((buf + i) >>> 0, sd[fp][i]);
          C.R[D0] = n | 0;
        }
      } else if (name === 'FCLOSE') { calls.push('FCLOSE'); fp = null; C.R[D0] = 0; }
      else if (name === 'NOTIFY') calls.push('NOTIFY');
      else if (name === 'PROP_GET') {
        calls.push('PROP_GET'); propArgs = { d0: C.R[D0] >>> 0, d1: C.R[D1] >>> 0, a0: C.R[A0] >>> 0 };
        C.R[D0] = PIC_MODE;
      }
      simRet(mask, frame);
      continue;
    }
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @${(C.R[C.PC] >>> 0).toString(16)}`; break; }
    steps++;
  }
  const regsOk = (C.R[C.PC] >>> 0) === HLS_RESUME && (C.R[C.SP] >>> 0) === SP0 && (C.R[D0] >>> 0) === (event >>> 0) &&
    (C.R[D2] >>> 0) === SENT.d2 && (C.R[D3] >>> 0) === SENT.d3 && (C.R[A2] >>> 0) === SENT.a2 && (C.R[A3] >>> 0) === SENT.a3;
  return { fault, steps, regsOk, calls, live, pluginEntered, propArgs, uncachedExec, heapN };
}

// --- v2 packers: build raw PLUGIN.BIN blobs the same way plugin/pack.py does ---
// rawPlugin2(initCode, handlers): 64-B header, init at 64, handlers 4-aligned
// after it, 12-B table entries {event, fn, flags} at the end. fn = file offset.
function rawPlugin2(initCode = Buffer.from([0x80, 0x00, 0xf0, 0xfc]), handlers = []) {
  const segs = []; let pos = 64;
  segs.push({ off: pos, buf: initCode }); pos += initCode.length;
  pos = (pos + 3) & ~3;
  const table = [];
  for (const h of handlers) {
    table.push([h.ev, pos]);
    segs.push({ off: pos, buf: h.code }); pos += h.code.length;
    pos = (pos + 3) & ~3;
  }
  const tableOff = pos, size = tableOff + 12 * table.length;
  const b = Buffer.alloc(size);
  b.write('E118', 0, 'latin1');
  b.writeUInt16LE(2, 8); b.writeUInt16LE(0, 10);
  b.writeUInt32LE(0x11800401, 12);
  b.writeUInt32LE(size, 16);
  b.writeUInt32LE(64, 20);                       // code_offset
  b.writeUInt32LE(table.length, 24);
  b.writeUInt32LE(tableOff, 28);
  b.writeUInt32LE(64, 32);                       // init
  for (const s of segs) s.buf.copy(b, s.off);
  table.forEach(([ev, fn], i) => {
    b.writeUInt32LE(ev >>> 0, tableOff + 12 * i);
    b.writeUInt32LE(fn >>> 0, tableOff + 12 * i + 4);
  });
  b.writeUInt32LE(zlib.crc32(b.subarray(8)) >>> 0, 4);
  return b;
}
// Mutate the real PLUGIN.BIN (optionally re-CRC so the header checks still pass).
function mutPlugin(f, recrc = true) {
  const b = Buffer.from(PLUGIN); f(b);
  if (recrc) b.writeUInt32LE(zlib.crc32(b.subarray(8)) >>> 0, 4); return b;
}
const P = HEAP[0], B = HEAP[1];
const st = () => ({ try: M.ld32(P + 8160) >>> 0, b: M.ld32(P + 8164) >>> 0, ready: M.ld32(P + 8168) >>> 0 });
const E11T = 0x54313145, E11K = 0x4b313145, RAN1 = 0x314e4152, HND1 = 0x31444e48;
const TBL_OFF = PLUGIN.readUInt32LE(28), HND_FN = PLUGIN.readUInt32LE(TBL_OFF + 4);

// Enter pl_dispatch directly (as a dispatcher stub would): ret PC at (sp),
// d0 = event, d1 = P, sentinels in d2/d3/a2/a3. Phase 1 loads the plugin via
// the normal half-press path first.
function runDispatch(event, { sd = { [LOOKS_PATH]: LOOKS, [PLUGIN_PATH]: PLUGIN }, plugin = PLUGIN } = {}) {
  setup();                       // fresh memory: no stale try-mark / P+8164 B
  const r0 = run({ sd });
  if (r0.fault) return { ...r0, disp: null };
  C.R[C.PC] = PL_DISPATCH | 0; C.R[C.SP] = SP0 | 0; C.R[C.PSW] = 0x800;
  M.st32(SP0, SENTINEL);
  C.R[D0] = event | 0; C.R[D1] = P | 0;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0; C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;
  let fault = null, steps = 0, uncachedExec = 0, handlerEntered = null;
  const tOff = plugin.readUInt32LE(28);
  const cachedH = ((B - 0x40000000) >>> 0) + (plugin.readUInt32LE(tOff + 4) >>> 0);
  while (steps < 100000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === SENTINEL) break;
    if (pc >= 0xa0000000 && pc < 0xc0000000) uncachedExec++;
    if (pc === cachedH) handlerEntered = { at: pc, a0: C.R[A0] >>> 0, d0: C.R[D0] >>> 0, d1: C.R[D1] >>> 0 };
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @${pc.toString(16)}`; break; }
    steps++;
  }
  const regsOk = (C.R[C.PC] >>> 0) === SENTINEL && (C.R[C.SP] >>> 0) === SP0 &&
    (C.R[D0] >>> 0) === (event >>> 0) &&
    (C.R[D2] >>> 0) === SENT.d2 && (C.R[D3] >>> 0) === SENT.d3 &&
    (C.R[A2] >>> 0) === SENT.a2 && (C.R[A3] >>> 0) === SENT.a3;
  return { fault, steps, regsOk, uncachedExec, handlerEntered, calls: r0.calls, live: r0.live };
}

// Direct call into the api_alloc thunk (as a plugin would: `calls` wrote the
// ret PC at (sp)). Returns d0 and whether a PHYALLOC happened.
function runAlloc(size) {
  C.resetCpu(100000);
  C.R[C.PC] = API_ALLOC | 0; C.R[C.SP] = SP0 | 0; C.R[C.PSW] = 0x800;
  M.st32(SP0, SENTINEL2);
  C.R[D0] = size >>> 0;
  let phyalloc = null, fault = null, n = 0;
  while ((C.R[C.PC] >>> 0) !== SENTINEL2 && n++ < 100000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === FW.PHYALLOC[0]) {
      phyalloc = C.R[D0] >>> 0;
      C.R[A0] = HEAP[2] | 0;                 // third heap slot stands in for the alloc
      simRet(FW.PHYALLOC[1], FW.PHYALLOC[2]);
      continue;
    }
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @${pc.toString(16)}`; break; }
  }
  return { d0: C.R[D0] >>> 0, phyalloc, fault, sp: C.R[C.SP] >>> 0 };
}

console.log('== E-M5 II 4.1 Caduceus-port SD plugin layer, ABI v2 — om-emu real-ISA verification (image read-only) ==');
console.log(`  PLUGIN.BIN ${PLUGIN.length} B, init ${INIT_OFF}, table ${TBL_OFF} (${PLUGIN.readUInt32LE(24)} handler(s), fn ${HND_FN}), pl_api ${MAN.symbols.pl_api}, pl_dispatch ${MAN.symbols.pl_dispatch}, .plug ${MAN.plug_bytes} B in ${MAN.plug_claim.join('..')}`);

// 1. happy path: load + init
setup();
let r = run({ sd: { [LOOKS_PATH]: LOOKS, [PLUGIN_PATH]: PLUGIN } });
let s = st();
check('LOOKS + PLUGIN (v2): no fault (no store into the read-only image), regs/SP/d0 intact', !r.fault && r.regsOk, r.fault ?? `${r.steps} steps`);
check('call order: LOOKS load, auto pool switch (CC, ap_post), then PLUGIN fsize/alloc/open/read/close, plugin prop_get',
  r.calls.join('|') === ['WAIT_EVENT', `FSIZE ${LOOKS_PATH}`, 'PHYALLOC 8192', `FOPEN ${LOOKS_PATH}`, 'FREAD', 'FCLOSE',
    'PROP_GET', 'NOTIFY', `FSIZE ${PLUGIN_PATH}`, 'PHYALLOC 8192', `FOPEN ${PLUGIN_PATH}`, 'FREAD', 'FCLOSE', 'PROP_GET'].join('|'), r.calls.join(' > '));
check('init entered via CACHED alias B-0x40000000+init_off with a0 = pl_api, d0 = B',
  r.pluginEntered && r.pluginEntered.at === ((B - 0x40000000) >>> 0) + INIT_OFF && r.pluginEntered.a0 === PL_API && r.pluginEntered.d0 === B,
  JSON.stringify(r.pluginEntered));
check('api_prop_get thunk: PROP_GET(d0=38017, d1=0, a0=0) and clean rets back into the plugin',
  r.propArgs && r.propArgs.d0 === 38017 && r.propArgs.d1 === 0 && r.propArgs.a0 === 0);
check('plugin ran: B+result = RAN1, PictureMode 9, api ptr, api word 0x00030002 (abi 2, 3 words)',
  M.ld32(B + RAN_OFF) >>> 0 === RAN1 && M.ld32(B + RAN_OFF + 4) === PIC_MODE && (M.ld32(B + RAN_OFF + 8) >>> 0) === PL_API &&
  (M.ld32(B + RAN_OFF + 12) >>> 0) === 0x00030002);
check('state in heap P only: try=E11T, B, ready=E11K; P and B both kept (B is code now)',
  s.try === E11T && s.b === B && s.ready === E11K && r.live.has(P) && r.live.has(B) && (M.ld32(BSS_PACK_PTR) >>> 0) === P);
check('no instruction fetched through the uncached alias', r.uncachedExec === 0, `${r.uncachedExec}`);
r = run({ sd: { [LOOKS_PATH]: LOOKS, [PLUGIN_PATH]: PLUGIN } });
check('second half-press: LOOKS latch + plugin try-mark -> no file I/O, plugin not re-run', !r.fault && r.regsOk && r.calls.join() === 'WAIT_EVENT');

// 2. pl_dispatch fan-out (v2): the LV-tick handler runs, registers preserved
const d = runDispatch(0x0000f001);
check('dispatch: LV tick 0xf001 -> handler runs (cached alias, a0=pl_api, d0=event, d1=P), clean ret, d2/d3/a2/a3/SP preserved',
  !d.fault && d.regsOk && d.handlerEntered && d.handlerEntered.a0 === PL_API && d.handlerEntered.d0 === 0xf001 && d.handlerEntered.d1 === P &&
  d.uncachedExec === 0, d.fault ?? `${d.steps} steps`);
check('dispatch: handler marker HND1 + event + P recorded in B+result2',
  M.ld32(B + RAN2_OFF) >>> 0 === HND1 && (M.ld32(B + RAN2_OFF + 4) >>> 0) === P && (M.ld32(B + RAN2_OFF + 8) >>> 0) === 0xf001,
  `${M.ld32(B + RAN2_OFF).toString(16)} ${M.ld32(B + RAN2_OFF + 4).toString(16)} ${M.ld32(B + RAN2_OFF + 8).toString(16)}`);
const d2 = runDispatch(0x000003d1);
check('dispatch: unknown event 0x3d1 -> no handler, registers preserved, clean ret',
  !d2.fault && d2.regsOk && !d2.handlerEntered, d2.fault ?? '');

// dispatch with a handler that clobbers d2,d3,a2,a3: dispatcher must restore
const CLOB_BLOB = Buffer.from(['fcceefbeadde', 'fccfbebafeca', 'fcde78563412', 'fcdff0debc9a', '8001', 'f0fc'].join(''), 'hex');
const clobPlugin = rawPlugin2(Buffer.from([0x80, 0x00, 0xf0, 0xfc]), [{ ev: 0x0000f001, code: CLOB_BLOB }]);
const dc = runDispatch(0x0000f001, { sd: { [LOOKS_PATH]: LOOKS, [PLUGIN_PATH]: clobPlugin }, plugin: clobPlugin });
check('dispatch: handler clobbering d2,d3,a2,a3 -> dispatcher restored them (defensive frame)',
  !dc.fault && dc.regsOk && dc.handlerEntered && dc.uncachedExec === 0, dc.fault ?? '');
const dn = runDispatch(0x0000f001, { sd: { [LOOKS_PATH]: LOOKS } });
check('dispatch with no plugin loaded (B = 0): silent, regs intact, clean ret',
  !dn.fault && dn.regsOk && !dn.handlerEntered, dn.fault ?? '');

// 3. rejections: plugin never entered, nothing marked ready, B freed (or never allocated)
function reject(name, opts, { allocated = true } = {}) {
  setup();
  const res = run(opts); const t = st();
  const freedOk = allocated ? !res.live.has(B) && res.calls.includes(`PHYFREE ${B.toString(16)}`) : !res.live.has(B);
  check(`reject: ${name}`, !res.fault && res.regsOk && !res.pluginEntered && t.ready !== E11K && t.try === E11T && freedOk &&
    res.live.has(P), res.fault ?? res.calls.slice(6).join(' > '));
}
const sdp = (b) => ({ sd: { [LOOKS_PATH]: LOOKS, [PLUGIN_PATH]: b } });
reject('no PLUGIN.BIN', { sd: { [LOOKS_PATH]: LOOKS } }, { allocated: false });
reject('CRC mismatch (payload bit flip)', sdp(mutPlugin((b) => { b[70] ^= 1; }, false)));
reject('bad magic', sdp(mutPlugin((b) => { b[0] ^= 0xff; })));
reject('ABI 1 (v1 file)', sdp(mutPlugin((b) => { b.writeUInt16LE(1, 8); })));
reject('ABI 3', sdp(mutPlugin((b) => { b.writeUInt16LE(3, 8); })));
reject('flags != 0', sdp(mutPlugin((b) => { b.writeUInt16LE(1, 10); })));
reject('wrong fw id (E-P7 / other body)', sdp(mutPlugin((b) => { b.writeUInt32LE(0x16afd95d, 12); })));
reject('size field != file size', sdp(mutPlugin((b) => { b.writeUInt32LE(b.length + 4, 16); })));
reject('file below 34 B', sdp(PLUGIN.subarray(0, 33)), { allocated: false });
reject('file above 8 KiB', sdp(Buffer.concat([PLUGIN, Buffer.alloc(8192)])), { allocated: false });
reject('fopen fails', { ...sdp(PLUGIN), fopenFail: true });
reject('short read', { ...sdp(PLUGIN), shortRead: PLUGIN_PATH });
reject('phyalloc OOM', { ...sdp(PLUGIN), oom: true }, { allocated: false });
// v2 table-bounds checks (CRC valid, so the reject must come from the new checks)
reject('handler_count > 16', sdp(mutPlugin((b) => { b.writeUInt32LE(17, 24); })));
reject('handler_table_off < 64', sdp(mutPlugin((b) => { b.writeUInt32LE(32, 28); })));
reject('handler table past end of file', sdp(mutPlugin((b) => { b.writeUInt32LE(PLUGIN.length - 4, 28); })));
reject('entry fn < 64', sdp(mutPlugin((b) => { b.writeUInt32LE(32, TBL_OFF + 4); })));
reject('entry fn >= size', sdp(mutPlugin((b) => { b.writeUInt32LE(PLUGIN.length, TBL_OFF + 4); })));
reject('init offset < 64', sdp(mutPlugin((b) => { b.writeUInt32LE(32, 32); })));
reject('init offset >= size', sdp(mutPlugin((b) => { b.writeUInt32LE(PLUGIN.length, 32); })));

// 3b. init-side declines: init ran, returned nonzero -> B kept (it has been code), not ready
function decline(name, blob, expectEntered = true) {
  setup();
  const res = run(sdp(blob));
  check(`decline: ${name}`, !res.fault && res.regsOk && res.live.has(B) && res.live.has(P) &&
    st().ready !== E11K && (expectEntered ? !!res.pluginEntered : !res.pluginEntered), res.fault ?? '');
}
decline('init returns 1', rawPlugin2(Buffer.from([0x80, 0x01, 0xf0, 0xfc])));
// init compares the build tag word and rejects on mismatch (firmware tag is ROM:
// this exercises the plugin-side fail-closed path; the mismatch itself is baked in)
decline('build-tag mismatch', rawPlugin2(Buffer.from(
  ['f82404', '71', 'fcc811111111', 'c904', '8000', 'f0fc', '8001', 'f0fc'].join(''), 'hex')));
// init that clobbers a2 (mov a0,a2 — breaking the author rule) but returns 0:
// the loader takes B from its own frame slot, so the right B still gets
// recorded and the ready mark is set (an ACCEPT case, not a decline).
setup();
{
  const res = run(sdp(rawPlugin2(Buffer.from([0x92, 0x80, 0x00, 0xf0, 0xfc]))));
  const t = st();
  check('accept: init clobbers a2 but returns 0 -> right B recorded, ready set',
    !res.fault && res.regsOk && res.pluginEntered && res.live.has(B) &&
    t.b === B && t.ready === E11K && (M.ld32(P + 8164) >>> 0) === B, res.fault ?? '');
}

// 4. gating
setup();
r = run({ sd: { [PLUGIN_PATH]: PLUGIN } });
check('no LOOKS.BIN (no P): plugin not attempted, stock resume', !r.fault && r.regsOk && !r.calls.some((c) => c.includes('PLUGIN')) && !r.pluginEntered);
setup();
r = run({ event: 0x04030020, sd: { [LOOKS_PATH]: LOOKS, [PLUGIN_PATH]: PLUGIN } });
check('non-half-press event: no loader, no plugin', !r.fault && r.regsOk && r.calls.join() === 'WAIT_EVENT');

// 5. api_alloc thunk (ABI v2 +12): d0 size -> d0 block, 0 over the cap
setup();
let al = runAlloc(4096);
check('api_alloc(4096): PHYALLOC(4096) called, block back in d0, clean ret, SP intact',
  !al.fault && al.phyalloc === 4096 && al.d0 === HEAP[2] && al.sp === SP0, al.fault ?? `d0 ${al.d0.toString(16)}`);
al = runAlloc(16384);
check('api_alloc(16384): at the cap -> allowed', !al.fault && al.phyalloc === 16384 && al.d0 === HEAP[2], al.fault ?? '');
al = runAlloc(20000);
check('api_alloc(20000): over the 16384 cap -> 0, no PHYALLOC call',
  !al.fault && al.d0 === 0 && al.phyalloc === null && al.sp === SP0, al.fault ?? '');

const pass = results.filter(Boolean).length;
console.log('================================================================');
console.log(`${pass}/${results.length} checks passed  ${pass === results.length ? GREEN + 'PLUGIN LAYER ABI v2 OM-EMU VERIFIED' : RED + 'FAILURES' + RST}`);
process.exit(pass === results.length ? 0 : 1);
