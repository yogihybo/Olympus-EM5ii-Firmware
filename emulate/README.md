# Boot-safety emulation of the half-press hook path

Before anything is flashed, this executes the **actual patched-image bytes** of
our stub (hook → latch → loader → CRC-32 → API thunks) and the **actual
`PLUGIN.BIN`**, and checks the invariants a bad flash would violate. It passed
`23/23` checks (see output below).

```
python -I emulate/hls_boot_test.py
```

## What it is (and is not)
- `mn103_trace.py` — a small **objdump-driven** MN103/AM33 executor. objdump (the
  real disassembler) decodes the bytes; this interprets the ~20 mnemonics our
  code actually uses, with correct `call/calls/ret/rets` frame semantics and the
  cache-alias fold (`0x6/0x8/0xa` tops → one cell). Memory outside the declared
  regions **faults**, like the strict GPL-libsim lab.
- `hls_boot_test.py` — the harness: loads the patched block as a read-only image,
  stubs every firmware entry with its **ground-truth `ret mask,imm`** (notes/05,
  notes/08), delivers a valid `PLUGIN.BIN` through `fread`, and runs from the
  hook with HLS-task register context.
- It is **not** silicon and not a full-system model. It proves **control-flow and
  ABI safety**, not that the live event id, heap class, or updater erase-scope
  hold — those stay the pre-flash checks in `notes/09`.

Because each firmware stub **pops with the real ABI frame**, not the frame our
call site wrote, a wrong call-site frame desyncs the stack and faults here
instead of on the camera (demonstrated by the last negative control).

## Inputs (build these first)
```
stub/build.sh      # -> stub/build/00_0100_40300020.decoded.patched.bin
plugin/build.sh    # -> plugin/build/PLUGIN.BIN
emulate/build.sh   # regenerates the two .dis dumps below, then runs the test
```
`emulate/build.sh` regenerates the ground-truth disassembly the interpreter
reads (`--adjust-vma` makes `--start/--stop-address` full VMAs):
```
objdump -D -b binary -m am33-2 --adjust-vma=0x60021020 \
  --start-address=0x603f8128 --stop-address=0x603f82d8 \
  stub/build/00_0100_40300020.decoded.patched.bin > emulate/build/stub.dis
objdump -d -m am33-2 plugin/build/plugin.elf        > emulate/build/plugin.dis
```

## What it verifies
**Run 1 — first half-press (latch clear):** no fault; control returns to
`RESUME 0x606cd4af` with `d0 = 0x02000100` (event) and `a2` (out-ptr) intact and
the **stack balanced** to entry `sp`; the latch is set; the loader calls
`scheap_alloc → fopen → filesize → fread → fclose` in order; after magic/fwid/
size/**CRC-32** all validate it enters the plugin at cached `B+32` with
`a0=api_table, d0=B`; the plugin reaches firmware **only through the API table** —
`trace → fopen(RAN.TXT) → fwrite(16×1) → fclose`.

**Run 2 — second half-press (latch set):** the loader is **not** re-entered;
control still reaches RESUME with `d0` passed through and the stack balanced.
(The loader runs at most once per power cycle.)

**Negative controls (teeth + fail-safe):** corrupt-CRC, wrong-magic, wrong-fwid,
undersize and oversize card files are each **rejected and the camera still
boots** (fail-safe: a bad/foreign `PLUGIN.BIN` cannot break boot); and a
deliberately wrong `fread` ret-frame is **detected** (stack desync), proving the
all-green run is not vacuous.

That the stub's bitwise CRC-32 accepts the `PLUGIN.BIN` whose header CRC was
written by `zlib.crc32` is an independent cross-check of the CRC routine.

## Install-safety of the multi-profile COLOR plugin (`color_install_test.py`)
```
plugin/color_build.sh            # -> plugin/build/COLOR_PLUGIN.BIN (+ color.elf)
python -I emulate/color_install_test.py
```
Same executor, one layer up: it runs the COLOR plugin's **`init`** against the
real E-M5 II image + the real `COLOR_PLUGIN.BIN` (code **plus the appended profile
pack**), then checks that **both** resident hooks install correctly and are
**boot/liveview-safe**:

* **selector hook** (`0x604df2b6`) — a non-carrier picture mode replays the stock
  path to `RESUME_STOCK` untouched; **each** carrier mode reaches the PEN-F builder
  with *that profile's* saturation block (so the right look is dispatched per
  profile, driven by the SD pack — notes/15);
* **string-getter hook** (`0x60c012cb`) — a mapped label id returns that profile's
  custom menu name; an unmapped id returns the **stock** string pointer; `id>=379`
  returns 0 (the getter's own bound preserved). The relabel never corrupts other
  UI strings.

It re-decodes the plugin *from patched memory* after `init`, so the executed stubs
reflect init's self-modification (the two pack-base immediates it rewrites).
Passes `27/27`. Single-hook builds (notes/16 Stage 4) are checked the same way:
`COLOR_VARIANT=color|relabel python -I emulate/color_install_test.py` asserts only
the intended hook installs and the other site is **untouched** (color `21/21`,
relabel `13/13`); build them with `VARIANT=all bash plugin/color_build.sh`. This covers the brick-relevant install behaviour (hook bytes,
relocation into B, pack dispatch, getter faithfulness); it does **not** check
COLOR output correctness — that needs the image-pipeline model (om-emu),
separately (notes/12).
