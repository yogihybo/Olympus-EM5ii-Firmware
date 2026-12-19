// levertest.mjs T B [shots dir] : P-MF and the Fn lever (setting 536: 0 = the first AF mode, 290; 1 = the second, 537) in om-emu with
// the feature block loaded (ext/emuload.mjs). Part 1: P-MF up only (flag 2001) must be off with the lever down, keep its flag
// there, drive the lens again when the lever comes back, and be left by the AF Mode bar's S-AF. Part 2: the same for P-MF down
// only (2002), then both, each with its own distance set on the Preset MF screen.
import fs from 'node:fs';
const [T,B,DIR]=process.argv.slice(2), H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q); if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300)); return r;};
const hx=a=>'0x'+(a>>>0).toString(16), N=a=>hx(a-0x10021020), sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex');
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const lever=async v=>{await dbg({op:'call',fn:N(0x602a296d),frame:[0,4],regs:{d0:536,d1:v}});await sleep(1500);}; // as the camera's setFocusModeChange does: 25, the mode in use, follows
const key=async(...ks)=>{for(const id of ks){for(const action of ['down','up']){await post('/api/input',{type:'key',id,action});for(let i=0;i<50&&(await st()).queue;i++)await sleep(100);await sleep(300);}await sleep(700);}};
const shot=async n=>{if(DIR)fs.writeFileSync(`${DIR}/${n}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));};
const FL=0xa1c18afa, MOD=0xa1c1ce60, TMP=0x6187ba00;
const lock=async()=>{ // the focus task's settings snapshot on a state of its own: byte 5 = 1 blocks half-press AF
  const b=Buffer.alloc(4);b.writeUInt32LE(TMP);await dbg({op:'write',addr:hx(MOD),hex:b.toString('hex')});
  await dbg({op:'write',addr:hx(TMP+5),hex:'eeee'});await dbg({op:'call',fn:N(0x6047d4d0),frame:[0,4],regs:{}});
  const r=(await rd(TMP+5,1))[0];await dbg({op:'write',addr:hx(MOD),hex:'00000000'});return r;};
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${JSON.stringify(g)}${ok?'':' want '+JSON.stringify(w)}`);};
// om-emu has no lens request queue: the drive asks for a request (0x6016cf69), gets none and leaves bit 0 of FL clear. So count
// the asks, and set the bit by hand where the camera would have it.
const poke=async()=>{await key('s1');}; // a half-press: GUI messages, so premf_tick runs
const drives=async()=>{await dbg({op:'hits',limit:1000});await poke();return (await dbg({op:'hits',limit:1000})).hits.length>0;};
const driven=async()=>(await rd(FL,1))[0]&9?1:0, setBit=async v=>{const b=await rd(FL,1);await dbg({op:'write',addr:hx(FL),hex:Buffer.from([b[0]&0xf6|v]).toString('hex')});}, setDriven=()=>setBit(1), setDriven2=()=>setBit(8);
await dbg({op:'write',addr:'0x6182dcd6',hex:'0100'}); // lens power, 0 in om-emu: the drive asks the stock lens status 0x6014d7b2 (notes/45 §36)
await dbg({op:'probe',pcs:[N(0x6016cf69)],mem:[]});
if((await rd(MOD,4)).readUInt32LE(0)) throw Error('a focus task state exists');
for(const [i,v] of [[536,0],[537,1],[538,0],[539,0],[290,0],[1019,0],[1024,0],[2001,1]]) await set(i,v);
await shot('lever1');
chk('lever 1: flag, half-press AF blocked, lens driven',[await get(2001),await lock(),await drives()],[1,1,true]);
await setDriven();chk('once driven, no more drives',[await drives(),await driven()],[false,1]);
await lever(1);const d2=await drives();await shot('lever2');
chk('lever 2: MF in use, flag kept, AF not blocked, no drive, ready to drive again',[await get(25),await get(2001),await lock(),d2,await driven()],[1,1,0,false,0]);
await key('ok');await shot('lever2-scp');if((await st()).panel!==27) throw Error('no SCP');
await key('right','right','down','down','ok');chk('lever 2: the AF Mode bar (panel, setting)',[(await st()).panel,await get(262)],[190,290]);
await shot('lever2-bar');
for(let i=0;i<5&&await get(537)!==0;i++) await key('left');
await shot('lever2-saf');await key('ok');await poke();
chk('lever 2: S-AF chosen there is in use, flag kept',[await get(537),await get(2001),await lock()],[0,1,0]);await shot('lever2-lv-saf');
await lever(0);const d1=await drives();await shot('lever1-back');
chk('lever back at 1: P-MF again, lens driven again',[await get(2001),await lock(),d1],[1,1,true]);
await setDriven();await key('ok','ok');await shot('lever1-bar');for(let i=0;i<5;i++) await key('left');await key('ok');const d3=await drives();await shot('lever1-saf');
chk('lever 1: S-AF leaves P-MF',[await get(290),await get(2001),await lock(),d3],[0,0,0,false]);
// part 2
const word=async ix=>(+(await dbg({op:'call',fn:N(0x60076bc6),frame:[0xc0,12],regs:{d0:0xe224,d1:ix,a0:0}})).regs.d0)>>>0;
const dist=async()=>{const w3=await word(3),w4=await word(4);return [(w3>>>16)===0x504d?w3&0xffff:null,(w4&0xffff)>>>2,w4&3];};
const driveMm=async()=>{await dbg({op:'hits',limit:1000});await poke();const h=(await dbg({op:'hits',limit:1000})).hits;if(!h.length)return null;return h[0].regs?(+h[0].regs.d3)|0:JSON.stringify(h[0]).slice(0,300);};
const dial=async n=>{await post('/api/input',{type:'dial',id:'main',detents:n});for(let i=0;i<50&&(await st()).queue;i++)await sleep(100);await sleep(800);};
const bar=async()=>{await key('ok','ok');const p=[(await st()).panel,await get(262)];if(p[0]!==190||p[1]!==290) throw Error('not the AF bar '+p);};
const toPmf=async id=>{for(let i=0;i<6&&await get(id)!==1;i++) await key('right');}; // the bar wraps
await lever(1);await bar();await shot('b1-down-saf');await toPmf(2002);await shot('b2-down-pmf');
chk('lever down: P-MF chosen in the bar (537, 2002, 2001)',[await get(537),await get(2002),await get(2001)],[0,1,0]);
await key('info');const g=await st();await shot('b3-down-screen');chk('INFO opens the Preset MF screen',g.gui,'0x0205');
chk('on the screen: S-AF, flag off',[await get(25),await get(2002)],[0,0]);
await dial(-6);await shot('b4-down-dialled');await key('ok');await sleep(1500);
let d=await dist();const down=d[1];chk('lever down: its distance saved (not infinity), flag back, side 1 as before',[down>0,d[2],await get(2002),await get(2001)],[true,2,1,0]);
chk('lever down: AF blocked, lens driven to it',[await lock(),await driveMm()],[1,down*5]);await setDriven2();
chk('once driven, no more drives (down)',await drives(),false);
await lever(0);const u=await drives();chk('lever up: S-AF, no drive, AF not blocked, side 2 flag kept',[await get(25),u,await lock(),await get(2002)],[0,false,0,1]);
await bar();await toPmf(2001);await key('info');await dial(-12);await shot('b5-up-dialled');await key('ok');await sleep(1500);
d=await dist();const up=d[0];chk('lever up: its own distance, side 2 unchanged, both flags',[up>0&&up!==down,d[1],d[2]],[true,down,3]);
chk('both on, lever up: driven to',await driveMm(),up*5);await setDriven();
await lever(1);chk('both on, lever down: driven to',await driveMm(),down*5);await setDriven2();
await lever(0);chk('both on, lever up again: driven to',await driveMm(),up*5);
await lever(1);await bar();for(let i=0;i<5;i++) await key('left');await key('ok');
chk('lever down: S-AF leaves P-MF there only',[await get(537),await get(2002),await get(2001),await lock()],[0,0,1,0]);
d=await dist();chk('both distances still saved',[d[0],d[1]],[up,down]);
await lever(0);chk('lever up: still P-MF',[await get(2001),await lock()],[1,1]);
console.log('distances (mm): up',up*5,'down',down*5);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
