#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Targeted MN103/AM33 interpreter that EXECUTES our patched stub + plugin.

Not a full-system or full-ISA emulator and not the GNU libsim lab
(oly_fw_analysis/EMULATOR.md): it is an objdump-driven, mnemonic-level
executor for the specific instruction set our stub/loader/thunks/plugin use.
objdump (the real disassembler) does the decoding; this just runs the
mnemonics. Each firmware call is stubbed using its GROUND-TRUTH `ret mask,imm`
read from the firmware, so a wrong call-site frame shows up as a stack
imbalance or fault. Goal: catch the brick-class bugs (bad frames, bad cache
math, bad CRC, runaway control flow) before any flash.

Memory faults (reads/writes outside declared regions) stop the run, matching
the strict lab's behavior. All DRAM aliases (0x6/0x8/0xa top) fold to one cell.
"""
import re
import struct
import subprocess
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OBJDUMP = "/c/msys64/opt/mn10300/bin/mn10300-elf-objdump.exe"
BASE = 0x60021020
MASK_ORDER = ["d2", "d3", "a2", "a3"]  # fixed push order; pop reverses (balance only needs consistency)


def u32(x): return x & 0xFFFFFFFF
def s32(x): return x - 0x100000000 if x & 0x80000000 else x
def canon(a): return (a & 0x1FFFFFFF) | 0x60000000  # fold cache aliases to one cell


class MemFault(Exception):
    pass


class Mem:
    def __init__(self, image_bytes):
        self.img = image_bytes
        self.ovl = {}                 # canon addr -> byte (writes / extra regions)
        self.regions = []             # (lo, hi) writable canon ranges
        self.reads, self.writes = 0, 0

    def add_region(self, lo, hi, init=b""):
        lo, hi = canon(lo), canon(hi)
        self.regions.append((lo, hi))
        for i, b in enumerate(init):
            self.ovl[lo + i] = b

    def _img_off(self, c):
        off = c - BASE
        return off if 0 <= off < len(self.img) else None

    def _rb(self, c):
        if c in self.ovl:
            return self.ovl[c]
        off = self._img_off(c)
        if off is not None:
            return self.img[off]
        for lo, hi in self.regions:
            if lo <= c < hi:
                return 0
        raise MemFault(f"read @ {c:#010x}")

    def _wb(self, c, v):
        for lo, hi in self.regions:
            if lo <= c < hi:
                self.ovl[c] = v & 0xFF
                return
        if self._img_off(c) is not None:          # writing into the loaded image region
            self.ovl[c] = v & 0xFF
            return
        raise MemFault(f"write @ {c:#010x}")

    def read(self, addr, size):
        self.reads += 1
        c = canon(addr)
        return sum(self._rb(c + i) << (8 * i) for i in range(size))

    def write(self, addr, size, val):
        self.writes += 1
        c = canon(addr)
        for i in range(size):
            self._wb(c + i, (val >> (8 * i)) & 0xFF)

    def put(self, addr, data):
        c = canon(addr)
        for i, b in enumerate(data):
            self.ovl[c + i] = b


LINE = re.compile(r"^\s*([0-9a-f]+):\t([0-9a-f ]+?)\t(\S+)(?:\t(.*))?$")


def parse_dis(text, reloc=0):
    code = {}
    for ln in text.splitlines():
        m = LINE.match(ln)
        if not m:
            continue
        addr = int(m.group(1), 16) + reloc
        mnem = m.group(3)
        ops = (m.group(4) or "").strip()
        code[addr] = (mnem, ops)
    return code


def objdump_range(path, start, stop, binary=True):
    cmd = [OBJDUMP, "-D" if binary else "-d", "-m", "am33-2"]
    if binary:
        cmd += ["-b", "binary", f"--adjust-vma={BASE:#x}",
                f"--start-address={start:#x}", f"--stop-address={stop:#x}"]
    cmd.append(str(path))
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout


class CPU:
    def __init__(self, mem, code, stubs, trace=False):
        self.m, self.code, self.stubs = mem, code, stubs
        self.r = {k: 0 for k in ("d0", "d1", "d2", "d3", "a0", "a1", "a2", "a3", "sp", "pc")}
        self.cmp = (0, 0)
        self.trace = trace
        self.log = []
        self.steps = 0
        self.watch = {}          # addr -> callback(cpu), fired when pc reaches addr
        self.calls = []          # firmware-call trace, filled by stubs

    # ---- operand helpers ----
    def getr(self, n): return self.r[n]

    def rd(self, n, v): self.r[n] = u32(v)

    def val(self, tok):
        tok = tok.strip()
        if tok in self.r:
            return self.r[tok]
        return u32(int(tok, 0))

    def mem_operand(self, tok):
        """Return (addr) for a (...) operand."""
        inner = tok[1:tok.index(")")]
        if "," in inner:
            disp, reg = inner.split(",")
            disp = disp.strip()
            base = self.r[reg.strip()]
            # (disp,reg): disp is an immediate, OR a register for indexed addressing
            idx = self.r[disp] if disp in self.r else s32(int(disp, 0))
            return u32(base + idx)
        if inner in self.r:
            return self.r[inner]
        inner = inner.split()[0]         # drop objdump's " <symbol>" annotation
        return u32(int(inner, 16 if not inner.startswith("0x") else 0))  # absolute

    # ---- call/return machinery ----
    def push(self, v):
        self.r["sp"] = u32(self.r["sp"] - 4)
        self.m.write(self.r["sp"], 4, v)

    def pop(self):
        v = self.m.read(self.r["sp"], 4)
        self.r["sp"] = u32(self.r["sp"] + 4)
        return v

    def do_call(self, target, mask, frame, ret_addr):
        # Push with the CALL-SITE's mask/frame...
        self.push(ret_addr)
        for rn in MASK_ORDER:
            if rn in mask:
                self.push(self.r[rn])
        self.r["sp"] = u32(self.r["sp"] - frame)
        if target in self.stubs:
            st = self.stubs[target]
            st["fn"](self)                         # firmware effect (sets d0/a0/...)
            # ...and POP with the firmware's GROUND-TRUTH ret mask/frame.
            # If our call site's frame disagrees with the real ABI, the stack
            # will not balance and the run faults -- which is the whole point.
            self.do_ret(st["mask"], st["frame"])
        else:
            self.r["pc"] = target

    def do_ret(self, mask, frame):
        self.r["sp"] = u32(self.r["sp"] + frame)
        for rn in reversed(MASK_ORDER):
            if rn in mask:
                self.r[rn] = self.pop()
        self.r["pc"] = self.pop()

    def parse_call_ops(self, ops):
        # objdump prints the target as "0xADDR" or bare "ADDR <symbol>"
        m = re.match(r"(?:0x)?([0-9a-f]+)(?:\s+<[^>]*>)?,\[([^\]]*)\],(\d+)", ops)
        target = int(m.group(1), 16)
        mask = set(re.findall(r"[da][0-3]", m.group(2)))
        frame = int(m.group(3))
        return target, mask, frame

    # ---- single step ----
    def step(self):
        pc = self.r["pc"]
        if pc not in self.code:
            raise MemFault(f"exec @ {pc:#010x} (no instruction)")
        mnem, ops = self.code[pc]
        nxt = min((a for a in self.code if a > pc), default=pc + 2)
        self.steps += 1
        if self.trace:
            self.log.append(f"{pc:08x} {mnem} {ops}")

        if mnem == "mov":
            self._mov(ops)
        elif mnem == "movbu":
            self._movx(ops, 1)
        elif mnem == "movhu":
            self._movx(ops, 2)
        elif mnem == "clr":
            self.rd(ops, 0)
        elif mnem == "add":
            s, d = ops.split(",")
            self.rd(d, self.r[d] + (self.val(s)))
        elif mnem == "sub":
            s, d = ops.split(",")
            self.rd(d, self.r[d] - self.val(s))
        elif mnem == "cmp":
            s, d = ops.split(",")
            self.cmp = (self.val(d) if d in self.r else self.val(d), self.val(s))
        elif mnem == "btst":
            s, d = ops.split(",")
            self.cmp = (self.r[d] & self.val(s), 0)   # Z set iff (d & imm)==0 -> beq/bne
        elif mnem in ("and", "or", "xor"):
            s, d = ops.split(",")
            a, b = self.r[d], self.val(s)
            self.rd(d, a & b if mnem == "and" else a | b if mnem == "or" else a ^ b)
        elif mnem == "lsr":
            s, d = ops.split(",")
            self.rd(d, self.r[d] >> self.val(s))
        elif mnem == "asl":
            s, d = ops.split(","); self.rd(d, self.r[d] << self.val(s))
        elif mnem == "asl2":
            self.rd(ops, self.r[ops] << 2)
        elif mnem == "exthu":
            self.rd(ops, self.r[ops] & 0xFFFF)
        elif mnem == "exth":
            v = self.r[ops] & 0xFFFF
            self.rd(ops, v | 0xFFFF0000 if v & 0x8000 else v)
        elif mnem == "inc":
            self.rd(ops, self.r[ops] + 1)
        elif mnem in ("beq", "bne", "blt", "bgt", "bcs", "bcc", "bra"):
            self.r["pc"] = self._branch(mnem, ops, nxt); return
        elif mnem == "jmp":
            tok = ops.split()[0]
            self.r["pc"] = self.r[tok[1:-1]] if tok.startswith("(") else int(tok, 16)
            return
        elif mnem == "call":
            target, mask, frame = self.parse_call_ops(ops)
            self.do_call(target, mask, frame, nxt); return
        elif mnem == "calls":
            reg = ops.strip()[1:-1]
            self.push(nxt); self.r["pc"] = self.r[reg]; return
        elif mnem == "ret":
            m = re.match(r"\[([^\]]*)\],(\d+)", ops)
            self.do_ret(set(re.findall(r"[da][0-3]", m.group(1))), int(m.group(2))); return
        elif mnem == "rets":
            self.r["pc"] = self.pop(); return
        elif mnem == "retf":
            m = re.match(r"\[([^\]]*)\],(\d+)", ops)
            self.do_ret(set(re.findall(r"[da][0-3]", m.group(1))), int(m.group(2))); return
        elif mnem == "movm":
            pass  # register-save prologue of a stubbed task; not on our executed paths
        else:
            raise MemFault(f"unhandled {mnem} @ {pc:#x}")
        self.r["pc"] = nxt

    def _branch(self, mnem, ops, nxt):
        tgt = int(ops.split()[0], 16)
        d, s = self.cmp
        take = {
            "bra": True, "beq": d == s, "bne": d != s,
            "blt": s32(d) < s32(s), "bgt": s32(d) > s32(s),
            "bcs": d < s, "bcc": d >= s,   # unsigned <, unsigned >=
        }[mnem]
        return tgt if take else nxt

    def _mov(self, ops):
        s, d = self._split2(ops)
        if d.startswith("("):
            self.m.write(self.mem_operand(d), 4, self.r[s] if s in self.r else self.val(s))
        elif s.startswith("("):
            self.rd(d, self.m.read(self.mem_operand(s), 4))
        else:
            self.rd(d, self.r[s] if s in self.r else self.val(s))

    def _movx(self, ops, size):
        s, d = self._split2(ops)
        if d.startswith("("):
            self.m.write(self.mem_operand(d), size, self.r[s])
        else:
            self.rd(d, self.m.read(self.mem_operand(s), size))

    @staticmethod
    def _split2(ops):
        # split "src,dst" respecting a (disp,reg) group on either side
        depth = 0
        for i, ch in enumerate(ops):
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            elif ch == "," and depth == 0:
                return ops[:i].strip(), ops[i + 1:].strip()
        raise ValueError(ops)

    def run(self, stop, limit=500000):
        while self.steps < limit:
            pc = self.r["pc"]
            if pc in self.watch:
                self.watch[pc](self)
            if pc in stop:
                return "stop"
            self.step()
        raise MemFault("step limit")
