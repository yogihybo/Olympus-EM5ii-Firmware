#!/bin/sh
# setup.sh T B : fresh om-emu (L6n main) -> the whole Preset MF prototype, the bar run once (half-press), marker hook on
T=$1; B=$2; cd "$(dirname "$0")"
for i in $(seq 1 100); do curl -s -m 30 -H "X-Token: $T" "$B/api/status?after=-1" | grep -q '"gui":"0x0108"' && break; sleep 3; done
./poke_all.sh $T $B | tail -2 && PREMF_GOTO=$(/c/msys64/opt/mn10300/bin/mn10300-elf-nm.exe premf_af.elf | awk "/premf_info/{print \$1}") node afbar_route.mjs $T $B 0407 | tail -1 && node keys.mjs $T $B s1 | tail -1 && \
node marker_poke.mjs $T $B $(/c/msys64/opt/mn10300/bin/mn10300-elf-nm.exe premf_screen.elf | awk '/premf_colour/{print $1}')
/c/msys64/opt/mn10300/bin/mn10300-elf-nm.exe premf_af.elf | node premf_af_poke.mjs $T $B | tail -1
node hook_poke.mjs $T $B $(/c/msys64/opt/mn10300/bin/mn10300-elf-nm.exe premf_af.elf | awk '/ premf_ev$/{print $1}')
