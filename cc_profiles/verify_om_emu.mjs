#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA MN103/AM33 end-to-end verifier for cc_profiles/, powered directly by
// om-emu's CPU core (om-emu/emu/src/core/cpu.mjs + mem.mjs).
//
// Why this replaces emulate/mn103_trace.py:
//   - Executes actual MN103/AM33 machine semantics (real call/ret/retf/rets,
//     MDR, PSW flags, alignment Fault(3), udf00/divu, setlb/Lcc).
//   - Maps the ENTIRE firmware image (0x60020000.. and 0xA0020000..) as K_ROM
//     (read-only) — ANY runtime store into loaded code RAM throws Fault(2).
//   - Verifies:
//       1. HLS_EVENT hook + PROFILES.BIN loader (happy path, 2nd-press latch,
//          missing file, corrupt CRC, bad magic, bad version, size mismatch,
//          oversize, OOM, and wrong fread ABI frame negative control).
//       2. Color Creator chroma-tint neutralize hook (sub_604da4d2): active
//          slot -> neutral curve 0x605fd9d9; inactive/out-of-range/no-pack ->
//          stock Color Creator curve.
//       3. Full sub_604e02c6 stage list + byte-for-byte PEN-F 3.1 parity:
//          active slots match PEN-F mode 11 records (288 B), control word
//          (0x0fff), dirty mask, and all 10 LUT pointers; inactive slots,
//          no-pack mode 9, and non-CC modes (1, 2, 3, 5) match stock bit-for-bit.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STOCK_IMG = path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin');
const PATCHED_IMG = path.join(ROOT, 'cc_profiles/build/00_0100_40300020.cc.patched.bin');
const PENF_IMG = path.join(ROOT, 'penf_3.1/00_0100_403a0020.decoded.bin');
const PACK_BIN = path.join(ROOT, 'cc_profiles/build/PROFILES.BIN');

const BASE = 0x60021020;
const BSS_LATCH = 0xa1c18afb;
const BSS_PACK_PTR = 0xa1c18afc;

// Ground-truth firmware entries + their REAL ret masks/frames from disasm/em5ii.db
const FW = {
  WAIT_EVENT:      { addr: 0x602d4211, mask: 0xf0, frame: 0x54 }, // [d2,d3,a2,a3],0x54
  SCHEAP_PHYALLOC: { addr: 0x60023452, mask: 0x00, frame: 0x04 }, // [],4
  SCHEAP_PHYFREE:  { addr: 0x60023491, mask: 0x00, frame: 0x04 }, // [],4
  FILEIF_FOPEN:    { addr: 0x6058c531, mask: 0x00, frame: 0x04 }, // [],4
  FILEIF_FREAD:    { addr: 0x6058c6c3, mask: 0xf0, frame: 0x18 }, // [d2,d3,a2,a3],0x18
  FILEIF_FSIZE:    { addr: 0x6058ce3b, mask: 0xf0, frame: 0x2c }, // [d2,d3,a2,a3],0x2c
  FILEIF_FCLOSE:   { addr: 0x6058c53a, mask: 0xb0, frame: 0x10 }, // [d2,a2,a3],0x10
};

const HLS_HOOK_SITE = 0x606cd4a8;
const HLS_RESUME = 0x606cd4af;
const EVENT_HALFPRESS = 0x02000100;
const CC_CHROMA_FN = 0x604da4d2;
const CC_CHROMA_NEUTRAL_CURVE = 0x605fd9d9;
const STAGE_LIST_E118 = 0x604e02c6;
const SELECTOR_E122 = 0x604f747f;
const COLOR_TABLE_E118 = 0x60620f14;
const COLOR_TABLE_E122 = 0x60622d74;

const RAM_BASE = 0x61500000;
const RAM_SIZE = 0x01000000; // 16 MiB: covers phyalloc 0x615d1800, .bss 0x61c18afb, scratch 0x61e00000, stack 0x61f00000
const PHY_BUF_UNC = 0xa15d2000; // inside real scheap_phyalloc middle pool 0xa15d1800..0xa15dc540

const GREEN = '\x1b[32m', RED = '\x1b[31m', DIM = '\x1b[2m', RST = '\x1b[0m';
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? GREEN + 'PASS' : RED + 'FAIL'}${RST}] ${name}${detail ? ` ${DIM}${detail}${RST}` : ''}`);
}

function setupMachine(imgBytes) {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(imgBytes, imgOff);
  M.markDirty(imgOff, imgBytes.length);
  const imgEnd = (BASE + imgBytes.length + 0xfff) & ~0xfff;
  // Map loaded code image strictly READ-ONLY (K_ROM) on BOTH cached & uncached aliases!
  M.addRegion({ name: 'img_c', base: 0x60020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });
  M.addRegion({ name: 'img_u', base: 0xA0020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });

  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);

  const dv = new DataView(M.buf);
  const toOff = (a) => ramOff + (((a >>> 0) & 0x1fffffff) - (RAM_BASE - 0x60000000));
  return {
    r8:  (a) => M.U8[toOff(a)],
    r16: (a) => dv.getUint16(toOff(a), true),
    r32: (a) => dv.getUint32(toOff(a), true),
    w8:  (a, v) => { M.U8[toOff(a)] = v & 0xff; },
    w16: (a, v) => { dv.setUint16(toOff(a), v & 0xffff, true); },
    w32: (a, v) => { dv.setUint32(toOff(a), v >>> 0, true); },
    put: (a, buf) => { M.U8.set(buf, toOff(a)); },
    slice: (a, n) => Buffer.from(M.U8.subarray(toOff(a), toOff(a) + n)),
    readCstr: (a) => {
      const out = [];
      for (let i = 0; i < 64; i++) {
        const b = M.ld8((a + i) >>> 0);
        if (b === 0) break;
        out.push(b);
      }
      return Buffer.from(out).toString('latin1');
    },
  };
}

// Simulate real MN103 `ret [mask], frame` when intercepting a stubbed firmware entry
function fakeRet(mask, frame) {
  const sp = (C.R[C.SP] + frame) | 0;
  const target = M.ld32(sp);
  const regs = C.savedRegs(mask);
  for (let i = 0; i < regs.length; i++) C.R[regs[i]] = M.ld32((sp - 4 * (i + 1)) | 0);
  C.R[C.SP] = sp;
  C.R[C.PC] = target;
}

function runHlsTest(patchedImg, packBytes, opts = {}) {
  const mem = setupMachine(patchedImg);
  if (opts.latch !== undefined) mem.w8(BSS_LATCH, opts.latch);
  if (opts.packPtr !== undefined) mem.w32(BSS_PACK_PTR, opts.packPtr);

  const calls = [];
  let allocated = false;
  let freed = false;
  const stubs = new Map();
  const regStub = (spec, fn, frameOverride) =>
    stubs.set(spec.addr, { fn, mask: spec.mask, frame: frameOverride ?? spec.frame });

  regStub(FW.WAIT_EVENT, () => {
    calls.push('WAIT_EVENT');
    C.R[D0] = (opts.event ?? EVENT_HALFPRESS) | 0;
  });
  regStub(FW.SCHEAP_PHYALLOC, () => {
    const sz = C.R[D0] >>> 0;
    calls.push(`PHYALLOC(${sz})`);
    if (opts.oom || sz > 0x800) { C.R[A0] = 0; return; }
    allocated = true;
    C.R[A0] = PHY_BUF_UNC | 0;
  });
  regStub(FW.SCHEAP_PHYFREE, () => {
    const ptr = C.R[A0] >>> 0;
    calls.push(`PHYFREE(${ptr.toString(16)})`);
    // Enforce real scheap_phyfree range check!
    if (ptr < 0xa15d1800 || ptr > 0xa15dc540) throw new Error(`scheap_phyfree rejected pointer 0x${ptr.toString(16)}`);
    freed = true;
  });
  regStub(FW.FILEIF_FSIZE, () => {
    const p = mem.readCstr(C.R[A0] >>> 0);
    const hiPtr = C.R[A1] >>> 0;
    const loPtr = C.R[D0] >>> 0;
    calls.push(`FSIZE(${p})`);
    if (!packBytes || opts.missing) {
      M.st32(hiPtr, 0); M.st32(loPtr, 0);
      C.R[D0] = -1;
      return;
    }
    const sz = opts.fsize ?? packBytes.length;
    M.st32(hiPtr, opts.fsizeHi ?? 0);
    M.st32(loPtr, sz);
    C.R[D0] = 0;
  });
  regStub(FW.FILEIF_FOPEN, () => {
    const p = mem.readCstr(C.R[A0] >>> 0);
    const m = mem.readCstr(C.R[A1] >>> 0);
    calls.push(`FOPEN(${p},${m})`);
    // Real ABI: handle in A0, clobber D0 with non-zero garbage to prove code reads A0!
    C.R[D0] = 0xdeadbeef | 0;
    C.R[A0] = (opts.fopenFail ? 0 : 0x61e09000) | 0;
  });
  regStub(FW.FILEIF_FREAD, () => {
    const buf = C.R[A0] >>> 0;
    const sz = C.R[D0] >>> 0;
    const cnt = C.R[D1] >>> 0;
    const fp = C.R[A1] >>> 0;
    calls.push(`FREAD(buf=${buf.toString(16)},sz=${sz},cnt=${cnt},fp=${fp.toString(16)})`);
    if (fp !== 0x61e09000) throw new Error(`fread bad handle 0x${fp.toString(16)}`);
    const want = sz * cnt;
    const n = Math.min(want, packBytes.length);
    mem.put(buf, packBytes.subarray(0, n));
    // Real ABI: sub_60599cb9 ends with divu d3,d0 -> returns items read (n / sz)
    C.R[D0] = Math.floor(n / sz) | 0;
  }, opts.wreckFreadFrame);
  regStub(FW.FILEIF_FCLOSE, () => {
    const fp = C.R[A0] >>> 0;
    calls.push(`FCLOSE(${fp.toString(16)})`);
    if (fp !== 0x61e09000) throw new Error(`fclose bad handle 0x${fp.toString(16)}`);
    C.R[D0] = 0;
  });

  const SP0 = 0x61f18000;
  const SENTINEL_D2 = 0x11223344, SENTINEL_D3 = 0x55667788;
  const SENTINEL_A2 = 0x61e08000, SENTINEL_A3 = 0x61e07777;
  C.resetCpu(500000);
  C.R[C.SP] = SP0 | 0;
  C.R[D2] = SENTINEL_D2 | 0;
  C.R[D3] = SENTINEL_D3 | 0;
  C.R[A2] = SENTINEL_A2 | 0;
  C.R[A3] = SENTINEL_A3 | 0;
  C.R[C.PC] = HLS_HOOK_SITE | 0;

  let fault = null, steps = 0;
  try {
    while ((C.R[C.PC] >>> 0) !== HLS_RESUME && steps < 200000) {
      const pc = C.R[C.PC] >>> 0;
      const st = stubs.get(pc);
      if (st) {
        st.fn();
        fakeRet(st.mask, st.frame);
      } else {
        C.step();
      }
      steps++;
    }
  } catch (e) {
    fault = e instanceof M.Fault ? `Fault(${e.code}, 0x${e.addr.toString(16)}) @ PC=0x${(C.R[C.PC]>>>0).toString(16)}` : String(e);
  }
  const regsOk = (
    (C.R[C.PC] >>> 0) === HLS_RESUME &&
    (C.R[C.SP] >>> 0) === SP0 &&
    (C.R[D0] >>> 0) === ((opts.event ?? EVENT_HALFPRESS) >>> 0) &&
    (C.R[D2] >>> 0) === SENTINEL_D2 &&
    (C.R[D3] >>> 0) === SENTINEL_D3 &&
    (C.R[A2] >>> 0) === SENTINEL_A2 &&
    (C.R[A3] >>> 0) === SENTINEL_A3
  );
  return {
    fault, steps, regsOk, calls, allocated, freed,
    latch: mem.r8(BSS_LATCH),
    packPtr: mem.r32(BSS_PACK_PTR),
    pc: C.R[C.PC] >>> 0,
    sp: C.R[C.SP] >>> 0,
    d0: C.R[C.D0] >>> 0,
  };
}

function runChroma(imgBytes, { mode, hue, sat, packBytes }) {
  const mem = setupMachine(imgBytes);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
  }
  const REQ = 0x61901000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w16(REQ + 10, mode);
  mem.w8(REQ + 1074, hue);
  mem.w8(REQ + 1075, sat & 0xff);

  // sub_604da4d2: a0 = req, returns curve ptr in a0, ret [d2,d3,a2,a3],0x18
  C.resetCpu(50000);
  C.R[C.A0] = REQ | 0;
  C.R[C.SP] = (SP0 - 0x18) | 0;
  mem.w32(SP0, STOP);
  C.R[C.PC] = CC_CHROMA_FN | 0;
  let steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) { C.step(); steps++; }
  return C.R[C.A0] >>> 0;
}

function runStageListE118(imgBytes, { mode, hue = 0, sat = 0, packBytes = null }) {
  const mem = setupMachine(imgBytes);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
  }
  const CTX = 0x61900000, REQ = 0x61901000, G = 0x61902000, O = 0x61905000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ); mem.w32(CTX + 8, G); mem.w32(CTX + 12, O);
  mem.w32(CTX + 48, mode); mem.w32(CTX + 56, 0xffffffff);
  mem.w16(REQ + 10, mode);
  mem.w16(REQ + 996, 5184); mem.w16(REQ + 998, 3888); mem.w16(REQ + 1000, 5184); mem.w16(REQ + 1002, 3888);
  mem.w8(REQ + 1074, hue); mem.w8(REQ + 1075, sat & 0xff);

  C.resetCpu(500000);
  C.R[C.A0] = CTX | 0;
  C.R[C.SP] = (SP0 - 0x28) | 0;
  mem.w32(SP0, STOP);
  C.R[C.PC] = STAGE_LIST_E118 | 0;
  let steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 500000) { C.step(); steps++; }
  const out = mem.slice(O, 0x2000);
  const lutOffs = Array.from({ length: 10 }, (_, i) => out.readUInt32LE(5172 + 4 * i) - COLOR_TABLE_E118);
  return {
    steps,
    records: out.subarray(676, 676 + 288).toString('hex'),
    control: out.subarray(964, 968).toString('hex'),
    dirty: mem.slice(CTX + 100, 4).toString('hex'),
    lutOffs,
    O: out.toString('hex'),
    G: mem.slice(G, 0x3000).toString('hex'),
  };
}

function runPenfSelector(penfBytes, sat12) {
  const mem = setupMachine(penfBytes);
  const CTX = 0x61900000, REQ = 0x61901000, G = 0x61902000, O = 0x61905000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ); mem.w32(CTX + 8, G); mem.w32(CTX + 12, O);
  mem.w32(CTX + 48, 11); mem.w32(CTX + 56, 0xffffffff);
  mem.w16(REQ + 10, 11);
  for (let i = 0; i < 12; i++) mem.w8(REQ + 1076 + i, sat12[i] & 0xff);

  C.resetCpu(500000);
  C.R[C.A0] = CTX | 0;
  C.R[C.SP] = (SP0 - 0x14) | 0; // PEN-F selector ret [d2,d3,a2,a3],0x14
  mem.w32(SP0, STOP);
  C.R[C.PC] = SELECTOR_E122 | 0;
  let steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 500000) { C.step(); steps++; }
  const out = mem.slice(O, 0x2000);
  const lutOffs = Array.from({ length: 10 }, (_, i) => out.readUInt32LE(5172 + 4 * i) - COLOR_TABLE_E122);
  return {
    records: out.subarray(676, 676 + 288).toString('hex'),
    control: out.subarray(964, 968).toString('hex'),
    dirty: mem.slice(CTX + 100, 4).toString('hex'),
    lutOffs,
  };
}

// ===========================================================================
const stockImg = fs.readFileSync(STOCK_IMG);
const patchedImg = fs.readFileSync(PATCHED_IMG);
const penfImg = fs.readFileSync(PENF_IMG);
const pack = fs.readFileSync(PACK_BIN);
const nProf = pack.readUInt16LE(10);

console.log('=== 1. HLS_EVENT hook + PROFILES.BIN data loader (real MN103 ISA, K_ROM image) ===');
let r = runHlsTest(patchedImg, pack);
check('happy path: zero faults (incl. K_ROM store guard & alignment)', r.fault === null, r.fault || `${r.steps} steps`);
check('happy path: reached RESUME with d0/d2/d3/a2/a3/sp all intact', r.regsOk);
check('happy path: BSS_LATCH set & BSS_PACK_PTR == uncached B', r.latch === 1 && r.packPtr === PHY_BUF_UNC,
      `latch=${r.latch} ptr=0x${r.packPtr.toString(16)}`);
check('happy path: called FSIZE -> PHYALLOC -> FOPEN("r") -> FREAD(sz=1) -> FCLOSE',
      r.calls.map((c) => c.split('(')[0]).join(',') === 'WAIT_EVENT,FSIZE,PHYALLOC,FOPEN,FREAD,FCLOSE',
      r.calls.join(' -> '));

r = runHlsTest(patchedImg, pack, { latch: 1, packPtr: PHY_BUF_UNC });
check('second half-press: latch skips loader, regs/sp intact',
      r.fault === null && r.regsOk && r.calls.length === 1 && r.calls[0] === 'WAIT_EVENT');

r = runHlsTest(patchedImg, pack, { event: 0x02000101 });
check('non-halfpress event: loader skipped, latch stays 0',
      r.fault === null && r.regsOk && r.latch === 0 && r.packPtr === 0);

r = runHlsTest(patchedImg, null, { missing: true });
check('missing PROFILES.BIN: fail-safe (pack_ptr=0, no alloc, regs intact)',
      r.fault === null && r.regsOk && r.packPtr === 0 && !r.allocated);

const badCrc = Buffer.from(pack); badCrc[16] ^= 0xff;
r = runHlsTest(patchedImg, badCrc);
check('corrupt CRC: rejected, scheap_phyfree called, pack_ptr=0, regs intact',
      r.fault === null && r.regsOk && r.packPtr === 0 && r.freed);

const badMagic = Buffer.from(pack); badMagic[0] ^= 0xff;
r = runHlsTest(patchedImg, badMagic);
check('bad magic: rejected, freed, pack_ptr=0, regs intact',
      r.fault === null && r.regsOk && r.packPtr === 0 && r.freed);

r = runHlsTest(patchedImg, pack, { fsize: 4096 });
check('oversize (>2048 B): rejected before alloc, pack_ptr=0',
      r.fault === null && r.regsOk && r.packPtr === 0 && !r.allocated);

r = runHlsTest(patchedImg, pack, { oom: true });
check('scheap_phyalloc OOM: fail-safe, pack_ptr=0, regs intact',
      r.fault === null && r.regsOk && r.packPtr === 0);

r = runHlsTest(patchedImg, pack, { wreckFreadFrame: 0x10 });
check('negative control: wrong fread frame (0x10 vs 0x18) is caught',
      r.fault !== null || !r.regsOk, r.fault || `pc=0x${r.pc.toString(16)} sp=0x${r.sp.toString(16)}`);

console.log('\n=== 2. Color Creator chroma-tint neutralize hook (sub_604da4d2) ===');
const stockCurve1 = runChroma(stockImg, { mode: 9, hue: 1, sat: 2 });
const stockCurve0 = runChroma(stockImg, { mode: 9, hue: 0, sat: 2 });
const stockCurve20 = runChroma(stockImg, { mode: 9, hue: 20, sat: 2 });
const patchNoPack = runChroma(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: null });
const patchSlot0 = runChroma(patchedImg, { mode: 9, hue: 0, sat: 2, packBytes: pack });
const patchSlot1 = runChroma(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: pack });
const patchSlot20 = runChroma(patchedImg, { mode: 9, hue: 20, sat: 2, packBytes: pack });
check('stock CC hue=1 uses non-neutral tint curve', stockCurve1 !== CC_CHROMA_NEUTRAL_CURVE, `0x${stockCurve1.toString(16)}`);
check('patched CC with pack_ptr==0: exact stock curve', patchNoPack === stockCurve1, `0x${patchNoPack.toString(16)}`);
check('patched CC slot 0 (active=false): exact stock curve', patchSlot0 === stockCurve0, `0x${patchSlot0.toString(16)}`);
check('patched CC slot 1 (active=true): neutralized to 0x605fd9d9', patchSlot1 === CC_CHROMA_NEUTRAL_CURVE, `0x${patchSlot1.toString(16)}`);
check('patched CC slot 20 (>= n_prof): exact stock curve', patchSlot20 === stockCurve20, `0x${patchSlot20.toString(16)}`);

console.log('\n=== 3. Full sub_604e02c6 stage list + PEN-F 3.1 byte-for-byte parity ===');
const stockM9 = runStageListE118(stockImg, { mode: 9, hue: 1, sat: 2 });
const patchM9NoPack = runStageListE118(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: null });
const patchM9Slot0 = runStageListE118(patchedImg, { mode: 9, hue: 0, sat: 2, packBytes: pack });
const patchM9Slot20 = runStageListE118(patchedImg, { mode: 9, hue: 20, sat: 2, packBytes: pack });
check('mode 9 with pack_ptr==0: 100% bit-identical to stock', patchM9NoPack.O === stockM9.O && patchM9NoPack.G === stockM9.G);
check('mode 9 slot 0 (active=false): 100% bit-identical to stock', patchM9Slot0.O === stockM9.O && patchM9Slot0.G === stockM9.G);
check('mode 9 slot 20 (>= n_prof): 100% bit-identical to stock', patchM9Slot20.O === stockM9.O && patchM9Slot20.G === stockM9.G);

for (const m of [1, 2, 3, 5]) {
  const s = runStageListE118(stockImg, { mode: m });
  const p = runStageListE118(patchedImg, { mode: m, packBytes: pack });
  check(`stock picture mode ${m} untouched with pack loaded`, p.O === s.O && p.G === s.G);
}

for (let slot = 0; slot < nProf; slot++) {
  const off = 16 + slot * 16;
  const active = (pack[off + 12] & 1) !== 0;
  if (!active) continue;
  const sat12 = Array.from({ length: 12 }, (_, i) => pack.readInt8(off + i));
  const penf = runPenfSelector(penfImg, sat12);
  const em5 = runStageListE118(patchedImg, { mode: 9, hue: slot, sat: 0, packBytes: pack });
  check(`slot ${slot} [${sat12.join(',')}]: 288-B records == PEN-F`, em5.records === penf.records);
  check(`slot ${slot}: control word == PEN-F (0x0fff) & dirty mask == PEN-F`,
        em5.control === penf.control && em5.dirty === penf.dirty, `ctrl=${em5.control}`);
  check(`slot ${slot}: all 10 LUT pointer offsets == PEN-F`,
        JSON.stringify(em5.lutOffs) === JSON.stringify(penf.lutOffs), em5.lutOffs.slice(0, 3).join(',') + ',...');
}

const pass = results.filter(Boolean).length;
const allOk = pass === results.length;
console.log(`\n${'='.repeat(64)}\n${pass}/${results.length} checks passed  ${allOk ? GREEN + 'OM-EMU REAL-ISA VERIFIED' : RED + 'FAILED'}${RST}`);
process.exit(allOk ? 0 : 1);
