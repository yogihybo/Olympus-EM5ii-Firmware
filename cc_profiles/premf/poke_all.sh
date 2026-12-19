#!/bin/sh
# Re-apply the Preset MF prototype to a fresh om-emu (RAM only). Usage: poke_all.sh TOKEN BASEURL
T=$1; B=$2; cd "$(dirname "$0")"
node panel_poke.mjs $T $B >/dev/null && node hreg.mjs $T $B 60f0 603f9d00 && \
node --input-type=module -e "
import fs from 'node:fs'; const H={'X-Token':'$T','Content-Type':'application/json'};
const r=await (await fetch('$B/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify({op:'write',addr:'0x603f9d00',hex:fs.readFileSync('premf_ctor.bin').toString('hex')})})).json(); console.log('ctor',r.ok);" && \
node state_poke.mjs $T $B
node --input-type=module -e "
import fs from 'node:fs'; const H={'X-Token':'$T','Content-Type':'application/json'};
const r=await (await fetch('$B/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify({op:'write',addr:'0x603f9e00',hex:fs.readFileSync('premf_screen.bin').toString('hex')})})).json(); console.log('screen',r.ok);"
