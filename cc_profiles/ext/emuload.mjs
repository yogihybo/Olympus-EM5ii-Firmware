// emuload.mjs T B [none|bad] : restart om-emu (flashed L6n main) and load build/ext/ram in the camera's order, through the CPU-side
// debug port; then report the loader's state before and after the first half-press.
import fs from 'node:fs';
const [T,B]=process.argv.slice(2), D=new URL('../../build/ext/',import.meta.url); const H={'X-Token':T,'Content-Type':'application/json'};
const post=(p,q)=>fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)}).then(r=>r.json());
const dbg=q=>post('/api/debug?sync=1',q), st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json(), sleep=ms=>new Promise(r=>setTimeout(r,ms));
const hx=a=>'0x'+(a>>>0).toString(16), u=async a=>Buffer.from((await dbg({op:'read',addr:hx(a),size:4})).hex,'hex').readUInt32LE(0);
await post('/api/input',{type:'control',op:'restart'}); await sleep(2000);
for(let i=0;i<60;i++){ const s=await st(); if(s.phase==='running'&&s.gui==='0x0108') break; await sleep(1000); } await sleep(4000);
for(const f of JSON.parse(fs.readFileSync(new URL('ram.json',D)))){ const b=fs.readFileSync(new URL('ram/'+f.name,D));
  for(let o=0;o<b.length;o+=256){ const r=await dbg({op:'write',addr:hx(+f.addr+o),hex:b.subarray(o,o+256).toString('hex')}); if(!r.ok) throw Error(f.name+' '+JSON.stringify(r)); } }
if(process.argv[4]==='none') await dbg({op:'write',addr:'0x603f9000',hex:'ff'.repeat(256)});          // blank flash
if(process.argv[4]==='bad') await dbg({op:'write',addr:'0x603fa123',hex:'55'});                          // one wrong byte
console.log('loaded; state',hx(await u(0xa1c18af4)),'phase',(await st()).phase);
for(const a of ['down','up']){ await post('/api/input',{type:'key',id:'s1',action:a}); await sleep(2500); }
const v=await u(0xa1c18af4), s=await st(), nd=await u(0x6186584c); console.log('after a half-press: state',hx(v),'magic',v>2?hx(await u(v)):'-','phase',s.phase,'gui',s.gui,'machine table',hx(await u(await u(0x615e9970)+4)),'node desc',hx(await u(0x6186584c)));
