#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA om-emu verifier for the self-contained Flash-to-Heap Extension Loader
// (flash_ext_loader.s + flash_ext_test.s).
//
// Maps the firmware image + loader READ-ONLY (K_ROM) on both cached (0x6...)
// and uncached (0xA...) aliases so any CPU store into image RAM faults.
// Runs the real sub_60073bd2 and its read dispatcher 0x6011da4b; only the mutex / log / idle
// helpers and the BML read below them (0x60072c8c) are stubbed, the latter with strict alignment
// and range checks, reading a patched block-0 tail at 0x41418000. Reaching the write (0x6011dad3)
// or erase (0x6011dced) branch of sub_60073bd2 is a fault in every case.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const EMU_DIR = [path.join(ROOT, 'om-emu'), path.join(ROOT, '..', 'om-emu')]
  .find(p => fs.existsSync(path.join(p, 'emu/src/core/mem.mjs')));
if (!EMU_DIR) throw new Error('om-emu checkout not found in ./om-emu or ../om-emu');
const M = await import(pathToFileURL(path.join(EMU_DIR, 'emu/src/core/mem.mjs')).href);
const C = await import(pathToFileURL(path.join(EMU_DIR, 'emu/src/core/cpu.mjs')).href);

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;

const IMG_STOCK = fs.readFileSync(path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin'));
const LOADER_BIN = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/flash_ext/loader.bin'));
const LOADER_META = JSON.parse(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/flash_ext/loader_meta.json'), 'utf8'));
const EXT_BIN = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/flash_ext/ext_test.bin'));
const EXT_META = JSON.parse(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/flash_ext/ext_meta.json'), 'utf8'));

const BASE = 0x60021020;
const FLASH_BASE = 0x40300020;
const EXT_FLASH_ADDR = 0x41418000;
const EXT_PAYLOAD_OFF = EXT_FLASH_ADDR - FLASH_BASE; // 0x1117FE0
const LOADER_ADDR = parseInt(LOADER_META.symbols.ext_load, 16);
const CALL_FN1_ADDR = parseInt(LOADER_META.symbols.ext_call_fn1, 16);
const RESULT_BOX_OFF = parseInt(EXT_META.symbols.result_box, 16);
const TAG_STR_OFF = parseInt(EXT_META.symbols.tag_str, 16);

const BSS_EXT_BASE = 0xa1c18af4;
const EXT_TRIED = 1;
// Bytes of others next to the state word (stock load bits, Preset MF, LOOKS.BIN latch and pointer): must not change
const NEIGHBOURS = [0xa1c18af0, 0xa1c18af8, 0xa1c18afc];

const FW = {
  PHYALLOC: [0x60023452, 0x00, 0x04],
  PHYFREE:  [0x60023491, 0x00, 0x04],
  BML_READ: [0x60072c8c, 0x80, 0x10], // ret [d2],16: d0 = size, a0 = flash, a1 = RAM, d1 = sub-mode 1
  MTX_WAIT: [0x60069606, 0xe0, 0x14],
  MTX_SIG:  [0x600696f9, 0xc0, 0x10],
  LOG:      [0x6006be17, 0x80, 0x08],
  IDLE:     [0x600226f7, 0x00, 0x04],
  ADDR_MAP: [0x6008095d, 0x80, 0x04],
  NAND_HW:  [0x60022759, 0x00, 0x00], // only on the write / erase branches
  PROP_GET: [0x60076bc6, 0xc0, 0x0c], // ret [d2,d3],12
};

// sub_60073bd2's write and erase branches
const FORBIDDEN = { 0x6011dad3: 'NAND WRITE', 0x6011dced: 'NAND ERASE' };

const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
const HEAP_SLOTS = [0xa15d2000, 0xa15d8000];
const SP0 = 0x61a00000;
const RET_SENTINEL = 0x61a01000;
const SENT = { d2: 0x22222222, d3: 0x33333333, a2: 0x61a00800, a3: 0x61a00900 };
const PIC_MODE = 9;

const GREEN = '\x1b[32m', RED = '\x1b[31m', RST = '\x1b[0m';
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? GREEN + 'PASS' : RED + 'FAIL'}${RST}] ${name}${detail ? ' ' + detail : ''}`);
}

function makeImage(extBytes) {
  const img = Buffer.from(IMG_STOCK);
  // Splice loader into aud cave at LOADER_ADDR
  LOADER_BIN.copy(img, LOADER_ADDR - BASE);
  // Splice extension blob into tail at EXT_PAYLOAD_OFF
  if (extBytes) extBytes.copy(img, EXT_PAYLOAD_OFF);
  return img;
}

function setupMem(img, { stale = false } = {}) {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(img, imgOff);
  M.markDirty(imgOff, img.length);
  const end = (BASE + img.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'img_u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  if (stale) { // the first heap slot's cached alias reads old bytes, as a stale D-cache line would
    const s = (HEAP_SLOTS[0] - 0x40000000) >>> 0, old = M.DRAM_OFF + 0x3800000;
    M.U8.fill(0xc5, old, old + 0x4000); M.markDirty(old, 0x4000);
    M.addRegion({ name: 'ram_c1', base: RAM_BASE, size: s - RAM_BASE, kind: M.K_RAM, off: ramOff });
    M.addRegion({ name: 'ram_old', base: s, size: 0x4000, kind: M.K_RAM, off: old });
    M.addRegion({ name: 'ram_c2', base: s + 0x4000, size: RAM_BASE + RAM_SIZE - s - 0x4000, kind: M.K_RAM, off: ramOff + s + 0x4000 - RAM_BASE });
  } else M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
  for (const a of NEIGHBOURS) M.st32(a, 0x5a5a5a5a);
}
const neighboursOk = () => NEIGHBOURS.every(a => M.ld32(a) === 0x5a5a5a5a);

function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  }
  C.R[C.PC] = M.ld32((sp + frame) >>> 0) | 0;
  C.R[C.SP] = (sp + frame) | 0;
}

function runCall(entryPc, { img, argD0 = 0, argA0 = 0, stopPc = 0, oom = false, bmlErr = 0, bmlErrAt = 0, slots = HEAP_SLOTS, live = new Set(), heapState = { n: 0 } } = {}) {
  C.resetCpu(20000000);
  C.R[C.PC] = entryPc | 0;
  C.R[C.SP] = SP0 | 0;
  C.R[C.PSW] = 0x800;
  C.R[D0] = argD0 | 0; C.R[A0] = argA0 | 0;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0;
  C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;
  // Push fake return PC at (sp) as `call` does
  M.st32(SP0, RET_SENTINEL);

  const calls = [];
  let fault = null, steps = 0, uncachedExec = 0, bmlCheck = null, readPath = false;

  while (steps < 20000000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === RET_SENTINEL || pc === stopPc) break;
    if (pc >= 0xa0000000 && pc < 0xc0000000) uncachedExec++;

    if (FORBIDDEN[pc]) { fault = FORBIDDEN[pc]; break; }
    if (pc === 0x6011da4b) readPath = true;

    const fw = Object.entries(FW).find(([, v]) => v[0] === pc);
    if (fw) {
      const [name, [, mask, frame]] = fw;
      if (name === 'PHYALLOC') {
        const sz = C.R[D0] >>> 0;
        calls.push(`PHYALLOC(${sz})`);
        if (oom || sz > 16384 || heapState.n >= slots.length) C.R[A0] = 0;
        else { const b = slots[heapState.n++]; live.add(b); C.R[A0] = b | 0; }
        simRet(mask, frame);
      } else if (name === 'PHYFREE') {
        const b = C.R[A0] >>> 0;
        calls.push(`PHYFREE(0x${b.toString(16)})`);
        if (!live.delete(b)) { fault = `bad free 0x${b.toString(16)}`; break; }
        simRet(mask, frame);
      } else if (name === 'BML_READ') {
        const dst = C.R[A1] >>> 0, flash = C.R[A0] >>> 0, sz = C.R[D0] >>> 0, mode = C.R[D1] >>> 0;
        calls.push(`BML_READ(dst=0x${dst.toString(16)},flash=0x${flash.toString(16)},sz=${sz},mode=0x${mode.toString(16)})`);
        const dstAligned = (dst & 0xf) === 0 && (dst >>> 28) === 0xa;
        const flashAligned = (flash & 0x7ff) === 0 && flash >= FLASH_BASE - 32 && (flash + sz) <= 0x41760000;
        const szOk = (sz & 0x7ff) === 0 && sz > 0 && sz <= 16384;
        const modeOk = mode === 1 && readPath;
        bmlCheck = { dstAligned, flashAligned, szOk, modeOk, ok: dstAligned && flashAligned && szOk && modeOk };
        if (!bmlCheck.ok) { fault = `BML_READ constraint violation: ${JSON.stringify(bmlCheck)}`; break; }
        if (bmlErr || flash === bmlErrAt) {
          C.R[D0] = (bmlErr || 0x3105) | 0;
        } else {
          const off = flash - FLASH_BASE;
          for (let i = 0; i < sz; i++) M.st8((dst + i) >>> 0, img[off + i] ?? 0); // the 32-byte header and trailer are not in img
          C.R[D0] = 0;
        }
        simRet(mask, frame);
      } else if (name === 'PROP_GET') {
        const key = C.R[D0] >>> 0;
        calls.push(`PROP_GET(0x${key.toString(16)})`);
        C.R[D0] = (key === 38017) ? PIC_MODE : 0;
        simRet(mask, frame);
      } else { if (name !== 'ADDR_MAP') C.R[D0] = 0; simRet(mask, frame); } // the helpers; ADDR_MAP returns its argument
      continue;
    }
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @0x${(C.R[C.PC] >>> 0).toString(16)}`; break; }
    steps++;
  }

  const regsOk = (C.R[C.PC] >>> 0) === (stopPc || RET_SENTINEL) && (C.R[C.SP] >>> 0) === SP0 &&
    (C.R[D2] >>> 0) === SENT.d2 && (C.R[D3] >>> 0) === SENT.d3 &&
    (C.R[A2] >>> 0) === SENT.a2 && (C.R[A3] >>> 0) === SENT.a3;
  return { fault, steps, d0: C.R[D0] >>> 0, regsOk, calls, live, uncachedExec, bmlCheck };
}

console.log(`Flash-to-Heap Extension Loader om-emu verification`);
console.log(`  loader: ${LOADER_BIN.length} B at 0x${LOADER_ADDR.toString(16)}, ext_test: ${EXT_META.used_size} B (${EXT_META.reloc_cnt} relocs) at flash 0x${EXT_FLASH_ADDR.toString(16)}\n`);

// Verify stock tail at 0x41418000 is 100% 0xFF
const tailSlice = IMG_STOCK.subarray(EXT_PAYLOAD_OFF, EXT_PAYLOAD_OFF + 16384);
check('stock block-0 tail at 0x41418000 (16 KiB) is 100% 0xFF', tailSlice.every(b => b === 0xff));

// 1. Unloaded fallback
{
  const img = makeImage(EXT_BIN);
  setupMem(img);
  const r = runCall(CALL_FN1_ADDR, { img, argD0: 2 });
  check('unloaded trampoline returns -1 cleanly without touching heap', !r.fault && r.regsOk && r.d0 === 0xffffffff && r.calls.length === 0);
}

// 2. Happy path + idempotency + feature dispatch
{
  const img = makeImage(EXT_BIN);
  setupMem(img);
  const live = new Set(), heapState = { n: 0 };
  const r = runCall(LOADER_ADDR, { img, live, heapState });
  const bUnc = HEAP_SLOTS[0], bCached = (bUnc - 0x40000000) >>> 0;
  check('happy path: ext_load returns 0, no fault, regs/SP intact', !r.fault && r.regsOk && r.d0 === 0, r.fault || `d0=${r.d0}`);
  check('happy path: the real sub_60073bd2 took its read branch; alignment/range/mode all met', r.bmlCheck?.ok === true);
  check('happy path: zero uncached instruction fetches', r.uncachedExec === 0, `uncached=${r.uncachedExec}`);
  check('happy path: BSS_EXT_BASE published as B_cached, the bytes beside it untouched', M.ld32(BSS_EXT_BASE) === bCached && neighboursOk());
  check('happy path: ext_init ran, called PROP_GET, used relocated ptrs',
    M.ld32(bUnc + RESULT_BOX_OFF) === 0x4f313145 &&
    M.ld32(bUnc + RESULT_BOX_OFF + 4) === PIC_MODE &&
    M.ld32(bUnc + RESULT_BOX_OFF + 8) === 0x54584546 && // "FEXT"
    M.ld32(bUnc + RESULT_BOX_OFF + 12) === ((bCached + TAG_STR_OFF) >>> 0));
  check('happy path: the direct call out to stock lands (PC-relative relocation)', M.ld32(bUnc + RESULT_BOX_OFF + 16) === PIC_MODE && r.calls.filter(c => c.startsWith('PROP_GET')).length === 2);

  // Second call: idempotent
  const r2 = runCall(LOADER_ADDR, { img, live, heapState });
  check('idempotency: second ext_load skips alloc/flash and returns 0', !r2.fault && r2.regsOk && r2.d0 === 0 && r2.calls.length === 0);

  // Feature dispatch: ext_call_fn1(0..3)
  let lutOk = true;
  const expected = [0x11110001, 0x22220002, 0x33330003, 0x44440004];
  for (let i = 0; i < 4; i++) {
    const rf = runCall(CALL_FN1_ADDR, { img, argD0: i, live, heapState });
    if (rf.fault || !rf.regsOk || rf.d0 !== expected[i] || rf.uncachedExec !== 0) lutOk = false;
  }
  check('feature dispatch: ext_call_fn1(0..3) reads relocated LUT cleanly', lutOk);
}

// 3. Negative tests
function negTest(name, modImg, opts = {}) {
  setupMem(modImg, opts);
  const live = new Set();
  const r = runCall(LOADER_ADDR, { img: modImg, live, ...opts });
  const ok = !r.fault && r.regsOk && r.d0 !== 0 && M.ld32(BSS_EXT_BASE) === EXT_TRIED && neighboursOk() && live.size === 0;
  // after a failure: no second try, and the trampoline still falls back to stock
  const r2 = runCall(LOADER_ADDR, { img: modImg, live }), r3 = runCall(CALL_FN1_ADDR, { img: modImg, argD0: 1, live });
  const after = !r2.fault && r2.d0 !== 0 && r2.calls.length === 0 && !r3.fault && r3.regsOk && r3.d0 === 0xffffffff;
  check(`reject: ${name}`, ok && after, r.fault || `d0=${r.d0} live=${live.size} base=0x${M.ld32(BSS_EXT_BASE).toString(16)}`);
}

negTest('OOM (scheap_phyalloc returns 0)', makeImage(EXT_BIN), { oom: true });
negTest('BML_NormalRead error (returns 0x3105)', makeImage(EXT_BIN), { bmlErr: 0x3105 });
negTest('blank 0xFF tail (bad magic)', makeImage(null));

{
  const badSz = Buffer.from(EXT_BIN);
  badSz.writeUInt32LE(20000, 4);
  negTest('size > 16384', makeImage(badSz));
}
{
  const badCrc = Buffer.from(EXT_BIN);
  badCrc[0x24] ^= 0x01;
  negTest('1-bit corruption (CRC-32 mismatch)', makeImage(badCrc));
}

negTest('cached alias reads old bytes (stale line)', makeImage(EXT_BIN), { stale: true });

// 4. The harness itself: a write or erase mode must be caught
for (const [mode, want] of [[0x001, 'NAND WRITE'], [0x201, 'NAND ERASE']]) {
  const img = makeImage(EXT_BIN), at = LOADER_BIN.indexOf(Buffer.from([0x2d, 0x01, 0x01])); // mov 0x101,d1
  if (at < 0 || LOADER_BIN.indexOf(Buffer.from([0x2d, 0x01, 0x01]), at + 1) >= 0) throw new Error('mode constant not found once');
  img.writeUInt16LE(mode, LOADER_ADDR - BASE + at + 1);
  setupMem(img);
  const r = runCall(LOADER_ADDR, { img });
  check(`harness: mode 0x${mode.toString(16)} is caught as ${want}`, r.fault === want, r.fault || 'not caught');
}

// 5. The read-only camera probe (flash_ext_probe.s)
{
  const PROBE = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/flash_ext/probe.bin'));
  const ENTRY = parseInt(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/flash_ext/probe_entry.txt'), 'utf8'), 16);
  const HLS_NEXT = 0x6064a5d8, HALF = 0x02000100, PAGES = [0x40300020, 0x40b00000, 0x41410800, 0x41418000, 0x4175f800];
  const img = makeImage(null); PROBE.copy(img, LOADER_ADDR - BASE); setupMem(img);
  const live = new Set(), heapState = { n: 0 }, go = ev => runCall(ENTRY, { img, argD0: ev, stopPc: HLS_NEXT, live, heapState });
  const r0 = go(0x02000200);
  check('probe: another event passes straight through', !r0.fault && r0.regsOk && r0.d0 === 0x02000200 && r0.calls.length === 0);
  const r = go(HALF), b = HEAP_SLOTS[0];
  check('probe: half-press: no fault, registers kept, on to the stock path', !r.fault && r.regsOk && r.d0 === HALF, r.fault || '');
  const w = i => M.ld32(b + 4 * i), eq = (n, fl, skip) => { for (let i = skip; i < 2048 && fl - FLASH_BASE + i < img.length; i++) if (M.ld8(b + 2048 * n + i) !== img[fl - FLASH_BASE + i]) return false; return true; };
  check('probe: five pages read into the heap block', w(0) === 0x4252504e && [1, 2, 3, 4, 5].every(i => w(i) === 0) && PAGES.every((p, i) => eq(i + 1, i ? p : 0x40300000, i ? 0 : 32)));
  check('probe: ext_load refused the blank tail and gave its block back', w(6) === 1 && w(7) === EXT_TRIED && live.size === 1);
  const r2 = go(HALF);
  check('probe: runs once', !r2.fault && r2.regsOk && r2.calls.length === 0);
  check('probe: every flash call is a read', r.calls.filter(c => c.startsWith('BML_READ')).length === 6);
}

// 6. The feature block itself (ext/make_ext.py), when built: the flashable image's own loader, from its own flash tail
const REAL = path.join(ROOT, 'build/ext');
if (fs.existsSync(path.join(REAL, 'image.bin'))) {
  const sy = JSON.parse(fs.readFileSync(path.join(REAL, 'symbols.json'), 'utf8')), real = fs.readFileSync(path.join(REAL, 'image.bin'));
  const { t_hls, t_gui, HLS_NEXT, EVENT_FILTER } = sy.image, GUI = 0x615e9970, GST = 0x615e9000, HALF = 0x02000100;
  // the heap as the camera has it: slots 16448 B apart. Ours: the first block, the tables' block, then the pair for the second block and its own slot (focus.s)
  const SL = [...Array(14).keys()].map(i => 0xa1b00540 + 16448 * i), SLOTS = SL.slice(0, 5), S2 = sy.block2, B2F = 0x41420000, B2OFF = B2F - FLASH_BASE;
  const go = (img, o) => { M.st32(0xa1c18afc, 0); return runCall(t_hls, { img, argD0: HALF, stopPc: HLS_NEXT, slots: SLOTS, ...o }); };   // no LOOKS.BIN: with one the packs would be read from the card (packs.s)
  // the menu task's event hook, up to its call of the stock filter, with the GUI in state v
  const gui = (img, v) => { M.st32(GUI, GST); M.st8(GST, v >> 8); M.st8(GST + 1, v & 255); return runCall(t_gui, { img, argD0: 0x1234, stopPc: EVENT_FILTER }); };
  setupMem(real); M.st32(GUI, 0xdeadbeef); // start-up: the GUI's pointer is not cleared, and must not be followed
  const r0 = go(real, {});
  check('feature block: start-up event: nothing but the state word read, not loaded', !r0.fault && r0.regsOk && r0.d0 === HALF && r0.calls.length === 0 && M.ld32(BSS_EXT_BASE) === 0, r0.fault || '');
  for (const v of [0, 0x0403]) {
    setupMem(real); const g = gui(real, v), r = go(real, {});
    check(`feature block: not loaded with the GUI in state 0x${v.toString(16)}`, !g.fault && g.d0 === 0x1234 && !r.fault && r.regsOk && r.calls.length === 0 && M.ld32(BSS_EXT_BASE) === 0, g.fault || r.fault || '');
  }
  setupMem(real); const g = gui(real, 0x0108);
  check('feature block: live view marked by the menu task', !g.fault && g.d0 === 0x1234 && M.ld32(BSS_EXT_BASE) === 2, g.fault || '');
  const live = new Set(), heapState = { n: 0 }, r = go(real, { live, heapState }), B = (SL[0] - 0x40000000) >>> 0;
  check('feature block: next event: read from the flash tail, checked, set up, published', !r.fault && r.regsOk && r.d0 === HALF && M.ld32(BSS_EXT_BASE) === B && live.size === 5 && r.uncachedExec === 0, r.fault || `state 0x${M.ld32(BSS_EXT_BASE).toString(16)}`);
  check('feature block: three flash calls (one for it, two for the second block), all reads', r.calls.filter(c => c.startsWith('BML_READ')).length === 3 && r.bmlCheck?.ok === true);
  const w = B + sy.block.w_mach;
  check('feature block: its tables are built', M.ld32(w) === real.readUInt32LE(0x60f39ab4 - BASE) && M.ld32(w + 4) === B + sy.block.w_ss && M.ld32(w + 12) === B + sy.block.w_p4);
  const r2 = go(real, { live, heapState });
  const S = sy.block, B2 = M.ld32(B + S.big_ptr), at = a => a - BASE, same = (a, from, n, skip = []) => { for (let i = 0; i < n; i++) if (!skip.includes(i) && M.ld8(a + i) !== real[at(from) + i]) return false; return true; };
  const ours = [572, 624].flatMap(r => [4, 8, 12, 36, 40].flatMap(o => [0, 1, 2, 3].map(k => r + o + k)));   // records 11 and 12: the AF mode
  check('feature block: the second heap block holds the bar and the menu index', B2 === (SL[1] - 0x40000000) >>> 0 && same(B2, 0x60f63f48, 2704, ours) && M.ld32(B2 + 576) === B2 + S.B_TA && M.ld32(B2 + 584) === 6 && M.ld32(B2 + 628) === B2 + S.B_TA && M.ld32(B2 + 636) === 6
    && same(B2 + 2704, 0x60f807c4, 1440, [206]) && M.ld8(B2 + 2704 + 206) === 118 && M.ld32(B + sy.block.w_p4 + 8) === B2 + 2704);
  // the tables that moved to the second block: stock bytes, our additions, and every pointer to them
  const own = (a, sym, n) => { for (let i = 0; i < n; i++) if (M.ld8(a + i) !== M.ld8(B + S[sym] + i)) return false; return true; };
  const E2 = (SL[2] - 0x40000000) >>> 0, p = a => M.ld32(a) - B2, T = S.B_AFM_TBL, L4 = o => [0, 1, 2, 3].map(k => o + k), afm = [12, 16, 28, 32, 84, 88, 100, 104];
  let col = true; // [code][child]: four stock columns and ours, then our three codes
  for (let i = 0; i < 35; i++) for (let c = 0; c < 6; c++) col &&= M.ld8(B2 + S.B_SS_IDX + 6 * i + c) === (i === 22 && c === 0 ? 26 : c < 4 ? real[at(0x60f87118) + 4 * i + c] : M.ld8(B + (c === 4 ? S.ss_col5 : S.ss_col6) + i));
  for (let i = 0; i < 18; i++) col &&= M.ld8(B2 + S.B_SS_IDX + 210 + i) === (i % 6 < 4 ? 1 : i % 6 === 4 ? 20 : 25);
  check('feature block: moved tables: the GUI state 0x02xx', p(B + S.w_ss + 8) === S.B_SS_IDX && p(B + S.w_ss + 12) === S.B_SS_HND && p(B + S.w_ss + 16) === S.B_SS_CODES && p(B + S.w_ss + 20) === S.B_SS_ENT && M.ld32(B + S.w_ss + 24) === B + S.ss_exit
    && same(B2 + S.B_SS_HND, 0x60f870c8, 80) && own(B2 + S.B_SS_HND + 80, 'ss_hnd_ours', 16) && M.ld32(B2 + S.B_SS_HND + 96) === 0 && M.ld32(B2 + S.B_SS_HND + 100) === E2 + S2.ls_key && M.ld32(B2 + S.B_SS_HND + 104) === E2 + S2.ls_direct && M.ld32(B2 + S.B_SS_ENT + 20) === E2 + S2.ls_enter && M.ld32(B + S.b2_list) === E2 + S2.ls_build && M.ld32(B2 + S.B_SS_ENT + 4) === 0x60ccd05a && M.ld32(B2 + S.B_SS_ENT) === 0x60ccd78b && M.ld8(B + S.w_ss + 4) === 27 && same(B2 + S.B_SS_CODES, 0x60f86fb0, 280) && own(B2 + S.B_SS_CODES + 280, 'ss_codes_ours', 24) && col);
  check('feature block: moved tables: the setting bar\'s handlers', p(B + S.w_p4 + 12) === S.B_P4_HND && same(B2 + S.B_P4_HND, 0x60f805ec, 472) && M.ld32(B2 + S.B_P4_HND + 472) === B + S.premf_info);
  check('feature block: moved tables: the AF group', p(B + S.w_afdesc + 4) === S.B_AFREC && p(B + S.w_afdesc2 + 4) === S.B_AFREC && same(B2 + S.B_AFREC, 0x6039fa20, 320) && [...Array(16).keys()].every(i => M.ld32(B2 + S.B_AFREC + 320 + 4 * i) === (i === 3 ? 1 : 0)));
  check('feature block: moved tables: the bar\'s AF lists', [572, 624].every(r => p(B2 + r + 4) === S.B_TA && p(B2 + r + 8) === S.B_TB && p(B2 + r + 36) === S.B_TS && M.ld32(B2 + r + 40) === 6)
    && [['B_TA', 0x60f61030, 'row_icon'], ['B_TB', 0x60f6106c, 'row_icon'], ['B_TS', 0x60f610a8, 'row_text']].every(([t, f, o]) => same(B2 + S[t], f, 60) && own(B2 + S[t] + 60, o, 12)));
  check('feature block: moved tables: the menu\'s AF Mode', p(B + S.w_afm_rec + 4) === T && same(B2 + T, 0x60f92990, 144, afm.flatMap(L4)) && afm.every((o, i) => i % 2 ? M.ld32(B2 + T + o) === 6 : p(B2 + T + o) === S.B_AFM_LIST)
    && same(B2 + S.B_AFM_LIST, 0x60f903b0, 60) && own(B2 + S.B_AFM_LIST + 60, 'afm_pmf', 12));
  check('feature block: moved tables: the main menu', [0x60000, B2 + S.B_M_TABS, B2 + S.B_M_HELP, B2 + S.B_M_ITEMS, 0x60f6faec].every((v, i) => M.ld32(B2 + S.B_M_MASTER + 4 * i) === v)
    && same(B2 + S.B_M_TABS, 0x60f6fa5c, 72, [...Array(12).keys()].map(i => 48 + i)) && own(B2 + S.B_M_TABS + 48, 'cf_tab', 12) && same(B2 + S.B_M_HELP, 0x60f6faa4, 72, [...Array(12).keys()].map(i => 48 + i)) && own(B2 + S.B_M_HELP + 48, 'cf_tabhelp', 12)
    && same(B2 + S.B_M_ITEMS, 0x60f6f9b4, 168, [...Array(28).keys()].map(i => 112 + i)) && own(B2 + S.B_M_ITEMS + 112, 'cf_items', 4) && p(B2 + S.B_M_ITEMS + 116) === S.cf_names && p(B2 + S.B_M_ITEMS + 120) === S.cf_helps
    && [12, 16, 20, 24].every(o => M.ld32(B2 + S.B_M_ITEMS + 112 + o) === M.ld32(B + S.cf_items + o)));
  { // Custom Features' rows, unpacked from cf_rows: {id, 5, text} for the names and the helps, then what each choice does
    const F = 2287, text = a => { let t = ''; for (let c; (c = M.ld8(a++)) && t.length < 120;) t += String.fromCharCode(c); return t; };
    const row = (t, i) => [M.ld32(B2 + t + 12 * i) - F, M.ld32(B2 + t + 12 * i + 4), text(M.ld32(B2 + t + 12 * i + 8))], order = [0, 1, 2, 11, 3, 30, 5];
    const names = order.map((_, i) => row(S.cf_names, i)), helps = order.map((_, i) => row(S.cf_helps, i));
    check('feature block: Custom Features: seven names and helps', names.every(([k, five, t], i) => k === order[i] && five === 5 && t.length > 5) && helps.every(([k, five, t], i) => k === order[i] && five === 5 && t.endsWith('.') && t.length <= [80, 80, 80, 80, 80, 70, 28][i] && t.split('\n').length <= 3 && t.split('\n').every(l => l.length <= 28)) && names[5][2] === 'Hide Info on Half-Press' && names[6][2] === 'Firmware', names.map(r => r[2]).join(', '));
    // 2287-2289 are stock's own Accessory Port rows, which the tab replaces
    const ids = order.map((_, i) => M.ld32(B2 + S.cf_names + 12 * i)).filter(id => id > 2289), used = [];
    for (let a = 0x60f40000; a < 0x60fa0000; a += 2) { const v = IMG_STOCK.readUInt16LE(a - BASE); if (ids.includes(v)) used.push(`${v} at 0x${a.toString(16)}`); }
    check('feature block: Custom Features: no row has the id of an Olympus menu row', ids.length === 4 && used.length === 0, used.join(', '));
    const act = i => [0, 4, 8, 12, 16, 20].map(o => M.ld32(B2 + S.B_CF_ACTS + 24 * i + o)), want = [[0, 0], [1, 0], [0, 1], [1, 1], [0, 2], [1, 2], [0, 11], [1, 11], [0, 30], [1, 30], [2, 30], null, [0, 3], [1, 3]];
    check('feature block: Custom Features: what each choice does', want.every((w, i) => act(i).join() === (w ? [2, w[0] * 65536 + F + w[1], B + S.cf_act, 15, 2, 0] : [1, F + 3, 0, 14, 31, 0]).join()), '');
  }
  check('feature block: moved tables: the AF icon lists and our panel', same(B2 + S.B_SCPL, 0x60ec0b7c, 80) && own(B2 + S.B_SCPL + 80, 'ent_scp', 16) && same(B2 + S.B_LVL, 0x60f02608, 80) && own(B2 + S.B_LVL + 80, 'ent_lv', 16)
    && same(B2 + S.B_PDESC, 0x60df33c0, 44, [0, 1]) && M.ld8(B2 + S.B_PDESC) === 0xf0 && M.ld8(B2 + S.B_PDESC + 1) === 0x60);
  check('feature block: the tables share no 64 B with the uncached tab icon', S.B_TABS % 64 === 0 && S.B_TABS >= S.B_ICON + 64 + 2 * S.ICON_BITS && S.BIG_SIZE <= 16384);
  check('feature block: Film\'s two pictures: past the tables, in 64-B lines of their own, not made yet', S.B_FILM >= S.B_TABS_END && S.B_FILM % 64 === 0 && S.B_FILM + 64 + 2048 + 1024 <= S.BIG_SIZE && M.ld32(B + S.film_at) === 0 && M.ld32(B + S.b2_film) === E2 + S2.film_make && M.ld32(B + S.b2_sym) >>> 0 === ((E2 + S2.film_sym + 0x40000000) >>> 0));
  { // the second block: its bytes, its relocations, its cleared .work
    const raw = real.subarray(B2OFF, B2OFF + 32768), used = raw.readUInt32LE(4), ro = raw.readUInt16LE(8), n = raw.readUInt16LE(10), moved = new Map();
    for (let i = 0; i < n; i++) { const e = raw.readUInt16LE(ro + 2 * i); moved.set(e & 0x7fff, e >> 15); }
    let same2 = true, i = 0; while (i < used) { const w = (raw[i] | raw[i + 1] << 8 | raw[i + 2] << 16 | raw[i + 3] << 24) >>> 0;
      if (moved.has(i)) { same2 &&= [0, 1, 2, 3].reduce((v, k) => v + M.ld8(E2 + i + k) * 2 ** (8 * k), 0) === ((moved.get(i) ? w - E2 : w + E2) >>> 0); i += 4; } else same2 &&= M.ld8(E2 + i) === raw[i++]; }
    let clear = true; for (let a = S2.work2; a < S2.work2_end; a++) clear &&= a >= S2.af_mem && a < S2.af_mem + 4 || M.ld8(E2 + a) === 0;
    check('second block: two neighbouring slots, every byte and relocation right, its .work cleared', same2 && clear && n === moved.size && live.has(SL[2]) && live.has(SL[3]), `${used} B, ${n} relocations`);
  }
  { // focus.s: its slot cleared and marked, the list's descriptors cached, the log after them; the hook's word set, the tab icon's mask found
    const F = SL[4], c = (F - 0x40000000) >>> 0; let clear = true; for (let i = 0; i < 16384; i++) clear &&= i >= 3072 && i < 3076 || M.ld8(F + i) === 0;
    check('second block: the slot for the descriptors and the focus log', live.has(F) && M.ld32(E2 + S2.af_mem) === c && M.ld32(F + 3072) === 0x474c4641 && clear && M.ld32(B + S.b2_af) === E2 + S2.af_frame && M.ld32(B + S.b2_mask) === E2 + S2.cf_mask);
  }
  check('feature block: loads once', !r2.fault && r2.regsOk && r2.d0 === HALF && r2.calls.join() === 'PROP_GET(0x9192)'); // only the extra look packs' switch is read (packs.s): off
  const bad = Buffer.from(real); bad[EXT_PAYLOAD_OFF + 5000] ^= 4;
  setupMem(bad); gui(bad, 0x0108); const l3 = new Set(), r3 = go(bad, { live: l3 });
  check('feature block: one wrong bit in flash: refused, heap given back', !r3.fault && r3.regsOk && r3.d0 === HALF && M.ld32(BSS_EXT_BASE) === EXT_TRIED && l3.size === 0, r3.fault || '');
  setupMem(real); gui(real, 0x0108); const l4 = new Set(), r4 = go(real, { live: l4, heapState: { n: SLOTS.length - 1 } });
  check('feature block: no heap for the second block: declined, the camera stays stock', !r4.fault && r4.regsOk && r4.d0 === HALF && M.ld32(BSS_EXT_BASE) === EXT_TRIED && l4.size === 1, r4.fault || '');
  // The second block refused or not found: the first loads as ever, state 0x0202 stays stock, nothing is kept
  const second = (img, o) => { setupMem(img); gui(img, 0x0108); const l = new Set(), x = go(img, { live: l, ...o }), b = M.ld32(BSS_EXT_BASE), T2 = M.ld32(b + S.big_ptr);
    let ours = 0; for (let i = 0; i < 35; i++) ours += M.ld8(T2 + S.B_SS_IDX + 6 * i) > 23;
    return { x, l, b, first: !x.fault && x.regsOk && x.d0 === HALF && b > 1, stock: ours === 0 && M.ld32(T2 + S.B_SS_ENT + 4) === 0x60ccd05a && M.ld8(b + S.w_ss + 4) === 24, at: M.ld32(T2 + S.B_SS_ENT + 20) - S2.ls_enter }; };
  const refused = (name, img, o) => { const q = second(img, o); check(`second block: ${name}: refused, both slots back, the first block and a stock wheel`, q.first && q.stock && q.l.size === 2, q.x.fault || `kept ${q.l.size}`); };
  const flip = at => { const b = Buffer.from(real); b[B2OFF + at] ^= 1; return b; }, u2 = real.readUInt32LE(B2OFF + 4);
  refused('not in flash (blank)', (() => { const b = Buffer.from(real); b.fill(255, B2OFF, B2OFF + 32768); return b; })());
  refused('one wrong bit in the code', flip(1000)); refused('one wrong bit in the last byte', flip(u2 - 1)); refused('one wrong bit in the entry table', flip(20));
  refused('a size past 32 KiB', (() => { const b = Buffer.from(real); b.writeUInt32LE(32769, B2OFF + 4); return b; })());
  refused('the first read fails', real, { bmlErrAt: B2F }); refused('the second read fails', real, { bmlErrAt: B2F + 16384 });
  const heap = (name, order, low) => { const q = second(real, { slots: [SL[0], SL[1], ...order.map(i => SL[i]), ...(low === null ? [] : [SL[13]])] });
    check(`second block: ${name}`, q.first && (low === null ? q.stock && q.l.size === 2 : q.l.size === 5 && q.l.has(SL[13]) && q.l.has(SL[low]) && q.l.has(SL[low + 1]) && q.at === (SL[low] - 0x40000000) >>> 0), q.x.fault || `kept ${q.l.size}`); };
  heap('neighbours only at the third try: the odd one given back', [2, 5, 6], 5); heap('the upper one first', [6, 5], 5); heap('neighbours, not one after the other', [4, 9, 7, 5], 4);
  heap('six slots and no neighbours: all given back', [2, 4, 6, 8, 10, 12], null); heap('one slot left: given back', [2], null); heap('no slot left', [], null); heap('its two slots but none for the descriptors and the log: given back', [2, 3], null);
}

const passed = results.filter(Boolean).length;
console.log(`\nResult: ${passed}/${results.length} passed`);
process.exit(passed === results.length ? 0 : 1);
