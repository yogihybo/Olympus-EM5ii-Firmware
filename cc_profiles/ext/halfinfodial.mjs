// halfinfodial.mjs T B screens|rules [shots dir] : a command dial turned while the shutter is half-pressed, with Hide Info on Half-Press (notes/62), on Image Only, and with All Screens on every screen:
// the camera's own exposure line for about a second, in om-emu, whose S1 must post START_SHOOTING_PICTURE (S1_PICTURE in its camapp.mjs).
import fs from 'node:fs';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
const [T,B,PART,D]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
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
const inp=q=>post('/api/input?sync=1',q),dial=(id,n=1)=>inp({type:'dial',id,detents:n});
let name='Image Only';const SHOWN='111';
if(D)fs.mkdirSync(D,{recursive:true});
await s1('down');await s1('up');await sleep(7000);          // the blocks are loaded by then
await set(2317,1);
const hold=async info=>{await set(28,info);await sleep(900);await s1('down');await sleep(700);};
const free=async()=>{await s1('up');await sleep(400);};
for(const [val,info,scr] of PART!=='screens'?[]:[[1,0,'image'],[2,0,'image'],[2,1,'basic'],[2,17,'histogram'],[2,18,'level']]){
  name=val===1?'Image Only':'All Screens';await set(2317,val);const n=`${name}, ${scr}`;
  await hold(info);const h=await snap(scr+'-held');chk(`${n}: nothing while held`,h.v==='000',h.v);
  await dial('sub');await sleep(400);const a=await snap(scr+'-click');chk(`${n}: the line after a click of the sub dial`,a.v===SHOWN,a.v);
  await sleep(1300);const g=await snap(scr+'-gone');chk(`${n}: gone 1.7 s after it`,g.v==='000'&&!diff(noBar(g),noBar(h)),`${g.v} ${diff(noBar(g),noBar(h))}`);
  await dial('main',-1);await sleep(400);const m=await widgets();chk(`${n}: the line after a click of the main dial`,m===SHOWN,m);
  await free();
  if(val===1){   // as Off shows it, but for our bar
    await hold(0);await dial('sub');await sleep(400);const x=await snap(scr+'-line');await free();await set(2317,0);await hold(0);const y=await snap(scr+'-normal');await free();await set(2317,1);
    chk(`${n}: the line is Off's`,x.v===SHOWN&&!diff(x,noBar(y)),diff(x,y));}
}
name='Image Only';
// the other screens are as with Off, held and after a click
if(PART==='screens')for(const [info,scr] of [[1,'basic'],[17,'histogram'],[18,'level']]){const f=[];
  await set(2317,0);await hold(info);await free();   // once before: stock draws the histogram's ground otherwise the first time, before any half-press
  for(const v of [0,1]){await set(2317,v);await hold(info);f.push(await snap(`${scr}-held-${v}`));await dial('sub');await sleep(400);f.push(await snap(`${scr}-click-${v}`));await dial('sub',-1);await free();}
  chk(`${name}, ${scr}: held as Off`,!diff(f[2],f[0]),diff(f[2],f[0]));chk(`${name}, ${scr}: after a click as Off`,!diff(f[3],f[1]),diff(f[3],f[1]));}
await set(2317,1);
if(PART==='rules'){
// each click starts the second again; the release ends it; a turn before the half-press is none
await hold(0);
for(let k=0;k<4;k++){await dial(k&1?'sub':'main',k&2?1:-1);await sleep(600);}
let v=await widgets();chk(`${name}: still there 0.6 s after the last of four clicks`,v===SHOWN,v);
await dial('sub');await sleep(200);await free();v=await widgets();chk(`${name}: gone 0.4 s after the release`,v==='000',v);
await dial('sub');await s1('down');await sleep(500);v=await widgets();chk(`${name}: half-pressed again at once, after a click between: nothing`,v==='000',v);
await free();
// the press itself clears a click made long before, whether or not live view has redrawn since (ext_hls, called with a press)
const S=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url))).block,base=await u32(0xa1c18af4),left=()=>u32(base+S.half_left);
await sleep(6000);await dial('sub');await sleep(500);const w=await left();await dbg({op:'call',fn:hx(base+S.ext_hls),space:'runtime',frame:[0,0],regs:{d0:0x02000100}});const q=await left();chk(`${name}: a press clears an idle click`,w>0&&q===0,`${w} ${q}`);
// how long, and not for a change of light
await hold(0);
await dial('sub');let end=0;for(const t0=Date.now();Date.now()-t0<1800;await sleep(20))if(await widgets()!=='000')end=Date.now()-t0;
chk(`${name}: the line stays about a second`,end>800&&end<1400,`${end} ms`);
let lit=0;for(const ev of [8,14,12]){await inp({type:'scene',change:{ev}});for(let k=0;k<6;k++){lit+=await widgets()!=='000';await sleep(80);}}chk(`${name}: a change of light shows nothing`,!lit,lit);
await free();
}
await set(2317,0);await set(28,1);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
