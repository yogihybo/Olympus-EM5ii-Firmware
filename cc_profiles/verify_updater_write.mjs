#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// What does the SD updater ask the flash layer to write? Runs the E-M5 II fw 4.1 validator
// sub_60b5eea6 in om-emu with mode 0 (the real update mode the TYPE_FIRMUP_USR state at 0x60b5ea78
// uses; verify_updater.mjs uses the dry-check mode 2) on a main-only container, and stops at the first
// write request 0x60b5fa98(a0 = source, a1 = flash address, d0 = length, d1 = mode << 16 | type) -
// before anything reaches the NAND layer (0x6011dad3). Reports the request and checks that the
// source range covers the whole block payload.
// Usage: node cc_profiles/verify_updater_write.mjs <main-only container> [decoded payload to compare]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as M from '../om-emu/emu/src/core/mem.mjs';
import * as C from '../om-emu/emu/src/core/cpu.mjs';

const D0 = C.D0, D1 = C.D0 + 1, D2 = C.D0 + 2, D3 = C.D0 + 3, A0 = C.A0, A1 = C.A0 + 1, A2 = C.A0 + 2, A3 = C.A0 + 3;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STOCK = fs.readFileSync(path.join(ROOT, 'em5ii_4.1/00_0100_40300020.decoded.bin'));
const BASE = 0x60021020, VALIDATE = 0x60b5eea6, PRINTF = 0x60023043, WRITE_REQ = 0x60b5fa98;
const RAM_BASE = 0x61500000, RAM_SIZE = 0x01000000;
const BUF_C = 0x62600000, BUF_SIZE = 0x01800000;
const OUT = 0xa1600000, SP0 = 0x61a00000, SENTINEL = 0x61f00000;

const container = fs.readFileSync(process.argv[2]);
const expect = process.argv[3] ? fs.readFileSync(process.argv[3]) : null;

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

C.resetCpu(4e9);
M.st32(SP0, SENTINEL);
C.R[C.PC] = VALIDATE | 0; C.R[C.SP] = (SP0 - 16) | 0; C.R[C.PSW] = 0x800;
C.R[A0] = (BUF_C + 0x40000000) | 0; C.R[D0] = container.length | 0; C.R[A1] = OUT | 0; C.R[D1] = 0;   // mode 0

const logs = [];
const cstr = (a) => { const o = []; for (let i = 0; i < 160; i++) { const b = M.ld8((a + i) >>> 0); if (!b) break; o.push(b); } return Buffer.from(o).toString('latin1'); };
let req = null, fault = null, steps = 0;
while (steps < 4e9) {
  const pc = C.R[C.PC] >>> 0;
  if (pc === SENTINEL) break;
  if (pc === PRINTF) {
    logs.push(cstr(C.R[A0] >>> 0).replace(/\s+$/, ''));
    const sp = C.R[C.SP] >>> 0;
    C.R[A2] = M.ld32((sp + 24 - 4) >>> 0);
    C.R[C.PC] = M.ld32((sp + 24) >>> 0) | 0; C.R[C.SP] = (sp + 24) | 0;
    continue;
  }
  if (pc === WRITE_REQ) {
    req = { src: C.R[A0] >>> 0, addr: C.R[A1] >>> 0, len: C.R[D0] >>> 0, kind: C.R[D1] >>> 0 };
    break;                                  // stop before the request reaches the flash layer
  }
  try { C.step(); } catch (e) { fault = `${e?.message ?? JSON.stringify(e)} @${pc.toString(16)}`; break; }
  steps++;
}

const out = { steps, fault, logs: logs.slice(0, 12), request: null };
if (req) {
  const srcPhys = ((req.src & 0x1fffffff) | 0x60000000) >>> 0;
  const payOff = srcPhys - BUF_C;                       // offset of the source inside the container buffer
  const r = {
    source: '0x' + req.src.toString(16), source_offset_in_container: payOff,
    flash_address: '0x' + req.addr.toString(16), length: req.len,
    mode_type: '0x' + req.kind.toString(16),
  };
  if (expect) {
    // the request is the whole unscrambled container: 32-B header, the block payload, 32-B trailer
    r.length_equals_container = req.len === container.length;
    r.length_is_header_payload_trailer = req.len === 32 + expect.length + 32;
    let same = true;
    for (let i = 0; same && i < expect.length; i++) if (M.U8[bufOff + payOff + 32 + i] !== expect[i]) same = false;
    r.written_bytes_32_on_equal_payload = same;
    r.payload_flash_address = '0x' + (((req.addr & 0x3fffffff) | 0x40000000) + 32).toString(16);
  }
  out.request = r;
}
console.log(JSON.stringify(out, null, 1));
process.exit(req && !fault ? 0 : 1);
