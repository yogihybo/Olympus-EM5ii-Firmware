#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Real-ISA om-emu check of fw_val (cc_stub.s .fwv, ladder L6f): the Firmware
// view's Body value call (0x60c198ab) must hand the text setter "<value> Caduceus"
// for a non-empty value, pass an empty or null value through unchanged, keep
// a0 (widget), and return to the view with d2/d3/a2/a3 and SP intact. The image
// is mapped READ-ONLY, so any store into it faults the run.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const IMG = fs.readFileSync(path.join(ROOT, process.argv[2] ?? 'cc_profiles/build/00_0100_40300020.cc.patched.bin'));
const BASE = 0x60021020;
const SITE = 0x60c198ab, NEXT = 0x60c198b2, SETTER = 0x60bf4071, SET_MASK = 0xf0, SET_FRAME = 0x18;
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000, SP0 = 0x61a00000, STR = 0x61800000, WIDGET = 0x61900000;
const SENT = { d2: 0x22222222, d3: 0x33333333, a2: 0x61a00800, a3: 0x61a00900 };
const GREEN = '\x1b[32m', RED = '\x1b[31m', RST = '\x1b[0m';
const results = [];
const check = (n, ok, d = '') => { results.push(!!ok); console.log(`  [${ok ? GREEN + 'PASS' : RED + 'FAIL'}${RST}] ${n}${d ? ' ' + d : ''}`); };

function setup() {
  M.initMemory(64 << 20);
  const imgOff = M.DRAM_OFF + 0x00021020;
  M.U8.set(IMG, imgOff); M.markDirty(imgOff, IMG.length);
  const end = (BASE + IMG.length + 0xfff) & ~0xfff;
  M.addRegion({ name: 'img_c', base: 0x60020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  M.addRegion({ name: 'img_u', base: 0xa0020000, size: end - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x20000 });
  const ramOff = M.DRAM_OFF + (RAM_BASE - 0x60000000);
  M.addRegion({ name: 'ram_c', base: RAM_BASE, size: RAM_SIZE, kind: M.K_RAM, off: ramOff });
  M.markDirty(ramOff, RAM_SIZE);
}
function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0; let off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  C.R[C.PC] = M.ld32((sp + frame) >>> 0) | 0; C.R[C.SP] = (sp + frame) | 0;
}
const wstr = (a) => { let s = ''; for (let i = 0; i < 64; i++) { const c = M.ld16((a + 2 * i) >>> 0); if (!c) break; s += String.fromCharCode(c); } return s; };

function run(field) {        // field: null (a1 = 0) or array of up to 4 wchars (+ NUL unless 4 long)
  setup();
  if (field) { for (let i = 0; i < 8; i++) M.st16((STR + 2 * i) >>> 0, 0x7777); field.forEach((c, i) => M.st16((STR + 2 * i) >>> 0, c)); if (field.length < 4) M.st16((STR + 2 * field.length) >>> 0, 0); }
  C.reset?.();
  C.R[C.PC] = SITE | 0; C.R[C.SP] = SP0 | 0; C.R[C.PSW] = 0x800;
  C.R[A0] = WIDGET | 0; C.R[A1] = field ? STR | 0 : 0;
  C.R[D2] = SENT.d2 | 0; C.R[D3] = SENT.d3 | 0; C.R[A2] = SENT.a2 | 0; C.R[A3] = SENT.a3 | 0;
  let got = null, fault = null, steps = 0;
  while (steps++ < 5000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === NEXT) break;
    if (pc === SETTER) {
      const a1 = C.R[A1] >>> 0;
      got = { a0: C.R[A0] >>> 0, a1, text: a1 ? wstr(a1) : null };
      C.R[D0] = 1; simRet(SET_MASK, SET_FRAME); continue;
    }
    try { C.step(); } catch (e) { fault = `${e.message ?? e} @${(C.R[C.PC] >>> 0).toString(16)}`; break; }
  }
  const back = (C.R[C.PC] >>> 0) === NEXT && (C.R[C.SP] >>> 0) === SP0 && (C.R[D2] >>> 0) === SENT.d2 &&
    (C.R[D3] >>> 0) === SENT.d3 && (C.R[A2] >>> 0) === SENT.a2 && (C.R[A3] >>> 0) === SENT.a3;
  return { got, fault, back };
}

console.log('== fw_val: Setup > Firmware Body value ==');
const site = IMG.subarray(SITE - BASE, SITE - BASE + 7);
check('site is call fw_val,[d2,d3,a2,a3],88', site[0] === 0xdd && site[5] === 0xf0 && site[6] === 88, Buffer.from(site).toString('hex'));
const W = (s) => [...s].map((c) => c.charCodeAt(0));
for (const [name, field, want] of [
  ['"4.1" -> "4.1 Caduceus"', W('4.1'), '4.1 Caduceus'],
  ['"10.1" (4 wchars, no NUL) -> "10.1 Caduceus"', W('10.1'), '10.1 Caduceus'],
  ['"1.0" -> "1.0 Caduceus"', W('1.0'), '1.0 Caduceus'],
  ['empty value passes through', [], ''],
]) {
  const r = run(field);
  check(name, !r.fault && r.back && r.got && r.got.a0 === WIDGET && r.got.text === want,
    r.fault ?? `setter got ${JSON.stringify(r.got?.text)}; widget ${r.got?.a0 === WIDGET}; regs/SP back ${r.back}`);
  if (want === '') check('  empty: setter gets the original pointer', r.got?.a1 === STR);
}
const r = run(null);
check('null value passes through (a1 = 0)', !r.fault && r.back && r.got && r.got.a1 === 0, r.fault ?? '');
const ok = results.every(Boolean);
console.log(`\nfw_val: ${results.filter(Boolean).length}/${results.length} ${ok ? 'PASS' : 'FAIL'}`);
process.exit(ok ? 0 : 1);
