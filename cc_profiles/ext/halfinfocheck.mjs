// halfinfocheck.mjs T B [shots dir] [stock] : Custom Features > Hide Info on Half-Press (notes/62) in om-emu, whose S1 must post START_SHOOTING_PICTURE
// (S1_PICTURE in its camapp.mjs). Image Only keeps that screen clear; the others, our bar too, are Off's. All Screens makes every one a clean Image Only. Each value on each INFO screen: the frame before, with S1 held, 1 s after and, on Image Only, 7 s after.
// With stock: the current settings alone and no checks, to compare a build without the feature by its printed lines.
import fs from 'node:fs';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
const [T,B,D,STOCK]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const u32=async a=>Buffer.from((await dbg({op:'read',addr:hx(a),size:4})).hex,'hex').readUInt32LE(0);
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const s1=action=>post('/api/input?sync=1',{type:'key',id:'s1',action});
const widgets=async()=>{const p=await u32(0x619bf8dc+412),o=[];for(const d0 of [43,45,46]){const w=(await dbg({op:'call',fn:N(0x60bb9838),frame:[0xf0,24],regs:{a0:p,d0}})).regs.a0>>>0;o.push(w?await u32(w+16)&1:0);}return o.join('');};
// the distance bar's strip, and a frame without it: our own bar has its own switch (row 1), and On hides it too while held
const BAR=[156,372,574,410],bar=f=>{let n=0;for(let y=BAR[1];y<BAR[3];y++)for(let x=BAR[0];x<BAR[2];x++)n+=f.p[(y*f.w+x)*f.c+2]>150;return n>200;};
const noBar=f=>{const p=Buffer.from(f.p);for(let y=BAR[1];y<BAR[3];y++)p.fill(f.p.subarray(0,f.c),(y*f.w+BAR[0])*f.c,(y*f.w+BAR[2])*f.c);return {...f,p};};
let bad=0;const chk=(n,ok,x='')=>{bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${x}`);};
// a frame's raw rows: png's filters undone, so that two are compared by pixel
function raw(png){let o=8,w,h,c,d=[];while(o<png.length){const n=png.readUInt32BE(o),t=png.toString('latin1',o+4,o+8),b=png.subarray(o+8,o+8+n);if(t==='IHDR'){w=b.readUInt32BE(0);h=b.readUInt32BE(4);c={2:3,6:4,0:1}[b[9]];}if(t==='IDAT')d.push(b);o+=12+n;}
  const z=zlib.inflateSync(Buffer.concat(d)),s=w*c,p=Buffer.alloc(s*h);
  for(let y=0;y<h;y++){const f=z[y*(s+1)];for(let i=0;i<s;i++){const a=i<c?0:p[y*s+i-c],u=y?p[(y-1)*s+i]:0,k=i<c||!y?0:p[(y-1)*s+i-c],q=a+u-k,pa=Math.abs(q-a),pb=Math.abs(q-u),pc=Math.abs(q-k);
    p[y*s+i]=z[y*(s+1)+1+i]+[0,a,u,(a+u)>>1,pa<=pb&&pa<=pc?a:pb<=pc?u:k][f];}}
  return {w,h,c,p};}
const diff=(a,b)=>{let n=0,x0=1e9,y0=1e9,x1=-1,y1=-1;for(let i=0;i<a.w*a.h;i++){let e=0;for(let k=0;k<a.c;k++)e|=a.p[i*a.c+k]^b.p[i*b.c+k];if(e){n++;const x=i%a.w,y=i/a.w|0;x0=Math.min(x0,x);x1=Math.max(x1,x);y0=Math.min(y0,y);y1=Math.max(y1,y);}}return n?`${n} px in ${x0},${y0}-${x1},${y1}`:'';};
const snap=async n=>{const png=Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer());if(D)fs.writeFileSync(`${D}/${n}.png`,png);return {...raw(png),v:await widgets()};};
const md=f=>crypto.createHash('md5').update(f.p).digest('hex').slice(0,8);
await s1('down');await s1('up');await sleep(7000);          // the blocks are loaded by then
const SCREENS=[[0,'image'],[1,'basic'],[17,'histogram'],[18,'level']];
let clean;const normal={},heldOff={};   // Off's frame 1 s after: stock redraws the histogram's background over our bar, so "before" is no measure there
for(const [v,name] of STOCK?[[0,'Off']]:[[0,'Off'],[1,'Image Only'],[2,'All Screens']]){
  if(!STOCK)await set(2317,v);
  for(const [info,scr] of SCREENS){
    await set(28,info);await sleep(900);
    const id=`${v}-${scr}`,a=await snap(id+'-before');if(!clean)clean=a;
    await s1('down');await sleep(700);const h=await snap(id+'-held');
    await s1('up');await sleep(1000);const r=await snap(id+'-after');
    let l=r;if(info===0){await sleep(6000);l=await snap(id+'-late');}
    if(v===0)console.log(`line ${scr}: ${[a,h,r,l].map(f=>f.v+' '+md(f)).join(' | ')}`);
    if(v===0){normal[scr]=r;heldOff[scr]=h;}
    if(STOCK)continue;
    const n=`${name}, ${scr}`;
    if(v===0){if(info===0){chk(`${n}: the readout while held, and 1 s after`,h.v==='111'&&r.v.startsWith('11'),`${h.v} ${r.v}`);chk(`${n}: gone 7 s after`,!diff(l,a),diff(l,a));}continue;}
    if(info)chk(`${n}: the screen has information before`,!!diff(a,clean));
    const stock=info&&v===1,want=stock?heldOff[scr]:noBar(clean);
    chk(`${n}: held as ${stock?'with Off':'an untouched Image Only'}`,!diff(stock?h:noBar(h),want)&&(stock||!bar(h))&&h.v===(stock?want.v:'000'),`${h.v} ${diff(h,want)}`);
    const back=info?normal[scr]:a;chk(`${n}: 1 s after as ${info?'with Off':'before'}`,!diff(r,back),diff(r,back));
    if(info===0)chk(`${n}: 7 s after as before`,!diff(l,a),diff(l,a));
  }
}
if(!STOCK){
  // the bar on the standard screen: while held, in every AF mode, MF and Preset MF (2001) too, there with Image Only and gone with All Screens
  await set(28,1);   // P-MF last: in live view a write of 0 doesn't clear it (premf_set)
  for(const [n,raw,pmf] of [['S-AF',0,0],['MF',1,0],['C-AF',2,0],['P-MF',0,1]])for(const v of [1,2]){const V=['','Image Only','All Screens'][v];await set(2317,v);
    await set(290,raw);await set(2001,pmf);const mode=[await get(536),await get(290),await get(2001)].join();await sleep(900);const a=await snap(`bar-${v}-${n}-before`);await s1('down');await sleep(700);const h=await snap(`bar-${v}-${n}-held`);await s1('up');await sleep(1000);const r=await snap(`bar-${v}-${n}-after`);
    chk(`${V}, ${n}: the bar before, ${v===1?'':'not '}while held, after`,bar(a)&&bar(h)===(v===1)&&bar(r)&&mode===`0,${raw},${pmf}`,`${bar(a)} ${bar(h)} ${bar(r)}, lever, AF mode, P-MF ${mode}`);}
  await set(290,0);await set(2001,0);await set(2317,0);await set(28,1);}
console.log(STOCK?'done':bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
