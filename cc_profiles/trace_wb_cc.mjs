#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Differential PC-trace engine for the "WB locked in Color Creator" SCP gate,
// powered by om-emu's CPU core (same core as verify_om_emu.mjs).
//
// IDEA: run the same firmware path twice with picture-mode = Color Creator (9)
// vs a known-working mode (Natural = 2) as the ONLY difference, record the exact
// PC sequence of each, and report the first point where control flow DIVERGES.
// That divergence is the mode gate. No prior knowledge of the gate address is
// needed -- the diff finds it.
//
// STATUS:
//  * The engine is proven end-to-end on a real, drivable, mode-dependent
//    firmware function (WB pipeline calc 0x604e3a24) -- see SELFTEST below.
//  * The actual SCP "open WB cell" path is event 0x1f40, dispatched through a
//    RUNTIME-registered hash table (0x615e833c, via sub_60badeb2). Its handler
//    has no static entry to call cold. Candidate GUI message-map tables pairing
//    0x1f40 with handlers 0x60f5ef74 / 0x60f6a548 live at 0x60f60140 / 0x60f6a774
//    (see notes/39). Once the SCP's 0x1f40 handler entry + minimal actuator-object
//    state are recovered, wire them into TARGETS below and the same diff pins the
//    exact gate branch.
//
// RUN:  node cc_profiles/trace_wb_cc.mjs           (self-test)
//       node cc_profiles/trace_wb_cc.mjs --full    (also dumps full traces)
//
// Analysis only. Reads the gitignored decoded stock image. No camera, no flash.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3;
const A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STOCK_IMG = path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin');
const STOCK = fs.readFileSync(STOCK_IMG); // image BYTES (setupMachine needs bytes, not the path)
const DB_PATH = path.join(ROOT, 'disasm/em5ii.db');
const BASE = 0x60021020;

// Picture-mode values (IMGPRO PictureMode): Color Creator vs Natural.
const MODE_CC = 9, MODE_NATURAL = 2;
const PROP_PIC_MODE_KEY = 38017; // 0x9481, live PictureMode (as in verify_om_emu)

// Firmware stub sites (PC-intercepted), mirroring verify_om_emu.mjs.
const PROP_GET = 0x60076bc6;      // PROP_GET stand-in: [d2,d3],12 ; d0=key -> d0=value
const WB_CALC_E118 = 0x604e3a24;  // drivable mode-dependent fn used for the self-test

const GREEN = '\x1b[32m', RED = '\x1b[31m', CYAN = '\x1b[36m', RST = '\x1b[0m';

// ---- optional symbol names from the DB, for readable traces -----------------
let fnName = (a) => `sub_${(a >>> 0).toString(16)}`;
try {
  const sqlite = await import('node:sqlite').catch(() => null);
  if (sqlite?.DatabaseSync && fs.existsSync(DB_PATH)) {
    const db = new sqlite.DatabaseSync(DB_PATH);
    const q = db.prepare('SELECT addr,name FROM func WHERE addr<=? AND end>? ORDER BY addr DESC LIMIT 1');
    fnName = (a) => { const r = q.get(a >>> 0, a >>> 0); return r && r.name ? r.name : `sub_${(a >>> 0).toString(16)}`; };
  }
} catch { /* names optional; node without node:sqlite still runs the trace */ }

// ---- machine setup (copied from verify_om_emu.mjs) --------------------------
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
  return {
    r16: (a) => dv.getUint16(toOff(a), true),
    w8: (a, v) => { M.U8[toOff(a)] = v & 0xff; },
    w16: (a, v) => { dv.setUint16(toOff(a), v & 0xffff, true); },
    w32: (a, v) => { dv.setUint32(toOff(a), v >>> 0, true); },
  };
}
function simRet(mask, frame) {
  let sp = C.R[C.SP] >>> 0, off = frame;
  for (const [bit, reg] of [[0x80, D2], [0x40, D3], [0x20, A2], [0x10, A3]]) {
    if (mask & bit) { off -= 4; C.R[reg] = M.ld32((sp + off) >>> 0); }
  }
  const newSp = (sp + frame) >>> 0;
  C.R[C.PC] = M.ld32(newSp) | 0; C.R[C.SP] = newSp | 0;
}

// ---- generic differential tracer --------------------------------------------
// target.setup(mem, picMode) places registers/stack/PC and returns {stop}.
// Returns the PC trace (one entry per executed instruction) + fault (if any).
function trace(target, picMode, stepCap = 400000) {
  const mem = setupMachine(STOCK);
  const stop = target.setup(mem, picMode);
  const pcs = [];
  let steps = 0, fault = null;
  while (steps < stepCap) {
    const pc = C.R[C.PC] >>> 0;
    if (pc === stop) break;
    // mode source: PROP_GET(38017) -> picMode (everything else -> 0), as verify_om_emu.
    if (pc === PROP_GET) { const k = C.R[D0] >>> 0; C.R[D0] = (k === PROP_PIC_MODE_KEY ? picMode : 0) | 0; simRet(0xc0, 12); continue; }
    if (target.stubs && target.stubs(pc, mem)) continue;
    pcs.push(pc);
    try { C.step(); } catch (e) { fault = e.message; break; }
    steps++;
  }
  return { pcs, steps, fault, stop, reached: (C.R[C.PC] >>> 0) === stop };
}

function firstDivergence(a, b) {
  const n = Math.min(a.length, b.length);
  for (let i = 0; i < n; i++) if (a[i] !== b[i]) return i;
  return a.length === b.length ? -1 : n;
}

function diff(target, full) {
  console.log(`\n${CYAN}=== ${target.name} : Color Creator (9) vs Natural (2) ===${RST}`);
  const cc = trace(target, MODE_CC);
  const nat = trace(target, MODE_NATURAL);
  for (const [tag, r] of [['CC(9)', cc], ['NAT(2)', nat]]) {
    console.log(`  ${tag}: ${r.pcs.length} insns, ${r.reached ? 'reached stop' : (r.fault ? RED + 'FAULT: ' + r.fault + RST : 'step cap')}` +
      (r.fault ? ` @ ${fnName(r.pcs.at(-1) ?? 0)} ${((r.pcs.at(-1) ?? 0) >>> 0).toString(16)}` : ''));
  }
  const i = firstDivergence(cc.pcs, nat.pcs);
  if (i === -1) {
    console.log(`  ${GREEN}identical control flow${RST} -> picture mode does NOT gate this path here.`);
  } else {
    const at = (arr, k) => (k >= 0 && k < arr.length) ? `${((arr[k] >>> 0)).toString(16)} ${fnName(arr[k])}` : '--';
    console.log(`  ${RED}DIVERGES at instruction #${i}${RST}  (the gate branch):`);
    console.log(`    common before : ${at(cc.pcs, i - 1)}`);
    console.log(`    CC(9) takes    : ${at(cc.pcs, i)}`);
    console.log(`    NAT(2) takes   : ${at(nat.pcs, i)}`);
    console.log(`    => inspect the branch at ${CYAN}${at(cc.pcs, i - 1)}${RST} (FW_DB=disasm/em5ii.db python em10-fw/tools/show.py 0x${(cc.pcs[i-1]>>>0).toString(16)})`);
  }
  if (full) {
    const win = (arr, k) => arr.slice(Math.max(0, k - 4), k + 6).map(p => (p >>> 0).toString(16)).join(' ');
    console.log(`    CC  window: ${win(cc.pcs, i)}`);
    console.log(`    NAT window: ${win(nat.pcs, i)}`);
  }
  return i;
}

// ---- TARGETS ----------------------------------------------------------------
// SELFTEST: WB pipeline calc (0x604e3a24) is drivable with the live mode in the
// MODE struct; running it CC vs Natural exercises real mode-dependent branches
// and proves the diff engine works on firmware bytes. (This is the RENDER path,
// not the SCP menu gate -- it validates the tool, it is not the answer.)
const SELFTEST = {
  name: 'SELFTEST: WB pipeline calc 0x604e3a24 (engine validation)',
  setup(mem, picMode) {
    const OUT = 0x61900000, IN = 0x61900100, MODE = 0x61900200, SP0 = 0x61a00000, STOP = 0x61b00000;
    for (let i = 0; i < 4; i++) mem.w16(IN + i * 2, [512, 384, 256, 256][i]);
    mem.w8(MODE + 0, 0); mem.w8(MODE + 1, 0); mem.w16(MODE + 2, picMode & 0xffff);
    mem.w32(SP0 + 0, STOP); mem.w32(SP0 + 4, MODE); mem.w32(SP0 + 8, 0); mem.w32(SP0 + 12, 0);
    mem.w32(SP0 + 16, 0); mem.w32(SP0 + 20, 0);
    C.resetCpu(200000);
    C.R[A0] = OUT | 0; C.R[A1] = IN | 0; C.R[D0] = 0; C.R[D1] = 0;
    C.R[C.SP] = (SP0 - 84) | 0; C.R[C.PC] = WB_CALC_E118 | 0;
    return STOP;
  },
};

// ENTRY RECOVERED (see notes/39): the SCP actuator vtable is 0x60f57d10. Its
// cell-type -> handler dispatch table (vtable+0x54..) maps id 9 (WB) to the WB
// adjust-screen constructor 0x60c9de9a -> 0x60c9deba (builds the WB option list;
// has a skip-without-building path at jmp 0x60c9dfad -- the gate candidate).
const WB_ADJ_CTOR = 0x60c9de9a;   // id-9 (WB) adjust-screen constructor
const WB_ADJ_INIT = 0x60c9deba;   // its real initializer (option-list build / skip)
//
// To run the diff against the WB open decision we still need to reproduce the
// PARENT CONTEXT this ctor reads (the object a1/a3 and the key at (4,a2) that the
// 0x60f77084 lookup consumes). That key is produced upstream by the SCP
// "open-adjust-for-current-cell" code (the function that searches vtable+0x54 for
// the cell id and calls the handler); the picmode gate is most likely THERE or in
// the 0x60c9deba key-lookup. NEXT: identify the opener, capture the context it
// passes in CC vs a working mode, then:
// const SCP_WB_OPEN = {
//   name: 'SCP open WB cell (id 9 -> 0x60c9de9a)',
//   setup(mem, picMode) {
//     // build parent context reflecting picMode; C.R[A0]=ctxObj; PC=WB_ADJ_CTOR; return STOP;
//   },
//   stubs(pc, mem) { /* alloc 0x60960a4e -> scratch; getSetting dispatch -> picMode */ return false; },
// };

// Direct diff of the WB adjust-screen constructor (id-9 handler). Tests whether
// the picmode gate is INSIDE the WB handler (would diverge CC vs Natural) or
// UPSTREAM in the opener (would be identical here). Stubs the allocator, the two
// base-ctor helpers, and the 0x47001d90 fill thunk (unmapped veneer region).
const SCRATCH = 0x61c00000;
let bump = SCRATCH;
const WB_CTOR = {
  name: 'WB adjust-screen ctor 0x60c9de9a (gate in handler vs upstream?)',
  setup(mem, _picMode) {
    bump = SCRATCH;
    const PARENT = 0x61901000, SP0 = 0x61a00000, STOP = 0x61b00000;
    mem.w16(PARENT + 4, 0);          // parent key (same both modes: isolate picmode)
    mem.w32(SP0, STOP);
    C.resetCpu(200000);
    C.R[A0] = PARENT | 0;
    C.R[C.SP] = (SP0 - 4) | 0;
    C.R[C.PC] = WB_ADJ_CTOR | 0;
    return STOP;
  },
  stubs(pc, _mem) {
    if (pc === 0x60960a4e) { bump = (bump + 0x1000) & ~0xfff; C.R[A0] = bump | 0; simRet(0x00, 4); return true; } // alloc -> scratch
    if (pc === 0x60c77568) { bump = (bump + 0x1000) & ~0xfff; C.R[A0] = bump | 0; simRet(0xf0, 0x18); return true; } // base ctor -> scratch
    if (pc === 0x60c77608) { C.R[A0] = 0; simRet(0x00, 4); return true; }
    if (pc === 0x47001d90) { simRet(0xa0, 8); return true; }  // fill/memset veneer (unmapped) -> no-op
    return false;
  },
};

const full = process.argv.includes('--full');
console.log('om-emu differential trace — WB in Color Creator gate');
diff(SELFTEST, full);
diff(WB_CTOR, full);
// diff(SCP_WB_OPEN, full);   // full open path — needs the actuator-object harness
