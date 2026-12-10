# Empty-space variant build report

Image: `firmware\OLY_E_118_4100_0000_0000.BIN`  Payload: `00_0100_40300020.decoded.bin`

Patches: P1 `0x210E9: 00601361 -> 00801461` (end8 0x61136000 -> 0x61148000); P2 `0x5D30: desc e3.w2 606c6000 -> 606c7000` (+0x1000).

Markers: 32 B, tag `GPM`+('0'+i)+`0000`, ramp `(0xC0+i+j)&0xFF`, j=0..23.

> **V3 is a CONDITIONAL probe (C2c).** It shifts section 4's RAM copy destination by +0x1000, overwriting the first 4 KiB of section 5's window. Do NOT flash without explicit risk approval; only relevant if C2b (V2) is negative-but-H2-plausible.

## V0  (P1=False, markers=True, P2=False)  PASS

changed regions: 8, total 256 B; outputs: V0-main.BIN 21,364,736 B, V0-full.BIN 89,522,176 B

```
  M0  [0x0066e780,0x0066e7a0)  spans=1  changed=32 B  OK
  M1  [0x003d87e0,0x003d8800)  spans=1  changed=32 B  OK
  M2  [0x00a3f7e0,0x00a3f800)  spans=1  changed=32 B  OK
  M3  [0x010027e0,0x01002800)  spans=1  changed=32 B  OK
  M4  [0x01102fe0,0x01103000)  spans=1  changed=32 B  OK
  M5  [0x01110fe0,0x01111000)  spans=1  changed=32 B  OK
  M6  [0x01114fe0,0x01115000)  spans=1  changed=32 B  OK
  M7  [0x0111afe0,0x0111b000)  spans=1  changed=32 B  OK
```

## V1  (P1=True, markers=False, P2=False)  PASS

changed regions: 1, total 2 B; outputs: V1-main.BIN 21,364,736 B, V1-full.BIN 89,522,176 B

```
  P1  [0x000210e9,0x000210ed)  spans=1  changed=2 B  OK
```

## V2  (P1=True, markers=True, P2=False)  PASS

changed regions: 9, total 258 B; outputs: V2-main.BIN 21,364,736 B, V2-full.BIN 89,522,176 B

```
  M0  [0x0066e780,0x0066e7a0)  spans=1  changed=32 B  OK
  M1  [0x003d87e0,0x003d8800)  spans=1  changed=32 B  OK
  M2  [0x00a3f7e0,0x00a3f800)  spans=1  changed=32 B  OK
  M3  [0x010027e0,0x01002800)  spans=1  changed=32 B  OK
  M4  [0x01102fe0,0x01103000)  spans=1  changed=32 B  OK
  M5  [0x01110fe0,0x01111000)  spans=1  changed=32 B  OK
  M6  [0x01114fe0,0x01115000)  spans=1  changed=32 B  OK
  M7  [0x0111afe0,0x0111b000)  spans=1  changed=32 B  OK
  P1  [0x000210e9,0x000210ed)  spans=1  changed=2 B  OK
```

## V3  (P1=True, markers=True, P2=True)  PASS

changed regions: 10, total 259 B; outputs: V3-main.BIN 21,364,736 B, V3-full.BIN 89,522,176 B

```
  M0  [0x0066e780,0x0066e7a0)  spans=1  changed=32 B  OK
  M1  [0x003d87e0,0x003d8800)  spans=1  changed=32 B  OK
  M2  [0x00a3f7e0,0x00a3f800)  spans=1  changed=32 B  OK
  M3  [0x010027e0,0x01002800)  spans=1  changed=32 B  OK
  M4  [0x01102fe0,0x01103000)  spans=1  changed=32 B  OK
  M5  [0x01110fe0,0x01111000)  spans=1  changed=32 B  OK
  M6  [0x01114fe0,0x01115000)  spans=1  changed=32 B  OK
  M7  [0x0111afe0,0x0111b000)  spans=1  changed=32 B  OK
  P1  [0x000210e9,0x000210ed)  spans=1  changed=2 B  OK
  P2  [0x00005d30,0x00005d34)  spans=1  changed=1 B  OK
```

## Verdict: ALL VARIANTS SPAN-CLEAN
