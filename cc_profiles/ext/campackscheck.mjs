// campackscheck.mjs T B LOOKS.BIN PACKS [shots dir] : campacks.mjs's packs in om-emu before they go to the camera: which load, and each position's word, name and record.
import fs from 'node:fs';
const [T,B,F,D,DIR]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'},{block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json(),dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms)),rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),u32=async a=>(await rd(a,4)).readUInt32LE(0);
const call=async(fn,frame,regs)=>(await dbg({op:'call',fn:N(fn),frame,regs})).regs,get=async id=>+(await call(0x602d6bc4,[0,4],{d0:id})).d0|0,set=(id,v)=>call(0x602a6050,[0xc0,12],{d0:id,d1:v}),st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const key=async(id,ms)=>{for(const action of ['down','up'])await post('/api/input?sync=1',{type:'key',id,action});await sleep(ms);},utf=b=>{let t='';for(let k=0;k<b.length/2;k++){const c=b.readUInt16LE(2*k);if(!c)break;t+=String.fromCharCode(c);}return t;};
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}${ok?'':'  '+JSON.stringify(g)+' want '+JSON.stringify(w)}`);};
await set(0x6f,21);await set(0x31,437);await set(437,6);await call(0x60076c9d,[0x80,28],{d0:0x9192,d1:2,a0:0,a1:0x5009});await key('s1',2500);
const B1=await u32(0xa1c18af4),B2=await u32(await u32(B1+S.big_ptr)+S.B_SS_ENT+4)-S2.wheel_enter,tab=await rd(B2+S2.pk_tab+0x40000000,32),main=fs.readFileSync(F);
chk('-1, -2, +1 and +2 load; -3 is damaged, +3 missing',[...Array(8).keys()].map(i=>tab.readUInt32LE(4*i)?1:0).join(''),'01100011');
await set(617,1);await set(618,0);for(let i=0;i<4&&(await st()).gui!=='0x0202';i++)await key('exp',1200);
const W={'0':'Pack 0','-1':'Pack -1','-2':'Pack -2','-3':'Empty -3','-4':'B&W -4','1':'Pack +1','2':'Pack +2','3':'Empty +3'},K={'-1':'M1','-2':'M2','1':'P1','2':'P2'};
for(const v of [0,1,2,3,-1,-2,-3,-4]){for(let k=0;k<9&&await get(618)!==v;k++){await post('/api/input?sync=1',{type:'dial',id:'main',detents:await get(618)<v?1:-1});await sleep(300);}
  const lab=utf(await rd(await u32(await u32(B2+S2.li_w+4*S2.W_DR)+0x9c),40));if(v===-4){chk(`${v}`,lab,W[v]);continue;}
  const f=K[v]?fs.readFileSync(`${D}/LOOKS_${K[v]}.BIN`):main,r=await call(0x603f8304,[0,4],{d0:1,d1:v&255}),nm=f.toString('latin1',112,124).replace(/\0.*$/,'');
  chk(`${v}: word, name, record (${nm})`,[lab,utf(await rd((await call(0x60bc57e0,[0x80,8],{d0:1270})).a0>>>0,64)),(await rd(r.a1>>>0,64)).equals(f.subarray(64,128))],[W[v],nm,true]);
  if(DIR)fs.writeFileSync(`${DIR}/cam${v}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));}
chk('running',(await st()).phase,'running');console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
