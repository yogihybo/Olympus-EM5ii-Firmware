#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA om-emu verifier for the self-contained Flash-to-Heap Extension Loader
// (flash_ext_loader.s + flash_ext_test.s).
//
// Maps the firmware image + loader READ-ONLY (K_ROM) on both cached (0x6...)
// and uncached (0xA...) aliases so any CPU store into image RAM faults.
// Stubs sub_60073bd2 (BML_NormalRead) with strict hardware alignment/range
// checks, reading directly from a patched block-0 tail at 0x41418000.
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
const BSS_EXT_LATCH = 0xa1c18afa;

const FW = {
  PHYALLOC: [0x60023452, 0x00, 0x04],
  PHYFREE:  [0x60023491, 0x00, 0x04],
  BML_OP:   [0x60073bd2, 0xf0, 0x14], // ret [d2,d3,a2,a3],20
  PROP_GET: [0x60076bc6, 0xc0, 0x0c], // ret [d2,d3],12
};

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

function setupMem(img) {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(img, imgOff);
  M.markDirty(imgOff, img.length);
  const end = (BASE + img.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'img_u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
}

function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  }
  C.R[C.PC] = M.ld32((sp + frame) >>> 0) | 0;
  C.R[C.SP] = (sp + frame) | 0;
}

function runCall(entryPc, { img, argD0 = 0, oom = false, bmlErr = 0, live = new Set(), heapState = { n: 0 } } = {}) {
  C.resetCpu(5000000);
  C.R[C.PC] = entryPc | 0;
  C.R[C.SP] = SP0 | 0;
  C.R[C.PSW] = 0x800;
  C.R[D0] = argD0 | 0;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0;
  C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;
  // Push fake return PC at (sp) as `call` does
  M.st32(SP0, RET_SENTINEL);

  const calls = [];
  let fault = null, steps = 0, uncachedExec = 0, bmlCheck = null;

  while (steps < 5000000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === RET_SENTINEL) break;
    if (pc >= 0xa0000000 && pc < 0xc0000000) uncachedExec++;

    const fw = Object.entries(FW).find(([, v]) => v[0] === pc);
    if (fw) {
      const [name, [, mask, frame]] = fw;
      if (name === 'PHYALLOC') {
        const sz = C.R[D0] >>> 0;
        calls.push(`PHYALLOC(${sz})`);
        if (oom || sz > 16384 || heapState.n >= HEAP_SLOTS.length) C.R[A0] = 0;
        else { const b = HEAP_SLOTS[heapState.n++]; live.add(b); C.R[A0] = b | 0; }
        simRet(mask, frame);
      } else if (name === 'PHYFREE') {
        const b = C.R[A0] >>> 0;
        calls.push(`PHYFREE(0x${b.toString(16)})`);
        if (!live.delete(b)) { fault = `bad free 0x${b.toString(16)}`; break; }
        simRet(mask, frame);
      } else if (name === 'BML_OP') {
        const dst = C.R[A0] >>> 0, flash = C.R[A1] >>> 0, sz = C.R[D0] >>> 0, mode = C.R[D1] >>> 0;
        calls.push(`BML_OP(dst=0x${dst.toString(16)},flash=0x${flash.toString(16)},sz=${sz},mode=0x${mode.toString(16)})`);
        const dstAligned = (dst & 0xf) === 0 && (dst >>> 28) === 0xa;
        const flashAligned = (flash & 0x7ff) === 0 && flash >= FLASH_BASE && (flash + sz) <= 0x41760000;
        const szOk = (sz & 0x7ff) === 0 && sz > 0 && sz <= 16384;
        const modeOk = mode === 0x101;
        bmlCheck = { dstAligned, flashAligned, szOk, modeOk, ok: dstAligned && flashAligned && szOk && modeOk };
        if (!bmlCheck.ok) { fault = `BML_OP constraint violation: ${JSON.stringify(bmlCheck)}`; break; }
        if (bmlErr) {
          C.R[D0] = bmlErr | 0;
        } else {
          const off = flash - FLASH_BASE;
          for (let i = 0; i < sz; i++) M.st8((dst + i) >>> 0, img[off + i]);
          C.R[D0] = 0;
        }
        simRet(mask, frame);
      } else if (name === 'PROP_GET') {
        const key = C.R[D0] >>> 0;
        calls.push(`PROP_GET(0x${key.toString(16)})`);
        C.R[D0] = (key === 38017) ? PIC_MODE : 0;
        // Note: ext_init invokes PROP_GET via `calls (a2)` (which pushes only PC, 0 frame)
        // WAIT: stock PROP_GET ends with `ret [d2,d3],12` — so `call` is needed, or a thunk!
        // Let's check how calls vs call works!
        simRet(mask, frame);
      }
      continue;
    }
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @0x${(C.R[C.PC] >>> 0).toString(16)}`; break; }
    steps++;
  }

  const regsOk = (C.R[C.PC] >>> 0) === RET_SENTINEL && (C.R[C.SP] >>> 0) === SP0 &&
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
  check('happy path: BML_NormalRead alignment/range/mode constraints all met', r.bmlCheck?.ok === true);
  check('happy path: zero uncached instruction fetches', r.uncachedExec === 0, `uncached=${r.uncachedExec}`);
  check('happy path: BSS_EXT_BASE published as B_cached & latch=1', M.ld32(BSS_EXT_BASE) === bCached && M.ld8(BSS_EXT_LATCH) === 1);
  check('happy path: ext_init ran, called PROP_GET, used relocated ptrs',
    M.ld32(bUnc + RESULT_BOX_OFF) === 0x4f313145 &&
    M.ld32(bUnc + RESULT_BOX_OFF + 4) === PIC_MODE &&
    M.ld32(bUnc + RESULT_BOX_OFF + 8) === 0x54584546 && // "FEXT"
    M.ld32(bUnc + RESULT_BOX_OFF + 12) === ((bCached + TAG_STR_OFF) >>> 0));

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
  setupMem(modImg);
  const live = new Set();
  const r = runCall(LOADER_ADDR, { img: modImg, live, ...opts });
  const ok = !r.fault && r.regsOk && r.d0 !== 0 && M.ld32(BSS_EXT_BASE) === 0 && M.ld8(BSS_EXT_LATCH) === 1 && live.size === 0;
  check(`reject: ${name}`, ok, r.fault || `d0=${r.d0} live=${live.size} base=0x${M.ld32(BSS_EXT_BASE).toString(16)}`);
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

const passed = results.filter(Boolean).length;
console.log(`\nResult: ${passed}/${results.length} passed`);
process.exit(passed === results.length ? 0 : 1);
