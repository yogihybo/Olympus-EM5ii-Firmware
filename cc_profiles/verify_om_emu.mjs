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
const SDRAM_POOL_MODE = 0xa1c2baec;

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
  if (opts.plTry) mem.w32(((opts.packPtr ?? 0) + 8160) >>> 0, 0x54313145);   // plugin layer 'E11T'
  if (opts.apTry) mem.w32(((opts.packPtr ?? 0) + 8176) >>> 0, 0x50413145);   // auto pool 'E1AP'
  mem.w16(SDRAM_POOL_MODE, opts.pool ?? 2);
  const props = [];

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
    if (pc === 0x60076bc6) {                         // PROP_GET [d2,d3],12 stand-in
      const key = C.R[D0] >>> 0;
      props.push(key);
      C.R[D0] = key === 38017 ? (opts.picMode ?? 2) : 0;
      simRet(0xc0, 12);
      continue;
    }
    if (pc === 0x602e7599) {                         // api_rec_Notify_Rec_Mode_Change [],4
      calls.push(`NOTIFY(pool=${mem.r16(SDRAM_POOL_MODE)})`);
      simRet(0x00, 4);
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
  const pp = mem.r32(BSS_PACK_PTR);
  return { fault, steps, regsOk, calls, props, allocated, freed, latch: mem.r8(BSS_LATCH), packPtr: pp,
           apMark: pp ? mem.r32((pp + 8176) >>> 0) : 0 };
}

// ===========================================================================
// 2. Color Creator chroma neutralize (sub_604da4d2)
// ===========================================================================
function runChroma(imgBytes, { mode, hue, sat, packBytes }) {
  const mem = setupMachine(imgBytes);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    mem.w32(PHY_BUF_UNC + 3072, 0);
    mem.w32(PHY_BUF_UNC + 3076, 0);
    mem.w32(PHY_BUF_UNC + 3080, 0);
    mem.w32(PHY_BUF_UNC + 3084, 0xffffffff);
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
    mem.w32(PHY_BUF_UNC + 3072, 0);
    mem.w32(PHY_BUF_UNC + 3076, 0);
    mem.w32(PHY_BUF_UNC + 3080, 0);
    mem.w32(PHY_BUF_UNC + 3084, 0xffffffff);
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
  const gammaPtrs = [out.readUInt32LE(4644), out.readUInt32LE(4648), out.readUInt32LE(4652)];
  const tonePtr = out.readUInt32LE(4656);
  const toneLut = Array.from({ length: 256 }, (_, i) => out.readUInt16LE(4660 + i * 2));
  const readLut256 = (addr) => {
    const arr = new Array(256);
    for (let i = 0; i < 256; i++) arr[i] = M.ld16((addr + i * 2) >>> 0);
    return arr;
  };
  return {
    fault, steps,
    records: out.subarray(676, 676 + 288),
    control: out.subarray(964, 968).toString('hex'),
    dirty: mem.slice(CTX + 100, 4).toString('hex'),
    lutOffs, mtxWords,
    gammaPtrs,
    gammaRGB: gammaPtrs.map((p) => (p ? readLut256(p) : null)),
    tonePtr,
    toneActiveLut: tonePtr ? readLut256(tonePtr) : null,
    toneLut,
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
    mem.w32(PHY_BUF_UNC + 3072, 0);
    mem.w32(PHY_BUF_UNC + 3076, 0);
    mem.w32(PHY_BUF_UNC + 3080, 0);
    mem.w32(PHY_BUF_UNC + 3084, 0xffffffff);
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
check('v4 LOOKS.BIN: exact call sequence FSIZE -> PHYALLOC(8192) -> FOPEN -> FREAD -> FCLOSE, then plugin probe',
      r.calls.map((c) => c.split('(')[0]).join(',') === 'WAIT_EVENT,FSIZE,PHYALLOC,FOPEN,FREAD,FCLOSE,FSIZE' &&
      r.calls[6] === 'FSIZE(C:\\E118MOD\\PLUGIN.BIN)',
      r.calls.join(' -> '));

r = runHlsTest(patchedImg, looksV3);
check('v3 LOOKS.BIN (v0.33a, 2112 B): zero faults, regs/sp intact, published',
      r.fault === null && r.regsOk && r.latch === 1 && r.packPtr === PHY_BUF_UNC,
      r.fault || `${r.steps} steps`);

r = runHlsTest(patchedImg, looksV4, { latch: 1, packPtr: PHY_BUF_UNC, plTry: true, apTry: true });
check('second half-press: latch skips loader (and plugin/auto-pool try-marks skip both probes)',
      r.fault === null && r.regsOk && r.calls.length === 1 && r.props.length === 0, r.calls.join(' -> '));

// ap_post (notes/24): one stock api_rec_Notify_Rec_Mode_Change after LOOKS.BIN loads, CC only
r = runHlsTest(patchedImg, looksV4, { picMode: 9, pool: 2 });
check('ap_post: first half-press in Color Creator (pool 2) -> exactly one stock NOTIFY after the load, before the plugin probe; marker set',
      r.fault === null && r.regsOk && r.packPtr === PHY_BUF_UNC && r.apMark === 0x50413145 &&
      r.calls.map((c) => c.split('(')[0]).join(',') === 'WAIT_EVENT,FSIZE,PHYALLOC,FOPEN,FREAD,FCLOSE,NOTIFY,FSIZE' &&
      r.props.join(',') === '38017',
      `${r.fault} steps=${r.steps} props=${r.props} ` + r.calls.join(' -> '));
r = runHlsTest(patchedImg, looksV4, { picMode: 9, pool: 1 });
check('ap_post: Color Creator with the pool already 1 -> no NOTIFY (marker set)',
      r.fault === null && r.regsOk && !r.calls.some((c) => c.startsWith('NOTIFY')) && r.apMark === 0x50413145,
      r.calls.join(' -> '));
r = runHlsTest(patchedImg, looksV4, { picMode: 2 });
check('ap_post: Natural -> no NOTIFY; marker set, so a later switch into CC is left to stock',
      r.fault === null && r.regsOk && !r.calls.some((c) => c.startsWith('NOTIFY')) && r.apMark === 0x50413145);
r = runHlsTest(patchedImg, looksV4, { latch: 1, packPtr: PHY_BUF_UNC, plTry: true, picMode: 9, pool: 2 });
check('ap_post: LOOKS loaded on an earlier press, marker unset -> one NOTIFY on this press',
      r.fault === null && r.regsOk && r.calls.join(',') === 'WAIT_EVENT,NOTIFY(pool=2)');
r = runHlsTest(patchedImg, null, { missing: true, picMode: 9, pool: 2 });
check('ap_post: LOOKS.BIN missing -> no PROP_GET, no NOTIFY',
      r.fault === null && r.regsOk && r.props.length === 0 && !r.calls.some((c) => c.startsWith('NOTIFY')));
r = runHlsTest(patchedImg, looksV4, { latch: 1, packPtr: PHY_BUF_UNC, plTry: true, event: 0x02000101, picMode: 9 });
check('ap_post: non-halfpress event -> no PROP_GET, no NOTIFY',
      r.fault === null && r.regsOk && r.props.length === 0 && r.calls.length === 1);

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
// Test a file where look 0 is mono (class=1) -> now supported! chroma curve neutralized
const monoTest = Buffer.from(looksV4); monoTest[64 + 45] = 1;
check('mono look (class=1) in slot 1: neutralized to 0x605fd9d9 (B&W supported)',
      runChroma(patchedImg, { mode: 9, hue: 1, sat: 2, packBytes: monoTest }) === CC_CHROMA_NEUTRAL_CURVE);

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

// ===========================================================================
// 5. Tier 1: Base Tone Curve, Split Toning (10-bit), Per-Look Tone (H/S/M + B/W)
// ===========================================================================
console.log('\n=== 5. Tier 1: Base Curve, Split Toning & Per-Look Tone (H/S/M + B/W) ===');

const ST_K = [
  [7, 7, -57], [26, -4, -47], [37, -12, -33], [43, -18, -18],
  [39, -26, 29], [17, -19, 53], [-11, -5, 56], [-33, 9, 39],
  [-43, 18, 18], [-45, 24, -5], [-36, 25, -36], [-13, 17, -55],
];

function readRomCurve256(img, vma) {
  const off = vma - BASE;
  return Array.from({ length: 256 }, (_, i) => img.readUInt16LE(off + i * 2));
}

function validSplitByte(b) {
  if (!b) return 0;
  const col = b & 0xf;
  const str = (b << 24) >> 28;
  if (col >= 12 || str === 0 || str < -5 || str > 5) return 0;
  return b;
}

function refSplitTone10(srcCurve, shByte, hiByte) {
  const sh = validSplitByte(shByte), hi = validSplitByte(hiByte);
  const shCol = sh & 0xf, shStr = (sh << 24) >> 28;
  const hiCol = hi & 0xf, hiStr = (hi << 24) >> 28;
  return [0, 1, 2].map((ch) => {
    const Ks = sh ? ST_K[shCol][ch] * shStr : 0;
    const Kh = hi ? ST_K[hiCol][ch] * hiStr : 0;
    const out = new Array(256);
    let rmax = 0;
    for (let i = 0; i < 256; i++) {
      let t = srcCurve[i] > 1023 ? 1023 : srcCurve[i];
      const s = 1023 - t;
      const ws = ((((t * s) >>> 10) * s) >>> 10);
      const wh = ((((t * t) >>> 10) * s) >>> 10);
      const d = (Ks * ws + Kh * wh) >> 8;
      let y = t + d;
      if (y < 0) y = 0;
      if (y > 1023) y = 1023;
      if (y < rmax) y = rmax;
      rmax = y;
      out[i] = y;
    }
    return out;
  });
}

function refBlacksWhites10(srcLut, B, W) {
  const b = (B >= -5 && B <= 5) ? B : 0;
  const w = (W >= -5 && W <= 5) ? W : 0;
  if (b === 0 && w === 0) return srcLut.slice();
  const lo = b > 0 ? 8 * b : 0;
  const cB = b < 0 ? -12 * b : 0;
  const hi = w < 0 ? 1023 + 10 * w : 1023;
  const cW = w > 0 ? 12 * w : 0;
  const K = (hi - lo) * 1025;
  const out = new Array(256);
  let rmax = 0;
  for (let i = 0; i < 256; i++) {
    let y = srcLut[i] > 1023 ? 1023 : srcLut[i];
    const t = 1023 - y;
    const toe = (cB * ((((t * t) >>> 10) * t) >>> 10)) >>> 10;
    y = y - toe;
    if (y < 0) y = 0;
    const shd = (cW * ((((y * y) >>> 10) * y) >>> 10)) >>> 10;
    y = y + shd;
    if (y > 1023) y = 1023;
    y = lo + (((y * K + 1048575) >>> 0) >>> 20);
    if (y < rmax) y = rmax;
    rmax = y;
    out[i] = y;
  }
  return out;
}

function refStockHsmSpline(img, baseLut, hi, mid, sh) {
  if (hi === 0 && mid === 0 && sh === 0) return baseLut.slice();
  const mem = setupMachine(img);
  const IN5 = 0x61910000, KNOTS = 0x61910100, LUT = 0x61910200, SP0 = 0x61a00000, STOP = 0x61b00000;
  const vals5 = [0, 0, hi, mid, sh];
  for (let i = 0; i < 5; i++) mem.w16(IN5 + i * 2, vals5[i] & 0xffff);
  for (let i = 0; i < 256; i++) mem.w16(LUT + i * 2, baseLut[i] & 0xffff);
  // 0x604a6018([], 16)
  C.resetCpu(50000);
  C.R[A0] = IN5 | 0; C.R[A1] = KNOTS | 0;
  C.R[C.SP] = (SP0 - 16) | 0; mem.w32(SP0, STOP); C.R[C.PC] = 0x604a6018 | 0;
  while ((C.R[C.PC] >>> 0) !== STOP) C.step();
  // 0x604a62d9([d2,d3,a2,a3], 16)
  C.resetCpu(100000);
  C.R[A0] = LUT | 0; C.R[A1] = KNOTS | 0; C.R[D0] = 0;
  C.R[C.SP] = (SP0 - 32) | 0; mem.w32(SP0, STOP); C.R[C.PC] = 0x604a62d9 | 0;
  while ((C.R[C.PC] >>> 0) !== STOP) C.step();
  return Array.from({ length: 256 }, (_, i) => mem.r16(LUT + i * 2));
}

const CURVE_VMA = {
  0: 0x60601504, // stock default (standard)
  1: 0x60601504, // standard (row 0)
  2: 0x60601904, // auto (row 2)
  3: 0x60601d04, // pale (row 3)
  4: 0x60602104, // light (row 4)
  5: 0x60603104, // pop (row 8)
  6: 0x60607904, // flat (E-M5 II native Flat movie curve)
  7: 0x60607904, // log (mapped to Flat movie curve on E-M5 II)
};

// 5a. Base Curve + Split Toning + Per-Look Tone on real Standard 1.3 looks
const stockToneBase = stockM9.toneActiveLut;
for (const [slot, name] of [
  [1, 'Velvia'],
  [2, 'Astia'],
  [4, 'Classic Neg'],
  [7, 'Eterna'],
  [14, 'CineStill800'],
  [15, 'Pro 400H'],
  [17, 'Kodachrome25'],
  [24, 'CineStill50D'],
  [28, 'Cross Proc.'],
]) {
  const idx = slot - 1;
  const recOff = 64 + idx * 64;
  const extOff = 64 + 64 * looksV4.readUInt16LE(24) + idx * 16;
  const curve = looksV4[extOff];
  const shB = looksV4[recOff + 61], hiB = looksV4[recOff + 62];
  const B = looksV4.readInt8(recOff + 33), W = looksV4.readInt8(recOff + 34);
  const Hi = looksV4.readInt8(recOff + 35), Mid = looksV4.readInt8(recOff + 36), Sh = looksV4.readInt8(recOff + 37);

  const r = runStageListE118(patchedImg, { mode: 9, hue: slot, sat: 0, packBytes: looksV4 });
  const baseRom = readRomCurve256(stockImg, CURVE_VMA[curve]);
  const hasST = validSplitByte(shB) !== 0 || validSplitByte(hiB) !== 0;
  const expRGB = hasST ? refSplitTone10(baseRom, shB, hiB) : [baseRom, baseRom, baseRom];

  const gammaMatch = r.fault === null &&
    [0, 1, 2].every((ch) => JSON.stringify(r.gammaRGB[ch]) === JSON.stringify(expRGB[ch]));
  check(`slot ${slot} (${name}): gamma curve=${curve} + split=(${shB.toString(16)},${hiB.toString(16)}) 3x256 bit-exact`,
        gammaMatch,
        hasST ? `R/G/B ptrs=${r.gammaPtrs.map(x => x.toString(16)).join(',')}` : `ptr=0x${r.gammaPtrs[0].toString(16)}`);

  const expHsm = refStockHsmSpline(stockImg, stockToneBase, Hi, Mid, Sh);
  const expTone = refBlacksWhites10(expHsm, B, W);
  const toneMatch = r.fault === null && JSON.stringify(r.toneActiveLut) === JSON.stringify(expTone);
  check(`slot ${slot} (${name}): tone (B=${B},W=${W},Hi=${Hi},Mid=${Mid},Sh=${Sh}) 256-u16 bit-exact`,
        toneMatch,
        `ptr=0x${r.tonePtr.toString(16)} [0,64,128,255]=[${r.toneActiveLut[0]},${r.toneActiveLut[64]},${r.toneActiveLut[128]},${r.toneActiveLut[255]}]`);
}

// 5b. Synthetic v4 LOOKS.BIN verifying all 7 base curves (1..7) + negative split strength + invalid split guards
const synthLooks = Buffer.from(looksV4);
const synthN = synthLooks.readUInt16LE(24);
const synthExtBase = 64 + 64 * synthN;
for (let c = 1; c <= 7; c++) {
  const idx = c - 1;
  synthLooks[64 + idx * 64 + 61] = 0; // clear split toning for pure base-curve test
  synthLooks[64 + idx * 64 + 62] = 0;
  synthLooks[synthExtBase + idx * 16] = c;
}
// Slot 8: negative split strength (-5 Blue = 0xb6, +5 Red = 0x53); Slot 9: invalid split bytes (col=13, str=-7)
synthLooks[64 + 7 * 64 + 61] = 0xb6;
synthLooks[64 + 7 * 64 + 62] = 0x53;
synthLooks[synthExtBase + 7 * 16] = 5; // pop + negative split
synthLooks[64 + 8 * 64 + 61] = 0x2d; // invalid col=13
synthLooks[64 + 8 * 64 + 62] = 0x91; // invalid str=-7
synthLooks[synthExtBase + 8 * 16] = 0;

for (let c = 1; c <= 7; c++) {
  const r = runStageListE118(patchedImg, { mode: 9, hue: c, sat: 0, packBytes: synthLooks });
  const exp = readRomCurve256(stockImg, CURVE_VMA[c]);
  check(`base curve ${c} (0x${CURVE_VMA[c].toString(16)}): selects exact E-M5 II ROM curve`,
        r.fault === null && r.gammaPtrs[0] === CURVE_VMA[c] && JSON.stringify(r.gammaRGB[0]) === JSON.stringify(exp));
}
const rNegSt = runStageListE118(patchedImg, { mode: 9, hue: 8, sat: 0, packBytes: synthLooks });
const expNegSt = refSplitTone10(readRomCurve256(stockImg, CURVE_VMA[5]), 0xb6, 0x53);
check('split toning negative strength (-5 Blue / +5 Red on Pop curve): 3x256 bit-exact',
      rNegSt.fault === null && [0, 1, 2].every((ch) => JSON.stringify(rNegSt.gammaRGB[ch]) === JSON.stringify(expNegSt[ch])));

const rBadSt = runStageListE118(patchedImg, { mode: 9, hue: 9, sat: 0, packBytes: synthLooks });
check('invalid split bytes (col=13 / str=-7): safely ignored (stock curve)',
      rBadSt.fault === null && rBadSt.gammaPtrs[0] === 0x60601504 && rBadSt.gammaPtrs[1] === 0x60601504);

// 5c. Multi-pass Live View test (persistent CTX/O/RAM):
//   Pass 1: Slot 1 (Velvia) with dirty=0xffffffff -> builds tone & split slot 1
//   Pass 2: Slot 1 (Velvia) with dirty=0 -> idempotent tone (no compounding!) & split cache hit
//   Pass 3: Slot 7 (Eterna) with dirty=0 -> forces tone rebuild & alternates split RAM slot 1->0!
//   Pass 4: Slot 0 (stock CC) with dirty=0 -> reverts O+4656 to stock ROM tone & reverts gamma to stock!
{
  const expVelviaTone = refBlacksWhites10(refStockHsmSpline(stockImg, stockToneBase, 1, 0, -4), -2, 1);
  const expEternaTone = refBlacksWhites10(refStockHsmSpline(stockImg, stockToneBase, -2, 0, 4), 0, -1);
  const expEdited = JSON.stringify(refBlacksWhites10(refStockHsmSpline(stockImg, stockToneBase, 5, 0, -4), -2, 1));
  const expAstia = JSON.stringify(refStockHsmSpline(stockImg, stockToneBase, -2, 0, 1));   // all before setupMachine: these use the same machine

  const mem = setupMachine(patchedImg);
  mem.put(PHY_BUF_UNC, looksV4);
  mem.w32(PHY_BUF_UNC + 3072, 0);
  mem.w32(PHY_BUF_UNC + 3076, 0);
  mem.w32(PHY_BUF_UNC + 3080, 0);
  mem.w32(PHY_BUF_UNC + 3084, 0xffffffff);
  mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);

  const CTX = 0x61900000, REQ = 0x61901000, G = 0x61902000, O = 0x61905000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ); mem.w32(CTX + 8, G); mem.w32(CTX + 12, O);
  mem.w32(CTX + 48, 9);
  mem.w16(REQ + 10, 9);
  mem.w16(REQ + 996, 5184); mem.w16(REQ + 998, 3888); mem.w16(REQ + 1000, 5184); mem.w16(REQ + 1002, 3888);
  const seedM = [160, -24, -8, -16, 152, -8, -4, -20, 152];
  for (let i = 0; i < 9; i++) mem.w16(REQ + 1020 + i * 2, seedM[i] & 0xffff);

  const runPass = (hue, dirty) => {
    mem.w32(CTX + 56, dirty >>> 0);
    mem.w8(REQ + 1074, hue & 0xff);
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
    const tp = mem.r32(O + 4656);
    const tl = Array.from({ length: 256 }, (_, i) => M.ld16((tp + i * 2) >>> 0));
    return {
      fault,
      dirtyAfter: mem.r32(CTX + 56),
      gammaR: mem.r32(O + 4644),
      tonePtr: tp,
      toneLut: tl,
    };
  };

  const p1 = runPass(1, 0xffffffff);
  const p2 = runPass(1, 0);
  const p3 = runPass(7, 0);
  const p4 = runPass(0, 0);

  check('Live View pass 2 (same look, dirty=0): tone idempotent (zero compounding) & split cache hit',
        p1.fault === null && p2.fault === null &&
        JSON.stringify(p2.toneLut) === JSON.stringify(expVelviaTone) &&
        p2.gammaR === p1.gammaR,
        `gammaR=0x${p2.gammaR.toString(16)}`);
  check('Live View pass 3 (Velvia -> Eterna, dirty=0): tone rebuilt to Eterna, dirty restored to 0, split slot alternated',
        p3.fault === null && p3.dirtyAfter === 0 &&
        JSON.stringify(p3.toneLut) === JSON.stringify(expEternaTone) &&
        p3.gammaR !== p1.gammaR &&
        (p3.gammaR === PHY_BUF_UNC + 3088 || p3.gammaR === PHY_BUF_UNC + 4624),
        `p1.R=0x${p1.gammaR.toString(16)} -> p3.R=0x${p3.gammaR.toString(16)}`);
  check('Live View pass 4 (Eterna -> Slot 0 stock, dirty=0): tone & gamma revert cleanly to stock ROM',
        p4.fault === null && p4.dirtyAfter === 0 &&
        p4.tonePtr !== O + 4660 &&
        JSON.stringify(p4.toneLut) === JSON.stringify(stockToneBase) &&
        p4.gammaR === 0x60601504,
        `tonePtr=0x${p4.tonePtr.toString(16)} gammaR=0x${p4.gammaR.toString(16)}`);

  // Pass 5..8: the tone of the look in use changed in the pack (ext/edit.s: bytes 35..37, then -1 at P + 3084), dirty=0 throughout
  const edit = (slot, off, v) => mem.w8(PHY_BUF_UNC + 64 + 64 * (slot - 1) + off, v & 0xff), told = () => mem.w32(PHY_BUF_UNC + 3084, 0xffffffff);
  runPass(1, 0);
  edit(1, 35, 5);
  const p5 = runPass(1, 0);
  check('Live View pass 5 (Highlights changed, key not reset): the old tone stays', p5.fault === null && JSON.stringify(p5.toneLut) === JSON.stringify(expVelviaTone));
  told();
  const p6 = runPass(1, 0), p6b = runPass(1, 0);
  check('Live View pass 6 (key = -1): the next pass has the new tone, bit-exact, and the one after it the same',
        p6.fault === null && p6.dirtyAfter === 0 && JSON.stringify(p6.toneLut) === expEdited && JSON.stringify(p6b.toneLut) === expEdited);
  edit(1, 35, 1); told();
  check('Live View pass 7 (put back): Velvia\'s own tone', JSON.stringify(runPass(1, 0).toneLut) === JSON.stringify(expVelviaTone));
  runPass(2, 0);
  const own = [35, 37].map(k => looksV4[128 + k]);
  edit(2, 35, 0); edit(2, 37, 0); told();
  const p8 = runPass(2, 0);
  edit(2, 35, own[0]); edit(2, 37, own[1]); told();
  const p8b = runPass(2, 0);
  check('Live View pass 8 (Astia to all 0 and back): the stock tone, then its own', p8.fault === null &&
        JSON.stringify(p8.toneLut) === JSON.stringify(stockToneBase) &&
        JSON.stringify(p8b.toneLut) === expAstia);
}

// 5d. v3 LOOKS.BIN (v0.33a): applies v3 tone + split toning bit-exact on stock base curve (no v4 ext)
{
  const v3RecOff = 64;
  const v3ShB = looksV3[v3RecOff + 61], v3HiB = looksV3[v3RecOff + 62];
  const v3B = looksV3.readInt8(v3RecOff + 33), v3W = looksV3.readInt8(v3RecOff + 34);
  const v3Hi = looksV3.readInt8(v3RecOff + 35), v3Mid = looksV3.readInt8(v3RecOff + 36), v3Sh = looksV3.readInt8(v3RecOff + 37);
  const expV3Gamma = refSplitTone10(readRomCurve256(stockImg, 0x60601504), v3ShB, v3HiB);
  const expV3Tone = refBlacksWhites10(refStockHsmSpline(stockImg, stockToneBase, v3Hi, v3Mid, v3Sh), v3B, v3W);
  check('v3 LOOKS.BIN (v0.33a) slot 1: applies v3 split + tone on stock base curve bit-exact',
        [0, 1, 2].every((ch) => JSON.stringify(em5V3.gammaRGB[ch]) === JSON.stringify(expV3Gamma[ch])) &&
        JSON.stringify(em5V3.toneActiveLut) === JSON.stringify(expV3Tone));
}

// =========================================================================
// 6. Tier 2: EXIF Look Name, OSD GetString Look Name & Hardware Film Grain
// =========================================================================
console.log('\n=== 6. Tier 2: EXIF Look Name, OSD Look Name & Hardware Film Grain ===');

// --- 6a. EXIF hook @ 0x60537de4 ---
function runExifHook(img, { mode, hue, packBytes = null }) {
  const mem = setupMachine(img);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
  } else {
    mem.w32(BSS_PACK_PTR, 0);
  }
  const CAP = 0x61910000, SP0 = 0x61a00000;
  mem.w8(CAP + 18531, mode & 0xff);
  mem.w8(CAP + 18534, hue & 0xff);
  const stockDesc = Buffer.alloc(32, 0);
  Buffer.from('OLYMPUS DIGITAL CAMERA').copy(stockDesc);
  mem.put(CAP + 1448, stockDesc);
  const hdrSentinel = Buffer.from([0xaa, 0xbb, 0xcc, 0xdd, 0x11, 0x22, 0x33, 0x44]);
  mem.put(CAP + 2188, hdrSentinel);
  mem.put(CAP + 2196, Buffer.alloc(117, 0x20));

  C.resetCpu(50000);
  C.R[C.SP] = SP0 | 0;
  mem.w32(SP0 + 8, CAP);
  C.R[D2] = 0x11223344 | 0;
  C.R[D3] = 0x55667788 | 0;
  C.R[A2] = 0x12345678 | 0;
  C.R[A3] = 0x9abcdef0 | 0;
  C.R[C.PC] = 0x60537dde | 0;

  let propCalls = [], fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== 0x60537deb && steps < 50000) {
    if ((C.R[C.PC] >>> 0) === 0x60076bc6) {
      propCalls.push({ d0: C.R[D0] >>> 0, d1: C.R[D1] >>> 0, a0: C.R[A0] >>> 0 });
      C.R[D0] = 0x00001234;
      simRet([D2, D3], 12);
      continue;
    }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const regsOk = (C.R[D0] >>> 0) === 0x1234 &&
                 (C.R[D2] >>> 0) === 0x11223344 &&
                 (C.R[D3] >>> 0) === 0x55667788 &&
                 (C.R[A2] >>> 0) === 0x12345678 &&
                 (C.R[A3] >>> 0) === 0x9abcdef0 &&
                 (C.R[C.SP] >>> 0) === SP0;
  const imgDesc = Buffer.from(Array.from({ length: 32 }, (_, i) => M.ld8(CAP + 1448 + i)));
  const cmtHdr = Buffer.from(Array.from({ length: 8 }, (_, i) => M.ld8(CAP + 2188 + i)));
  const usrCmt = Buffer.from(Array.from({ length: 117 }, (_, i) => M.ld8(CAP + 2196 + i)));
  return { fault, regsOk, propCalls, imgDesc, cmtHdr, usrCmt, stockDesc, hdrSentinel };
}

for (const [slot, expName] of [[1, 'Velvia'], [4, 'Classic Neg'], [14, 'CineStill800']]) {
  const r = runExifHook(patchedImg, { mode: 9, hue: slot, packBytes: looksV4 });
  const expDesc = Buffer.alloc(32, 0);
  Buffer.from(expName).copy(expDesc);
  const expCmt = Buffer.alloc(117, 0x20);
  Buffer.from('Caduceus ' + expName).copy(expCmt);
  check(`EXIF slot ${slot} (${expName}): ImageDescription + UserComment + charset hdr + regs intact`,
        r.fault === null && r.regsOk &&
        r.propCalls.length === 1 && r.propCalls[0].d0 === 24305 &&
        r.imgDesc.equals(expDesc) && r.cmtHdr.equals(r.hdrSentinel) && r.usrCmt.equals(expCmt));
}
{
  const r0 = runExifHook(patchedImg, { mode: 9, hue: 0, packBytes: looksV4 });
  const rNon = runExifHook(patchedImg, { mode: 2, hue: 4, packBytes: looksV4 });
  const rNoPack = runExifHook(patchedImg, { mode: 9, hue: 4, packBytes: null });
  const blankSpaces = Buffer.alloc(117, 0x20);
  check('EXIF slot 0 / non-CC mode / pack_ptr==0: stock ImageDescription & UserComment untouched',
        [r0, rNon, rNoPack].every((r) => r.fault === null && r.regsOk &&
          r.imgDesc.equals(r.stockDesc) && r.usrCmt.equals(blankSpaces)));
}

// --- 6b. OSD GetString hook @ 0x60bc57e0 ---
function readUtf16z(addr) {
  let s = '';
  for (let i = 0; i < 64; i++) {
    const ch = M.ld16((addr + i * 2) >>> 0);
    if (ch === 0) break;
    s += String.fromCharCode(ch);
  }
  return s;
}

function runOsdGetString(img, { strId, liveHue, packBytes = null }) {
  const mem = setupMachine(img);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
  } else {
    mem.w32(BSS_PACK_PTR, 0);
  }
  // Set up stock language 0 string table @ 0x615f5338
  const STRTAB = 0x61920000;
  mem.w8(0x615e9b08, 0);
  mem.w32(0x615f5338, STRTAB);
  const stockPtrs = { 310: 0x61928000, 1270: 0x61928100, 1213: 0x61928200, 2323: 0x61928300 };
  for (const [id, ptr] of Object.entries(stockPtrs)) {
    mem.w32(STRTAB + Number(id) * 4, ptr);
    const txt = id === '310' ? 'Vivid' : id === '1270' ? 'Color Creator' :
                id === '1213' ? 'Select Color@A028@' : '@A07D@Color Creator';
    for (let i = 0; i <= txt.length; i++) mem.w16(ptr + i * 2, i < txt.length ? txt.charCodeAt(i) : 0);
  }

  const SP0 = 0x61a00000, STOP = 0x61b00000;
  C.resetCpu(50000);
  // Simulate `call 0x60bc57e0, [d2], 8`: push ret PC at SP0, save d2 at SP0-4, sp = SP0-8
  mem.w32(SP0, STOP);
  mem.w32(SP0 - 4, 0x22334455);
  C.R[C.SP] = (SP0 - 8) | 0;
  C.R[D0] = strId & 0xffff;
  C.R[D1] = 0x778899aa | 0;
  C.R[D2] = 0x22334455 | 0;
  C.R[D3] = 0x55667788 | 0;
  C.R[A1] = 0x33445566 | 0;
  C.R[A2] = 0x12345678 | 0;
  C.R[A3] = 0x9abcdef0 | 0;
  C.R[C.PC] = 0x60bc57e0 | 0;

  let propCalls = [], fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) {
    if ((C.R[C.PC] >>> 0) === 0x60076bc6) {
      propCalls.push(C.R[D0] >>> 0);
      C.R[D0] = liveHue & 0xff;
      simRet([D2, D3], 12);
      continue;
    }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const retPtr = C.R[A0] >>> 0;
  const regsOk = (C.R[D2] >>> 0) === 0x22334455 &&
                 (C.R[D3] >>> 0) === 0x55667788 &&
                 (C.R[A2] >>> 0) === 0x12345678 &&
                 (C.R[A3] >>> 0) === 0x9abcdef0 &&
                 (C.R[C.SP] >>> 0) === SP0;
  return { fault, regsOk, retPtr, text: retPtr ? readUtf16z(retPtr) : '', propCalls, stockPtrs };
}

{
  const r1270 = runOsdGetString(patchedImg, { strId: 1270, liveHue: 4, packBytes: looksV4 });
  const r1213 = runOsdGetString(patchedImg, { strId: 1213, liveHue: 4, packBytes: looksV4 });
  const r2323 = runOsdGetString(patchedImg, { strId: 2323, liveHue: 4, packBytes: looksV4 });
  const r310  = runOsdGetString(patchedImg, { strId: 310,  liveHue: 4, packBytes: looksV4 });
  check('OSD slot 4 (Classic Neg): id 1270 -> UTF-16LE "Classic Neg" @ P+6160',
        r1270.fault === null && r1270.regsOk && r1270.retPtr === PHY_BUF_UNC + 6160 && r1270.text === 'Classic Neg');
  check('OSD slot 4 (Classic Neg): id 2323 (icon) -> UTF-16LE "@A07D@Classic Neg" @ P+6256',
        r2323.fault === null && r2323.regsOk && r2323.retPtr === PHY_BUF_UNC + 6256 && r2323.text === '@A07D@Classic Neg');
  check('OSD Partial Color id 1213 & non-CC id 310: exact stock pointers & zero PROP_GET calls',
        r1213.fault === null && r1213.regsOk && r1213.retPtr === r1213.stockPtrs[1213] && r1213.propCalls.length === 0 &&
        r310.fault === null && r310.regsOk && r310.retPtr === r310.stockPtrs[310] && r310.propCalls.length === 0);

  const r14 = runOsdGetString(patchedImg, { strId: 1270, liveHue: 14, packBytes: looksV4 });
  check('OSD slot 14 (12-char CineStill800): id 1270 -> "CineStill800"',
        r14.fault === null && r14.regsOk && r14.text === 'CineStill800');

  const rSlot0 = runOsdGetString(patchedImg, { strId: 1270, liveHue: 0, packBytes: looksV4 });
  const rBoot  = runOsdGetString(patchedImg, { strId: 1270, liveHue: 4, packBytes: null });
  check('OSD slot 0 & pack_ptr==0 (early boot): exact stock "Color Creator", boot makes 0 PROP_GET calls',
        rSlot0.fault === null && rSlot0.regsOk && rSlot0.retPtr === rSlot0.stockPtrs[1270] &&
        rBoot.fault === null && rBoot.regsOk && rBoot.retPtr === rBoot.stockPtrs[1270] && rBoot.propCalls.length === 0);
}

// --- 6b1. Playback detail look name (group pbname, notes/26) ---
// The playback label table entry (tone 22) carries PB_CC_ID; GetString resolves it
// from the photo's EXIF ImageDescription via api_play_Get_ExifTag_ASCII (stubbed).
const PB_CC_ID = 0x0cc0, PB_TABLE_WORD = 0x60f7a57c, EXIF_ASCII = 0x602dea00;
function runPbGetString(img, { strId = PB_CC_ID, desc = null, liveHue = 4, packBytes = looksV4 }) {
  const mem = setupMachine(img);
  if (packBytes) { mem.put(PHY_BUF_UNC, packBytes); mem.w32(BSS_PACK_PTR, PHY_BUF_UNC); }
  else mem.w32(BSS_PACK_PTR, 0);
  const STRTAB = 0x61920000;
  mem.w8(0x615e9b08, 0);
  mem.w32(0x615f5338, STRTAB);
  const stockPtrs = { 310: 0x61928000, 1270: 0x61928100, 2323: 0x61928300 };
  for (const [id, ptr] of Object.entries(stockPtrs)) {
    mem.w32(STRTAB + Number(id) * 4, ptr);
    const txt = id === '310' ? 'Vivid' : id === '1270' ? 'Color Creator' : '@A07D@Color Creator';
    for (let i = 0; i <= txt.length; i++) mem.w16(ptr + i * 2, i < txt.length ? txt.charCodeAt(i) : 0);
  }
  mem.w32(STRTAB + PB_CC_ID * 4, 0xdeadbeef);       // must never be read
  const DESC = 0x61930000;
  if (desc !== null) mem.put(DESC, Buffer.concat([Buffer.from(desc, 'latin1'), Buffer.alloc(1)]));
  // canaries around the P+7040 buffer (26 B used)
  const before = packBytes ? mem.slice(PHY_BUF_UNC, 8192) : null;

  const SP0 = 0x61a00000, STOP = 0x61b00000;
  C.resetCpu(50000);
  mem.w32(SP0, STOP);
  mem.w32(SP0 - 4, 0x22334455);
  C.R[C.SP] = (SP0 - 8) | 0;
  C.R[D0] = strId & 0xffff;
  C.R[D1] = 0x778899aa | 0; C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0;
  C.R[A1] = 0x33445566 | 0; C.R[A2] = 0x12345678 | 0; C.R[A3] = 0x9abcdef0 | 0;
  C.R[C.MDR] = 0x0badf00d | 0;
  C.R[C.PC] = 0x60bc57e0 | 0;

  const exifCalls = [], propCalls = [];
  let fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === EXIF_ASCII) {
      exifCalls.push([C.R[D0] >>> 0, C.R[D1] >>> 0, C.R[A0] >>> 0, C.R[A1] >>> 0]);
      C.R[D0] = 1; C.R[D1] = 0x1111; C.R[A1] = 0x2222; C.R[C.MDR] = 0x3333;   // clobber scratch
      C.R[A0] = (desc === null ? 0 : DESC) | 0;
      simRet(0xf0, 52);
      continue;
    }
    if (pc === 0x60076bc6) { propCalls.push(C.R[D0] >>> 0); C.R[D0] = liveHue & 0xff; simRet(0, 12); continue; }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const retPtr = C.R[A0] >>> 0;
  const regsOk = (C.R[D1] >>> 0) === 0x778899aa && (C.R[D2] >>> 0) === 0x22334455 &&
                 (C.R[D3] >>> 0) === 0x55667788 && (C.R[A1] >>> 0) === 0x33445566 &&
                 (C.R[A2] >>> 0) === 0x12345678 && (C.R[A3] >>> 0) === 0x9abcdef0 &&
                 (C.R[C.MDR] >>> 0) === 0x0badf00d && (C.R[C.SP] >>> 0) === SP0;
  let strayP = 0;
  if (before) {
    const after = mem.slice(PHY_BUF_UNC, 8192);
    for (let i = 0; i < 8192; i++) if (after[i] !== before[i] && !(i >= 6160 && i < 6304) && !(i >= 7040 && i < 7066)) strayP++;
  }
  return { fault, regsOk, retPtr, text: retPtr ? readUtf16z(retPtr) : '', exifCalls, propCalls, stockPtrs, strayP };
}

{
  const P = PHY_BUF_UNC;
  // "GUI App picmode" 0x60bd9b00: d0 = mode code, d1 = 0 (playback detail switch) / 1 (other switch)
  const picmode = (img, code, sel) => {
    setupMachine(img);
    const SP0 = 0x61a00000, STOP = 0x61b00000;
    C.resetCpu(20000);
    M.st32(SP0, STOP); M.st32(SP0 - 4, 0x22222222); M.st32(SP0 - 8, 0x33333333); M.st32(SP0 - 12, 0x44444444);
    C.R[C.SP] = (SP0 - 28) | 0;
    C.R[D0] = code; C.R[D1] = sel; C.R[A3] = 0x55555555 | 0;
    C.R[C.PC] = 0x60bd9b00 | 0;
    let n = 0, fault = null;
    while ((C.R[C.PC] >>> 0) !== STOP && n < 20000) {
      if ((C.R[C.PC] >>> 0) === 0x60ceab75) { simRet(0x30, 8); continue; }   // debug printf
      try { C.step(); } catch (e) { fault = e.message; break; }
      n++;
    }
    return fault ? `fault ${fault}` : (C.R[D0] >>> 0);
  };
  const pm = (img) => [21, 22, 23].map((c) => picmode(img, c, 0)).concat([21, 22, 23].map((c) => picmode(img, c, 1)));
  const pmS = pm(stockImg), pmP = pm(patchedImg);
  check('pbname: playback picmode (0x60bd9b00) code 22 -> PB_CC_ID 0x0cc0 (stock 1270); codes 21/23 and the d1=1 switch unchanged',
        pmS[1] === 1270 && pmP[1] === PB_CC_ID && pmS[0] === 114 && pmS[2] === 2644 &&
        [0, 2, 3, 4, 5].every((i) => pmP[i] === pmS[i]) && patchedImg.readUInt32LE(PB_TABLE_WORD - BASE) === 1270,
        JSON.stringify({ stock: pmS, patched: pmP }));
  const ok = (r) => r.fault === null && r.regsOk && r.strayP === 0;
  const isStock = (r) => ok(r) && r.retPtr === r.stockPtrs[1270];
  const rV = runPbGetString(patchedImg, { desc: 'Velvia' });
  check('pbname: EXIF "Velvia" -> "Velvia" @ P+7040; reader called once with (IFD0 1, 0x010E, buf 0, max 0); no PROP_GET',
        ok(rV) && rV.retPtr === P + 7040 && rV.text === 'Velvia' && rV.propCalls.length === 0 &&
        rV.exifCalls.length === 1 && rV.exifCalls[0].join() === [1, 0x10e, 0, 0].join());
  const r12 = runPbGetString(patchedImg, { desc: 'CineStill800' });
  const rTr = runPbGetString(patchedImg, { desc: 'Acros   ' });
  check('pbname: 12-char "CineStill800" kept; trailing spaces trimmed ("Acros   " -> "Acros")',
        ok(r12) && r12.text === 'CineStill800' && ok(rTr) && rTr.text === 'Acros');
  const cases = {
    '13 chars': runPbGetString(patchedImg, { desc: 'ABCDEFGHIJKLM' }),
    'stock description': runPbGetString(patchedImg, { desc: 'OLYMPUS DIGITAL CAMERA          ' }),
    'empty': runPbGetString(patchedImg, { desc: '' }),
    'spaces only': runPbGetString(patchedImg, { desc: '    ' }),
    'control byte': runPbGetString(patchedImg, { desc: 'Vel\x01via' }),
    'byte > 0x7e': runPbGetString(patchedImg, { desc: 'Vel\xe9' }),
    'no tag (reader 0)': runPbGetString(patchedImg, { desc: null }),
  };
  const bad = Object.entries(cases).filter(([, r]) => !isStock(r) || r.text !== 'Color Creator').map(([k]) => k);
  check('pbname: 13 chars / stock "OLYMPUS DIGITAL CAMERA" / empty / spaces / control / high byte / no tag -> stock "Color Creator" (never the live look)',
        bad.length === 0, bad.join(', '));
  const rNoPack = runPbGetString(patchedImg, { desc: 'Velvia', packBytes: null });
  check('pbname: no LOOKS.BIN loaded -> stock "Color Creator", reader not called',
        isStock(rNoPack) && rNoPack.exifCalls.length === 0);
  const r1270 = runPbGetString(patchedImg, { strId: 1270, desc: 'Velvia', liveHue: 4 });
  const r2323 = runPbGetString(patchedImg, { strId: 2323, desc: 'Velvia', liveHue: 4 });
  const r310 = runPbGetString(patchedImg, { strId: 310, desc: 'Velvia' });
  check('pbname: ids 1270 / 2323 still give the live look (SCP, menus); 310 stock; reader never called',
        ok(r1270) && r1270.text === 'Classic Neg' && ok(r2323) && r2323.text === '@A07D@Classic Neg' &&
        ok(r310) && r310.retPtr === r310.stockPtrs[310] &&
        [r1270, r2323, r310].every((r) => r.exifCalls.length === 0));
}

// --- 6b2. Screen 129 Color Creator wheel label hook @ 0x60c77556 ---
function runWheelLabelHook(img, { liveHue, liveVivid = 0, packBytes = null, runBwExpand = false }) {
  const mem = setupMachine(img);
  if (packBytes) {
    mem.put(PHY_BUF_UNC, packBytes);
    if (runBwExpand) {
      // Run real bw_expand(PHY_BUF_UNC) via om-emu so P+6400..7039 is genuine!
      const bwSym = JSON.parse(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/manifest.json'), 'utf8')).symbols.bw_expand;
      C.resetCpu(50000);
      const SP_BW = 0x61a00000, STOP_BW = 0x61b00000;
      mem.w32(SP_BW, STOP_BW);
      C.R[C.SP] = (SP_BW - 16) | 0;
      C.R[A0] = PHY_BUF_UNC | 0;
      C.R[C.PC] = parseInt(bwSym, 16) | 0;
      while ((C.R[C.PC] >>> 0) !== STOP_BW) C.step();
    }
    mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
  } else {
    mem.w32(BSS_PACK_PTR, 0);
  }
  const OBJ = 0x61930000, HUE_PROP = 0x61930200, VIV_PROP = 0x61930240;
  const VTAB_H = 0x61930220, VTAB_V = 0x61930260;
  const VCALL_H_IDX = 0x61930300, VCALL_H_VAL = 0x61930310;
  const VCALL_V_IDX = 0x61930320, VCALL_V_VAL = 0x61930330;
  const SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.put(OBJ, Buffer.alloc(128, 0));
  mem.w32(OBJ + 24, HUE_PROP);
  mem.w32(OBJ + 28, VIV_PROP);
  mem.w32(HUE_PROP, VTAB_H);
  mem.w32(VTAB_H + 4, VCALL_H_IDX);
  mem.w32(VTAB_H + 16, VCALL_H_VAL);
  mem.w32(VIV_PROP, VTAB_V);
  mem.w32(VTAB_V + 4, VCALL_V_IDX);
  mem.w32(VTAB_V + 16, VCALL_V_VAL);

  C.resetCpu(50000);
  mem.w32(SP0, STOP);
  mem.w32(SP0 - 4, 0x11223344);
  mem.w32(SP0 - 8, 0x12345678);
  mem.w32(SP0 - 12, 0x9abcdef0);
  C.R[C.SP] = (SP0 - 24) | 0;
  C.R[D2] = 2;
  C.R[D3] = 0x55667788 | 0;
  C.R[A2] = 0x33334444 | 0;
  C.R[A3] = OBJ | 0;
  C.R[C.PC] = 0x60c77550 | 0;

  let vcalls = 0, fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === VCALL_H_IDX) { vcalls++; C.R[D0] = (liveHue + 100) & 0xffff; simRet([], 0); continue; }
    if (pc === VCALL_H_VAL) { vcalls++; C.R[D0] = liveHue & 0xff; simRet([], 0); continue; }
    if (pc === VCALL_V_IDX) { vcalls++; C.R[D0] = 7; simRet([], 0); continue; }
    if (pc === VCALL_V_VAL) { vcalls++; C.R[D0] = liveVivid | 0; simRet([], 0); continue; }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const L = OBJ + 36;
  const regsOk = (C.R[D2] >>> 0) === 0x11223344 &&
                 (C.R[D3] >>> 0) === 0x55667788 &&
                 (C.R[A2] >>> 0) === 0x12345678 &&
                 (C.R[A3] >>> 0) === 0x9abcdef0 &&
                 (C.R[C.SP] >>> 0) === SP0;
  return {
    fault, regsOk, vcalls,
    modeByte: M.ld8(OBJ + 35),
    kind: M.ld16(L + 0),
    strId: M.ld16(L + 4),
    style: M.ld16(L + 6),
    text: readUtf16z(L + 8),
  };
}

for (const [slot, expText] of [[1, '01: Velvia'], [14, '14: CineStill800'], [23, '23: Agfa Vista']]) {
  const r = runWheelLabelHook(patchedImg, { liveHue: slot, packBytes: looksV4 });
  check(`Wheel OSD slot ${slot}: kind=5 style=2 text="${expText}" & d3/sp/regs intact`,
        r.fault === null && r.regsOk && r.vcalls === 4 && r.modeByte === 2 &&
        r.kind === 5 && r.style === 2 && r.text === expText,
        `kind=${r.kind} style=${r.style} text=${JSON.stringify(r.text)}`);
}
{
  const r0 = runWheelLabelHook(patchedImg, { liveHue: 0, packBytes: looksV4 });
  const rNoPack = runWheelLabelHook(patchedImg, { liveHue: 23, packBytes: null });
  const r33 = runWheelLabelHook(patchedImg, { liveHue: 33, packBytes: looksV4 });
  check('Wheel OSD slot 0 / pack_ptr==0 / OOB slot 33: stock kind=4 id=1259 style=2 (0 vcalls if no pack)',
        r0.fault === null && r0.regsOk && r0.kind === 4 && r0.strId === 1259 && r0.style === 2 &&
        rNoPack.fault === null && rNoPack.regsOk && rNoPack.vcalls === 0 &&
        rNoPack.kind === 4 && rNoPack.strId === 1259 && rNoPack.style === 2 &&
        r33.fault === null && r33.regsOk && r33.kind === 4 && r33.strId === 1259 && r33.style === 2);
}

// --- 6c. Hardware Film Grain (alloc + worklist + selector + Combiner 35/36) ---
// Find concrete Fine (rec[24]==1), Film (rec[24]==2), and Clean (rec[24]==0) slots in official looksV4
let fineSlot = 0, filmSlot = 0, cleanSlot = 0;
{
  const n = looksV4.readUInt16LE(24);
  for (let j = 0; j < n; j++) {
    const rec = 64 + j * 64;
    if (looksV4[rec + 45] !== 0) continue;
    const g = looksV4[rec + 24];
    if (g === 0 && !cleanSlot) cleanSlot = j + 1;
    if (g === 1 && !fineSlot) fineSlot = j + 1;
    if (g === 2 && !filmSlot) filmSlot = j + 1;
  }
}
check(`Official Caduceus v0.36.1 LOOKS.BIN has Clean/Fine/Film looks`,
      cleanSlot > 0 && fineSlot > 0 && filmSlot > 0,
      `clean=slot ${cleanSlot}, fine=slot ${fineSlot}, film=slot ${filmSlot}`);

function testGrainAlloc(img, { mode, hue, jobFlags20 = 0, packBytes = looksV4 }) {
  const mem = setupMachine(img);
  if (packBytes) { mem.put(PHY_BUF_UNC, packBytes); mem.w32(BSS_PACK_PTR, PHY_BUF_UNC); }
  else mem.w32(BSS_PACK_PTR, 0);
  const JOB = 0x61910000, SP0 = 0x61a00000;
  mem.w16(JOB + 20, jobFlags20 & 0xffff);
  mem.w32(JOB + 12192, mode >>> 0);
  mem.w8(JOB + 5718, hue & 0xff);
  C.resetCpu(5000);
  C.R[C.SP] = SP0 | 0;
  mem.w32(SP0 + 4, JOB);
  C.R[C.PC] = 0x604ae728 | 0;
  let steps = 0, fault = null;
  while (steps < 5000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === 0x604ae74e || pc === 0x604ae7ee || pc === 0x604ae7c4) return { pc, fault };
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  return { pc: C.R[C.PC] >>> 0, fault };
}

check(`Grain alloc hook: Fine (slot ${fineSlot}) & Film (slot ${filmSlot}) -> 0x604ae74e (tile alloc)`,
      testGrainAlloc(patchedImg, { mode: 9, hue: fineSlot }).pc === 0x604ae74e &&
      testGrainAlloc(patchedImg, { mode: 9, hue: filmSlot }).pc === 0x604ae74e);
check(`Grain alloc hook: Clean (slot ${cleanSlot}), Slot 0, pack_ptr==0, LV(0x10)/Thumb(0x40/0x100) -> 0x604ae7ee (skip)`,
      testGrainAlloc(patchedImg, { mode: 9, hue: cleanSlot }).pc === 0x604ae7ee &&
      testGrainAlloc(patchedImg, { mode: 9, hue: 0 }).pc === 0x604ae7ee &&
      testGrainAlloc(patchedImg, { mode: 9, hue: filmSlot, packBytes: null }).pc === 0x604ae7ee &&
      testGrainAlloc(patchedImg, { mode: 9, hue: filmSlot, jobFlags20: 0x0010 }).pc === 0x604ae7ee &&
      testGrainAlloc(patchedImg, { mode: 9, hue: filmSlot, jobFlags20: 0x0040 }).pc === 0x604ae7ee &&
      testGrainAlloc(patchedImg, { mode: 9, hue: filmSlot, jobFlags20: 0x0100 }).pc === 0x604ae7ee);
check('Grain alloc hook: stock Grainy Film I (0x01010068) -> 0x604ae74e untouched',
      testGrainAlloc(patchedImg, { mode: 0x01010068, hue: 0 }).pc === 0x604ae74e);

function testGrainWl(img, { mode, hue = 0, vivid = 0, jobFlags20 = 0, packBytes = looksV4, block2 = false }) {
  const mem = setupMachine(img);
  if (packBytes) { mem.put(PHY_BUF_UNC, packBytes); mem.w32(BSS_PACK_PTR, PHY_BUF_UNC); }
  else mem.w32(BSS_PACK_PTR, 0);
  const JOB = 0x61910000, SP0 = 0x61a00000;
  mem.w16(JOB + 20, jobFlags20 & 0xffff);
  mem.w32(JOB + 12192, mode >>> 0);
  mem.w8(JOB + 5718, hue & 0xff);
  mem.w8(JOB + 5719, vivid & 0xff);
  C.resetCpu(5000);
  C.R[C.SP] = SP0 | 0;
  mem.w32(SP0 + 12, JOB);
  C.R[C.PC] = (block2 ? 0x604ad9af : 0x604ad5ff) | 0;
  let steps = 0;
  while (steps < 5000) {
    const pc = C.R[C.PC] >>> 0;
    if (!block2 && (pc === 0x604ad651 || pc === 0x604ad9a5 || pc === 0x604ad610)) return pc;
    if (block2  && (pc === 0x604ada02 || pc === 0x604addd3 || pc === 0x604ad9c2)) return pc;
    C.step();
    steps++;
  }
  return C.R[C.PC] >>> 0;
}

check('Grain worklist Block 1: Fine/Film -> 0x604ad651; Clean/Slot0/LV -> 0x604ad9a5; Grainy I -> 0x604ad610',
      testGrainWl(patchedImg, { mode: 9, hue: fineSlot }) === 0x604ad651 &&
      testGrainWl(patchedImg, { mode: 9, hue: filmSlot }) === 0x604ad651 &&
      testGrainWl(patchedImg, { mode: 9, hue: cleanSlot }) === 0x604ad9a5 &&
      testGrainWl(patchedImg, { mode: 9, hue: 0 }) === 0x604ad9a5 &&
      testGrainWl(patchedImg, { mode: 9, hue: filmSlot, jobFlags20: 0x0020 }) === 0x604ad9a5 &&
      testGrainWl(patchedImg, { mode: 0x01010068, hue: 0 }) === 0x604ad610);
check('Grain worklist Block 2 (composable Grain+SoftFocus): CineStill800 still -> 0x604ada02; Clean/LV -> 0x604addd3; Grainy I -> 0x604ad9c2',
      testGrainWl(patchedImg, { mode: 9, hue: filmSlot, block2: true }) === 0x604ada02 &&
      testGrainWl(patchedImg, { mode: 9, hue: cleanSlot, block2: true }) === 0x604addd3 &&
      testGrainWl(patchedImg, { mode: 9, hue: filmSlot, jobFlags20: 0x0010, block2: true }) === 0x604addd3 &&
      testGrainWl(patchedImg, { mode: 0x01010068, hue: 0, block2: true }) === 0x604ad9c2);

function runCombinerFull(img, { mode, hue, stage = 256, kind = 0, flag1070 = 0, packBytes = looksV4 }) {
  const mem = setupMachine(img);
  if (packBytes) { mem.put(PHY_BUF_UNC, packBytes); mem.w32(BSS_PACK_PTR, PHY_BUF_UNC); }
  else mem.w32(BSS_PACK_PTR, 0);
  const CTX = 0x61900000, REQ = 0x61901000, G = 0x61902000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ);
  mem.w32(CTX + 8, G);
  mem.w32(CTX + 48, mode >>> 0);
  mem.w16(REQ + 12, stage & 0xffff);
  mem.w8(REQ + 16, kind & 0xff);
  mem.w8(REQ + 1070, flag1070 & 0xff);
  mem.w8(REQ + 1074, hue & 0xff);

  // First run selector 0x604e353b directly to read returned combiner ID
  C.resetCpu(50000);
  mem.w32(SP0, STOP);
  C.R[C.SP] = (SP0 - 8) | 0;
  C.R[A0] = CTX | 0;
  C.R[C.PC] = 0x604e353b | 0;
  let steps = 0, fault = null;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) {
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const combId = C.R[D0] & 0xff;

  // Now run full combiner dispatcher 0x604d23d4 (calls 0x604e353b -> 0x604d20e2 -> writes G+6056 bank!)
  C.resetCpu(50000);
  mem.w32(SP0, STOP);
  C.R[C.SP] = (SP0 - 20) | 0;
  C.R[A0] = CTX | 0;
  C.R[C.PC] = 0x604d23d4 | 0;
  steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) {
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const B = G + 6056;
  return {
    fault, combId,
    op: mem.r32(B + 4),
    gainA_YC: mem.r32(B + 68),
    gainA_Cr: mem.r32(B + 72),
    preB: mem.r32(B + 100),
    minB: mem.r32(B + 124),
    gainB_YC: mem.r32(B + 112),
    gainB_Cr: mem.r32(B + 116),
  };
}

{
  const rFine  = runCombinerFull(patchedImg, { mode: 9, hue: fineSlot });
  const rFilm  = runCombinerFull(patchedImg, { mode: 9, hue: filmSlot });
  const rClean = runCombinerFull(patchedImg, { mode: 9, hue: cleanSlot });
  const rNoStg = runCombinerFull(patchedImg, { mode: 9, hue: filmSlot, stage: 0 });
  const rGuard = runCombinerFull(patchedImg, { mode: 9, hue: filmSlot, flag1070: 2 });
  const rStockG = runCombinerFull(patchedImg, { mode: 0x01010068, hue: 0 });
  const rRefG   = runCombinerFull(stockImg,   { mode: 0x01010068, hue: 0 });

  check(`Grain Combiner Fine (slot ${fineSlot}): id=35, full colour A (0x04000400/1024), zero-mean B (-26, Y_gain=256)`,
        rFine.fault === null && rFine.combId === 35 &&
        rFine.op === 0x00022011 && rFine.gainA_YC === 0x04000400 && rFine.gainA_Cr === 1024 &&
        rFine.preB === 0x0000ffe6 && rFine.minB === 0xff80ffe6 && rFine.gainB_YC === 256 && rFine.gainB_Cr === 0);
  check(`Grain Combiner Film (slot ${filmSlot}): id=36, full colour A (0x04000400/1024), zero-mean B (-26, Y_gain=512)`,
        rFilm.fault === null && rFilm.combId === 36 &&
        rFilm.op === 0x00022011 && rFilm.gainA_YC === 0x04000400 && rFilm.gainA_Cr === 1024 &&
        rFilm.preB === 0x0000ffe6 && rFilm.minB === 0xff80ffe6 && rFilm.gainB_YC === 512 && rFilm.gainB_Cr === 0);
  check('Grain Combiner clean look / non-grain stage / flag1070==2 guard: id=0 (pass-through)',
        rClean.fault === null && rClean.combId === 0 &&
        rNoStg.fault === null && rNoStg.combId === 0 &&
        rGuard.fault === null && rGuard.combId === 0);
  check('Grain Combiner stock Grainy Film I (0x01010068): 100% bit-identical to stock Combiner 1',
        rStockG.fault === null && rStockG.combId === 1 &&
        JSON.stringify(rStockG) === JSON.stringify(rRefG));
}

// =========================================================================
// 7. Tier 2 Items #2 (B&W Mono Looks) & #4 (Bloom / Halation / Clarity / NR)
// =========================================================================
console.log('\n=== 7. Tier 2 Items #2 (B&W Mono) & #4 (Bloom/Halation/Clarity/NR) ===');

const manifestSyms = JSON.parse(fs.readFileSync(path.join(ROOT, 'cc_profiles/build/manifest.json'), 'utf8')).symbols;
const BW_EXPAND_ADDR = parseInt(manifestSyms.bw_expand, 16);

function populatePackWithBw(mem, packBytes) {
  mem.put(PHY_BUF_UNC, packBytes);
  mem.w32(PHY_BUF_UNC + 3072, 0);
  mem.w32(PHY_BUF_UNC + 3076, 0);
  mem.w32(PHY_BUF_UNC + 3080, 0);
  mem.w32(PHY_BUF_UNC + 3084, 0xffffffff);
  const SP_BW = 0x61a00000, STOP_BW = 0x61b00000;
  C.resetCpu(50000);
  mem.w32(SP_BW, STOP_BW);
  C.R[C.SP] = (SP_BW - 16) | 0;
  C.R[A0] = PHY_BUF_UNC | 0;
  C.R[C.PC] = BW_EXPAND_ADDR | 0;
  while ((C.R[C.PC] >>> 0) !== STOP_BW) C.step();
  mem.w32(BSS_PACK_PTR, PHY_BUF_UNC);
}

// 7a. Full stage-list B&W Mono pipeline (Acros, Tri-X 400, HP5 Plus, Red Contrast, Sepia Print, Cyanotype)
function runStageListWithBw(imgBytes, { mode, hue = 0, sat = 0, packBytes = looksV4 }) {
  const mem = setupMachine(imgBytes);
  if (packBytes) populatePackWithBw(mem, packBytes);
  const CTX = 0x61900000, REQ = 0x61901000, G = 0x61902000, O = 0x61905000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ); mem.w32(CTX + 8, G); mem.w32(CTX + 12, O);
  mem.w32(CTX + 48, mode); mem.w32(CTX + 56, 0xffffffff);
  mem.w16(REQ + 10, mode);
  mem.w16(REQ + 996, 5184); mem.w16(REQ + 998, 3888); mem.w16(REQ + 1000, 5184); mem.w16(REQ + 1002, 3888);
  mem.w8(REQ + 1074, hue & 0xff);
  mem.w8(REQ + 1075, sat & 0xff);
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
  const mtxWords = Array.from({ length: 5 }, (_, i) => mem.r32(O + 88 + i * 4));
  const m9 = [];
  for (let i = 0; i < 4; i++) {
    const w = mtxWords[i];
    m9.push((w << 16) >> 16, w >> 16);
  }
  m9.push((mtxWords[4] << 16) >> 16);
  const gammaPtrs = [mem.r32(O + 4644), mem.r32(O + 4648), mem.r32(O + 4652)];
  const gammaRGB = gammaPtrs.map((p) => Array.from({ length: 256 }, (_, i) => M.ld16((p + i * 2) >>> 0)));
  const tp = mem.r32(O + 4656);
  const toneLut = Array.from({ length: 256 }, (_, i) => M.ld16((tp + i * 2) >>> 0));
  return { fault, m9, gammaPtrs, gammaRGB, toneLut };
}

{
  // Unpack stock M from stockM9 to compute exact reference N = W_mono * M
  const stockM = [];
  for (let i = 0; i < 4; i++) {
    const w = stockM9.mtxWords[i];
    stockM.push((w << 16) >> 16, w >> 16);
  }
  stockM.push((stockM9.mtxWords[4] << 16) >> 16);

  const bwCases = [
    [1, 'Acros',        [24, 94, 10], -1,  0, -2, 0x00, 0x00],
    [2, 'Tri-X 400',    [58, 66,  4], -1,  0, -3, 0x00, 0x00],
    [3, 'HP5 Plus',     [38, 76, 14], -2,  0,  1, 0x00, 0x00],
    [8, 'Red Contrast', [96, 30,  2],  1,  0, -2, 0x00, 0x00],
    [9, 'Sepia Print',  [38, 76, 14], -1,  0,  1, 0x31, 0x21],
    [10, 'Cyanotype',   [58, 66,  4],  0,  0, -1, 0x46, 0x37],
  ];
  for (const [slot, name, [wR, wG, wB], hi, mid, sh, stSh, stHi] of bwCases) {
    const r = runStageListWithBw(patchedImg, { mode: 9, hue: slot, sat: -4 });
    const n0 = (((wR * stockM[0] + wG * stockM[3] + wB * stockM[6] + 64) >> 7) & ~1);
    const n1 = (((wR * stockM[1] + wG * stockM[4] + wB * stockM[7] + 64) >> 7) & ~1);
    const n2 = 128 - n0 - n1;
    const expM = [n0, n1, n2, n0, n1, n2, n0, n1, n2];
    const baseRom = readRomCurve256(stockImg, 0x60601504);
    const expGamma = (stSh || stHi) ? refSplitTone10(baseRom, stSh, stHi) : [baseRom, baseRom, baseRom];
    const expTone = refStockHsmSpline(stockImg, stockToneBase, hi, mid, sh);
    const ok = r.fault === null &&
      JSON.stringify(r.m9) === JSON.stringify(expM) &&
      [0, 1, 2].every((c) => JSON.stringify(r.gammaRGB[c]) === JSON.stringify(expGamma[c])) &&
      JSON.stringify(r.toneLut) === JSON.stringify(expTone);
    check(`B&W slot ${slot} (${name}, Vivid=-4): exact R==G==B mono matrix [${n0},${n1},${n2}] + tone + toning`,
          ok, `gotM=[${r.m9.slice(0,3)}] exp=[${n0},${n1},${n2}]`);
  }
}

// 7a2. A record changed in the pack between two Live View passes (ext/edit.s), nothing marked dirty: the next pass must have what a fresh start with
// that record has, and the one after the change is undone what it had before
{
  const SLOT = 4, R4 = 64 + 64 * (SLOT - 1), edited = (f) => { const b = Buffer.from(looksV4); f(b); return b; };
  const satUp = (b) => { for (let k = 0; k < 12; k++) { const o = R4 + 38 + (k >> 1), s = 4 * (k & 1), v = Math.min(5, ((b[o] >> s & 15) << 28 >> 28) + 3); b[o] = b[o] & ~(15 << s) | (v & 15) << s; } };
  const tint = (b) => { b[R4 + 62] = 0xb5; b[R4 + 61] = 0x36; };
  const fresh = (b) => { const r = runStageListE118(patchedImg, { mode: 9, hue: SLOT, sat: 0, packBytes: b }); return { rec: r.records.toString('hex'), gam: JSON.stringify(r.gammaRGB), fault: r.fault }; };
  const eOwn = fresh(looksV4), eSat = fresh(edited(satUp)), eTint = fresh(edited(tint));
  const mOwn = JSON.stringify(runStageListWithBw(patchedImg, { mode: 9, hue: 9, sat: -4 }).m9), mRed = JSON.stringify(runStageListWithBw(patchedImg, { mode: 9, hue: 8, sat: -4 }).m9);
  const mem = setupMachine(patchedImg);
  populatePackWithBw(mem, looksV4);
  const CTX = 0x61900000, REQ = 0x61901000, G = 0x61902000, O = 0x61905000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ); mem.w32(CTX + 8, G); mem.w32(CTX + 12, O); mem.w32(CTX + 48, 9); mem.w16(REQ + 10, 9);
  mem.w16(REQ + 996, 5184); mem.w16(REQ + 998, 3888); mem.w16(REQ + 1000, 5184); mem.w16(REQ + 1002, 3888);
  const seedM = [160, -24, -8, -16, 152, -8, -4, -20, 152];
  for (let i = 0; i < 9; i++) mem.w16(REQ + 1020 + i * 2, seedM[i] & 0xffff);
  const pass = (hue, vivid, dirty) => {
    mem.w32(CTX + 56, dirty >>> 0); mem.w8(REQ + 1074, hue); mem.w8(REQ + 1075, vivid & 0xff);
    C.resetCpu(500000); C.R[A0] = CTX | 0; C.R[C.SP] = (SP0 - 0x28) | 0; mem.w32(SP0, STOP); C.R[C.PC] = STAGE_LIST_E118 | 0;
    let n = 0, fault = null;
    while ((C.R[C.PC] >>> 0) !== STOP && n < 500000) { try { C.step(); } catch (e) { fault = e.message; break; } n++; }
    const m9 = [];
    for (let i = 0; i < 5; i++) { const w = mem.r32(O + 88 + i * 4); m9.push((w << 16) >> 16); if (i < 4) m9.push(w >> 16); }
    return { rec: mem.slice(O + 676, 288).toString('hex'), gam: JSON.stringify([0, 1, 2].map((c) => { const q = mem.r32(O + 4644 + 4 * c); return Array.from({ length: 256 }, (_, i) => M.ld16((q + i * 2) >>> 0)); })), fault, m9: JSON.stringify(m9) };
  };
  const put = (b) => mem.put(PHY_BUF_UNC + R4, b.subarray(R4, R4 + 64)), same = (a, b) => a.fault === null && b.fault === null && a.rec === b.rec && a.gam === b.gam;
  const q1 = pass(SLOT, 0, 0xffffffff); put(edited(satUp)); const q2 = pass(SLOT, 0, 0); put(looksV4); const q3 = pass(SLOT, 0, 0);
  check('Live View, saturation +3 in the record (dirty=0): the next pass has the 12 new colours, and its own again after',
        same(q1, eOwn) && eSat.rec !== eOwn.rec && same(q2, eSat) && same(q3, eOwn));
  put(edited(tint)); const q4 = pass(SLOT, 0, 0); put(looksV4); const q5 = pass(SLOT, 0, 0);
  check('Live View, both tints changed (dirty=0): the next pass has the new curves, and its own again after',
        eTint.gam !== eOwn.gam && same(q4, eTint) && same(q5, eOwn));
  const F9 = PHY_BUF_UNC + 6400 + 64 * 8, w = [0, 1, 2].map((k) => mem.slice(F9 + k, 1)[0]);
  const q6 = pass(9, -4, 0); [96, 30, 2].forEach((v, k) => mem.w8(F9 + k, v)); const q7 = pass(9, -4, 0); w.forEach((v, k) => mem.w8(F9 + k, v)); const q8 = pass(9, -4, 0);
  check('Live View, B&W 09 with the red filter (dirty=0): the next pass has its matrix, and its own again after',
        mRed !== mOwn && q6.fault === null && q6.m9 === mOwn && q7.m9 === mRed && q8.m9 === mOwn);
}

// 7b. B&W Wheel OSD ("BW 01: Acros" .. "BW 10: Cyanotype", "BW: Slots 01-10")
{
  const rAc = runWheelLabelHook(patchedImg, { liveHue: 1, liveVivid: -4, packBytes: looksV4, runBwExpand: true });
  const rCy = runWheelLabelHook(patchedImg, { liveHue: 10, liveVivid: -4, packBytes: looksV4, runBwExpand: true });
  const rHi = runWheelLabelHook(patchedImg, { liveHue: 15, liveVivid: -4, packBytes: looksV4, runBwExpand: true });
  const rZ  = runWheelLabelHook(patchedImg, { liveHue: 0, liveVivid: -4, packBytes: looksV4, runBwExpand: true });
  check('B&W Wheel OSD: "BW 01: Acros", "BW 10: Cyanotype", OOB "BW: Slots 01-10", Slot 0 stock',
        rAc.fault === null && rAc.regsOk && rAc.kind === 5 && rAc.text === 'BW 01: Acros' &&
        rCy.fault === null && rCy.regsOk && rCy.kind === 5 && rCy.text === 'BW 10: Cyanotype' &&
        rHi.fault === null && rHi.regsOk && rHi.kind === 5 && rHi.text === 'BW: Slots 01-10' &&
        rZ.fault === null && rZ.regsOk && rZ.kind === 4 && rZ.strId === 1259,
        `ac=${rAc.text} cy=${rCy.text} hi=${rHi.text}`);
}

// 7c. Job Init Hook @ 0x604a9ff7 (job[12] promote + Hue/Vivid cache + Soft Focus flag 0x80)
function runJobInitHook(img, { catByte = 0, mode, liveHue, liveVivid = 0, initFlags = 0, jobFlags20 = 0, poolMode = 1, packBytes = looksV4 }) {
  const mem = setupMachine(img);
  if (packBytes) populatePackWithBw(mem, packBytes);
  else mem.w32(BSS_PACK_PTR, 0);
  mem.w16(SDRAM_POOL_MODE, poolMode & 0xffff);
  const JOB = 0x61910000, SP0 = 0x61a00000;
  mem.put(JOB, Buffer.alloc(12400, 0));
  mem.w8(JOB + 12, catByte & 0xff);
  mem.w32(JOB + 16, initFlags >>> 0);
  mem.w16(JOB + 20, jobFlags20 & 0xffff);
  mem.w32(JOB + 12192, mode >>> 0);
  C.resetCpu(50000);
  C.R[C.SP] = (SP0 - 20) | 0;
  mem.w32((SP0 - 20) + 16, JOB + 12192);
  C.R[D3] = (JOB + 20) | 0;
  C.R[A2] = (JOB + 12) | 0;
  C.R[A3] = JOB | 0;
  C.R[C.PC] = 0x604a9ff7 | 0;
  let fault = null, steps = 0;
  while (steps < 50000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === 0x604aa116 || pc === 0x604aa000 || pc === 0x604aa186) break;
    if (pc === 0x60076bc6) {
      const key = C.R[D0] >>> 0;
      C.R[D0] = key === 59633 ? (liveHue & 0xff) : key === 59657 ? (liveVivid | 0) : 0;
      simRet([D2, D3], 12);
      continue;
    }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const exitPc = C.R[C.PC] >>> 0;
  const expA2 = exitPc === 0x604aa116 ? (JOB + 16) : (JOB + 12);
  return {
    fault,
    exitPc,
    catAfter: M.ld8(JOB + 12),
    flags: mem.r32(JOB + 16),
    hue: M.ld8(JOB + 5718),
    vivid: (M.ld8(JOB + 5719) << 24) >> 24,
    regsOk: (C.R[D3] >>> 0) === (JOB + 20) && (C.R[A2] >>> 0) === expA2 && (C.R[A3] >>> 0) === JOB,
  };
}

{
  const rCs = runJobInitHook(patchedImg, { mode: 9, liveHue: 14, initFlags: 0x60000 });
  const rAt = runJobInitHook(patchedImg, { mode: 9, liveHue: 29 });
  const rTx = runJobInitHook(patchedImg, { mode: 9, liveHue: 2, liveVivid: -4, initFlags: 0x80 });
  const rVl = runJobInitHook(patchedImg, { mode: 9, liveHue: 1 });
  const rPf = runJobInitHook(patchedImg, { mode: 9, liveHue: 4, liveVivid: -4 });
  const r0  = runJobInitHook(patchedImg, { mode: 9, liveHue: 0 });
  const rSf = runJobInitHook(patchedImg, { catByte: 1, mode: 0x01010065, liveHue: 14 });
  const rPm = runJobInitHook(patchedImg, { catByte: 0, mode: 2, liveHue: 14 });
  check('job_init_hook: CineStill800 & Atrophy promote job[12]=1 + flag 0x80 + clear 0x60000; Tri-X promotes job[12]=1 without 0x80',
        rCs.fault === null && rCs.regsOk && rCs.exitPc === 0x604aa116 && rCs.catAfter === 1 && rCs.flags === 0x80 && rCs.hue === 14 &&
        rAt.fault === null && rAt.regsOk && rAt.exitPc === 0x604aa116 && rAt.catAfter === 1 && (rAt.flags & 0x80) === 0x80 && rAt.hue === 29 &&
        rTx.fault === null && rTx.regsOk && rTx.exitPc === 0x604aa116 && rTx.catAfter === 1 && (rTx.flags & 0x80) === 0 && rTx.hue === 2 && rTx.vivid === -4,
        `cs=(cat=${rCs.catAfter},fl=0x${rCs.flags.toString(16)},pc=0x${rCs.exitPc.toString(16)}) tx=(cat=${rTx.catAfter},fl=0x${rTx.flags.toString(16)})`);
  check('job_init_hook: Velvia / Pan F 50 / Slot 0 / mode 2 stay job[12]=0 -> 0x604aa186; stock Art Filter -> 0x604aa000',
        rVl.fault === null && rVl.regsOk && rVl.exitPc === 0x604aa186 && rVl.catAfter === 0 &&
        rPf.fault === null && rPf.regsOk && rPf.exitPc === 0x604aa186 && rPf.catAfter === 0 &&
        r0.fault  === null && r0.regsOk  && r0.exitPc  === 0x604aa186 && r0.catAfter  === 0 &&
        rPm.fault === null && rPm.regsOk && rPm.exitPc === 0x604aa186 && rPm.catAfter === 0 &&
        rSf.fault === null && rSf.regsOk && rSf.exitPc === 0x604aa000 && rSf.catAfter === 1);
  const rP0 = runJobInitHook(patchedImg, { mode: 9, liveHue: 14, poolMode: 0 });
  const rP2 = runJobInitHook(patchedImg, { mode: 9, liveHue: 2, liveVivid: -4, poolMode: 2 });
  check('job_init_hook fail-safe: SDRAM pool mode 0 or 2 refuses job[12]=1 promotion (prevents OOM/stall)',
        rP0.fault === null && rP0.regsOk && rP0.exitPc === 0x604aa186 && rP0.catAfter === 0 &&
        rP2.fault === null && rP2.regsOk && rP2.exitPc === 0x604aa186 && rP2.catAfter === 0);
  const rBwLv = runJobInitHook(patchedImg, { mode: 9, liveHue: 1, liveVivid: -4, jobFlags20: 0x10 }); // Acros LV
  const rTxLv = runJobInitHook(patchedImg, { mode: 9, liveHue: 2, liveVivid: -4, jobFlags20: 0x30 }); // Tri-X LV
  const rCsLv = runJobInitHook(patchedImg, { mode: 9, liveHue: 14, jobFlags20: 0x10 }); // CineStill800 LV (has 0x80!)
  check('job_init_hook Live View guard: grain-only B&W LV stays job[12]=0 (no LV freeze); Bloom LV promotes with 0x80',
        rBwLv.fault === null && rBwLv.regsOk && rBwLv.exitPc === 0x604aa186 && rBwLv.catAfter === 0 &&
        rTxLv.fault === null && rTxLv.regsOk && rTxLv.exitPc === 0x604aa186 && rTxLv.catAfter === 0 &&
        rCsLv.fault === null && rCsLv.regsOk && rCsLv.exitPc === 0x604aa116 && rCsLv.catAfter === 1 && (rCsLv.flags & 0x80) === 0x80);
}

// 7d. Combiner 11 (Stills) & Combiner 12 (LV/small): Bloom, Red Halation, Amber Bloom, Clarity
//     + kind-3 gr_sel_hook (composable Grain + SoftFocus)
function runBloomCombiner(img, { combId, mode, hue, vivid = 0, packBytes = looksV4 }) {
  const mem = setupMachine(img);
  if (packBytes) populatePackWithBw(mem, packBytes);
  const JOB = 0x61910000, REQ = JOB + 12228, CTX = 0x61900000, G = 0x61902000;
  const SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(CTX + 4, REQ);
  mem.w32(CTX + 8, G);
  mem.w32(CTX + 48, mode >>> 0);
  mem.w8(REQ + 16, 3);             // kind = 3 (Soft Focus / composable)
  mem.w32(REQ + 572, JOB + 12060); // REQ - 168 proof of job-embedded kind-3 REQ!
  mem.w8(JOB + 5718, hue & 0xff);
  mem.w8(JOB + 5719, vivid & 0xff);

  C.resetCpu(50000);
  mem.w32(SP0, STOP);
  C.R[C.SP] = (SP0 - 20) | 0;
  C.R[D0] = combId & 0xff;
  C.R[D3] = 1024;
  C.R[A2] = CTX | 0;
  C.R[C.PC] = 0x604d2406 | 0;
  let fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 50000) {
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const B = G + 6056;
  return {
    fault,
    op: mem.r32(B + 4),
    aYC: mem.r32(B + 68), aCr: mem.r32(B + 72),
    bYC: mem.r32(B + 112), bCr: mem.r32(B + 116),
  };
}

{
  const rP11 = runBloomCombiner(patchedImg, { combId: 11, mode: 9, hue: 10 }); // Portra 400: Bloom str=1, neutral (w=942, b=82)
  const rP12 = runBloomCombiner(patchedImg, { combId: 12, mode: 9, hue: 10 });
  const rC11 = runBloomCombiner(patchedImg, { combId: 11, mode: 9, hue: 14 }); // CineStill800: Bloom str=4, Red tint=1 (w=748, b=276, B_Cb=138, B_Cr=966)
  const rPol = runBloomCombiner(patchedImg, { combId: 11, mode: 9, hue: 27 }); // Polaroid: Bloom str=2, Amber tint=2 (w=881, b=143, B_Cb=286, B_Cr=429)
  const rA11 = runBloomCombiner(patchedImg, { combId: 11, mode: 9, hue: 29 }); // Atrophy: Clarity str=3 (w=1260, b=-236)
  const rA12 = runBloomCombiner(patchedImg, { combId: 12, mode: 9, hue: 29 }); // Clarity comb 12 -> neutral A=0, B=1024
  const rSf  = runBloomCombiner(patchedImg, { combId: 11, mode: 0x01010065, hue: 14 }); // stock Soft Focus -> 600 / 424

  check('Bloom neutral (Portra 400, str=1): Comb 11 A=942/B=82, Comb 12 A=82/B=942',
        rP11.fault === null && rP11.op === 0x0eee0001 &&
        rP11.aYC === ((942 << 16) | 942) && rP11.aCr === 942 &&
        rP11.bYC === ((82 << 16) | 82) && rP11.bCr === 82 &&
        rP12.fault === null && rP12.aYC === ((82 << 16) | 82) && rP12.bYC === ((942 << 16) | 942));
  check('Red Halation (CineStill800, str=4, tint=1): Comb 11 A=(748,886,58) B=(276,138,966)',
        rC11.fault === null &&
        rC11.aYC === ((886 << 16) | 748) && rC11.aCr === 58 &&
        rC11.bYC === ((138 << 16) | 276) && rC11.bCr === 966,
        `aYC=0x${rC11.aYC.toString(16)} aCr=${rC11.aCr} bYC=0x${rC11.bYC.toString(16)} bCr=${rC11.bCr}`);
  check('Amber Bloom (Polaroid, str=2, tint=2): Comb 11 A=(881,738,595) B=(143,286,429)',
        rPol.fault === null &&
        rPol.aYC === ((738 << 16) | 881) && rPol.aCr === 595 &&
        rPol.bYC === ((286 << 16) | 143) && rPol.bCr === 429);
  const bNeg16 = (-236) & 0xffff;
  check('Clarity (Atrophy, str=3): Comb 11 A=1260/B=-236 (signed); Comb 12 safe neutral A=0/B=1024',
        rA11.fault === null &&
        rA11.aYC === ((1260 << 16) | 1260) && rA11.aCr === 1260 &&
        rA11.bYC === (((bNeg16 << 16) | bNeg16) >>> 0) && rA11.bCr === ((-236) >>> 0) &&
        rA12.fault === null && rA12.aYC === 0 && rA12.aCr === 0 &&
        rA12.bYC === ((1024 << 16) | 1024) && rA12.bCr === 1024);
  check('Stock Soft Focus (0x01010065) Comb 11: exact stock A=600 / B=424 untouched',
        rSf.fault === null && rSf.aYC === ((600 << 16) | 600) && rSf.bYC === ((424 << 16) | 424));

  // Kind-3 grain combiner selection (composable Grain + Bloom, e.g. CineStill800 -> 36, Polaroid -> 35)
  const testKind3Sel = (hue) => {
    const mem = setupMachine(patchedImg);
    populatePackWithBw(mem, looksV4);
    const JOB = 0x61910000, REQ = JOB + 12228, CTX = 0x61900000, SP0 = 0x61a00000, STOP = 0x61b00000;
    mem.w32(CTX + 4, REQ); mem.w32(CTX + 48, 9);
    mem.w16(REQ + 12, 256); mem.w8(REQ + 16, 3);
    mem.w32(REQ + 572, JOB + 12060);
    mem.w8(JOB + 5718, hue); mem.w8(JOB + 5719, 0);
    C.resetCpu(50000);
    mem.w32(SP0, STOP);
    C.R[C.SP] = (SP0 - 8) | 0; C.R[A0] = CTX | 0; C.R[C.PC] = 0x604e353b | 0;
    while ((C.R[C.PC] >>> 0) !== STOP) C.step();
    return C.R[D0] & 0xff;
  };
  check('gr_sel_hook kind-3 composable Grain+Bloom: CineStill800 -> Comb 36, Polaroid -> Comb 35',
        testKind3Sel(14) === 36 && testKind3Sel(27) === 35,
        `cs=${testKind3Sel(14)} pol=${testKind3Sel(27)}`);
}

// 7f. req_mode_hook @ 0x604ab138 inside sub_604ab128
{
  const runReqHdr = (cat, subcat, mode, packPtr = PHY_BUF_UNC) => {
    const mem = setupMachine(patchedImg);
    mem.w32(BSS_PACK_PTR, packPtr);             // entry stub (L6b): real hook only once LOOKS.BIN loaded
    const JOB = 0x61910000, REQ = 0x61918000, SP0 = 0x61a00000, STOP = 0x61b00000;
    mem.w8(JOB + 12, cat); mem.w8(JOB + 13, subcat); mem.w16(JOB + 14, mode); mem.w16(JOB + 20, 0x0002);
    C.resetCpu(5000);
    mem.w32(SP0, STOP);
    C.R[C.SP] = (SP0 - 8) | 0; C.R[C.MDR] = STOP | 0; C.R[A0] = JOB | 0; C.R[A1] = REQ | 0; C.R[C.PC] = 0x604ab128 | 0;
    while ((C.R[C.PC] >>> 0) !== STOP) C.step();
    return { catSub: M.ld16(REQ + 8), modeOut: M.ld16(REQ + 10) };
  };
  const rCc = runReqHdr(1, 0, 9);
  const rAf = runReqHdr(1, 2, 104);
  check('req_mode_hook @ 0x604ab138: promoted CC (job[12]=1, mode=9) -> REQ[8..11]=(0, 9); stock Art (1,2,104) untouched',
        rCc.catSub === 0 && rCc.modeOut === 9 && rAf.catSub === 0x0201 && rAf.modeOut === 104,
        `cc=(0x${rCc.catSub.toString(16)},${rCc.modeOut}) af=(0x${rAf.catSub.toString(16)},${rAf.modeOut})`);
  const rCcBoot = runReqHdr(1, 0, 9, 0);
  check('req_mode entry stub before LOOKS.BIN (pack pointer 0): CC takes the STOCK path, REQ[8..9] = job[12..13]',
        rCcBoot.catSub === 0x0001 && rCcBoot.modeOut === 9,
        `cc=(0x${rCcBoot.catSub.toString(16)},${rCcBoot.modeOut})`);
}

// 7g. pool_mode_hook @ 0x60520b34 inside sub_6052090d (Color Creator -> Pool Mode 1 / 196.65 MB)
{
  const runPoolHook = (picMode, sceneMode, packPtr = PHY_BUF_UNC) => {
    const mem = setupMachine(patchedImg);
    mem.w32(BSS_PACK_PTR, packPtr);              // gated hook (v2): acts only once LOOKS.BIN loaded
    const SP0 = 0x61a00000;
    C.resetCpu(5000);
    C.R[C.SP] = SP0 | 0;
    C.R[A2] = picMode | 0;
    C.R[A3] = sceneMode | 0;
    C.R[D0] = 0x11111111 | 0;
    C.R[D1] = 0x22222222 | 0;
    C.R[D2] = 0x33333333 | 0;
    C.R[D3] = 0x44444444 | 0;
    C.R[C.PC] = 0x60520b34 | 0;
    let fault = null, steps = 0;
    while (steps < 100) {
      const pc = C.R[C.PC] >>> 0;
      if (pc === 0x60520b6c || pc === 0x60520b3c) break;
      try { C.step(); } catch (e) { fault = e.message; break; }
      steps++;
    }
    const regsOk = (C.R[A2] >>> 0) === (picMode >>> 0) &&
                   (C.R[A3] >>> 0) === (sceneMode >>> 0) &&
                   (C.R[D0] >>> 0) === 0x11111111 &&
                   (C.R[D1] >>> 0) === 0x22222222 &&
                   (C.R[D2] >>> 0) === 0x33333333 &&
                   (C.R[D3] >>> 0) === 0x44444444 &&
                   (C.R[C.SP] >>> 0) === SP0;
    return { fault, exitPc: C.R[C.PC] >>> 0, regsOk };
  };
  const rCc = runPoolHook(9, 3);
  const rIe = runPoolHook(8, 3);
  const rSc = runPoolHook(2, 67);
  const rNm = runPoolHook(2, 3);
  const rCcBoot = runPoolHook(9, 3, 0);
  const rIeBoot = runPoolHook(8, 3, 0);
  check('pool_gate_hook @ 0x60520b34 (LOOKS loaded): CC (9), i-Enhance (8), scene 67 -> 0x60520b6c (196 MB Art pool); Natural (2) -> 0x60520b3c',
        rCc.fault === null && rCc.regsOk && rCc.exitPc === 0x60520b6c &&
        rIe.fault === null && rIe.regsOk && rIe.exitPc === 0x60520b6c &&
        rSc.fault === null && rSc.regsOk && rSc.exitPc === 0x60520b6c &&
        rNm.fault === null && rNm.regsOk && rNm.exitPc === 0x60520b3c,
        `cc=0x${rCc.exitPc.toString(16)} nm=0x${rNm.exitPc.toString(16)}`);
  check('pool_gate_hook at boot (pack pointer 0): CC (9) takes the STOCK path 0x60520b3c; i-Enhance (8) still 0x60520b6c',
        rCcBoot.fault === null && rCcBoot.regsOk && rCcBoot.exitPc === 0x60520b3c &&
        rIeBoot.fault === null && rIeBoot.regsOk && rIeBoot.exitPc === 0x60520b6c,
        `cc=0x${rCcBoot.exitPc.toString(16)} ie=0x${rIeBoot.exitPc.toString(16)}`);
}

// 7e. Grain-Aware Noise Filter Hook @ 0x6023fb30
function runNrGetHook(img, { picMode, liveHue, liveVivid = 0, stockNr = 0, packBytes = looksV4 }) {
  const mem = setupMachine(img);
  if (packBytes) populatePackWithBw(mem, packBytes);
  else mem.w32(BSS_PACK_PTR, 0);
  const SP0 = 0x61a00000;
  C.resetCpu(50000);
  C.R[C.SP] = SP0 | 0;
  C.R[D2] = 0x11223344 | 0;
  C.R[D3] = 0x55667788 | 0;
  C.R[A2] = 0x12345678 | 0;
  C.R[A3] = 0x9abcdef0 | 0;
  C.R[C.PC] = 0x6023fb27 | 0;
  let fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== 0x6023fb37 && steps < 50000) {
    if ((C.R[C.PC] >>> 0) === 0x60076bc6) {
      const key = C.R[D0] >>> 0;
      if (key === 38017) C.R[D0] = picMode & 0xff;
      else if (key === 40209) C.R[D0] = 9;
      else if (key === 59633) C.R[D0] = liveHue & 0xff;
      else if (key === 59657) C.R[D0] = liveVivid | 0;
      else if (key === 38681) C.R[D0] = stockNr | 0;
      else C.R[D0] = 0;
      simRet([D2, D3], 12);
      continue;
    }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const regsOk = (C.R[D2] >>> 0) === 0x11223344 && (C.R[D3] >>> 0) === 0x55667788 &&
                 (C.R[A2] >>> 0) === 0x12345678 && (C.R[A3] >>> 0) === 0x9abcdef0 &&
                 (C.R[C.SP] >>> 0) === SP0;
  return { fault, regsOk, nr: (C.R[D0] << 24) >> 24 };
}

{
  const rFine = runNrGetHook(patchedImg, { picMode: 9, liveHue: fineSlot, stockNr: 0 });
  const rFilm = runNrGetHook(patchedImg, { picMode: 9, liveHue: filmSlot, stockNr: 0 });
  const rBwF  = runNrGetHook(patchedImg, { picMode: 9, liveHue: 2, liveVivid: -4, stockNr: 0 }); // Tri-X 400 Film grain
  const rCln  = runNrGetHook(patchedImg, { picMode: 9, liveHue: cleanSlot, stockNr: 1 });
  const rNon  = runNrGetHook(patchedImg, { picMode: 2, liveHue: filmSlot, stockNr: 1 });
  const rNoPk = runNrGetHook(patchedImg, { picMode: 9, liveHue: filmSlot, stockNr: 1, packBytes: null });
  check('nr_get_hook: Fine -> -1 (Low), Film & B&W Tri-X -> -2 (Off), Clean/non-CC/no-pack -> stock',
        rFine.fault === null && rFine.regsOk && rFine.nr === -1 &&
        rFilm.fault === null && rFilm.regsOk && rFilm.nr === -2 &&
        rBwF.fault  === null && rBwF.regsOk  && rBwF.nr  === -2 &&
        rCln.fault  === null && rCln.regsOk  && rCln.nr  === 1 &&
        rNon.fault  === null && rNon.regsOk  && rNon.nr  === 1 &&
        rNoPk.fault === null && rNoPk.regsOk && rNoPk.nr === 1);
}

const pass = results.filter(Boolean).length;
const allOk = pass === results.length;
console.log(`\n${'='.repeat(64)}\n${pass}/${results.length} checks passed  ${allOk ? GREEN + 'OM-EMU REAL-ISA VERIFIED' : RED + 'FAILED'}${RST}`);
process.exit(allOk ? 0 : 1);
