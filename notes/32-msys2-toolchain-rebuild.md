# 32 — Toolchain rebuilt on a real MSYS2, native Windows (2026-12-10)

Fresh-machine setup: the notes/07 install recipe (winget MSYS2 + git sparse-clone of
binutils) replaced with a fully documented base-tarball route, because the studio's
isolated terminal could not run autotools builds at all (see Pitfalls). Everything
below was performed and verified on 2026-12-10. The result matches the layout
`cc_profiles/build.sh` and `plugin/build.sh` expect (`MN=/c/msys64/opt/mn10300/bin`)
and the versions notes/07 recorded (gcc 16.2.0, make 4.4.1, binutils 2.45).

## Result — installed layout

| Component | Path | Version / source |
|---|---|---|
| MSYS2 base (cygwin-based) | `C:\msys64` | `msys2-base-x86_64-20261120.tar.xz` (42,463,788 B) from repo.msys2.org; bash 5.3.20(3) (x86_64-pc-cygwin) |
| Host gcc | `C:\msys64\mingw64\bin` | gcc 16.2.0 (x86_64-posix-seh, MinGW-Builds/niXman `x86_64-16.2.0-release-posix-seh-ucrt` 7z, 107,890,935 B) |
| make + utils | `C:\msys64\usr\bin` | GNU Make 4.4.1; sed, grep, gawk, diffutils, findutils, tar, gzip, patch, texinfo (pacman) |
| Cross binutils | `C:\msys64\opt\mn10300\bin` | 16 × `mn10300-elf-*.exe`; objdump reports "GNU objdump (GNU Binutils) 2.45" |
| binutils source | `C:\msys64\tmp\binutils-2.45` | official tarball `binutils-2.45.tar.xz` (27,868,232 B); live build dir `build-msys2/` (`build/` is the abandoned first attempt) |
| Firmware | `firmware/` (gitignored) | `OLY_E_118_4100_0000_0000.BIN` 89,522,176 B + `OLY_E_122_3101_0000_0000.BIN` 87,031,808 B from the OM System catalog API (`fw01.om-digitalsolutions.net/ww_inform/fcache.do`, signed dl01 URLs); both sha256-verified against the README inventory |

## Steps (reproducible)

1. **Host gcc**: download the niXman `x86_64-16.2.0-release-posix-seh-ucrt` 7z to
   `C:\msys64\tmp\mingw.7z`. Windows' own bsdtar reads 7z:
   `C:\Windows\System32\tar.exe -xf C:\msys64\tmp\mingw.7z -C C:\msys64`
   (fallback: `pip install py7zr`). The archive ships `mingw32-make.exe` too,
   but we use MSYS2's make 4.4.1 instead.
2. **MSYS2 base**: `curl -sL -o /c/msys64/tmp/msys2-base.tar.xz
   https://repo.msys2.org/distrib/x86_64/msys2-base-x86_64-20261120.tar.xz`,
   then `tar -xf ... -C /c/` (tarball top dir is `msys64/`; merges with an
   existing tree).
3. **First run**: `C:\msys64\usr\bin\bash.exe --login` (copies skeletons, builds
   the pacman keyring). Then `pacman -Syuu --noconfirm` — **run it twice**: the
   first pass self-terminates at the "close all MSYS2 processes" prompt (standard
   behavior), the second completes.
4. **autorebase.bat**: not applicable to this cygwin-based base — it fails with
   `Invalid Baseaddress 0x70000000, must be > 0x200000000`. Nothing needed it
   (notes/07's fork/rebase flakiness belonged to the msys-runtime era).
5. **Tools**: `pacman -S --needed --noconfirm make sed grep gawk diffutils
   findutils tar gzip patch texinfo` — texinfo is required, see Pitfalls.
6. **binutils**: use the release tarball, not a git sparse-clone (the clone needs
   autoconf; the tarball ships a pre-generated configure). mn10300 is intact in
   2.45: `bfd/elf-m10300.c` (not `elf32-mn10300.c`), `gas/config/tc-mn10300.c`,
   `ld/emulparams/mn10300.sh`. From a real MSYS2 bash:
   ```sh
   export PATH=/usr/bin:/mingw64/bin:$PATH
   cd /tmp/binutils-2.45 && mkdir -p build-msys2 && cd build-msys2
   ../configure --target=mn10300-elf --prefix=/opt/mn10300 \
       --disable-nls --disable-werror
   make -j8 && make install
   ```
7. **Verify**: `ls /opt/mn10300/bin` (16 tools) and
   `mn10300-elf-objdump.exe --version`.

## Pitfalls hit (and fixes)

1. **Studio terminal sandbox**: the older isolated terminal profile denied
   out-of-project paths ("Access is denied." on `dir C:\msys64`, git clone
   EACCES, tar failures) — NTFS ACLs were never the problem (`icacls C:/msys64`:
   `Authenticated Users:(M)`, no deny ACEs). The full-access setting unblocked
   the command-name filters (curl/icacls/rm).
2. **Git-shell CONFIG_SHELL poisoning**: building under the studio's Git-based
   bundled shell, configure recorded
   `CONFIG_SHELL="C:/Program Files/Git/usr/bin/sh.exe"`; recipes invoke it
   unquoted → `sh: C:/Program: No such file or directory` → every `configure-*`
   rule failed (subdirs never created). Diagnose with `make -n configure-gas`.
   Fix: build under the real MSYS2 bash only.
3. **texinfo**: without it, make dies at `doc/bfd.info` with Error 127 (the
   `missing` script cannot fake info generation). Install texinfo, then simply
   resume `make` — the build is resumable and picks up where it stopped. (No
   compiler errors with gcc 16 even on the first try.)
4. **Nested-shell escaping**: from another bash, `bash.exe --login -lc "..."`
   needs `\$PATH` / `\$?`, else the outer shell expands them first.
5. **Backslashes**: the terminal bash eats `\` (`C:\msys64\tmp` →
   `C:msys64tmp`). Use MSYS paths (`/c/msys64/...`) in the shell; Windows paths
   work in the python tools and quoted Windows binaries.

## Smoke test (2026-12-10)

Full production chain against the project's own linker script:

```sh
printf '    .text\n    .globl start\nstart:\n    nop\n    nop\n    nop\n' > /tmp/smoke.s
mn10300-elf-as /tmp/smoke.s -o /tmp/smoke.o
mn10300-elf-ld -T <repo>/cc_profiles/em5ii_cc.ld /tmp/smoke.o -e start -o /tmp/smoke.elf
mn10300-elf-objcopy -O binary /tmp/smoke.elf /tmp/smoke.bin
mn10300-elf-objdump -d /tmp/smoke.elf
```

→ `smoke.elf: file format elf32-mn10300` and

```
603f8128 <start>:
603f8128:	cb          	nop
```

i.e. `em5ii_cc.ld` placed `.text` at the section-1 free tail (0x603f8128)
exactly as documented, and the disassembler decodes mn10300. The raw-firmware
mode from notes/07 (`objdump -D -b binary -m am33-2 --adjust-vma=0x60021020`)
runs without error on the same build.

## Using the shell

- Interactive: `C:\msys64\msys2.exe` (or `msys2_shell.cmd`).
- One-liners from elsewhere:
  `C:\msys64\usr\bin\bash.exe --login -lc "export PATH=/usr/bin:/mingw64/bin:/opt/mn10300/bin:$PATH; ..."`.
- `cc_profiles/build.sh` and `plugin/build.sh` work unmodified: their `MN=` path
  exists, and `plugin/build.sh`'s extra `/c/msys64/usr/bin` PATH entry is real
  now.

## Firmware decode (2026-12-10)

Both stock images were decoded into per-model block directories with a new
self-contained extractor, **`encode/extract.py`**, which drives the project's
own `repack.parse()` (de-scramble + per-block `sum32` verify) and requires the
total container to round-trip through `reconstruct()` byte-identically before
writing anything:

```
python -I encode/extract.py --image firmware/OLY_E_118_4100_0000_0000.BIN --out em5ii_4.1
python -I encode/extract.py --image firmware/OLY_E_122_3101_0000_0000.BIN --out penf_3.1
```

**File naming** (the notes/01 convention, established empirically — the first
guess from raw header bytes was wrong): `NN_KKKK_AAAAAAAA.decoded.bin` where
`NN` = block index, `KKKK` = the kind **value** (`%04x` of u16le at header+20,
e.g. `0x0100` → `0100`), and `AAAAAAAA` = the **payload address** (u32le at
header+8 plus the 32-byte header, e.g. `0x40300000`+`0x20` → `40300020`).
All five previously-known names reproduce exactly (four in the notes/01 table,
plus the PEN-F path `cc_profiles/flash_ladder.py` expects).

### E-M5 II 4.1 → `em5ii_4.1/` (gitignored)

| file | size | kind | block addr | sha256 |
|---|---:|---|---|---|
| `00_0100_40300020.decoded.bin` | 21,364,672 | 0x0100 | 0x40300000 | `ecd9603c4a264a358d91ef110a05f9236055e6369399f7c7de5985b21a2fd96a` |
| `01_0101_41760020.decoded.bin` | 27,262,912 | 0x0101 | 0x41760000 | `9fd354fbf4421883eb8728169874ada1ed0952de5ad64260d8b6258f30dd8f8a` |
| `02_0106_43160020.decoded.bin` | 20,971,456 | 0x0106 | 0x43160000 | `cc8bbf146d3095328e985ddbc36ddb768d6f814c2d2f2185747c9d15cf2f1825` |
| `03_0102_46260020.decoded.bin` | 19,922,880 | 0x0102 | 0x46260000 | `47e6c64079ff2d543e30fe05fe302757e02a91986ac82c4c1ccff4dab7e403a3` |

All four names and sizes match the notes/01 table, and block 0's sha256 equals
the `ecd9603c…` recorded there — the decode is byte-identical to the original
`oly_container.py` extraction (which additionally emitted
strings/leads/manifest JSON; our extractor is payload-only, which is all
`flash_ladder.py`, `build.sh` and the objdump pipeline consume).

### PEN-F 3.1 → `penf_3.1/` (gitignored)

| file | size | kind | block addr | sha256 |
|---|---:|---|---|---|
| `00_0100_403a0020.decoded.bin` | 21,364,672 | 0x0100 | 0x403a0000 | `a2eb1d1f1afe47cce148e9aae0a04dfb82547d9de9437d342e012341140913f4` |
| `01_0101_41800020.decoded.bin` | 23,068,608 | 0x0101 | 0x41800000 | `e06330df45867f192e708254c996f93f622793583dd52a938ac7414e8cbc076e` |
| `02_0106_42e00020.decoded.bin` | 21,626,816 | 0x0106 | 0x42e00000 | `be3c04d34297eeeb1ad84d8e186d8549e131080a65889e9ebbade77b6fcc078d` |
| `03_0201_46160020.decoded.bin` | 20,971,456 | 0x0201 | 0x46160000 | `a48ee600f668055249bca1967483b35bb14a20e6f1b79b46425001b4469b021b` |

### Verification

- Every block: `sum32` checksum valid; container round-trip identical.
- **Re-encode proof**: feeding each extracted block 0 back through the repack
  CLI as `--patched` gives `differs in 0 bytes (unchanged=True)`, unchanged
  checksums, and a reconstructed full image whose sha256 equals the original
  download (`c03050db…` / `77398610…`, both matching the README inventory):
  `python -I encode/repack.py --image firmware/OLY_E_118_4100_0000_0000.BIN \
  --patched em5ii_4.1/00_0100_40300020.decoded.bin --block 0`
- **Disassembly sanity**: the first 256 bytes of E-M5 II block 0 at
  `--adjust-vma=0x60021020` decode as mn10300 (psw-mask entry, `add -4,sp` /
  `call` prologues) — ready for the notes/07 objdump→DB pipeline.
- Bug found & fixed on the way: the repack CLI crashed on a byte-identical
  `--patched` (empty change-span list formatted as hex → `NoneType` TypeError);
  now prints an explicit "no changed spans" branch.

## Cleanup (done 2026-12-10)

- `C:\msys64\tmp`: archives (`mingw.7z` 107.9 MB, `msys2-base.tar.xz` 42.5 MB,
  `binutils-2.45.tar.xz` 27.9 MB), all build/pacman logs, the stale
  `binutils-2.45/build/` dir and the smoke-test artifacts (`smoke.*`, `t.c`,
  `t.exe`) removed. Kept: the `binutils-2.45` source tree with `build-msys2/`
  (so a rebuild stays one `make && make install` away).
- Repo-root download scratch removed: probe_net.py, dl_mingw.py, query_catalog.py,
  catalog_*.xml (stale signed URLs), firmware_page.html, the `pip/` cache dir
  and `__pycache__/`.
- Kept and committed under `tools/`: `om_firmware_catalog.py` (catalog query,
  optional `--download` with sha256 digest; `--out <dir>` saves `request.xml` +
  `response.xml`) and `download_fw.py` (`python tools/download_fw.py <model_id>
  [catalog.xml]` — sha256-checked against the README inventory; catalog arg
  defaults to `catalog_<model_id>.xml` in the CWD).
