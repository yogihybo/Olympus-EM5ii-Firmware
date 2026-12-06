#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Emulator check for the RAM-only GUI event probe (probe_guievt.s, notes/25 I). Runs evprobe as the
// GUI loop reaches it (jmp from 0x60bb43dc, a0 = a3 = event record) with the event filter simulated,
// over a stream of events; checks the log in P, the registers and that nothing outside P+7360..8015 is
// written.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const CODE = fs.readFileSync(path.join(ROOT, 'cc_profiles/build/shot/evprobe.bin'));
const BASE = 0x6064a2c0, FILTER = 0x60cec1d1, RESUME = 0x60bb43e3, PACK_PTR = 0xa1c18afc;
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, P = 0xa1700000, EVP = P + 7360;

const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? ' ' + detail : ''}`);
}
let mem;
function setup(pack) {
  M.initMemory(64 << 20);
  const ramOff = M.DRAM_OFF + 0x1500000, imgOff = M.DRAM_OFF + 0x2600000;
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'img', base: 0x60600000, size: 0x100000, kind: M.K_ROM, off: imgOff });
  M.markDirty(M.DRAM_OFF, 0x3000000);
  M.U8.set(CODE, imgOff + (BASE - 0x60600000));
  M.st32(PACK_PTR, pack ? P : 0);
  for (let i = 0; i < 8192; i += 4) M.st32(P + i, 0x5a5a5a5a);
  for (let i = 7360; i < 8016; i += 4) M.st32(P + i, 0);       // the probe's area is zero (P is zeroed at alloc)
  mem = { snap: () => Buffer.from(M.U8.subarray(ramOff + (P - 0xa1500000), ramOff + (P - 0xa1500000) + 8192)) };
}
function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  const nsp = (sp + frame) >>> 0;
  C.R[C.PC] = M.ld32(nsp) | 0; C.R[C.SP] = nsp | 0;
}
const REC = 0x61900000, SP0 = 0x61a00000;
function event(code) {
  M.st32(REC, code);
  C.resetCpu(50000);
  C.R[C.SP] = SP0 | 0; C.R[C.PC] = BASE | 0;
  C.R[A3] = REC | 0; C.R[A0] = REC | 0;
  C.R[D2] = 0x22334455 | 0; C.R[D3] = 0x55667788 | 0; C.R[A2] = 0x12345678 | 0;
  let filterA0 = null, fault = null, steps = 0;
  while ((C.R[C.PC] >>> 0) !== RESUME) {
    if ((C.R[C.PC] >>> 0) === FILTER) { filterA0 = C.R[A0] >>> 0; C.R[D0] = 1; simRet(0xb0, 168); continue; }
    try { C.step(); } catch (e) { fault = e.message; break; }
    if (++steps > 2000) { fault = 'step limit'; break; }
  }
  const kept = (C.R[D2] >>> 0) === 0x22334455 && (C.R[D3] >>> 0) === 0x55667788 && (C.R[A2] >>> 0) === 0x12345678 &&
    (C.R[A3] >>> 0) === REC && (C.R[C.SP] >>> 0) === SP0 && (C.R[D0] >>> 0) === 1;
  return { fault, filterA0, kept, steps };
}

console.log(`== GUI event probe (RAM-only), ${CODE.length} B at 0x${BASE.toString(16)} ==`);
setup(false);
const before0 = mem.snap();
const e0 = event(0xf001);
check('before LOOKS.BIN (pack_ptr 0): calls the filter with a0 = the record, writes nothing, returns', e0.fault === null && e0.filterA0 === REC && e0.kept && mem.snap().equals(before0), JSON.stringify(e0));

setup(true);
const before = mem.snap();
const stream = [];
for (let i = 0; i < 100; i++) stream.push(0xf001);
for (let i = 0; i < 30; i++) stream.push(0x9718);
for (let i = 0; i < 60; i++) stream.push(0x10000 + i);      // 60 distinct codes: the table fills
let allOk = true;
for (const c of stream) { const r = event(c); allOk &&= r.fault === null && r.filterA0 === REC && r.kept; }
check(`${stream.length} events: each reaches the filter with a0 = the record; d0 (result), d2, d3, a2, a3, sp kept`, allOk);
const after = mem.snap();
const rd = (o) => after.readUInt32LE(o);
check('header: EVP1, events seen = 190, ring index = 190 mod 64', rd(7360) === 0x31505645 && rd(7364) === 190 && rd(7368) === 190 % 64, [rd(7360).toString(16), rd(7364), rd(7368)].join());
const ring = Array.from({ length: 64 }, (_, i) => rd(7376 + 4 * i));
const expectRing = Array.from({ length: 64 }, (_, i) => { const k = 190 - 64 + ((i - (190 % 64) + 64) % 64); return stream[k]; });
check('ring holds the last 64 codes', ring.every((v, i) => v === expectRing[i]));
const tab = Array.from({ length: 48 }, (_, i) => [rd(7632 + 8 * i), rd(7636 + 8 * i)]);
check('table: 0xf001 x100, 0x9718 x30, then 46 new codes x1; 14 events past the full table counted',
  tab[0][0] === 0xf001 && tab[0][1] === 100 && tab[1][0] === 0x9718 && tab[1][1] === 30 &&
  tab.slice(2).every(([c, n], i) => c === 0x10000 + i && n === 1) && rd(7372) === 14, JSON.stringify(tab.slice(0, 3)) + ' full=' + rd(7372));
const outside = [];
for (let i = 0; i < 8192; i++) if (after[i] !== before[i] && (i < 7360 || i >= 8016)) outside.push(i);
check('writes only P+7360..8015', outside.length === 0, outside.slice(0, 4).join());
const pass = results.filter(Boolean).length;
console.log(`\n${pass}/${results.length} event-probe checks passed`);
process.exit(pass === results.length ? 0 : 1);
