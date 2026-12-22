// followtest.mjs T B : (BAR_OFF=1: with Custom Features > Distance Bar Off, which must not touch this screen) on the Preset MF screen the white focus mark follows the lens, and after a half-press so does the yellow
// target, also when the lens reports its distance late (notes/45 §39). om-emu has no idle live-view tick (0xf001, 6.6 Hz on the camera); the other dial, which the screen ignores, stands in. om-emu with the feature block loaded (ext/emuload.mjs).
import fs from 'node:fs';
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const S=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url))).block;
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),u32=async a=>(await rd(a,4)).readUInt32LE(0);
const set=(i,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:i,d1:v}}),get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0;
const act=async(id,action)=>{await post('/api/input',{type:'key',id,action});for(let i=0;i<50&&(await st()).queue;i++)await sleep(100);await sleep(400);};
const key=async(...k)=>{for(const id of k){await act(id,'down');await act(id,'up');await sleep(600);}};
const saved=async()=>((+(await dbg({op:'call',fn:N(0x60076bc6),frame:[0xc0,12],regs:{d0:0xe224,d1:3,a0:0}})).regs.d0)&0xffff)*5;
const rec=await u32(0xa1c00608),lens=async v=>{const b=Buffer.alloc(4);b.writeUInt32LE(v);await dbg({op:'write',addr:hx(rec+12),hex:b.toString('hex')});};
const P=await u32(await u32(0xa1c18af4)+S.hud_ptr)+7360,bar=async()=>{const b=await rd(P,136);return {white:b.readInt32LE(92),yellow:b.readInt32LE(132),mm:b.readUInt16LE(130)*5};};
const tick=async()=>{await post('/api/input',{type:'dial',id:'sub',detents:1});await sleep(1500);if((await st()).gui!=='0x0205') throw Error('left the screen');};
let bad=0;const chk=(n,ok,x)=>{bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${JSON.stringify(x)}`);};
for(const [i,v] of [[536,0],[290,0],[1019,0],[1024,0],[2001,1]]) await set(i,v);
if(process.env.BAR_OFF){await set(2287,0);console.log('Distance Bar now',await get(2287));}
await lens(1000);await key('s1');await key('ok');await key('right','right','down','down');await key('ok');
for(let i=0;i<6&&await get(290)!==1&&await get(2001)!==1;i++) await key('right');
await key('info');if((await st()).gui!=='0x0205') throw Error('not the Preset MF screen');
let b=await bar(),y0=b.yellow;
await act('s1','down');await lens(3000);await act('s1','up');b=await bar();chk('AF to 3 m: both there',b.mm===3000&&b.white===b.yellow,b);
await act('s1','down');await act('s1','up');await lens(8000);await tick();b=await bar();chk('reported 8 m late, then a tick: both follow',b.mm===8000&&b.white===b.yellow,b);
await lens(2000);await key('ok');await sleep(800);let s=await saved();chk('reported 2 m just before OK: saved',s===2000,s);
await key('ok','ok');for(let i=0;i<6&&await get(290)!==1&&await get(2001)!==1;i++) await key('right');await key('info');
await act('s1','down');await act('s1','up');await post('/api/input',{type:'dial',id:'main',detents:-1});await sleep(1500);const d=(await bar()).mm;
await lens(12000);await tick();b=await bar();chk('dial turned after the half-press: its distance stays, white goes on',b.mm===d&&d!==12000&&b.white!==b.yellow,b);
await key('ok');await sleep(800);s=await saved();chk('and that is saved',s===d,s);
await key('s1');b=await bar();chk('live view: white at 2 m',(await st()).panel===10&&b.white>0,[b.white,(await st()).panel]);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
