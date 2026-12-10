#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Emulator check for the notes/34 empty-space hypothesis, writer side (phase A).
//
// Runs the real block-0 section-loader code path in om-emu's real-ISA core:
//   sub_60042276        the one-time initial arm: end(8) + descriptor e0 word 2 -> mailbox
//   sub_6004210f        the per-section step, driven with wait-stub section indices 0..7
//   sub_600420ad        the end switch (case immediates)
//   sub_60080917        the alias normalizer
//   sub_6008233a        mailbox prep (lock normalize + trigger clear)
//   sub_60081e59        the mailbox driver (cmd dispatch, control bits, trigger, clears)
//   sub_60082352->0x60081d80  the idx>=7 teardown (clears the mailbox block)
// Stubs at entry (kernel/OS side, not the mailbox protocol):
//   0x60069138  the section wait   -> returns the driven index in d2 (mask f0, frame 36)
//   0x6006da6c  idx<=5 post step   -> recorded, no-ops (mask a0, frame 12)
//   0x60092ce3 / 0x60081dbf / 0x6008235a  teardown kernel children (recorded)
//
// Every run captures the 0x99700000 mailbox block and the load words 0xa1c18af0..af9,
// for the stock image and two byte-patched variants:
//   v1: the end(8) switch immediate 0x61136000 -> 0x61148000 (payload 0x210E9)
//   v2: descriptor e3 word 2 (sec4 RAM start) +0x1000      (payload 0x5D30)
// Checks: the protocol shape per index, load-bit accumulation, the busy guard, the
// teardown, and that the patched image bytes are the ONLY change in what reaches the
// window registers 0x99700058/0x9970005c - writer-side H2 of notes/34.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D2 = C.D0 + 2;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const BASE = 0x60021020;
const SENT = 0x12340000;                 // unmapped sentinel return address
const STACK_TOP = 0x61508000;
const IMG = path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin');

// runtime addresses of the code under test
const ARM = 0x60042276, STEP = 0x6004210f;
const DESC = 0x60026d24;                 // descriptor table (8 entries x 12 bytes)
const END8_IMM_PAYLOAD = 0x210e9;        // the end(8) case immediate in the image
const E3_W2_PAYLOAD = 0x5d30;            // descriptor e3 word 2 = payload 0x5D04 + 3*12 + 8

const STUBS = {
  0x60069138: { mask: 0xf0, frame: 36, name: 'wait', after: () => { C.R[D2] = curIdx | 0; } },
  0x6006da6c: { mask: 0xa0, frame: 12, name: 'sec-post' },
  0x60092ce3: { mask: 0xf0, frame: 60, name: 'k092ce3', after: () => { C.R[D0] = 0; } },
  0x60081dbf: { mask: 0xc0, frame: 24, name: 'k081dbf' },
  0x6008235a: { mask: 0xc0, frame: 12, name: 'k08235a' },
};
let curIdx = 0;

const results = [];
function check(name, ok, detail = '') {
  results.push(!!ok);
  console.log(`  [${ok ? '\x1b[32mPASS' : '\x1b[31mFAIL'}\x1b[0m] ${name}${detail ? '  ' + detail : ''}`);
}
function h(x) { return '0x' + (x >>> 0).toString(16).padStart(8, '0'); }

let dv = null, imgOff = 0, stOff = 0, coOff = 0, moOff = 0;
function setup(img) {
  M.initMemory(64 << 20);
  const size = img.length;
  const imgEnd = (BASE + size + 0xfff) & ~0xfff;
  imgOff = M.DRAM_OFF + 0x00020000;
  M.U8.set(img, M.DRAM_OFF + 0x00021020);
  M.markDirty(M.DRAM_OFF + 0x00020000, imgEnd - 0x60020000);
  M.addRegion({ name: 'img_c', base: 0x60020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });
  M.addRegion({ name: 'img_u', base: 0xA0020000, size: imgEnd - 0x60020000, kind: M.K_ROM, off: M.DRAM_OFF + 0x00020000 });
  stOff = M.DRAM_OFF + 0x02000000;
  M.addRegion({ name: 'stack', base: 0x61500000, size: 0x10000, kind: M.K_RAM, off: stOff });
  coOff = M.DRAM_OFF + 0x02100000;
  M.addRegion({ name: 'ctrl_c', base: 0x61C00000, size: 0x20000, kind: M.K_RAM, off: coOff });
  M.addRegion({ name: 'ctrl_u', base: 0xA1C00000, size: 0x20000, kind: M.K_RAM, off: coOff });
  moOff = M.DRAM_OFF + 0x03000000;
  M.addRegion({ name: 'mailbox', base: 0x99700000, size: 0x1000, kind: M.K_RAM, off: moOff });
  M.markDirty(stOff, 0x10000); M.markDirty(coOff, 0x20000); M.markDirty(moOff, 0x1000);
  dv = new DataView(M.buf);
}
const w32 = (off, v) => dv.setUint32(off, v >>> 0, true);
const r32 = (off) => dv.getUint32(off, true);
const mailR = (a) => r32(moOff + (a - 0x99700000));
const ctrlR = (a) => r32(coOff + ((a >>> 0) >= 0xA0000000 ? a - 0xA1C00000 : a - 0x61C00000));
const imgR32 = (payload) => r32(imgOff + 0x1020 + payload);   // BASE sits at +0x1020 in the mapping

function simRet(mask, frame) {
  const sp = C.R[C.SP] >>> 0;
  let off = frame;
  for (const [bit, reg] of [[0x80, D0 + 2], [0x40, C.D0 + 3], [0x20, C.A0 + 2], [0x10, C.A0 + 3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0) | 0; }
  }
  const nsp = (sp + frame) >>> 0;
  C.R[C.PC] = M.ld32(nsp) | 0;
  C.R[C.SP] = nsp | 0;
}

function callFn(addr, frame) {
  // AM33 convention (verified against the core + disasm): `call f,[mask],frame`
  // pushes the return address at [SP0], saves the masked regs below it, then SP -= frame.
  // So: return slot at [S0], frame zeroed below it, SP = S0 - frame; the callee's
  // `ret [mask],frame` pops [SP+frame] = [S0].
  const S0 = STACK_TOP;
  C.resetCpu(400000);
  for (let o = 0; o < frame; o += 4) w32(stOff + 0x8000 - frame + o, 0);
  w32(stOff + 0x8000, SENT);
  C.R[C.SP] = (S0 - frame) | 0;
  C.R[C.PC] = addr | 0;
  let fault = null, steps = 0;
  const hits = {};
  while ((C.R[C.PC] >>> 0) !== SENT && steps < 400000) {
    const pc = C.R[C.PC] >>> 0;
    const st = STUBS[pc];
    if (st) { hits[st.name] = (hits[st.name] || 0) + 1; simRet(st.mask, st.frame); if (st.after) st.after(); continue; }
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  return { fault, steps, hits, done: (C.R[C.PC] >>> 0) === SENT };
}

function resetLoadWords() {
  w32(coOff + 0x18af0, 0);               // section counter
  w32(coOff + 0x18af8, 0);               // load-bit byte (af8) + busy byte (af9)
}
function clearMail() {
  for (let o = 0; o < 0x60; o += 4) w32(moOff + o, 0);
}
function capture() {
  const m = [];
  for (let a = 0x99700000; a <= 0x99700080; a += 4) m.push(mailR(a) >>> 0);
  return { m, bits: ctrlR(0xa1c18af8) >>> 0, cnt: ctrlR(0xa1c18af0) >>> 0, busy: ctrlR(0xa1c18af9) & 0xff };
}

function runVariant(name, img) {
  console.log(`\n== ${name} ==`);
  setup(img);
  const out = [];
  resetLoadWords(); clearMail();
  let r = callFn(ARM, 24);
  out.push({ stage: 'arm', ...capture(), ...r });
  for (let idx = 0; idx <= 7; idx++) {
    curIdx = idx;
    resetLoadWords(); w32(coOff + 0x18af0, idx + 1);   // counter = idx+1, bits/busy fresh per stage
    r = callFn(STEP, 44);
    out.push({ stage: 'idx' + idx, ...capture(), ...r });
  }
  // busy guard: byte af9 = 1 -> loader must return with no mailbox writes
  w32(coOff + 0x18af9, 1); w32(coOff + 0x18af0, 5);
  const before = capture();
  r = callFn(STEP, 44);
  out.push({ stage: 'busy', ...capture(), before, ...r });
  w32(coOff + 0x18af9, 0);
  for (const o of out) {
    const tag = o.stage === 'busy' ? 'busy-guard' : o.stage;
    console.log(`  ${tag.padEnd(10)} 58=${h(o.m[0x58 / 4])} 5c=${h(o.m[0x5c / 4])} trig=${h(o.m[0x04 / 4])} ctrl10=${h(o.m[0x10 / 4])} bits=${h(o.bits)} cnt=${o.cnt} busy=${o.busy}${o.fault ? ' FAULT:' + o.fault : ''}${o.done ? '' : ' NOT-RETURNED'} steps=${o.steps}`);
  }
  return { out, img };
}

// ---- load images ----
const stock = fs.readFileSync(IMG);
setup(stock);

// image facts (notes/34 §1 patch surface, verified against the decoded block)
const END8 = imgR32(END8_IMM_PAYLOAD);
const DESC_TAB = [];
for (let i = 0; i < 8; i++) DESC_TAB.push([0, 4, 8].map(o => imgR32(DESC + i * 12 + o - BASE)));
const MARKERS = [0x66e780, 0x3d87e0, 0xa3f7e0, 0x10027e0, 0x1102fe0, 0x1110fe0, 0x1114fe0, 0x111afe0];

console.log(`stock: end8 imm @payload 0x210e9 = ${h(END8)}`);
console.log('descriptor table (payload 0x5d04, ram, flash, ram):');
DESC_TAB.forEach((row, i) => console.log(`  e${i}: ${row.map(h).join(' ')}`));

check('end8 immediate = 0x61136000', END8 === 0x61136000, h(END8));
{
  const needle = Buffer.from([0x00, 0x60, 0x13, 0x61]);
  let n = 0, p = stock.indexOf(needle);
  while (p >= 0) { n++; p = stock.indexOf(needle, p + 1); }
  check('0x61136000 occurs exactly 3x (e7.w0, e7.w2, end8 imm)', n === 3, `n=${n}`);
}
check('all 8 marker locations are 0xFF (32 B each)', MARKERS.every(p => {
  for (let i = 0; i < 32; i++) if (stock[p + i] !== 0xff) return false;
  return true;
}), MARKERS.map(h).join(' '));

const v1 = Buffer.from(stock);
v1.writeUInt32LE(0x61148000, END8_IMM_PAYLOAD);
const v2 = Buffer.from(stock);
v2.writeUInt32LE((DESC_TAB[3][2] + 0x1000) >>> 0, E3_W2_PAYLOAD);

const A = runVariant('stock', stock);
const B = runVariant('v1 end8->0x61148000', v1);
const V = runVariant('v2 e3.w2+0x1000', v2);

// ---- checks ----
console.log('');
const stg = (run, s) => run.out.find(x => x.stage === s);
const mAt = (c, a) => c.m[a / 4];
const STAGES = ['arm', 'idx0', 'idx1', 'idx2', 'idx3', 'idx4', 'idx5', 'idx6', 'idx7', 'busy'];

for (const [run, nm, end8v] of [[A, 'stock', END8], [B, 'v1', 0x61148000]]) {
  const arm = stg(run, 'arm');
  check(`${nm}: arm returns cleanly`, !arm.fault && arm.done, arm.fault || '');
  check(`${nm}: arm 0x99700058 = e0.w2 (sec1 RAM start)`, mAt(arm, 0x58) === DESC_TAB[0][2], h(mAt(arm, 0x58)));
  check(`${nm}: arm 0x9970005c = end8 ${h(end8v)}`, mAt(arm, 0x5c) === end8v, h(mAt(arm, 0x5c)));
  check(`${nm}: arm trigger = 8, ctrl bits 16/17 set`, mAt(arm, 0x04) === 8 && (mAt(arm, 0x10) & 0x30000) === 0x30000, `trig=${h(mAt(arm, 0x04))} ctrl=${h(mAt(arm, 0x10))}`);
  for (let idx = 0; idx <= 6; idx++) {
    const c = stg(run, 'idx' + idx);
    check(`${nm}: idx${idx} returns cleanly`, !c.fault && c.done, c.fault || '');
    check(`${nm}: idx${idx} 0x99700058 = e${idx}.w2 ${h(DESC_TAB[idx][2])}`, mAt(c, 0x58) === DESC_TAB[idx][2], h(mAt(c, 0x58)));
    check(`${nm}: idx${idx} 0x9970005c = end8`, mAt(c, 0x5c) === end8v, h(mAt(c, 0x5c)));
    check(`${nm}: idx${idx} trigger = 8, ctrl 16/17`, mAt(c, 0x04) === 8 && (mAt(c, 0x10) & 0x30000) === 0x30000);
    check(`${nm}: idx${idx} load bit ${idx} set, counter cleared`, c.bits === (1 << idx) && c.cnt === 0, `bits=${h(c.bits)} cnt=${c.cnt}`);
    check(`${nm}: idx${idx} wait hit once${idx <= 5 ? ', sec-post hit once' : ''}`, c.hits.wait === 1 && (idx <= 5 ? c.hits['sec-post'] === 1 : c.hits['sec-post'] === undefined), JSON.stringify(c.hits));
  }
  const t = stg(run, 'idx7');
  check(`${nm}: idx7 runs the real teardown (0x60082352 -> 0x60081d80)`, t.hits.wait === 1 && (t.hits.k092ce3 || 0) === 1 && (t.hits.k081dbf || 0) === 1 && (t.hits.k08235a || 0) === 1 && !t.hits['sec-post'], JSON.stringify(t.hits));
  check(`${nm}: idx7 clears mailbox ctrl/lock/trigger, keeps 58/5c`, [0x00, 0x04, 0x10, 0x14, 0x18, 0x1c].every(a => mAt(t, a) === 0) && mAt(t, 0x58) === DESC_TAB[6][2] && mAt(t, 0x5c) === end8v);
  check(`${nm}: idx7 load bit 7, counter cleared`, t.bits === (1 << 7) && t.cnt === 0, `bits=${h(t.bits)} cnt=${t.cnt}`);
  const b = stg(run, 'busy');
  check(`${nm}: busy guard returns with no mailbox/word writes`, !b.fault && b.done && Object.keys(b.hits).length === 0 && b.m.every((v, i) => v === b.before.m[i]) && b.bits === b.before.bits && b.cnt === b.before.cnt, JSON.stringify(b.hits));
}

// writer-side H2 (notes/34): patched image bytes are the ONLY change reaching the window registers
{
  const diffsAB = [];
  for (const s of STAGES) {
    const a = stg(A, s), b = stg(B, s);
    for (let i = 0; i < a.m.length; i++) if (a.m[i] !== b.m[i]) diffsAB.push(`${s}:0x${(0x99700000 + i * 4).toString(16)} ${h(a.m[i])}->${h(b.m[i])}`);
    for (const k of ['bits', 'cnt', 'busy']) if (a[k] !== b[k]) diffsAB.push(`${s}:${k}`);
  }
  check('v1 vs stock: only 0x9970005c changes', diffsAB.length > 0 && diffsAB.every(d => d.includes('0x9970005c')), diffsAB.join(' | '));
  check('v1: every window write carries 0x61148000', stg(B, 'arm').m[0x5c / 4] === 0x61148000 && [0, 1, 2, 3, 4, 5, 6].every(i => stg(B, 'idx' + i).m[0x5c / 4] === 0x61148000));
  const diffsAV = [];
  for (const s of STAGES) {
    const a = stg(A, s), v = stg(V, s);
    for (let i = 0; i < a.m.length; i++) if (a.m[i] !== v.m[i]) diffsAV.push(`${s}:0x${(0x99700000 + i * 4).toString(16)}`);
    for (const k of ['bits', 'cnt', 'busy']) if (a[k] !== v[k]) diffsAV.push(`${s}:${k}`);
  }
  check('v2 vs stock: only idx3 0x99700058 changes', diffsAV.length === 1 && diffsAV[0] === 'idx3:0x99700058', diffsAV.join(' | '));
  check('v2: idx3 0x99700058 = e3.w2 + 0x1000', stg(V, 'idx3').m[0x58 / 4] === ((DESC_TAB[3][2] + 0x1000) >>> 0), h(stg(V, 'idx3').m[0x58 / 4]));
}

// notes/33 correction (writer side)
{
  const arm = stg(A, 'arm');
  console.log(`\n  notes/33 correction: the initial arm writes ${h(mAt(arm, 0x58))} (descriptor e0 word 2,`);
  console.log(`  sec-1 RAM start) to 0x99700058 - not 0x4040f000 (sec-1 flash start) as notes/33 recorded.`);
}

console.log(`\n${results.filter(Boolean).length}/${results.length} checks pass`);
process.exit(results.every(Boolean) ? 0 : 1);
