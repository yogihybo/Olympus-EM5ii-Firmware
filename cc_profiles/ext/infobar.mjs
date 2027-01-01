// infobar.mjs T B [shots dir] : the distance bar follows INFO (hud_dof.s, notes/29): in live view it shows on the standard screen alone. On each
// screen the frame with Custom Features > Distance Bar On is the one with it Off, pixel by pixel, but for the standard screen's bar. Also in MF and
// P-MF, with the INFO key round twice, and the Preset MF screen keeps its scale from Image Only.
import fs from 'node:fs';
import zlib from 'node:zlib';
const [T,B,D]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const blue=f=>{let n=0;for(let i=0;i<f.p.length;i+=f.c)n+=f.p[i]<70&&f.p[i+1]>70&&f.p[i+1]<160&&f.p[i+2]>200;return n;};
// the bar, by its blue depth of field: the level gauge has white marks in the same place
const bar=f=>blue(f)>100;
let bad=0;const chk=(n,ok,x='')=>{bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${x}`);};
function raw(png){let o=8,w,h,c,d=[];while(o<png.length){const n=png.readUInt32BE(o),t=png.toString('latin1',o+4,o+8),b=png.subarray(o+8,o+8+n);if(t==='IHDR'){w=b.readUInt32BE(0);h=b.readUInt32BE(4);c={2:3,6:4,0:1}[b[9]];}if(t==='IDAT')d.push(b);o+=12+n;}
  const z=zlib.inflateSync(Buffer.concat(d)),s=w*c,p=Buffer.alloc(s*h);
  for(let y=0;y<h;y++){const f=z[y*(s+1)];for(let i=0;i<s;i++){const a=i<c?0:p[y*s+i-c],u=y?p[(y-1)*s+i]:0,k=i<c||!y?0:p[(y-1)*s+i-c],q=a+u-k,pa=Math.abs(q-a),pb=Math.abs(q-u),pc=Math.abs(q-k);
    p[y*s+i]=z[y*(s+1)+1+i]+[0,a,u,(a+u)>>1,pa<=pb&&pa<=pc?a:pb<=pc?u:k][f];}}
  return {w,h,c,p};}
const diff=(a,b)=>{let n=0,x0=1e9,y0=1e9,x1=-1,y1=-1;for(let i=0;i<a.w*a.h;i++){let e=0;for(let k=0;k<a.c;k++)e|=a.p[i*a.c+k]^b.p[i*b.c+k];if(e){n++;const x=i%a.w,y=i/a.w|0;x0=Math.min(x0,x);x1=Math.max(x1,x);y0=Math.min(y0,y);y1=Math.max(y1,y);}}return n?`${n} px in ${x0},${y0}-${x1},${y1}`:'';};
const press=(id,action)=>post('/api/input?sync=1',{type:'key',id,action}),key=async(id,ms=900)=>{await press(id,'down');await press(id,'up');await sleep(ms);};
const gui=async()=>(await(await fetch(B+'/api/status?after=-1',{headers:H})).json()).gui;
const snap=async n=>{const png=Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer());if(D)fs.writeFileSync(`${D}/${n}.png`,png);return raw(png);};
if(D)fs.mkdirSync(D,{recursive:true});
await key('s1',7000);
const NAMES={0:'image only',1:'standard',17:'histogram',18:'level'},ref={};
// Off's frames, each screen come to with the INFO key
await set(2287,0);await set(28,1);await sleep(900);
for(let i=0;i<4;i++){const v=await get(28);ref[v]=await snap('off-'+v);await key('info');}
chk('INFO goes round the four screens',Object.keys(ref).join()==='0,1,17,18',Object.keys(ref).join());
await set(2287,1);await sleep(900);
for(let i=0;i<8;i++){const v=await get(28),f=await snap(`on-${i}-${v}`),d=diff(f,ref[v]);
  if(v===1)chk(`round ${1+(i>>2)}, ${NAMES[v]}: the bar`,bar(f)&&!bar(ref[v])&&!!d,d);else chk(`round ${1+(i>>2)}, ${NAMES[v]}: as with the bar Off`,!d,d);
  await key('info');}
for(const [n,raw_,p] of [['MF',1,0],['P-MF',0,1]]){await set(290,raw_);await set(2001,p);
  const o=[];for(const v of [1,0,17,18,1]){await set(28,v);await sleep(900);o.push(+bar(await snap(`${n}-${v}`)));}chk(`${n}: on the standard screen alone`,o.join('')==='10001',o.join(''));}
await set(28,0);await sleep(900);
// the Preset MF screen, opened from Image Only through the Super Control Panel's AF cell: its scale has the blue depth of field
for(const k of ['ok','right','right','down','down','ok'])await key(k,1000);
for(let i=0;i<6&&await get(2001)!==1;i++)await key('right',1000);
await key('info',1500);const g=await gui(),scr=await snap('pmf-screen');chk('the Preset MF screen from Image Only keeps its scale',g==='0x0205'&&blue(scr)>100,`${g} ${blue(scr)} blue px`);
await key('menu');await key('menu');
await set(290,0);await set(2001,0);await set(28,1);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
