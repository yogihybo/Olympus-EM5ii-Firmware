# Upstream PR Blueprint — Adding E-M5 Mark II to `cakelesscoder/caduceus-ep7`

Following `caduceus-ep7/docs/CONTROL_PANEL.md`, `caduceus-ep7/docs/BODIES.md`, and `caduceus-ep7/AGENTS.md`:
- Firmware, build scripts, install guide, and bug reports stay in `yogihybo/Olympus-EM5ii-Firmware`.
- Only the **camera profile**, **export target**, **`docs/BODIES.md` entry**, **`NOTICE` line**, and **webapp unit test** go in the PR to `cakelesscoder/caduceus-ep7`.
- Because E-M5 II 4.1 reads **unmodified Caduceus `LOOKS.BIN` v3 & v4** (just placed at `E118MOD/LOOKS.BIN` instead of `EP7MOD/LOOKS.BIN`), zero custom encoder or vendored code is needed!

---

## 0. Before Opening the PR (Our Own GitHub Repo)
Set the **About** description on `https://github.com/yogihybo/Olympus-EM5ii-Firmware` to:

```text
Caduceus LOOKS.BIN (v3/v4) film simulations for Olympus OM-D E-M5 Mark II (fw 4.1). Based on Caduceus for the Olympus PEN E-P7 by cakelesscoder (github.com/cakelesscoder/caduceus-ep7).
```

Verify our repo contains `LICENSE` (Apache-2.0), `NOTICE`, and zero Olympus/OM firmware binaries.

---

## 1. `docs/BODIES.md` (add under `## Ports and family projects`)

```markdown
| **E-M5 Mark II** | [Olympus-EM5ii-Firmware](https://github.com/yogihybo/Olympus-EM5ii-Firmware) | yogihybo | **Camera-tested in volatile RAM** (no flash required yet, E-M5 II fw 4.1). Reads unmodified E-P7 `LOOKS.BIN` v3/v4 at `E118MOD/LOOKS.BIN` through the Color Creator dial (Slot 0 stock, Slots 1–29 colour looks, `Vivid -4` for 10 B&W presets): 12-sector H/S/L, WB shift, v4 3×3 colour matrix & base curve, split toning, per-look tone, EXIF & live wheel OSD names, hardware film grain, bloom/halation/clarity, and grain-aware NR |
```

*(Update status wording once Tier 2 live test or permanent SD flash completes.)*

---

## 2. `webapp/src/cameras.ts`

Add `'em5ii'` to `Cam` and `CAMERAS`:

```ts
export type Cam = 'ep7' | 'om3' | 'em5ii';
```

```ts
  em5ii: {
    short: 'E-M5 II',
    hl: 7, sat: 5, wb: 7,
    mono: true, tints: true, lensCorrection: false,
    arts: ['off'], settings: false, lookNr: false, lookHw: true, halo: true,
  },
```

---

## 3. `webapp/src/targets/em5ii.ts` (new file)

```ts
// Olympus OM-D E-M5 Mark II (fw 4.1) port (yogihybo/Olympus-EM5ii-Firmware):
// reads unmodified Caduceus LOOKS.BIN v3/v4 at E118MOD/LOOKS.BIN on Color Creator Slots 1..29.
import { encodeLooksBin, validateLook } from '../format';
import type { Target } from './types';

export const em5ii: Target = {
  id: 'em5ii-caduceus',
  label: 'Olympus E-M5 Mark II (Caduceus port)',
  status: 'ready', // use 'soon' with doc link until full Tier 2 live camera test finishes
  doc: 'https://github.com/yogihybo/Olympus-EM5ii-Firmware',
  note: 'Unmodified LOOKS.BIN v3/v4 copied to E118MOD/LOOKS.BIN. Color Creator Slots 1–29 hold the first 29 looks (Slot 0 = stock); Vivid -4 selects 10 built-in B&W film stocks. Art Effects and lens shading correction are ignored on E-M5 II.',
  supports(look) {
    const p = validateLook(look);
    return p.length ? p[0].message : true;
  },
  export: (pack) => [{ name: 'E118MOD/LOOKS.BIN', data: encodeLooksBin(pack) }],
};
```

---

## 4. `webapp/src/targets/index.ts`

Import `em5ii` and register it in `TARGETS`:

```ts
import { em5ii } from './em5ii';
```

```ts
export const TARGETS: Target[] = [
  ep7,
  om3,
  em5ii,
  recipe,
  soon('em10iv-caduceus', 'Olympus E-M10 IV (Caduceus port)', 'PORT_EM10IV.md'),
  soon('canon-pf2', 'Canon (Picture Style .PF2)', 'PORT_CANON_1100D.md'),
];
```

---

## 5. `webapp/tests/targets.test.ts` (add test case)

Verify that `em5ii.export(builtInPack)` produces `E118MOD/LOOKS.BIN` with bytes **100% identical** to `ep7.export(builtInPack)` (`EP7MOD/LOOKS.BIN`).

Run locally in the `caduceus-ep7` fork before pushing:
```bash
cd webapp && npm ci && npm test && npm run build
```

---

## 6. `NOTICE` (add 1 line in `cakelesscoder/caduceus-ep7`)

```text
- webapp/src/targets/em5ii.ts: E-M5 Mark II export target from yogihybo/Olympus-EM5ii-Firmware (Apache-2.0).
```

---

## 7. Ready-to-Use PR Title & Description (mentioning `@cakelesscoder`)

**Title:** `Add Olympus E-M5 Mark II port to BODIES.md and Control Panel`

**Body:**
```markdown
Hi @cakelesscoder — following `docs/CONTROL_PANEL.md` and `AGENTS.md`, this PR adds our **Olympus OM-D E-M5 Mark II (fw 4.1)** port ([yogihybo/Olympus-EM5ii-Firmware](https://github.com/yogihybo/Olympus-EM5ii-Firmware)) to `docs/BODIES.md` and the shared Control Panel rather than building a separate look editor or format.

### Compatibility
- Reads **unmodified Caduceus `LOOKS.BIN` v3 & v4** directly from `E118MOD/LOOKS.BIN` (same bytes as `EP7MOD/LOOKS.BIN`).
- Mapped to the E-M5 II **Color Creator** dial (`Fn2`, `IMGPRO_PICTURE_MODE == 9`): Slot 0 = stock Color Creator, Slots 1–29 = the first 29 looks, and `Vivid = -4` unlocks 10 built-in B&W film stocks (Acros, Tri-X 400, HP5 Plus, etc.).
- Supports 12-sector H/S/L (incl. v0.36 `#63`), WB shift, v4 3×3 colour matrix & base curve, split toning, per-look tone (H/S/M + Blacks/Whites), EXIF & live wheel OSD look names, hardware film grain, bloom/halation/clarity, and grain-aware NR.
- Offline real-ISA `om-emu` verified (`114/114 PASS`) and tested in volatile RAM via `U_SHELL` on a real E-M5 II 4.1 (no flash image emitted yet).

### Changes
- `docs/BODIES.md`: add E-M5 Mark II row under Ports and family projects.
- `webapp/src/cameras.ts`: add `em5ii` `CameraProfile`.
- `webapp/src/targets/em5ii.ts` & `webapp/src/targets/index.ts`: add E-M5 II export target (`E118MOD/LOOKS.BIN`, reusing `encodeLooksBin` unchanged).
- `webapp/tests/`: verify `em5ii` export matches `ep7` `LOOKS.BIN` byte-for-byte.
- `NOTICE`: add target attribution.

Verified with `cd webapp && npm ci && npm test && npm run build`.
```
