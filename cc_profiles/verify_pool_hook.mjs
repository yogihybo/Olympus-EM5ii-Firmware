#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Exhaustive om-emu equivalence check of the gated pool hook (hook 18 v2,
// pool_gate_hook, ladder L6a, notes/23) on the E-M5 II (0x1180) fw 4.1 against
// stock. Both images run from the site 0x60520b34 for every Picture Mode a2 in
// 0..511 and scene a3 in 0..255 (plus extremes), image read-only, in two
// states: pack pointer 0 (boot: must equal stock for EVERY input, Color
// Creator included) and pack pointer set (LOOKS.BIN loaded: equal to stock
// except a2 == 9 -> 0x60520b6c, the 196 MB pool). No memory store anywhere.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BASE = 0x60021020, SITE = 0x60520b34, ART = 0x60520b6c, NEXT = 0x60520b3c;
const img = (p) => fs.readFileSync(path.join(ROOT, p));
const STOCK = img('em5ii_4.1/00_0100_40300020.decoded.bin');
const L6A = img(process.argv[2] ?? 'cc_profiles/build/ladder/L6a/block0.decoded.bin');
const SP0 = 0x61a00000, RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;

function map(image) {
  M.initMemory(64 << 20);
  const off = M.DRAM_OFF + 0x21020;
  M.U8.set(image, off); M.markDirty(off, image.length);
  const end = (BASE + image.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'c', base: 0x60020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  const r = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'r', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: r });
  M.addRegion({ name: 'ru', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: r });
  M.markDirty(r, RAM_SIZE);
}
const BSS_PACK_PTR = 0xa1c18afc;

function run(a2, a3, pack) {
  M.st32(BSS_PACK_PTR, pack);
  C.resetCpu(200);
  for (let i = 0; i < 8; i++) C.R[i] = (0x11110000 + i) | 0;
  C.R[C.A0 + 2] = a2 | 0; C.R[C.A0 + 3] = a3 | 0;
  C.R[C.PC] = SITE | 0; C.R[C.SP] = SP0 | 0; C.R[C.PSW] = 0x800;
  const stackBefore = Buffer.from(M.U8.subarray(M.DRAM_OFF + (SP0 - 0x60000000) - 256, M.DRAM_OFF + (SP0 - 0x60000000) + 256));
  let steps = 0;
  while (steps++ < 50) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === ART || pc === NEXT) break;
    C.step();
  }
  const stackAfter = Buffer.from(M.U8.subarray(M.DRAM_OFF + (SP0 - 0x60000000) - 256, M.DRAM_OFF + (SP0 - 0x60000000) + 256));
  return { pc: C.R[C.PC] >>> 0, regs: Array.from(C.R.slice(0, 9)).join(','), stackSame: stackBefore.equals(stackAfter), steps };
}

const a2s = [...Array(512).keys(), -1, -128, 0x7fffffff, 0x80000000 | 0];
const a3s = [...Array(256).keys(), -1, 0x7fffffff];
let allOk = true;
for (const [state, pack] of [['boot (pack pointer 0)', 0], ['LOOKS loaded (pack 0xa1410580)', 0xa1410580 | 0]]) {
  const results = {};
  for (const [name, image] of [['stock', STOCK], ['l6a', L6A]]) {
    map(image);
    const out = new Map();
    for (const a2 of a2s) for (const a3 of a3s) out.set(`${a2},${a3}`, run(a2, a3, pack));
    results[name] = out;
  }
  const expectCC = pack ? ART : null;   // null = must equal stock
  let badCC = 0, badOther = 0, stackChanged = 0, cases = 0;
  for (const [k, s] of results.stock) {
    const p = results.l6a.get(k);
    const a2 = Number(k.split(',')[0]);
    cases++;
    if (!p.stackSame || !s.stackSame) stackChanged++;
    if (a2 === 9 && expectCC !== null) {
      if (p.pc !== ART || p.regs !== s.regs) badCC++;
    } else if (p.pc !== s.pc || p.regs !== s.regs) {
      if (a2 === 9) badCC++; else badOther++;
    }
  }
  const cc = results.l6a.get('9,0').pc, ccStock = results.stock.get('9,0').pc;
  const ok = badCC === 0 && badOther === 0 && stackChanged === 0 && (expectCC === null ? cc === ccStock : cc === ART);
  allOk &&= ok;
  console.log(`[${ok ? 'PASS' : 'FAIL'}] ${state}: ${cases} cases; Color Creator stock -> ${ccStock.toString(16)}, gated hook -> ${cc.toString(16)}; CC mismatches ${badCC}; other inputs differing ${badOther}; stack changes ${stackChanged}`);
}
console.log(allOk ? 'GATED POOL HOOK EQUIVALENCE: PASS' : 'GATED POOL HOOK EQUIVALENCE: FAIL');
process.exit(allOk ? 0 : 1);
