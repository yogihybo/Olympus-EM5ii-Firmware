# E-M5 II HLS SD-card loader stub

An on-camera hook that, once per power-on, reads `C:\E118MOD\PLUGIN.BIN` from
the SD card into a 16 KB heap block, validates it, and calls the plugin's
`init()`. Target: Olympus OM-D **E-M5 Mark II**, body `0x1180`, firmware **4.1**
(TruePic VII / Panasonic MN103S / AM33-2). Port of the caduceus-ep7 mechanism
(Apache-2.0) to E-M5 II addresses. See `../notes/04`–`../notes/07`.

> ⚠️ **Safety.** `patch.py` only produces a *patched decoded block*. It does
> **not** flash the camera and does **not** modify its input in place.
> Re-encoding that block into a flashable update and flashing it are separate,
> dangerous steps not included here — a bad flash can brick the body with no
> known recovery. Review independently before ever flashing.

## Files
| file | purpose |
|---|---|
| `hls_loader.s` | the stub (hook trampoline + loader + CRC-32 + data) |
| `em5ii.ld` | linker script: firmware entry-point symbols + blob base |
| `patch.py` | splice blob into the decoded block + install the 7-byte hook |
| `build.sh` | assemble → link → objcopy → patch (needs mn10300-elf binutils) |

## Build
```
bash stub/build.sh          # -> stub/build/…​.patched.bin  (gitignored)
```
Needs the native `mn10300-elf` binutils from notes/07
(`C:\msys64\opt\mn10300\bin`). The blob is **380 bytes**; it lives in the
section-1 tail at **0x603f8128** (1752 B free, notes/02).

## How the hook works
The HLS_EVENT task fetches each app-event in `sub_606cd49b` via
`call appevent::Wait_Event` at **0x606cd4a8**. That 7-byte call is replaced
with a 5-byte `jmp` to the stub + 2 `nop`:

```
0x606cd4a8:  dd 69 6d c0 ff f0 54   call 0x602d4211,[d2,d3,a2,a3],0x54   (orig)
0x606cd4a8:  dc 80 ac d2 ff cb cb   jmp 0x603f8128 ; nop ; nop           (patched)
0x606cd4af:  62 00 df 20 08         mov d0,(a2); clr d0; ret [a2],8      (resume, unchanged)
```

The stub replays the exact call (so `d0` = event, `a2` = out-ptr preserved by
the callee), and on the **first** half-press (`d0 == 0x02000100`) per power-on
runs the loader, then `jmp 0x606cd4af` to resume the original path.
`sub_606cd49b` runs **only** in the HLS_EVENT task, so no task-id gate is
needed (notes/04).

### One-shot latch
`latch` is a byte **inside the blob**, flash-initialised to 0. `c_start`
(`sub_60041acf → sub_60042276`) copies all of block-00 to RAM in one
contiguous DMA each boot (notes/06), so the latch auto-resets to 0 every
power-on. The stub sets it to 1 (via the **uncached** alias `+0x40000000`)
before attempting a load, so a bad card can't retry on every half-press.

## Loader sequence (`loader`)
1. `scheap_alloc(16384)` → **B** (class-2 pool). B is normalised to both cache
   aliases: uncached `(B&0x1fffffff)|0xa0000000` for data, cached `|0x60000000`
   for execution.
2. `fileif_fopen("C:\E118MOD\PLUGIN.BIN", "rd")` → handle.
3. `fileif_filesize_get(handle)` → size; range-check `32 < size ≤ 16384`.
   (No `fseek` needed — a fresh `fopen` starts at offset 0.)
4. `fileif_fread(handle, size, 1, B)` → verify bytes == size; `fileif_fclose`.
5. Validate header (read via uncached B).
6. `calls` the plugin `init` at **cached(B)+32**. On accept, B stays allocated
   (it is code now); on any failure B is freed. All `fileif_*` are media-aware
   (SD = media 0, a direct synchronous read — safe from the HLS task).

## Plugin binary format (`PLUGIN.BIN`)
Little-endian header, then PIC code:

| off | field |
|---|---|
| +0  | magic `"E118"` (bytes 45 31 31 38) |
| +4  | CRC-32 (zlib, reflected poly 0xEDB88320) of bytes `[8 .. size)` |
| +8  | u16 abi (=1), u16 flags |
| +12 | firmware id = `0x11800401` (body 0x1180 / fw 4.1) |
| +16 | u32 size (== file size) |
| +20 | reserved / name (12 B) |
| +32 | **code** — entered `init(a0 = api_table, d0 = B)`, `d0 = 0` to accept |

Plugin contract: PIC only (reach own data via `d0 = B`); ≤ 16 KB incl. header;
no absolute stores into the loaded flash image; `init` returns with `rets`.

### Host API table (ABI v1) — `a0` passed to the plugin
```
+0  u16 abi_ver = 1     +2  u16 count = 4
+4  fw_ver (string)
+8  api_fopen           a0=path, a1=mode   -> d0=handle
+12 api_fwrite          a0=h,d0=sz,d1=cnt,a1=buf -> d0=bytes
+16 api_fclose          a0=handle
+20 api_trace           a0=string -> debug trace buffer
```
`api_*` are **fixed-address helper thunks in the stub**. A PIC plugin cannot
`call` a fixed firmware address PC-relatively, and bare `calls` can't set up the
callee's reg-save/frame (`calls (Am),regs,imm` doesn't exist on AM33). Each
thunk does the proper `call <fw>,regs,imm; rets`, so the plugin calls it by
pointer with a plain `calls`. Append-only; a plugin checks `abi_ver`/`count`
first. See `../plugin/` for a worked example. **TODO:** add `prop_get` /
`text_set` property callbacks once those E-M5 II entries are pinned.

## Open items to confirm before a live test
- **`EVENT_HALFPRESS = 0x02000100`** — derived from the appevent processor
  (notes/04) and consistent with the HLS loop's event namespace; confirm by a
  live read/test. One-line change in `hls_loader.s` if different.
- **scheap class-2 pool returns a usable heap block** for 16 KB (selector
  thresholds in notes/07). The alias normalisation makes the stub correct for
  either a cached or uncached return.
- The **re-encode / flashable-packaging** path and an independent review —
  explicitly out of scope here.
