# 05 — SD-card code loader: how the extension is loaded and called (2026-12-02)

Source: caduceus-ep7 (E-P7, Apache-2.0) `patches/plugin_loader/pl.s.in`, `docs/PLUGINS.md`,
`docs/FIRMWARE_GUIDE.md` §8–§9. This is the proven mechanism for running **our own code
from the SD card**; the E-M5 II port must reproduce it with E-M5 II addresses.

## It does NOT run at boot — it loads on the first half-press (by design)

> "**Nothing is read at boot.**" (FIRMWARE_GUIDE §8). Anything that runs before the first
> shot is high-risk (bootloop lesson #1). The loader is armed by the **HLS_EVENT half-press
> hook** (notes/04) and runs **at most once per power-on**, lazily, when the user half-presses.

Flash only holds the **hook + loader stub + host API table** (fits the ~5.8 KB free, notes/02).
The extension itself (≤16 KB) is **read into heap from the card and executed there** — that is
the whole point of the SD-loader design for a body with almost no free flash.

## Trigger chain (EP7)

```
HLS_EVENT half-press trigger tracker   (hook @0x602c805f, event 0x02000100)
   -> mv_trig            data loads: LOOKS.BIN / MOVIE.BIN (look/bundle DATA)
   -> ap_post -> ap_load more data (AP custom)
   -> pl_ap             <-- chained onto ap_post's `call ap_load,[d2,d3,a2,a3],24`
                             the CODE loader: PLUGIN.BIN -> heap -> call init
```
`pl_ap` runs `ap_load` first exactly as stock (chaining), then loads the plugin. So the code
loader is the *last* step of the half-press load sequence and inherits the same context/gate.

## The load-and-call sequence (pl_ap / pl_chk) — the core answer

1. `malloc(bsize)` → **B**, **class-2 heap** (uncached, fresh). EP7: `malloc(16384)` selects
   class 2 at selector 0x60022782 (≤128→0, ≤2048→1, ≤16384→2). If 0 → bail (stock).
2. `fopen "C:\EP7MOD\PLUGIN.BIN", "r"` → handle (0 → free B, stock).
3. `fseek END; ftell` → **size** (kept in d2). Range-check `minsz ≤ size ≤ bsize`.
4. `fseek SET; fread size → B; fclose`. Verify bytes-read == size, else free B.
5. **Header + CRC validation** (`pl_chk`, all little-endian):
   - B+0  magic `EP7P`
   - B+4  CRC-32 (zlib) of bytes 8..size-1
   - B+8  u16 ABI version (=1), u16 flags
   - B+12 firmware id (must match this body/build)
   - B+16 size (== d2)
   - B+20..31 reserved / name;  **code starts at B+32**
   Any mismatch → free B, no code runs, camera unchanged.
6. **CALL into card code:**
   ```
   entry = B - 0x40000000 + 32      ; cached alias of B, past the 32-B header
   a0 = pl_api  (host API table)
   d0 = B       (uncached alias; plugin uses it for its own DATA)
   calls (a1)                        ; init(a0=api, d0=B) -> d0==0 to accept
   ```
   **The write/execute cache trick is essential:** bytes are written through the **uncached**
   alias B, but executed through the **cached** alias `B − 0x40000000`, so the I-cache sees the
   freshly-loaded code. (MN103/AM33 ±0x40000000 aliasing; E-M5 II has it too — `0xa…` uncached.)
7. On accept (d0==0): store P+{pb}=B, P+{ps}='{rname}'. **From the init call on, B is never
   freed — it is code now and lives until power-off.** Decline/any failure → B freed.

## Host API table handed to the plugin (`pl_api`, ABI v1)
`{u16 abi_ver, u16 count=3}, +4 fw_text (wide ver string), +8 getter (prop_get), +12 setter
(text_set)`. Plugin must check version+count before using an entry (later ABIs only append).

## Plugin contract (what our card code must obey)
- **PIC only** — reach own data via `d0 = B`, never an absolute address.
- ≤ **16384 B** incl. 32-B header; keep any state inside B (persists to power-off).
- **No absolute stores into the loaded flash image** (0x60020020–0x6191ffe0). Scratch goes in
  B or a proven .bss pad (EP7: 0x622cbcc2) via the **cached** alias (shared cache lines!).
- `init` entered with `calls`, returns with `rets`, d0=0 accept.

## E-M5 II mapping — RESOLVED from the function DB (2026-12-02)

| Loader primitive | EP7 address | **E-M5 II (pinned)** |
|---|---|---|
| Trigger (half-press hook) | 0x602c805f in HLS_EVENT | **0x606cd4a8** `call appevent::Wait_Event` in HLS-exclusive `sub_606cd49b`; **no tid gate** (notes/04) |
| malloc (class-2, uncached) | sel 0x60022782 | **`scheap_alloc` 0x600233b6**, `d0=size→a0=ptr`; ≤0x4000→class-2 pool 0x600236b4 (notes/07) |
| fopen(a0=path, a1=mode "rd")→handle | 0x60634fbc | **`fileif_fopen` sub_6058c531** |
| fclose(a0=handle) | 0x60634fc5 | **`fileif_fclose` sub_6058c53a** |
| fread → d0=bytes | 0x6063514b | **`fileif_fread` sub_6058c6c3** — **a0=handle, d0=size, d1=count, a1=buf** |
| fseek (whence) | 0x60635243 | **`fileif_fseek` sub_6058c7bc** — **a0=handle, d0=offset, d1=whence** |
| ftell / filesize | 0x606351d9 | **`fileif_filesize_get` sub_6058ce3b** (direct size — simpler than fseek-END/ftell) |
| CRC-32 (zlib) | ep7_fm_crc | find or **supply our own** in the loader stub |
| cached/uncached alias | ±0x40000000 | **confirmed** on E-M5 II (`0xa…` uncached) |
| card path | `C:\EP7MOD\PLUGIN.BIN` | pick E-M5 II folder, e.g. `C:\E118MOD\PLUGIN.BIN` (model: `C:\SCTEST\1000TEST\SCTEST.BIN`, notes/07) |
| free flash for stub | — | ~5.8 KB tail padding (notes/02) — **RAM-resident on this build**, see below |

> **Arg-order note:** the E-M5 II `fileif_fread`/`fileif_fseek` convention is **handle-first**
> (`a0=handle`), **not** EP7's buffer-first `fread(a0=buf,…,a1=handle)`. Use the E-M5 II order
> in the stub. All five `fileif_*` wrappers dispatch by media type via `sub_605978e7` (SD=0).

### Stub placement — RESOLVED: tail padding is RAM-resident (no load-padding edit)
`c_start` (`sub_60041acf`) loads **all** of block-00 to RAM in **one contiguous DMA**,
`0x60130000 → 0x61136000` (via `sub_60042276`), so interior section-tail padding is present in
RAM. (The per-section descriptor table 0x60026d24 + end table `sub_600420ad` are used only by
the **error re-read** path, and use padding-inclusive ends.) This is **opposite to em10-fw's
E-M10** (notes/06). ⇒ **Place hook trampoline + loader + api table directly in tail padding**;
best single runs: sec1 @0x603f8128 (1752 B), sec3 @0x60a5f3a0 (1120 B), sec0 @0x601d6c54 (940 B).
Patch a tail byte at RAM `A` by writing flash offset `flash_src + (A − dst_start)` for its section.

## Next concrete hunts (objdump-trace work)
1. HLS_EVENT **tid .bss slot** + **trigger-tracker** `call …,36` hook site (notes/04 items).
2. E-M5 II **clean fopen/fclose/fread/fseek/ftell** entries (match EP7's §8 shape: fopen→handle,
   fread(a0 buf,d0 size,d1 count,a1 handle)→d0). File calls are a synchronous RPC to the
   FILECLBK task — never call from a task it waits on.
3. E-M5 II **scheap class-2 alloc** entry (uncached pool).
4. A CRC-32/zlib routine in the image, or carry our own in the stub.
