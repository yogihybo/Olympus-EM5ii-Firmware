// campacks.mjs LOOKS.BIN OUTDIR : extra look packs for a camera test (notes/56), made from LOOKS.BIN so that each position is easy to tell from the others.
// -1 = every colour 2 steps weaker, -2 = 4 weaker, +1 = 3 stronger, +2 = the 29 colour looks in reverse order; names begin with M1, M2, P1, P2.
// -3 = the -1 pack with one wrong bit (must show "Empty -3"); no file for +3 ("Empty +3").
import fs from 'node:fs';import path from 'node:path';import zlib from 'node:zlib';
const [F,OUT]=process.argv.slice(2),f=fs.readFileSync(F),n=f.readUInt16LE(24);
if(f.readUInt16LE(4)!==4||f.length!==64+80*n||n<29)throw Error('a version 4 LOOKS.BIN with at least 29 looks, please');
const nib=(r,i)=>(r[38+(i>>1)]>>(i&1?4:0)&15)<<28>>28,lim=v=>Math.max(-5,Math.min(5,v));
const make=(tag,order,step)=>{const R=[],E=[];for(const i of order){const r=Buffer.from(f.subarray(64+64*i,128+64*i));if(r[45]!==1&&step){if(r[32]!==1||r[44]!==1)throw Error('old kind of record');
      for(let k=0;k<6;k++)r[38+k]=lim(nib(r,2*k)+step)&15|(lim(nib(r,2*k+1)+step)&15)<<4;}
    const nm=r.toString('latin1',48,60).replace(/\0.*$/,'');r.fill(0,48,60);r.write(`${tag} ${nm}`.slice(0,12).trimEnd(),48,'latin1');R.push(r);E.push(f.subarray(64+64*n+16*i,80+64*n+16*i));}
  const h=Buffer.from(f.subarray(0,64)),e=Buffer.concat(E);h.writeUInt32LE(64*R.length,12);h.writeUInt16LE(R.length,24);h.writeUInt32LE(zlib.crc32(e),32);
  const b=Buffer.concat([h,...R]);b.writeUInt32LE(zlib.crc32(b.subarray(20),zlib.crc32(b.subarray(0,16))),16);return Buffer.concat([b,e]);};
const all=[...Array(n).keys()],M1=make('M1',all,-2),M3=Buffer.from(M1);M3[64+64*3+13]^=1;
const packs={M1,M2:make('M2',all,-4),M3,P1:make('P1',all,3),P2:make('P2',all.slice(0,29).reverse(),0)};
fs.mkdirSync(OUT,{recursive:true});for(const [k,b] of Object.entries(packs)){fs.writeFileSync(path.join(OUT,`LOOKS_${k}.BIN`),b);console.log(k,b.length,'B');}
