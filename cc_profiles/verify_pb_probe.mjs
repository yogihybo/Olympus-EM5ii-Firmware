#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Emulator check for the RAM-only playback-label probe (notes/26, make_pb_probe.py).
// Runs GetString (0x60bc57e0) of the probe image in om-emu with a staged stack.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BASE = 0x60021020, BSS_PACK_PTR = 0xa1c18afc, PHY_BUF_UNC = 0xa15d2000;
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
const probeImg = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/probe_pb/block0.decoded.bin'));
const l6fImg = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/ladder/L6f/block0.decoded.bin'));
const looks = fs.readFileSync(path.join(ROOT, 'caduceus-ep7/releases/v0.36.1/card/EP7MOD/LOOKS.BIN'));

const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? ' ' + detail : ''}`);
}

function setup(img) {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(img, imgOff);
  M.markDirty(imgOff, img.length);
  const imgEnd = (BASE + img.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });
  M.addRegion({ name: 'img_u', base: 0xA0020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
  const dv = new DataView(M.buf);
  const to = (a) => ramOff + (((a >>> 0) & 0x1fffffff) - (RAM_BASE - 0x60000000));
  return {
    w8: (a, v) => { M.U8[to(a)] = v & 0xff; },
    w16: (a, v) => dv.setUint16(to(a), v & 0xffff, true),
    w32: (a, v) => dv.setUint32(to(a), v >>> 0, true),
    r32: (a) => dv.getUint32(to(a), true),
    put: (a, b) => M.U8.set(b, to(a)),
    slice: (a, n) => Buffer.from(M.U8.subarray(to(a), to(a) + n)),
  };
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
function utf16z(a) {
  let s = '';
  for (let i = 0; i < 64; i++) { const c = M.ld16((a + 2 * i) >>> 0); if (!c) break; s += String.fromCharCode(c); }
  return s;
}

// stack words above GetString's return slot (SP0): SP0+4.. ; MDR is GetString's caller
const MDR = 0x60c76234;
function run(img, { id, pack = true, stack = [] }) {
  const mem = setup(img);
  if (pack) { mem.put(PHY_BUF_UNC, looks); mem.w32(BSS_PACK_PTR, PHY_BUF_UNC); } else mem.w32(BSS_PACK_PTR, 0);
  const STRTAB = 0x61920000;
  mem.w8(0x615e9b08, 0);
  mem.w32(0x615f5338, STRTAB);
  const stockPtrs = { 310: 0x61928000, 1270: 0x61928100, 2323: 0x61928300 };
  for (const [sid, ptr] of Object.entries(stockPtrs)) {
    mem.w32(STRTAB + Number(sid) * 4, ptr);
    const t = sid === '310' ? 'Vivid' : sid === '1270' ? 'Color Creator' : '@A07D@Color Creator';
    for (let i = 0; i <= t.length; i++) mem.w16(ptr + 2 * i, i < t.length ? t.charCodeAt(i) : 0);
  }
  const SP0 = 0x61a00000, STOP = 0x61b00000;
  C.resetCpu(50000);
  mem.w32(SP0, STOP);                       // GetString's return slot
  mem.w32(SP0 - 4, 0x22334455);             // saved d2
  stack.forEach((v, i) => mem.w32(SP0 + 4 + 4 * i, v));
  C.R[C.SP] = (SP0 - 8) | 0;
  C.R[D0] = id; C.R[D1] = 0x778899aa | 0; C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0;
  C.R[A1] = 0x33445566 | 0; C.R[A2] = 0x12345678 | 0; C.R[A3] = 0x9abcdef0 | 0;
  C.R[C.MDR] = MDR | 0;
  C.R[C.PC] = 0x60bc57e0 | 0;
  const before = pack ? mem.slice(PHY_BUF_UNC, 8192) : null;
  const stackBefore = mem.slice(SP0 - 8, 264);
  let fault = null, steps = 0, propCalls = 0;
  while ((C.R[C.PC] >>> 0) !== STOP && steps < 100000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === 0x60076bc6) { propCalls++; C.R[D0] = 4; simRet(0, 12); continue; }   // PROP_GET: live hue 4
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  const regsOk = (C.R[D1] >>> 0) === 0x778899aa && (C.R[D2] >>> 0) === 0x22334455 &&
                 (C.R[D3] >>> 0) === 0x55667788 && (C.R[A1] >>> 0) === 0x33445566 &&
                 (C.R[A2] >>> 0) === 0x12345678 && (C.R[A3] >>> 0) === 0x9abcdef0 &&
                 (C.R[C.MDR] >>> 0) === MDR && (C.R[C.SP] >>> 0) === SP0;
  const ret = C.R[A0] >>> 0;
  const changed = [];
  if (before) {
    const after = mem.slice(PHY_BUF_UNC, 8192);
    for (let i = 0; i < 8192; i++) if (after[i] !== before[i]) changed.push(i);
  }
  const snap = pack ? mem.slice(PHY_BUF_UNC + 7040, 272) : null;
  return { fault, steps, regsOk, ret, text: ret ? utf16z(ret) : '', changed, snap, stackBefore,
           stackSame: mem.slice(SP0 - 8, 264).equals(stackBefore), propCalls, stockPtrs };
}

console.log('== playback-label probe (RAM-only) ==');
const P = PHY_BUF_UNC;
const stk = [MDR, 5, 0x60c2091a, 0x611f0000, 0x60123456, 0xa1000000];
const r = run(probeImg, { id: 1270, stack: stk });
const outside = (r.changed || []).filter((i) => i < 7040 || i >= 7346);
check('id 1270: label "0C2091A 11F0000" (skips mdr, non-image words; stops after two)',
      r.fault === null && r.regsOk && r.ret === P + 7312 && r.text === '0C2091A 11F0000', JSON.stringify([r.fault, r.text]));
check('id 1270: snapshot = PRB1, count 1, mdr, entry sp, 64 stack words verbatim',
      r.snap.readUInt32LE(0) === 0x31425250 && r.snap.readUInt32LE(4) === 1 && r.snap.readUInt32LE(8) === MDR &&
      r.snap.readUInt32LE(12) === 0x61a00000 - 8 && r.snap.subarray(16, 272).equals(r.stackBefore.subarray(0, 256)));
check('id 1270: stores only to P+7040..7345; stack untouched; registers, mdr, sp kept',
      outside.length === 0 && r.stackSame && r.regsOk, outside.slice(0, 5).join(','));
const r1 = run(probeImg, { id: 1270, stack: [MDR, 0x60aa0001] });
check('id 1270, one code word: label "0AA0001"', r1.fault === null && r1.regsOk && r1.text === '0AA0001', r1.text);
const r0 = run(probeImg, { id: 1270, stack: [MDR, 1, 2, 3] });
check('id 1270, no code word in the 64 words: label "?"', r0.fault === null && r0.regsOk && r0.text === '?', r0.text);
const rNo = run(probeImg, { id: 1270, pack: false, stack: stk });
check('no LOOKS.BIN: stock "Color Creator", no stores', rNo.fault === null && rNo.regsOk && rNo.ret === rNo.stockPtrs[1270]);
for (const id of [2323, 310]) {
  const a = run(probeImg, { id, stack: stk }), b = run(l6fImg, { id, stack: stk });
  check(`id ${id}: same result as L6f ("${b.text}")`, a.fault === null && a.regsOk && b.regsOk &&
        a.text === b.text && a.changed.join() === b.changed.join());
}
const pass = results.filter(Boolean).length;
console.log(`\n${pass}/${results.length} probe checks passed`);
process.exit(pass === results.length ? 0 : 1);
