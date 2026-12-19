# Preset MF (P-MF) prototype

RAM-only prototype for the E-M5 Mark II 4.1 on top of L6n; design, addresses and test results are in
[notes/45](../../notes/45-preset-mf-backport.md). It sits in the gap at `0x603f9000`, which the camera does **not** load
at boot, so it can't be flashed as it is (the plan for that is in notes/31).

- `premf_*.s`, `pmf_*.rle`: the code and our own drawn icons. `build_all.sh` assembles them.
- `setup.sh TOKEN BASE`: pokes the build into a fresh om-emu (E118, L6n main).
- `mkslices.mjs TOKEN BASE OUTDIR`: turns that om-emu into U_SHELL memload slices, checked against the L6n image.
- `loadslices.mjs`: loads the slices into a fresh om-emu (dry run). `emutest.mjs`, `keys.mjs`, `afstate.mjs`,
  `locktest.mjs` (does a half-press run AF?): test helpers.
- `tocard.sh BUILDDIR CARD`: copies the slices to the dev card; never overwrites, verifies.
- `ushell_patient.py cc_profiles/ushell.py CMD...`: the camera load, one connection, with retries.

The tables and icons of the stock firmware are copied from the running image; none are stored here.
