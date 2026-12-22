// wheelkeys.mjs T B DIR : what each key does on the Color Creator wheel (state 0x0202, panel 129), in om-emu with the feature block (notes/51)
import fs from 'node:fs';
const [T,B,DIR]=process.argv.slice(2), H={'X-Token':T,'Content-Type':'application/json'};
fs.mkdirSync(DIR,{recursive:true});
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q); if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300)); return r;};
const hx=a=>'0x'+(a>>>0).toString(16), N=a=>hx(a-0x10021020), sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex');
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const inp=async q=>{const j=await post('/api/input?sync=1',q);const r=j.result?.record??{};await sleep(700);return r;};
const key=async id=>{const a=await inp({type:'key',id,action:'down'}),b=await inp({type:'key',id,action:'up'});return [a,b];};
const shot=async n=>{const b=Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer());fs.writeFileSync(`${DIR}/${n}.png`,b);return b;};
for(let i=0;i<90;i++){const s=await st();if(s.phase==='running'&&s.gui==='0x0108')break;await sleep(1000);} await sleep(3000);
await key('s1'); await sleep(2500);
console.log('state word',hx((await rd(0xa1c18af4,4)).readUInt32LE(0)),'pack',hx((await rd(0xa1c18af0,4)).readUInt32LE(0)));
await set(0x6f,21); await set(0x31,437); await set(437,6); console.log('settings',await get(0x6f),await get(0x31),await get(437));
const cc=async()=>({hue:(await dbg({op:'call',fn:N(0x60076bc6),frame:[0xc0,12],regs:{d0:59633,d1:0,a0:0}})).regs.d0, viv:(await dbg({op:'call',fn:N(0x60076bc6),frame:[0xc0,12],regs:{d0:59657,d1:0,a0:0}})).regs.d0});
const open=async()=>{for(let k=0;k<3;k++){const s=await st();if(s.gui==='0x0202')return true;await key('exp');await sleep(1200);} return (await st()).gui==='0x0202';};
console.log('open',await open()); let s=await st();console.log(s.gui,s.gui_name,'panel',s.panel);await shot('open');
await inp({type:'dial',id:'main',detents:1});await shot('main1');console.log('dial main',JSON.stringify(await cc()));
await inp({type:'dial',id:'sub',detents:1});await shot('sub1');console.log('dial sub',JSON.stringify(await cc()));
for(const k of ['info','info','up','down','left','right','ok']){
  if(!await open()){console.log('cannot reopen');break;}
  const c0=JSON.stringify(await cc()), r=await key(k), n=await st(), b=await shot('key-'+k);
  console.log(k.padEnd(6),'->',n.gui,'panel',n.panel,'writes',JSON.stringify(r.map(x=>x.writes)),'cc',c0,JSON.stringify(await cc()));
}
