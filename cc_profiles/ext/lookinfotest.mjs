// lookinfotest.mjs T B DIR step... : the look info panel in om-emu with the feature block (notes/51). Opens the Color Creator wheel, then
// each step is a key (info, ok, menu, up ...), cc:HUE:VIVID (by the dials), shot:NAME, or open.
import fs from 'node:fs';
const [T,B,DIR,...steps]=process.argv.slice(2), H={'X-Token':T,'Content-Type':'application/json'};
fs.mkdirSync(DIR,{recursive:true});
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q); if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300)); return r;};
const hx=a=>'0x'+(a>>>0).toString(16), N=a=>hx(a-0x10021020), sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const key=async id=>{for(const action of ['down','up']) await post('/api/input?sync=1',{type:'key',id,action}); await sleep(700);};
const u32=async a=>Buffer.from((await dbg({op:'read',addr:hx(a),size:4})).hex,'hex').readUInt32LE(0);
for(let i=0;i<90;i++){const s=await st();if(s.phase==='running'&&s.gui==='0x0108')break;await sleep(1000);}
if(await u32(0xa1c18afc)===0){await sleep(3000);await key('s1');await sleep(2500);}
if(await get(437)!==6||await get(0x6f)!==21){await set(0x6f,21);await set(0x31,437);await set(437,6);}
const open=async()=>{for(let k=0;k<4&&(await st()).gui!=='0x0202';k++){await key('exp');await sleep(1000);}};
const dial=async(id,detents)=>{await post('/api/input?sync=1',{type:'dial',id,detents});await sleep(350);};
const goto=async(hue,viv)=>{ // with the dials: the arrows belong to the panel while it shows
  for(let k=0;k<12&&await get(618)!==viv;k++) await dial('main',await get(618)<viv?1:-1);
  for(let k=0;k<32&&await get(617)!==hue;k++) await dial('sub',(hue-await get(617)+30)%30<=15?-1:1);};
await open();
for(const s of steps){const [c,a,b]=s.split(':');
  if(c==='open') await open(); else if(c==='cc') await goto(+a,+b);
  else if(c==='shot'){const q=await st();fs.writeFileSync(`${DIR}/${a}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));console.log(a.padEnd(10),q.phase,q.gui,'panel',q.panel,'slot',await get(617),'vivid',await get(618));}
  else await key(c);}
