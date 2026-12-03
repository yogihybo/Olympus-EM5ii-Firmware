#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA MN103/AM33 end-to-end verifier for Caduceus-compatible LOOKS.BIN
// (v3 & v4) Color Creator port on E-M5 II 4.1, powered directly by om-emu's
// CPU core (om-emu/emu/src/core/cpu.mjs + mem.mjs) with firmware mapped K_ROM.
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
const LOOKS_V4 = path.join(ROOT, 'caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN');
const LOOKS_V3 = path.join(ROOT, 'caduceus-ep7/releases/v0.33a/card/EP7MOD/LOOKS.BIN');

const BASE = 0x60021020;
const BSS_LATCH = 0xa1c18afb;
const BSS_PACK_PTR = 0xa1c18afc;

const FW = {
  WAIT_EVENT:      { addr: 0x602d4211, mask: 0xf0, frame: 0x54 },
  SCHEAP_PHYALLOC: { addr: 0x60023452, mask: 0x00, frame: 0x04 },
  SCHEAP_PHYFREE:  { addr: 0x60023491, mask: 0x00, frame: 0x04 },
  FILEIF_FOPEN:    { addr: 0x6058c531, mask: 0x00, frame: 0x04 },
  FILEIF_FREAD:    { addr: 0x6058c6c3, mask: 0xf0, frame: 0x18 },
  FILEIF_FSIZE:    { addr: 0x6058ce3b, mask: 0xf0, frame: 0x2c },
  FILEIF_FCLOSE:   { addr: 0x6058c53a, mask: 0xb0, frame: 0x10 },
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
const WB_CALC_E118 = 0x604e3a24;

// Caduceus v0.36.1 (#63) exact tables
const HUE_LUT = Array.from({ length: 15 }, (_, i) => 1000 * (i - 7));
const L_LUT = [-300, -250, -200, -150, -100, -50, -25, 0, 25, 50, 100, 150, 200, 250, 300];
const PERM = [0, 2, 4, 6, 8, 10, 1, 3, 5, 7, 9, 11];

const RAM_BASE = 0x61500000;
const RAM_SIZE = 0x01000000;
const PHY_BUF_UNC = 0xa15d2000;

const GREEN = '\x1b[32m', RED = '\x1b[31m', RST = '\x1b[0m';
const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? GREEN + 'PASS' : RED + 'FAIL'}${RST}] ${name}${detail ? ' ' + detail : ''}`);
}

function setupMachine(imgBytes) {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(imgBytes, imgOff);
  M.markDirty(imgOff, imgBytes.length);
  const imgEnd = (BASE + imgBytes.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });
  M.addRegion({ name: 'img_u', base: 0xA0020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });

  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);

  const dv = new DataView(M.buf);
  const toOff = (a) => ramOff + (((a >>> 0) & 0x1fffffff) - (RAM_BASE - 0x60000000));
  return {
    r8: (a) => M.U8[toOff(a)],
    r16: (a) => dv.getUint16(toOff(a), true),
    r32: (a) => dv.getUint32(toOff(a), true),
    w8: (a, v) => { M.U8[toOff(a)] = v & 0xff; },
    w16: (a, v) => { dv.setUint16(toOff(a), v & 0xffff, true); },
    w32: (a, v) => { dv.setUint32(toOff(a), v >>> 0, true); },
    cstr: (a) => {
      const out = [];
      for (let i = 0; i < 128; i++) {
        const b = M.ld8((a + i) >>> 0);
        if (b === 0) break;
        out.push(b);
      }
      return Buffer.from(out).toString('latin1');
    },
    put: (a, bytes) => { M.U8.set(bytes, toOff(a)); },
    slice: (a, n) => Buffer.from(M.U8.subarray(toOff(a), toOff(a) + n)),
  };
}

function simRet(mask, frame) {
  let sp = C.R[C.SP] >>> 0;
  let off = frame;
  const order = [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]];
  for (const [bit, reg] of order) {
    if (mask & bit) {
      off -= 4;
      C.R[reg] = M.ld32((sp + off) >>> 0);
    }
  }
  const newSp = (sp + frame) >>> 0;
  C.R[C.PC] = M.ld32(newSp) | 0;
  C.R[C.SP] = newSp | 0;
}

// ===========================================================================
// 1. HLS_EVENT hook + Caduceus LOOKS.BIN (v3 & v4) loader
// ===========================================================================
function runHlsTest(imgBytes, fileBytes, opts = {}) {
  const mem = setupMachine(imgBytes);
  mem.w8(BSS_LATCH, opts.latch ?? 0);
  mem.w32(BSS_PACK_PTR, opts.packPtr ?? 0);

  const SP0 = 0x61a00000;
  const SENT = { d2: 0x22222222, d3: 0x33333333, a2: 0x61a00800, a3: 0x61a00900 };
  C.resetCpu(500000);
  C.R[C.PC] = HLS_HOOK_SITE | 0;
  C.R[C.SP] = SP0 | 0;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0;
  C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;

  const calls = [];
  let allocated = false, freed = false, fpOpen = false;
  const FP = 0x61e09000;
  let steps = 0, fault = null;

  while (steps < 500000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === HLS_RESUME) break;
    if (pc === FW.WAIT_EVENT.addr) {
      calls.push('WAIT_EVENT');
      C.R[D0] = (opts.event ?? EVENT_HALFPRESS) | 0;
      simRet(FW.WAIT_EVENT.mask, FW.WAIT_EVENT.frame);
      continue;
    }
    if (pc === FW.FILEIF_FSIZE.addr) {
      const p = mem.cstr(C.R[A0] >>> 0);
      calls.push(`FSIZE(${p})`);
      if (opts.missing || p !== 'C:\\E118MOD\\LOOKS.BIN') {
        C.R[D0] = -1;
      } else {
        mem.w32(C.R[A1] >>> 0, opts.sizeHi ?? 0);
        mem.w32(C.R[D0] >>> 0, opts.fsize ?? fileBytes.length);
        C.R[D0] = 0;
      }
      simRet(FW.FILEIF_FSIZE.mask, FW.FILEIF_FSIZE.frame);
      continue;
    }
    if (pc === FW.SCHEAP_PHYALLOC.addr) {
      const sz = C.R[D0] >>> 0;
      calls.push(`PHYALLOC(${sz})`);
      if (opts.oom || sz > 16384) {
        C.R[A0] = 0;
      } else {
        allocated = true;
        C.R[A0] = PHY_BUF_UNC | 0;
      }
      simRet(FW.SCHEAP_PHYALLOC.mask, FW.SCHEAP_PHYALLOC.frame);
      continue;
    }
    if (pc === FW.SCHEAP_PHYFREE.addr) {
      const ptr = C.R[A0] >>> 0;
      calls.push(`PHYFREE(${ptr.toString(16)})`);
      if (ptr !== PHY_BUF_UNC) { fault = `PHYFREE bad ptr 0x${ptr.toString(16)}`; break; }
      freed = true;
      simRet(FW.SCHEAP_PHYFREE.mask, FW.SCHEAP_PHYFREE.frame);
      continue;
    }
    if (pc === FW.FILEIF_FOPEN.addr) {
      const p = mem.cstr(C.R[A0] >>> 0);
      const m = mem.cstr(C.R[A1] >>> 0);
      calls.push(`FOPEN(${p},${m})`);
      if (opts.fopenFail || p !== 'C:\\E118MOD\\LOOKS.BIN' || m !== 'r') {
        C.R[A0] = 0;
      } else {
        fpOpen = true;
        C.R[A0] = FP | 0;
      }
      simRet(FW.FILEIF_FOPEN.mask, FW.FILEIF_FOPEN.frame);
      continue;
    }
    if (pc === FW.FILEIF_FREAD.addr) {
      const buf = C.R[A0] >>> 0, sz = C.R[D0] >>> 0, cnt = C.R[D1] >>> 0, fp = C.R[A1] >>> 0;
      calls.push(`FREAD(buf=${buf.toString(16)},sz=${sz},cnt=${cnt})`);
      if (!fpOpen || fp !== FP || sz !== 1) {
        C.R[D0] = 0;
      } else {
        const n = Math.min(cnt, fileBytes.length);
        mem.put(buf, fileBytes.subarray(0, n));
        C.R[D0] = n | 0;
      }
      simRet(FW.FILEIF_FREAD.mask, opts.wreckFreadFrame ?? FW.FILEIF_FREAD.frame);
      continue;
    }
    if (pc === FW.FILEIF_FCLOSE.addr) {
      const fp = C.R[A0] >>> 0;
      calls.push(`FCLOSE(${fp.toString(16)})`);
      fpOpen = false;
      C.R[D0] = 0;
      simRet(FW.FILEIF_FCLOSE.mask, FW.FILEIF_FCLOSE.frame);
      continue;
    }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }

  const regsOk = (C.R[C.PC] >>> 0) === HLS_RESUME &&
    (C.R[C.SP] >>> 0) === SP0 &&
    (C.R[D0] >>> 0) === ((opts.event ?? EVENT_HALFPRESS) >>> 0) &&
    (C.R[D2] >>> 0) === SENT.d2 && (C.R[D3] >>> 0) === SENT.d3 &&
    (C.R[A2] >>> 0) === SENT.a2 && (C.R[A3] >>> 0) === SENT.a3;
  return { fault, steps, regsOk, calls, allocated, freed, latch: mem.r8(BSS_LATCH), packPtr: mem.r32(BSS_PACK_PTR) };
}

// ===========================================================================
// 2. Color Creator chroma neutralize (sub_604da4d2)
// ===========================================================================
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

  C.resetCpu(50000);
  C.R[A0] = REQ | 0;
  C.R[C.SP] = (SP0 - 0x18) | 0;
  mem.w32(SP0, STOP);
  C.R[C.PC] = CC_CHROMA_FN | 0;
  let steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) { C.step(); steps++; }
  return C.R[A0] >>> 0;
}

// ===========================================================================
// 3. Full sub_604e02c6 stage list (matrix + 12-sector S/H/L) + PEN-F parity
// ===========================================================================
function unpackLooksSat(looks, idx) {
  const off = 64 + idx * 64;
  const tf = looks[off + 32];
  if (tf === 1 && looks[off + 44] === 1) {
    return Array.from({ length: 12 }, (_, k) => {
      let nib = (looks[off + 38 + (k >> 1)] >> (4 * (k & 1))) & 0xf;
      if (nib >= 8) nib -= 16;
      return nib;
    });
  }
  if (tf === 0) return Array.from({ length: 12 }, (_, k) => looks.readInt8(off + 33 + k));
  return new Array(12).fill(0);
}

function refPackMatrix(M) {
  // Exact JS port of E-M5 II 0x604dc445 (same as E-P7 0x603ace56)
  const u16 = (x) => x & 0xffff;
  const s16 = (x) => ((x << 16) >> 16);
  const out = new Array(9).fill(0);
  out[1] = u16(M[1]) & 0xfffe;
  out[2] = u16(M[2]);
  out[0] = u16(128 - (out[1] + out[2]));
  let m10 = u16(M[3]), m12 = u16(M[5]);
  if ((s16(m10) + s16(m12)) & 1) { m10 &= 0xfffe; m12 &= 0xfffe; }
  out[3] = m10; out[5] = m12;
  out[4] = u16(128 - (m10 + m12));
  out[6] = u16(M[6]);
  out[7] = u16(M[7]) & 0xfffe;
  out[8] = u16(128 - (out[6] + out[7]));
  return out;
}

function refApplyLookMatrix(stockWords, L6) {
  const s16 = (x) => ((x << 16) >> 16);
  const M = [
    s16(stockWords[0] & 0xffff), s16(stockWords[0] >>> 16),
    s16(stockWords[1] & 0xffff), s16(stockWords[1] >>> 16),
    s16(stockWords[2] & 0xffff), s16(stockWords[2] >>> 16),
    s16(stockWords[3] & 0xffff), s16(stockWords[3] >>> 16),
    s16(stockWords[4] & 0xffff),
  ];
  const [l01, l02, l10, l12, l20, l21] = L6;
  const nij = (ij, aj, bj, la, lb) => M[ij] + ((la * (M[aj] - M[ij]) + lb * (M[bj] - M[ij]) + 64) >> 7);
  const N = [
    0, nij(1, 4, 7, l01, l02), nij(2, 5, 8, l01, l02),
    nij(3, 0, 6, l10, l12), 0, nij(5, 2, 8, l10, l12),
    nij(6, 0, 3, l20, l21), nij(7, 1, 4, l20, l21), 0,
  ];
  const p = refPackMatrix(N);
  return [
    (p[0] | (p[1] << 16)) >>> 0,
    (p[2] | (p[3] << 16)) >>> 0,
    (p[4] | (p[5] << 16)) >>> 0,
    (p[6] | (p[7] << 16)) >>> 0,
    p[8] >>> 0,
  ];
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
  mem.w8(REQ + 1074, hue);
  mem.w8(REQ + 1075, sat & 0xff);
  // Seed a valid identity-sum (0x80) 3x3 colour matrix in REQ+1020 (9 x s16)
  // Typical Olympus sensor matrix summing to 128 per row:
  const seedM = [160, -24, -8, -16, 152, -8, -4, -20, 152];
  for (let i = 0; i < 9; i++) mem.w16(REQ + 1020 + i * 2, seedM[i] & 0xffff);

  C.resetCpu(500000);
  C.R[A0] = CTX | 0;
  C.R[C.SP] = (SP0 - 0x28) | 0;
  mem.w32(SP0, STOP);
  C.R[C.PC] = STAGE_LIST_E118 | 0;

  let steps = 0, fault = null;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 500000) {
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const out = mem.slice(O, 0x2000);
  const lutOffs = Array.from({ length: 10 }, (_, i) => out.readUInt32LE(5172 + 4 * i) - COLOR_TABLE_E118);
  const mtxWords = Array.from({ length: 5 }, (_, i) => out.readUInt32LE(88 + 4 * i));
  return {
    fault, steps,
    records: out.subarray(676, 676 + 288),
    control: out.subarray(964, 968).toString('hex'),
    dirty: mem.slice(CTX + 100, 4).toString('hex'),
    lutOffs, mtxWords,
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
  C.R[A0] = CTX | 0;
  C.R[C.SP] = (SP0 - 0x14) | 0;
  mem.w32(SP0, STOP);
  C.R[C.PC] = SELECTOR_E122 | 0;
  let steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 500000) { C.step(); steps++; }
  const out = mem.slice(O, 0x2000);
  const lutOffs = Array.from({ length: 10 }, (_, i) => out.readUInt32LE(5172 + 4 * i) - COLOR_TABLE_E122);
  return {
    records: out.subarray(676, 676 + 288),
    control: out.subarray(964, 968).toString('hex'),
    dirty: mem.slice(CTX + 100, 4).toString('hex'),
    lutOffs,
  };
}

function applyExpectedHL(penfRecs, looks, idx) {
  const out = Buffer.from(penfRecs);
  const off = 64 + idx * 64;
  if ((looks[off + 31] & 2) === 0) return out;
  for (let r = 0; r < 12; r++) {
    const w = PERM[r];
    const h = looks.readInt8(off + w);
    const l = looks.readInt8(off + 12 + w);
    out.writeInt16LE(HUE_LUT[h + 7], r * 24 + 18);
    out.writeInt16LE(L_LUT[l + 7], r * 24 + 22);
  }
  return out;
}

// ===========================================================================
// 4. White Balance shift & CC tint bypass (sub_604e3a24)
// ===========================================================================
function runWbCalc(imgBytes, { mode, hue = 0, sat = 0, ab = 0, gm = 0, inGains = [512, 384, 256, 256], packBytes = null }) {
  const mem = setupMachine(imgBytes);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
  }
  const OUT = 0x61900000, IN = 0x61900100, MODE = 0x61900200, SP0 = 0x61a00000, STOP = 0x61b00000;
  for (let i = 0; i < 4; i++) mem.w16(IN + i * 2, inGains[i]);
  mem.w8(MODE + 0, (mode >>> 24) & 0xff);
  mem.w8(MODE + 1, (mode >>> 16) & 0xff);
  mem.w16(MODE + 2, mode & 0xffff);

  const CALLER_SP = SP0;
  mem.w32(CALLER_SP + 0, STOP);
  mem.w32(CALLER_SP + 4, MODE);
  mem.w32(CALLER_SP + 8, 0);
  mem.w32(CALLER_SP + 12, 0);
  mem.w32(CALLER_SP + 16, hue & 0xff);
  mem.w32(CALLER_SP + 20, sat & 0xff);

  C.resetCpu(200000);
  C.R[A0] = OUT | 0; C.R[A1] = IN | 0;
  C.R[D0] = ab | 0; C.R[D1] = gm | 0;
  C.R[C.SP] = (CALLER_SP - 84) | 0;
  mem.w32(CALLER_SP - 4, 0x11111111);
  mem.w32(CALLER_SP - 8, 0x22222222);
  mem.w32(CALLER_SP - 12, 0x33333333);
  mem.w32(CALLER_SP - 16, 0x44444444);
  C.R[C.PC] = WB_CALC_E118 | 0;

  let steps = 0, fault = null;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 200000) {
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const gains = [mem.r16(OUT), mem.r16(OUT + 2), mem.r16(OUT + 4), mem.r16(OUT + 6)];
  const regsOk = ((C.R[C.PC] >>> 0) === STOP) && ((C.R[C.SP] >>> 0) === CALLER_SP) &&
                 ((C.R[D2] >>> 0) === 0x11111111) && ((C.R[D3] >>> 0) === 0x22222222) &&
                 ((C.R[A2] >>> 0) === 0x33333333) && ((C.R[A3] >>> 0) === 0x44444444);
  return { fault, steps, gains, regsOk };
}

// ===========================================================================
const stockImg = fs.readFileSync(STOCK_IMG);
const patchedImg = fs.readFileSync(PATCHED_IMG);
const penfImg = fs.readFileSync(PENF_IMG);
const looksV4 = fs.readFileSync(LOOKS_V4);
const looksV3 = fs.readFileSync(LOOKS_V3);

console.log('=== 1. HLS_EVENT hook + Caduceus LOOKS.BIN (v3 & v4) loader ===');
let r = runHlsTest(patchedImg, looksV4);
check('v4 LOOKS.BIN (v0.36.1, 2624 B): zero faults, regs/sp intact, published',
      r.fault === null && r.regsOk && r.latch === 1 && r.packPtr === PHY_BUF_UNC,
      r.fault || `${r.steps} steps, ptr=0x${r.packPtr.toString(16)}`);
check('v4 LOOKS.BIN: exact call sequence FSIZE -> PHYALLOC(4096) -> FOPEN -> FREAD -> FCLOSE',
      r.calls.map((c) => c.split('(')[0]).join(',') === 'WAIT_EVENT,FSIZE,PHYALLOC,FOPEN,FREAD,FCLOSE',
      r.calls.join(' -> '));

r = runHlsTest(patchedImg, looksV3);
check('v3 LOOKS.BIN (v0.33a, 2112 B): zero faults, regs/sp intact, published',
      r.fault === null && r.regsOk && r.latch === 1 && r.packPtr === PHY_BUF_UNC,
      r.fault || `${r.steps} steps`);

r = runHlsTest(patchedImg, looksV4, { latch: 1, packPtr: PHY_BUF_UNC });
check('second half-press: latch skips loader', r.fault === null && r.regsOk && r.calls.length === 1);

r = runHlsTest(patchedImg, looksV4, { event: 0x02000101 });
check('non-halfpress event: loader skipped, latch=0', r.fault === null && r.regsOk && r.latch === 0 && r.packPtr === 0);

r = runHlsTest(patchedImg, null, { missing: true });
check('missing LOOKS.BIN: fail-safe (pack_ptr=0, no alloc)', r.fault === null && r.regsOk && r.packPtr === 0 && !r.allocated);

const badV3Crc = Buffer.from(looksV4); badV3Crc[80] ^= 0xff;
r = runHlsTest(patchedImg, badV3Crc);
check('corrupt v3 CRC: rejected, freed, pack_ptr=0', r.fault === null && r.regsOk && r.packPtr === 0 && r.freed);

const badV4ExtCrc = Buffer.from(looksV4); badV4ExtCrc[looksV4.length - 1] ^= 0xff;
r = runHlsTest(patchedImg, badV4ExtCrc);
check('corrupt v4 extension CRC: rejected, freed, pack_ptr=0', r.fault === null && r.regsOk && r.packPtr === 0 && r.freed);

const badMagic = Buffer.from(looksV4); badMagic[0] ^= 0xff;
r = runHlsTest(patchedImg, badMagic);
check('bad magic: rejected, freed, pack_ptr=0', r.fault === null && r.regsOk && r.packPtr === 0 && r.freed);

r = runHlsTest(patchedImg, looksV4, { fsize: 4096 });
check('oversize (>2624 B): rejected before alloc', r.fault === null && r.regsOk && r.packPtr === 0 && !r.allocated);

r = runHlsTest(patchedImg, looksV4, { oom: true });
check('OOM: fail-safe, pack_ptr=0', r.fault === null && r.regsOk && r.packPtr === 0);

r = runHlsTest(patchedImg, looksV4, { wreckFreadFrame: 0x10 });
check('negative control: wrong fread frame caught', r.fault !== null || !r.regsOk);

console.log('\n=== 2. Color Creator chroma curve neutralize (sub_604da4d2) ===');
const stockCurve0 = runChroma(stockImg, { mode: 9, hue: 0, sat: 2 });
const stockCurve1 = runChroma(stockImg, { mode: 9, hue: 1, sat: 2 });
const stockCurve29 = runChroma(stockImg, { mode: 9, hue: 29, sat: 2 });
check('slot 0 (stock CC): exact stock curve', runChroma(patchedImg, { mode: 9, hue: 0, sat: 2, packBytes: looksV4 }) === stockCurve0);
check('slot 1 (Velvia, colour): neutralized to 0x605fd9d9', runChroma(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: looksV4 }) === CC_CHROMA_NEUTRAL_CURVE);
check('slot 29 (Atrophy, colour): neutralized to 0x605fd9d9', runChroma(patchedImg, { mode: 9, hue: 29, sat: 2, packBytes: looksV4 }) === CC_CHROMA_NEUTRAL_CURVE);
check('pack_ptr == 0: exact stock curve', runChroma(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: null }) === stockCurve1);
// Test a file where look 0 is mono (class=1) -> slot 1 must fall back to stock
const monoTest = Buffer.from(looksV4); monoTest[64 + 45] = 1;
check('mono look (class=1) in slot 1: falls back to stock curve',
      runChroma(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: monoTest }) === stockCurve1);

console.log('\n=== 3. Full sub_604e02c6: Caduceus v0.36.1 12-sector H+S+L & v4 3x3 Matrix ===');
const stockM9 = runStageListE118(stockImg, { mode: 9, hue: 1, sat: 2 });
const patchM9NoPack = runStageListE118(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: null });
const patchM9Slot0 = runStageListE118(patchedImg, { mode: 9, hue: 0, sat: 2, packBytes: looksV4 });
check('mode 9 with pack_ptr==0: 100% bit-identical to stock', patchM9NoPack.O === stockM9.O && patchM9NoPack.G === stockM9.G);
check('mode 9 slot 0 (stock CC): 100% bit-identical to stock', patchM9Slot0.O === stockM9.O && patchM9Slot0.G === stockM9.G);

for (const m of [1, 2, 3, 5]) {
  const s = runStageListE118(stockImg, { mode: m });
  const p = runStageListE118(patchedImg, { mode: m, packBytes: looksV4 });
  check(`stock picture mode ${m} untouched with LOOKS.BIN loaded`, p.O === s.O && p.G === s.G);
}

// Test representative official Caduceus v0.36.1 looks (including non-zero H, S, L AND 3x3 matrix!)
const nV4 = looksV4.readUInt16LE(24);
const testSlots = [1, 3, 4, 9, 10, 14, 16, 29]; // Velvia, Cl.Chrome, ClassicNeg, Kodachrome64, Portra400, CineStill800, FauxIR, Atrophy
for (const slot of testSlots) {
  const idx = slot - 1;
  const off = 64 + idx * 64;
  const name = looksV4.subarray(off + 48, off + 61).toString('ascii').replace(/\0.*$/, '');
  const sat12 = unpackLooksSat(looksV4, idx);
  const penf = runPenfSelector(penfImg, sat12);
  const expRecs = applyExpectedHL(penf.records, looksV4, idx);
  const em5 = runStageListE118(patchedImg, { mode: 9, hue: slot, sat: 0, packBytes: looksV4 });
  const extOff = 64 + nV4 * 64 + idx * 16;
  const mtx6 = Array.from({ length: 6 }, (_, i) => looksV4.readInt8(extOff + 1 + i));
  const hasMtx = mtx6.some((v) => v !== 0);
  const expMtx = hasMtx ? refApplyLookMatrix(stockM9.mtxWords, mtx6) : stockM9.mtxWords;

  check(`slot ${slot} (${name}): 288-B H+S+L records == Caduceus v0.36.1`,
        em5.fault === null && em5.records.equals(expRecs),
        em5.fault || `ctrl=${em5.control}`);
  check(`slot ${slot} (${name}): 3x3 colour matrix ${hasMtx ? '[' + mtx6.join(',') + ']' : '(identity)'} == exact N=L*M`,
        JSON.stringify(em5.mtxWords) === JSON.stringify(expMtx),
        `got=[${em5.mtxWords.map(x => x.toString(16)).join(',')}]`);
}

// Verify v3 LOOKS.BIN applies H+S+L and leaves matrix stock
const em5V3 = runStageListE118(patchedImg, { mode: 9, hue: 1, sat: 0, packBytes: looksV3 });
const penfV3 = runPenfSelector(penfImg, unpackLooksSat(looksV3, 0));
check('v3 LOOKS.BIN slot 1: 288-B H+S+L exact & matrix untouched (stock)',
      em5V3.fault === null && em5V3.records.equals(applyExpectedHL(penfV3.records, looksV3, 0)) &&
      JSON.stringify(em5V3.mtxWords) === JSON.stringify(stockM9.mtxWords));

console.log('\n=== 4. Per-Look White Balance Shift (0x604e3a5d) + CC Tint Bypass (0x604e3bd6) ===');
const wbBase = [512, 384, 256, 256];
const wbStockM2 = runWbCalc(stockImg, { mode: 2, hue: 4, inGains: wbBase });
const wbStockCC4 = runWbCalc(stockImg, { mode: 9, hue: 4, inGains: wbBase });
const wbStockCC0 = runWbCalc(stockImg, { mode: 9, hue: 0, inGains: wbBase });
const wbStockUserShift = runWbCalc(stockImg, { mode: 2, ab: 4, gm: 2, inGains: wbBase });
const wbExpProvia = runWbCalc(stockImg, { mode: 2, ab: 0, gm: -3, inGains: wbBase });
const wbExpCinestill = runWbCalc(stockImg, { mode: 2, ab: -2, gm: 0, inGains: wbBase });
const wbExpCuban = runWbCalc(stockImg, { mode: 2, ab: 3, gm: 0, inGains: wbBase });

const wbSlot0 = runWbCalc(patchedImg, { mode: 9, hue: 0, inGains: wbBase, packBytes: looksV4 });
const wbNoPack = runWbCalc(patchedImg, { mode: 9, hue: 4, inGains: wbBase, packBytes: null });
const wbVelvia = runWbCalc(patchedImg, { mode: 9, hue: 1, ab: 4, gm: 2, inGains: wbBase, packBytes: looksV4 });
const wbProvia = runWbCalc(patchedImg, { mode: 9, hue: 5, ab: 4, gm: 2, inGains: wbBase, packBytes: looksV4 });
const wbCinestill = runWbCalc(patchedImg, { mode: 9, hue: 14, ab: 4, gm: 2, inGains: wbBase, packBytes: looksV4 });
const wbCuban = runWbCalc(patchedImg, { mode: 9, hue: 20, ab: -3, gm: 1, inGains: wbBase, packBytes: looksV4 });

check('slot 0 (stock CC): exact stock CC WB tint', JSON.stringify(wbSlot0.gains) === JSON.stringify(wbStockCC0.gains));
check('pack_ptr == 0: exact stock CC WB tint', JSON.stringify(wbNoPack.gains) === JSON.stringify(wbStockCC4.gains));
check('slot 1 (Velvia, wb_flags=0): strips CC tint & preserves user A+4/G+2',
      wbVelvia.fault === null && wbVelvia.regsOk && JSON.stringify(wbVelvia.gains) === JSON.stringify(wbStockUserShift.gains),
      `got=${wbVelvia.gains} exp=${wbStockUserShift.gains}`);
check('slot 5 (Provia 400, A0/G-3): applies look WB A0/G-3 (overrides user A+4/G+2)',
      wbProvia.fault === null && wbProvia.regsOk && JSON.stringify(wbProvia.gains) === JSON.stringify(wbExpProvia.gains),
      `got=${wbProvia.gains} exp=${wbExpProvia.gains}`);
check('slot 14 (CineStill 800T, A-2/G0): applies look WB A-2/G0',
      wbCinestill.fault === null && wbCinestill.regsOk && JSON.stringify(wbCinestill.gains) === JSON.stringify(wbExpCinestill.gains),
      `got=${wbCinestill.gains} exp=${wbExpCinestill.gains}`);
check('slot 20 (Cuban Neg, A+3/G0): applies look WB A+3/G0',
      wbCuban.fault === null && wbCuban.regsOk && JSON.stringify(wbCuban.gains) === JSON.stringify(wbExpCuban.gains),
      `got=${wbCuban.gains} exp=${wbExpCuban.gains}`);

const pass = results.filter(Boolean).length;
const allOk = pass === results.length;
console.log(`\n${'='.repeat(64)}\n${pass}/${results.length} checks passed  ${allOk ? GREEN + 'OM-EMU REAL-ISA VERIFIED' : RED + 'FAILED'}${RST}`);
process.exit(allOk ? 0 : 1);
