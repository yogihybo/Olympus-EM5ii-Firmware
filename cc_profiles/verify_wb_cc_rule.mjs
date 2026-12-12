#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Verify the "WB locked in Color Creator" restriction rule, and the one-word data
// edit that lifts it, by running the camera's REAL setting-restriction engine in
// om-emu on the real firmware bytes.
//
// The engine (notes/39): every "can setting X take value V now?" query funnels to
//   settings-DB +0x24 (0x60745069) -> 0x6076efec -> 0x602a2a77(id, 0, V)
//   -> 0x602a8804 -> evaluator 0x602a82f6 -> lookup 0x602a88b7 (RAM hash 0x61864314)
// Rule records live in ROM: master array 0x60372e34, stride 0x14, 241 entries
// (walked by 0x602a8884). WB = setting id 9 = record 0x60372e84:
//   {id 9, 0x7d0, groups 0x6034bec8, nGroups 1}
//   group0: condition {prop 0x6f (picture mode) == 9 (Color Creator)}
//           map {every WB value -> 0 (Auto)}  => in CC only Auto is permitted.
// Patch under test: nGroups (record +8) 1 -> 0  => the rule never matches.
//
// Harness: seed hash bucket[9] with node {rule, next=0} (as boot registration
// does), stub the leaf property getter 0x602d6bc4 (prop 0x6f -> test picture mode,
// all else 0) and the live strobe / file-count queries (-> 0). Everything else --
// lookup, condition matching, value-map check, post-processing -- runs natively.
//
// RUN: node cc_profiles/verify_wb_cc_rule.mjs
// Analysis only. Reads the gitignored decoded stock image. No camera, no flash.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STOCK = fs.readFileSync(path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin'));
const BASE = 0x60021020;

const WB_ID = 9, PROP_PICMODE = 0x6f, MODE_CC = 9, MODE_NATURAL = 2;
const WB_RULE = 0x60372e84, WB_RULE_NGROUPS = WB_RULE + 8;
const CAN_SET = 0x602a2a77;            // (d0=id, d1=0, a0=value) -> d0 (0 = allowed)
const EVAL_RET = 0x602a8823;           // insn after evaluator call: d0 = raw evaluator result
const HASH = 0x61864314;

// leaf stubs: pc -> [retMask, frame, returnValue | fn]
let picMode = 0;
const STUBS = new Map([
  [0x602d6bc4, [0x00, 4, () => (((C.R[D0] >>> 0) & 0xffff) === PROP_PICMODE ? picMode : 0)]], // get prop (mode 0)
  [0x602d7100, [0x00, 0, () => (((C.R[D0] >>> 0) & 0xffff) === PROP_PICMODE ? picMode : 0)]], // get prop (mode 1)
  [0x602e9350, [0x80, 8, 0]], [0x602e485c, [0x80, 8, 0]], [0x602e75b2, [0x80, 8, 0]],         // strobe state
  [0x602e4889, [0x80, 8, 0]], [0x602e892d, [0x80, 8, 0]],
  [0x602dc342, [0xe0, 0x18, 0]],                                                              // picfile counts
  [0x602ad3ff, [0x80, 4, 0]], [0x602a73e4, [0x00, 0, 0]], [0x602ad373, [0x80, 8, 0]],
  [0x602ad38d, [0x80, 8, 0]], [0x602ad3a7, [0x80, 8, 0]], [0x602ad3bb, [0x80, 0x14, 0]],
]);

const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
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
  return { w32: (a, v) => dv.setUint32(toOff(a), v >>> 0, true) };
}
function simRet(mask, frame) {
  let sp = C.R[C.SP] >>> 0, off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  }
  const newSp = (sp + frame) >>> 0;
  C.R[C.PC] = M.ld32(newSp) | 0; C.R[C.SP] = newSp | 0;
}

function canSet(img, mode, value) {
  const mem = setupMachine(img);
  picMode = mode;
  const NODE = 0x61901000, SP0 = 0x61a00000, STOP = 0x61b00000;
  mem.w32(HASH + 4 * (WB_ID & 0x1f), NODE);   // bucket[9] -> node
  mem.w32(NODE, WB_RULE); mem.w32(NODE + 4, 0);
  mem.w32(SP0, STOP);
  C.resetCpu(200000);
  C.R[D0] = WB_ID; C.R[D1] = 0; C.R[A0] = value | 0;
  C.R[C.SP] = (SP0 - 8) | 0;                   // as after `call 0x602a2a77,[d2],8`
  C.R[C.PC] = CAN_SET | 0;
  let steps = 0, evalRes = null, unknownCalls = new Set();
  while (steps < 200000) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === STOP) return { ret: C.R[D0] >>> 0, evalRes, steps, unknownCalls };
    if (pc === EVAL_RET) evalRes = C.R[D0] & 0xffff;
    const s = STUBS.get(pc);
    if (s) { const [mask, frame, v] = s; C.R[D0] = (typeof v === 'function' ? v() : v) | 0; simRet(mask, frame); continue; }
    try { C.step(); } catch (e) { return { fault: `${e.message} @ ${pc.toString(16)}`, steps }; }
    steps++;
  }
  return { fault: `step cap @ ${(C.R[C.PC] >>> 0).toString(16)}`, steps };
}

// patched image: WB rule nGroups 1 -> 0 (one u16 in ROM data)
const PATCHED = Buffer.from(STOCK);
const off = WB_RULE_NGROUPS - BASE;
if (PATCHED.readUInt16LE(off) !== 1) throw new Error(`unexpected stock bytes at ${WB_RULE_NGROUPS.toString(16)}`);
PATCHED.writeUInt16LE(0, off);

const GREEN = '\x1b[32m', RED = '\x1b[31m', RST = '\x1b[0m';
console.log('WB (setting 9) restriction rule — real engine 0x602a2a77 on firmware bytes');
console.log(`patch: u16 @ ${WB_RULE_NGROUPS.toString(16)} (file off ${off.toString(16)}): 0001 -> 0000\n`);
let pass = true;
const expect = { stock: { [MODE_CC]: [true, false], [MODE_NATURAL]: [true, true] },
                 patched: { [MODE_CC]: [true, true], [MODE_NATURAL]: [true, true] } };
for (const [tag, img] of [['stock', STOCK], ['patched', PATCHED]]) {
  for (const mode of [MODE_CC, MODE_NATURAL]) {
    for (const [i, value] of [[0, 0], [1, 1]]) {
      const r = canSet(img, mode, value);
      if (r.fault) { console.log(`  ${tag.padEnd(7)} mode=${mode} WB=${value}: ${RED}FAULT ${r.fault}${RST}`); pass = false; continue; }
      const allowed = r.ret === 0;
      const ok = allowed === expect[tag][mode][i];
      pass &&= ok;
      console.log(`  ${tag.padEnd(7)} ${mode === MODE_CC ? 'ColorCreator' : 'Natural     '} WB=${value === 0 ? 'Auto ' : 'preset'}: ` +
        `ret=0x${r.ret.toString(16)} eval=0x${(r.evalRes ?? 0).toString(16)} -> ${allowed ? 'ALLOWED   ' : 'RESTRICTED'} ` +
        `${ok ? GREEN + 'as expected' : RED + 'UNEXPECTED'}${RST}  (${r.steps} insns)`);
    }
  }
}
console.log(`\n${pass ? GREEN + 'PASS' : RED + 'FAIL'}${RST}: stock locks non-Auto WB only in Color Creator; patch lifts it, nothing else changes.`);
process.exit(pass ? 0 : 1);
