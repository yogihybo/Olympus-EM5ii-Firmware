# Preset MF (P-MF)

Preset MF for the E-M5 Mark II 4.1; design, addresses and test results are in
[notes/45](../../notes/45-preset-mf-backport.md). **Flashed in L6o** (2026-12-19) as part of the feature block, which `../ext/make_ext.py` builds
from these sources (`EXT_BLOCK` set; notes/31).

The scripts below build the older RAM-only prototype on top of L6n instead. It sits in the gap at `0x603f9000`, which the camera does **not** load
at boot, so that version can't be flashed.

- `premf_*.s`, `pmf_*.rle`: the code and our own drawn icons. `build_all.sh` assembles them.
- `setup.sh TOKEN BASE`: pokes the build into a fresh om-emu (E118, L6n main).
- `mkslices.mjs TOKEN BASE OUTDIR`: turns that om-emu into U_SHELL memload slices, checked against the L6n image.
- `loadslices.mjs`: loads the slices into a fresh om-emu (dry run). `emutest.mjs`, `keys.mjs`, `afstate.mjs`,
  `locktest.mjs` (does a half-press run AF?): test helpers.
- `tocard.sh BUILDDIR CARD`: copies the slices to the dev card; never overwrites, verifies.
- `ushell_patient.py cc_profiles/ushell.py CMD...`: the camera load, one connection, with retries.

The tables and icons of the stock firmware are copied from the running image; none are stored here.
