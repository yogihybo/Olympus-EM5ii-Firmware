// holdcheck.mjs T B : how long the Color Creator wheel stays open (notes/52): 60 s after the last key or dial while the look info panel shows,
// the stock 8 s without it. Reads GUI timer 500 after each action, then waits two of them out. About 100 s.
import fs from 'node:fs';
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'},{block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms)),st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),u32=async a=>(await rd(a,4)).readUInt32LE(0);
const set=(id,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const key=async(id,ms=300)=>{for(const action of ['down','up'])await post('/api/input?sync=1',{type:'key',id,action});await sleep(ms);},dial=async(id,detents)=>{await post('/api/input?sync=1',{type:'dial',id,detents});await sleep(300);};
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${JSON.stringify(g)}${ok?'':' want '+JSON.stringify(w)}`);};
// the 10 GUI timers: 28 B each: +0 in use, +4 start (64 bit), +20 u16 id, +24 period
const tm=async()=>{const b=await rd(0x615e833c,280),r=[];for(let i=0;i<10;i++)if(b[28*i]===1&&b.readUInt16LE(28*i+20)===500)r.push([b.readUInt32LE(28*i+24),b.readUInt32LE(28*i+4)]);return r;};
let last=0;const t=async()=>{const r=await tm();const x=r.length===1?[r[0][0],r[0][1]!==last]:['timers',r.length];last=r[0]?.[1];return x;}; // [period, started again since the last look]
const gui=async()=>(await st()).gui,open=async()=>{for(let k=0;k<6&&await gui()!=='0x0202';k++)await key('exp',900);};
await set(0x6f,21);await set(0x31,437);await set(437,6);await set(617,4);await set(618,0);await key('s1',2500);
await open();const B2=await u32(await u32(await u32(0xa1c18af4)+S.big_ptr)+S.B_SS_ENT+4)-S2.wheel_enter,li=async s=>(await rd(B2+S2[s],4)).readInt32LE(0);
if(await li('li_on'))await key('info');await t();
await dial('sub',-1);chk('panel hidden, a dial: stock',await t(),[8000,true]);
await key('info');chk('INFO shows the panel',await t(),[60000,true]);
await key('right');chk('RIGHT, the first key after it: the list',[await gui(),await li('gr_open'),...await t()],['0x0202',1,60000,true]);
await key('down');chk('DOWN in the list',await t(),[60000,true]);await key('ok');chk('OK in the list',[await gui(),...await t()],['0x0202',60000,true]);
await key('left');chk('LEFT, which does nothing',await t(),[60000,true]);
await dial('sub',-1);chk('a dial with the panel',await t(),[60000,true]);
for(let k=0;k<12&&await get(617);k++)await dial('sub',1);chk('on to slot 0, no look, no panel: stock',[await li('li_mode'),...await t()],[0,8000,true]);
await dial('sub',-1);chk('back on a look',[await li('li_mode'),...await t()],[1,60000,true]);
await key('info');chk('INFO hides it',await t(),[8000,true]);await key('info');
await key('ok',900);chk('closed with OK: the timer is stopped',[await gui(),(await tm()).length],['0x0108',0]);
await open();await sleep(1500);chk('opened with the panel already on',[await li('li_mode'),...await t()],[1,60000,true]);await key('ok',900);
// another Multifunction screen of the same state keeps its own time
const was=await li('li_mode');await set(437,1);await open();await dial('sub',1);chk('another function there: not ours',[(await st()).panel,was,(await tm()).map(x=>x[0]).filter(p=>p===60000).length],[18,1,0]);await key('ok',900);await set(437,6);
// for real
await open();await key('info');let t0=Date.now();while(await gui()==='0x0202'&&Date.now()-t0<20000)await sleep(100);let d=Date.now()-t0;chk('hidden: closes by itself after about 8 s',d>7000&&d<11000,true);console.log('  ',d,'ms');
await open();await key('info');t0=Date.now();await sleep(20000);await key('right');chk('20 s of reading, then RIGHT: the list opens',[await gui(),await li('gr_open')],['0x0202',1]);
t0=Date.now();while(await gui()==='0x0202'&&Date.now()-t0<80000)await sleep(200);d=Date.now()-t0;chk('the list left alone: closes after about 60 s',d>57000&&d<68000,true);console.log('  ',d,'ms');
await open();chk('and opens again without the list',[await gui(),await li('gr_open'),(await st()).phase],['0x0202',0,'running']);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
