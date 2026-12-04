#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Equivalence check of the 8 pipeline entry stubs (ladder L6b-L6d, notes/23)
// on the E-M5 II (0x1180) fw 4.1, image read-only (K_ROM, both aliases).
//   pack pointer 0 (boot, before LOOKS.BIN): from each hook site the patched
//     image must leave the site/stub with the same exit pc, d0-d3/a0-a3, sp,
//     flags and scratch-memory writes as stock;
//   pack pointer set: it must reach the real hook with every register as at
//     the site (the real hook then runs exactly as in the RAM-tested build).
// Usage: node cc_profiles/verify_stubs.mjs [patched block0] [manifest.json]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BASE = 0x60021020;
const STOCK = fs.readFileSync(path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin'));
const PATCHED = fs.readFileSync(path.resolve(process.argv[2] ?? path.join(ROOT, 'cc_profiles/build/00_0100_40300020.cc.patched.bin')));
const MAN = JSON.parse(fs.readFileSync(path.resolve(process.argv[3] ?? path.join(ROOT, 'cc_profiles/build/manifest.json')), 'utf8'));
const sym = (n) => parseInt(MAN.symbols[n], 16);
const PROP_GET = 0x60076bc6, BSS_PACK_PTR = 0xa1c18afc;
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, SP0 = 0x61a00000;
const SCR = [0x61600000, 0x61601000, 0x61602000];        // a1, a2, a3 targets
const D0 = C.D0, A0 = C.A0;

const HOOKS = [
  ['nr_get', 0x6023fb30, 7], ['req_mode', 0x604ab138, 8], ['job_init', 0x604a9ff7, 9],
  ['gr_alloc', 0x604ae733, 8], ['gr_wl', 0x604ad605, 8], ['gr_wl2', 0x604ad9b7, 8],
  ['gr_sel', 0x604e35d3, 8], ['gr_comb', 0x604d2406, 8],
];
const STUB_RANGES = [[0x605f62f0, 0x605f63c6], [0x603b9e84, 0x603b9e9e]];

let rnd = 0x12345678;
const rand = () => { rnd ^= rnd << 13; rnd ^= rnd >>> 17; rnd ^= rnd << 5; return rnd >>> 0; };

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

function scratch() { return SCR.map((a) => Buffer.from(M.U8.subarray(M.DRAM_OFF + (a - 0x60000000), M.DRAM_OFF + (a - 0x60000000) + 64))); }

function run(site, len, regs, mem, pack, stopAt) {
  M.st32(BSS_PACK_PTR, pack);
  for (let i = 0; i < 3; i++) for (let j = 0; j < 64; j++) M.st8(SCR[i] + j, mem[i][j]);
  C.resetCpu(1000);
  for (let i = 0; i < 8; i++) C.R[i] = regs[i] | 0;
  C.R[C.SP] = SP0 | 0; C.R[C.PSW] = 0x800 | (regs[8] & 0xf); C.R[C.PC] = site | 0;
  let steps = 0, fault = null;
  while (steps++ < 200) {
    const pc = C.R[C.PC] >>> 0;
    if (stopAt !== undefined && pc === stopAt) break;
    if (pc === PROP_GET) {                       // stand-in getter: [d2,d3],12 frame, d0 from inputs
      const sp = C.R[C.SP] >>> 0;
      C.R[D0 + 3] = M.ld32((sp + 12 - 8) >>> 0); C.R[D0 + 2] = M.ld32((sp + 12 - 4) >>> 0);
      C.R[D0] = (regs[0] ^ 0x5a5a5a5a) | 0;
      C.R[C.PSW] = (C.R[C.PSW] & ~0xf) | 0x4;      // the callee's flags, the same on both sides
      C.R[C.PC] = M.ld32((sp + 12) >>> 0) | 0; C.R[C.SP] = (sp + 12) | 0;
      continue;
    }
    const inSite = pc >= site && pc < site + len;
    const inStub = STUB_RANGES.some(([lo, hi]) => pc >= lo && pc < hi);
    // an unconditional jmp right after the site (or chained) is followed on both sides
    const op = M.ld8(pc);
    const isJmp = op === 0xcc || op === 0xdc;
    if (steps > 1 && !inSite && !inStub && !(isJmp && stopAt === undefined)) break;
    try { C.step(); } catch (e) { fault = String(e?.message ?? JSON.stringify(e)); break; }
  }
  return {
    pc: C.R[C.PC] >>> 0, regs: Array.from(C.R.slice(0, 9)).map((v) => v >>> 0).join(','),
    flags: C.R[C.PSW] & 0xf, mem: scratch().map((b) => b.toString('hex')).join('|'), fault,
  };
}

const PACK = 0xa1438800 | 0;
let allOk = true;
for (const [name, site, len] of HOOKS) {
  const cases = [];
  const specials = [0, 1, 2, 0x01010067, 0x01010068, 0x01010069, 0x7fffffff, 0x80000000, 0xffffffff, 0x101, 0xff, 0x100];
  for (const v of specials) for (const w of specials.slice(0, 6)) cases.push([v, w]);
  for (let i = 0; i < 3000; i++) cases.push([rand(), rand()]);
  let diff = 0, faults = 0, badHook = 0, first = '';
  const real = sym(`${name}_hook`);
  for (const [v0, v1] of cases) {
    const regs = [v0, v1, rand(), rand(), rand(), SCR[0], SCR[1], SCR[2], rand()];
    const mem = SCR.map(() => Array.from({ length: 64 }, () => rand() & 0xff));
    mem[1][0] = v0 & 0xff;                       // job_init reads (a2)
    map(STOCK); const s = run(site, len, regs, mem, 0);
    map(PATCHED); const p = run(site, len, regs, mem, 0);
    if (s.fault || p.fault) faults++;
    if (s.pc !== p.pc || s.regs !== p.regs || s.flags !== p.flags || s.mem !== p.mem) {
      if (!diff++) first = `in ${v0.toString(16)},${v1.toString(16)}: stock pc ${s.pc.toString(16)} flags ${s.flags} / patched pc ${p.pc.toString(16)} flags ${p.flags}`;
    }
    const q = run(site, len, regs, mem, PACK, real);
    if (q.pc !== real || q.regs !== regs.slice(0, 9).map((v, i) => (i === 8 ? (C.R[C.SP] >>> 0) : v >>> 0)).join(',').replace(/,[^,]*$/, `,${SP0}`)) badHook++;
  }
  const ok = diff === 0 && faults === 0 && badHook === 0;
  allOk &&= ok;
  console.log(`[${ok ? 'PASS' : 'FAIL'}] ${name.padEnd(9)} ${cases.length} cases: stock-equivalent at boot ${cases.length - diff}/${cases.length}` +
    `, faults ${faults}, reaches ${name}_hook (${real.toString(16)}) with regs intact when LOOKS loaded: ${cases.length - badHook}/${cases.length}${first ? '  first diff ' + first : ''}`);
}
console.log(allOk ? 'ENTRY STUBS: PASS' : 'ENTRY STUBS: FAIL');
process.exit(allOk ? 0 : 1);
