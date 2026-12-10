#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Runs the E-M5 II (0x1180) fw 4.1 SD updater's own container validator
// sub_60b5eea6(a0 = buffer, d0 = size, a1 = out, d1 = mode) in om-emu with
// mode 2 (dry check, notes/20 §3) on an OE container read from stdin.
// Nothing touches a device; the "container" exists only in emulator RAM.
// Usage: python -I cc_profiles/flash_ladder.py ... | node cc_profiles/verify_updater.mjs [--trace]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, A0 = C.A0, A1 = C.A0 + 1;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STOCK = fs.readFileSync(path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin'));
const BASE = 0x60021020;
const VALIDATE = 0x60b5eea6;
const PRINTF = 0x60023043;
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
const BUF_C = 0x62600000, BUF_SIZE = 0x01800000;     // 24 MiB for a main-only container
const OUT = 0xa1600000, SP0 = 0x61a00000, SENTINEL = 0x61f00000;
const TRACE = process.argv.includes('--trace');

export function runValidator(container, { mode = 2, maxSteps = 2e9 } = {}) {
  M.initMemory(96 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(STOCK, imgOff);
  M.markDirty(imgOff, STOCK.length);
  const end = (BASE + STOCK.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'img_u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.addRegion({ name: 'ram_u', base: RAM_BASE + 0x40000000, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
  const bufOff = M.DRAM_OFF + (BUF_C - 0x60000000);
  M.addRegion({ name: 'buf_c', base: BUF_C, size: BUF_SIZE, kind: M.K_RAM, off: bufOff });
  M.addRegion({ name: 'buf_u', base: BUF_C + 0x40000000, size: BUF_SIZE, kind: M.K_RAM, off: bufOff });
  M.U8.set(container, bufOff);
  M.markDirty(bufOff, BUF_SIZE);

  C.resetCpu(maxSteps);
  // Callers use `call 0x60b5eea6,[d2,d3,a2,a3],16`: return PC at entry sp + 16.
  M.st32(SP0, SENTINEL);
  C.R[C.PC] = VALIDATE | 0; C.R[C.SP] = (SP0 - 16) | 0; C.R[C.PSW] = 0x800;
  C.R[A0] = (BUF_C + 0x40000000) | 0; C.R[D0] = container.length | 0; C.R[A1] = OUT | 0; C.R[D1] = mode;

  const logs = [], calls = new Map();
  let steps = 0, fault = null;
  const ring = new Array(32).fill(0);
  const cstr = (a) => { const o = []; for (let i = 0; i < 160; i++) { const b = M.ld8((a + i) >>> 0); if (!b) break; o.push(b); } return Buffer.from(o).toString('latin1'); };
  while (steps < maxSteps) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === SENTINEL) break;
    if (pc === PRINTF) {
      logs.push(cstr(C.R[A0] >>> 0).replace(/\s+$/, ''));
      // printf-like: [a2],24 frame -> just return
      const sp = C.R[C.SP] >>> 0;
      C.R[C.A0 + 2] = M.ld32((sp + 24 - 4) >>> 0);
      C.R[C.PC] = M.ld32((sp + 24) >>> 0) | 0; C.R[C.SP] = (sp + 24) | 0;
      continue;
    }
    ring[steps & 31] = pc;
    try { C.step(); } catch (e) { fault = `${e?.message ?? JSON.stringify(e)} @${pc.toString(16)}`; break; }
    steps++;
    if (TRACE) {
      const np = C.R[C.PC] >>> 0;
      if (np !== pc + 1 && (np < VALIDATE || np > VALIDATE + 0x800) && np < 0x62000000) calls.set(np, (calls.get(np) ?? 0) + 1);
    }
  }
  const last = Array.from({ length: 32 }, (_, i) => ring[(steps + i) & 31]).filter(Boolean);
  return { ret: C.R[D0] & 0xffff, fault, steps, logs, calls, last, done: (C.R[C.PC] >>> 0) === SENTINEL };
}

if (process.argv[1] && process.argv[1].endsWith('verify_updater.mjs')) {
  // args: [container] [expect-payload-file] [--trace]; container defaults to stdin
  const pos = process.argv.slice(2).filter((a) => !a.startsWith('--'));
  const input = pos[0] ? fs.readFileSync(pos[0]) : fs.readFileSync(0);
  const r = runValidator(input);
  // Post-run buffer identity: the validator unscrambles in place, so the OE
  // payload slot (container offset 32) must equal the expected decoded file
  // bit-for-bit. This is the notes/20 §3 "unscrambled bytes match" check.
  let bufMatch = null;
  const expect = pos[1] ?? null;
  if (expect) {
    const exp = fs.readFileSync(expect);
    const pOff = M.DRAM_OFF + (BUF_C - 0x60000000) + 32;
    let same = exp.length + 32 <= BUF_SIZE;
    for (let i = 0; same && i < exp.length; i++) {
      if (M.U8[pOff + i] !== exp[i]) same = false;
    }
    bufMatch = same;
  }
  console.log(JSON.stringify({ ret: '0x' + r.ret.toString(16).padStart(4, '0'), done: r.done, fault: r.fault, steps: r.steps, logs: r.logs.slice(0, 20), bufMatch }));
  if (TRACE) console.log('last pcs:', r.last.map((a) => a.toString(16)).join(' '));
  if (TRACE) console.log([...r.calls].sort((a, b) => b[1] - a[1]).slice(0, 40).map(([a, n]) => `${a.toString(16)}:${n}`).join(' '));
}
