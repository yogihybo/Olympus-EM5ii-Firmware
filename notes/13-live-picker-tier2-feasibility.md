# notes/13 — Tier-2 live per-hue COLOR picker on E-M5 II: feasibility + staged plan

**Goal (user).** The thing that makes the project worth pursuing: a real in-camera
**per-hue COLOR editor** on the E-M5 II — PEN-F's *Color Profile Control*, not a
single global hue/saturation knob. Per-sector saturation (and ideally H/S/L),
edited on screen with the wheel + numeric widget, persisted.

This note scopes that honestly against the firmware we have. It does **not** start
building, touch hardware, or commit to flashing.

## 1. There is a reference implementation — but it is PEN-F, and it *extends* an
## editor the E-M5 II does not have

`oly_fw_analysis` contains a complete, byte-reproducible **PEN-F HSL patch**
(`patches/hsl/pen-f/`, release `alpha-20261017`): per-hue **H/S/L**, −7…+7,
persistence, custom-bank recall, wheel + "Value" numeric display, RAW development,
ORF metadata, settings backup, Wi-Fi. Total payload: **5,145 main + 725 OSD bytes**
(+ checksums). It is small and surgical because it **extends PEN-F's existing
12-sector COLOR editor** — it redirects that editor's getter/setter/default and its
two display consumers, it does not create an editor.

Per `docs/color/MODES.md`, PEN-F has **two** front-dial color editors:

| Editor | Control | On E-M5 II? |
| --- | --- | --- |
| **COLOR** | 12 sector saturations, 3 profiles (the thing we want) | **No** |
| **CRT / Color Creator** | 30 hue positions, 1 global hue+sat; "shares some editor infrastructure" | **Yes** (native, Fn2 + dials) |

So the PEN-F patch's hooks (editor FSM `60bcba4d`, controller `60cd03cc`, actuator
`60c73065`, viewers, group-18 descriptors `13b2–13b4`, properties 931–966…) hang off
UI that **exists on PEN-F and not on the E-M5 II**. Applying that patch here is a
category error — and the binary is PEN-F firmware anyway (wrong body/addresses).
It is a **mechanism reference**, not code to lift (and it is **GPL-3.0**; this
project is Apache-oriented — study it, don't copy it into our files).

## 2. What Tier-2-on-E-M5-II therefore actually is

**Build a 12-sector COLOR editor on a body that only has the 30-hue Color Creator.**
The one lever that makes this conceivable: MODES.md says COLOR and Color Creator
**share editor infrastructure** on PEN-F. If the E-M5 II OSD carries that same
*reusable property-based editor framework* (it very likely does, because its Color
Creator uses it), we instantiate a new COLOR editor on the framework Color Creator
already exercises — rather than porting PEN-F's foreign screen or writing an OSD
from scratch. That assumption is the project's load-bearing unknown (Stage 0).

Decomposition, hardest-first:

| Piece | State | Notes |
| --- | --- | --- |
| **(A) OSD editor framework on E-M5 II** | **UNKNOWN — the gate** | Does the E-M5 II OSD component contain the property-based editor framework + a `Draw_C3d_Async`-class polygon primitive? Color Creator strongly implies yes; unproven and unmapped. |
| **(B) Wheel + numeric widget** | hard | 12-sector polygon via the draw primitive; "Value" lettering is bitmap artwork (52×26 palette indices in PEN-F). Needs E-M5 II OSD draw entry points. |
| **(C) Invocation / input** | medium | Bind a new editor entry to an E-M5 II control; Color Creator already owns Fn2 + dial handlers to study/reuse. |
| **(D) Capture-path application** | **largely DONE** | Our plugin builder already takes `a1` = 12 sat values and installs safely (notes/12, 14/14). HSL adds H/L axes; native HSL tables already hold hue/lightness coefficients (`docs/color/pen-f/HSL_TABLES.md`, MODES.md). |
| **(E) Persistence** | **hardest design constraint** | PEN-F persists to settings + custom banks + ORF. Our safety model **does not flash main/settings**. Options: (i) write the settings partition = brick-adjacent, the thing we've avoided; (ii) resident-only in B = resets every power cycle; (iii) ride an existing E-M5 II setting — but Color Creator's store holds 1 hue+sat, not 12×3. |
| **(F) Delivery of OSD-side code** | **new** | Everything safe we built delivers code into **main-block** RAM (buffer B). An editor lives in the **OSD component** (separate partition, `osd=0x41760000`, notes/11). The PEN-F patch is a **static main+OSD flash**. Here that means either (i) static-flash main+OSD like PEN-F = **abandon the fail-safe SD-loader** and take full brick exposure, or (ii) extend the loader to inject OSD-resident code = new RE + its own safety proof. Resident-code placement precedent exists (`docs/safety/CODE_SPACE.md`, the E-M10 descriptor-extension loader we already model), but on the OSD side it is unaudited. |

## 3. Honest cost / risk

- **Capture side (D)** is in hand and safe — we proved it.
- **Everything else is the OSD/GUI subsystem, which we have never touched.** The
  analysis tree is ~entirely PEN-F; there is **no E-M5 II OSD/editor/Color-Creator
  map** yet. (A)+(B)+(C) is multi-month reverse-engineering with real lockup risk
  (a UI crash is usually battery-pull-recoverable, not a brick).
- **(E) persistence and (F) OSD delivery are where brick risk re-enters.** A live
  editor that survives power-cycles essentially wants settings-partition writes or a
  static main+OSD flash — both outside the fail-safe envelope the loader gave us.
  This is the real price of Tier 2 vs Tier 1.

## 4. Staged plan — each stage is a go/no-go gate, nothing flashed

- **Stage 0 — OSD recon (cheap, decisive; do first).** In the E-M5 II main+OSD:
  locate **Color Creator** (strings/resources + the editor-framework signatures the
  PEN-F docs hand us), confirm the **property-based editor framework** is present and
  reachable, and find a **`Draw_C3d_Async`-class** polygon primitive + the numeric
  widget path. Output: "framework present & instantiable" → Tier 2 is buildable;
  "absent/entangled" → stop, Tier 2 impractical on this body, fall back to Tier 1
  (global live knob via Color Creator). **No hardware.**
- **Stage 1 — capture-path HSL (independent, deliverable).** Extend the builder from
  S-only to H/S/L using the native HSL tables; verify in `om-emu`. Reuses our proven
  install path; delivers richer color even before any editor exists.
- **Stage 2 — the editor.** Instantiate the 12-sector COLOR editor on the E-M5 II
  framework; wire wheel + numeric display + dial input.
- **Stage 3 — persistence + delivery safety.** Decide (E) and (F): static main+OSD
  flash (abandons loader safety) vs an OSD-side loader; solve power-cycle persistence.
  This stage is where the brick-risk/authorization conversation actually happens.

## 5. Recommendation

Run **Stage 0** next. It is static analysis only, it is the one result that tells us
whether Tier 2 is even buildable on the E-M5 II (the editor-framework question), and
it costs nothing on hardware. Treat Stage 1 (HSL capture path) as worth doing
regardless, since it's safe and additive. Hold Stages 2–3 until Stage 0 says the
framework is there and the persistence/delivery model is chosen with the owner.
