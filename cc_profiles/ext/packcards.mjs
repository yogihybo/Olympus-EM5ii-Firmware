// packcards.mjs LOOKS.BIN CARD.omsd OUTDIR : the test packs of packscheck.mjs, made from LOOKS.BIN, in OUTDIR and on the emulator card
// (notes/56). M1 = LOOKS.BIN with its looks in reverse order and other names, M2 = version 3 with five looks, M3 = M1 with one wrong bit
// (must be refused), P1 = LOOKS.BIN with other names, P2 = no file, P3 = the largest size + 1 (must be refused).
import fs from 'node:fs';import {execFileSync} from 'node:child_process';import {fileURLToPath} from 'node:url';import path from 'node:path';import zlib from 'node:zlib';
const [F,CARD,OUT]=process.argv.slice(2),file=fs.readFileSync(F),n=file.readUInt16LE(24);
if(file.readUInt16LE(4)!==4||file.length!==64+80*n)throw Error('a version 4 LOOKS.BIN, please');
const rec=i=>Buffer.from(file.subarray(64+64*i,128+64*i)),ext=i=>Buffer.from(file.subarray(64+64*n+16*i,80+64*n+16*i));
const make=(order,name,v)=>{const m=order.length,h=Buffer.from(file.subarray(0,64)),R=order.map((i,k)=>{const r=rec(i);r.write(name(k).padEnd(12),48,'ascii');return r;}),E=order.map(ext);
  h.writeUInt16LE(v,4);h.writeUInt32LE(64*m,12);h.writeUInt16LE(m,24);h.writeUInt32LE(v===4?zlib.crc32(Buffer.concat(E)):0,32);h.writeUInt16LE(v===4?16:0,36);
  const b=Buffer.concat([h,...R]);b.writeUInt32LE(zlib.crc32(b.subarray(20),zlib.crc32(b.subarray(0,16))),16);return v===4?Buffer.concat([b,...E]):b;};
const all=[...Array(n).keys()],same=make(all,k=>file.toString('latin1',112+64*k,124+64*k),4);if(!same.equals(file))throw Error('a pack made the same way is not LOOKS.BIN');
const M1=make([...all].reverse(),k=>`M1 look ${k+1}`,4),bad=Buffer.from(M1);bad[64+64*3+13]^=1;
const packs={M1,M2:make([4,3,2,1,0],k=>`M2 look ${k+1}`,3),M3:bad,P1:make(all,k=>`P1 look ${k+1}`,4),P3:Buffer.concat([file,Buffer.alloc(1)])};
fs.mkdirSync(OUT,{recursive:true});const tool=fileURLToPath(new URL('../../../../om-emu/emu/bin/card.mjs',import.meta.url));
for(const [k,b] of Object.entries(packs)){const p=path.join(OUT,`LOOKS_${k}.BIN`);fs.writeFileSync(p,b);execFileSync(process.execPath,[tool,'put',CARD,p,`E118MOD/LOOKS_${k}.BIN`]);console.log(k,b.length,'B');}
