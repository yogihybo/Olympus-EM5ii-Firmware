# 43 — Movie / video hidden-feature sweep (E-M5 II fw 4.1)

Date: 2026-12-14. Static analysis only (strings, data tables, disassembly). Nothing run on the camera or in om-emu.
Addresses are E-M5 II main image addresses (base `0x60021020`) unless marked "block 2" (decoded offset in block 2, the
name/enum resource block).

Question that started it: can E-M5 III 4K video be backported? Short answer: no. The E-M5 III is TruePic VIII and its
code cannot run here, and this firmware has no 4K H.264 recording path at all. Below is everything movie-related found.

## 1. Movie bitrate table (real, editable data)

`0x605f40a8`, with a byte-identical copy at `0x605f7020`. Both are ROM data.

- Indexed as `base + size*80 + fps*16 + quality*4` (u32, bits per second).
  - fps rows: 60/50/30/25/24.
  - quality columns: A-I / SF / F / N. The code maps the quality bits 1/2/4/8 to 0..3.
- Readers:
  - Copy 1 is read at `0x60483502` (`add 0x605f40a8,d2`).
  - Copy 2 is read at `0x60487244` and `0x60489844`.
  - A zero entry takes an error/log path (`call 0x60486b35`).

| size slot | rows (fps) | A-I | SF | F | N |
|---|---|---|---|---|---|
| 0 (FHD MOV) | 60/50/30/25/24 | 75 M | 50 M | 28 M | 16 M |
| 1 (HD MOV) | all 5 | 66 M | 24 M | 12 M | 8 M |
| 2 | all 5 | 12 M | 12 M | 8 M | 6 M |
| 3, 4 | 30/25/24 only | 24 M | 24 M | 16 M | 12 M |
| 5 | 30/25/24 only | 12 M | 12 M | 8 M | 6 M |
| 6 | … | 9.7 M | 9.7 M | … | |

Slots 3–5 match AVCHD-class rates.

Just before the table (`0x605f4078…`) is a run of `24, 51, 51, 51` repeating. These are probably H.264 QP limits per
quality (51 is the H.264 maximum QP). Not confirmed.

**Lead: a higher 1080p bitrate is a data-only edit.** For example, change A-I 75 M or SF 50 M in both copies.

Still to check first:
- How the encoder's rate control and VBV buffer sizing use the value.
- Whether "remaining time" and the card-speed checks read the same table.
- Whether the SD write path keeps up.

Method: om-emu cannot judge image quality. It would need a RAM test, then recording on the camera, then reading the
file's bitrate.

## 2. 4K exists only as time-lapse, and it is Motion JPEG

- Time-lapse movie size list at `0x601e1dfc`: `{3,1280,720} {3,1920,1080} {3,3840,2160}`. This is the only
  3840×2160 pair in the main image. There is no 4096×2160 anywhere.
- The time-lapse movie is built in playback from stills (`api_play_Create_TimeLapseMovie`) and written as AVI with
  `vidsmjpg` (`0x606514f4`, `IMAGE_TYPE_MOTION_JPEG`). The still JPEG engine does the encoding, not the H.264 encoder.
  So 4K time-lapse says nothing about H.264 at 4K.
- The H.264 bitrate table has no 4K size slot, and the movie quality names stop at `MODE_QUALITY_MOVIE_1080P` / `720P`
  / `VGA` (block 2 `0x123069c…`).
- Sensor readout modes (strings at `0x601af105…`, table printed by the `[com]:9 set cam sensor mode` debug command):

  | id | mode |
  |---|---|
  | 0x00 | MOVIE_HS 30 fps |
  | 0x01 | MOVIE_HSSC 60 fps |
  | 0x02 | MOVIE_MSSC 120 fps |
  | 0x03 | MOVIE_LSSC 240 fps |
  | 0x04 | MOVIE_HSHR 30 fps |
  | 0x05 | MOVIE_CLIP 30 fps |
  | 0x06 | MOVIE_FULL (no rate given) |
  | 0x07 | STILL 10 fps |
  | 0x08 | MOVIE_PD (async) |
  | 0x09 | MOVIE_MSPD (no rate given) |
  | 0x0A | MOVIE_MSHDR 120 fps |

  None is a 4K-class video readout. HSHR (high resolution, 30 fps) is the best 1080p source.
- Verdict: real-time 4K would need a new sensor mode, an encoder size above 1080p (no evidence the TruePic VII H.264
  block supports it), new pipeline buffers and a new UI. Not feasible.
- Curiosity only: full readout (`MOVIE_FULL` / `STILL` 10 fps) plus the MJPEG writer could in theory make a "4K MJPEG"
  at a few fps. That is not useful video.

## 3. High-speed movie: platform leftovers, with real sensor modes behind them

Evidence:
- Settings enum `MODE_QUALITY_MOVIE_HIGH_SPEED` (block 2 `0x1248e9c`), after SET1–4, MJPEG1/2 and CUSTOM.
- Buffer ids `IMGBUFF_ALOC_MJPEG_120_CHUNK/_YC` (0x4400/0x4500) and `MJPEG_240_CHUNK/_YC` (0x4600/0x4700), from the name
  list at `0x6064506c`.
- Record-path debug fields:
  - `HighSpeedMovie` (`0x605f8247`, printed at `0x6048ac0f`)
  - `FpsHighSpeed` (`0x6064e198`, at `0x6053ef60`)
  - `ucHighSpeedMovie` (`0x60632668`, at `0x60500eb6`)
- Playback: `api_movie_dummy_Get_HighSpeedMovie_FrameRate` and the `#highspeedmovie_fps` header field. The
  `api_movie_dummy_*` prefix is the playback API family; it does not mean a stub.
- Sensor modes MSSC 120 fps / LSSC 240 fps exist, with "AB Field" / "A Field" variants (`0x60668da7…`). The fps-change
  ids `NORMAL_FPS_CHANGE_MSSC_120`, `LSSC_240` and `LSSC_120` are at `0x60337660…`.
  - Live view uses these: `MODE_FRAME_RATE_LIVEVIEW_HIGHSPEED` (stock EVF high frame rate) and
    `LENS_SYNC_240FPS_STATE_*` for AF.

Many of these field lists also carry other bodies' features (`PrecaptureFrameNumber`, `uc3DType`), so they are a
shared platform, not proof the E-M5 II can record high-speed.

What it would take:
- Set movie quality to the HIGH_SPEED value and see whether the record path builds a 120/240 fps MJPEG session. Steps:
  1. Find the quality setting id.
  2. Check its restriction-engine rules (notes/39).
  3. Check that the MJPEG_120/240 buffer ids have sizes in the allocator.
  4. Try it in om-emu.
- Expected result if it works: low-resolution (VGA-class, line-skipped) MJPEG at 120 fps. Feasibility is unknown;
  research.

## 4. Other movie items seen

- `MODE_EXPOSE_PRECAPTURE_MOVIE` / `MODE_CAMERA_PRECAPTURE_MOVIE` enum names: shared platform, already listed in
  notes/25.
- `CAM_SENSOR_MODE_MOVIE_MSHDR(120fps)`: an HDR movie readout mode (alternate-exposure fields?). There is no HDR movie UI
  or setting name; it would be research.
- The pipeline debug print lists bit depths 8/9/10/12/14/16 (`0x6030c347…`). That is the internal image pipe format, not
  a 10-bit movie output.
- HDMI output tops out at 1080p60 (`HDMI_1080P_60HZ` lists). Clean HDMI was not checked.
- Movie limit 29 min / 2 h → longer: already planned in notes/25 (B2, 4 bytes).

## Ranking

1. **Bitrate bump (section 1):** data edit in two table copies. Needs on-camera checks for buffer and card behaviour.
   Most practical.
2. **Movie time limit (notes/25 B2):** 4 bytes, already understood.
3. **High-speed MJPEG (section 3):** research. The parts exist across sensor, buffers, settings and playback; whether
   they are wired is unknown.
4. **4K:** not feasible (section 2).
