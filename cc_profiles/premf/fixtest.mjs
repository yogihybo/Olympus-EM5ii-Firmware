// fixtest.mjs T B : P-MF's correction after a move by motor position (notes/45 §45), set up as postest.mjs. Was: postest.mjs T B : P-MF's drive by motor position (notes/45 §37) in om-emu with the feature block loaded (as lensdroptest.mjs).
// The lens record gets the Panasonic 14-42's own table, read from the camera at 14 mm. om-emu has no lens task: the sender
// 0x6014e751 only returns (0 = taken), and an answer is premf_done, the message's callback, called on it. Restart afterwards. Start the emulator fresh if levertest ran before: its probe stays.
import fs from 'node:fs';
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const S=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url))).block;
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,600));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),wr=(a,h)=>dbg({op:'write',addr:hx(a),hex:h});
const w4=(a,v)=>{const b=Buffer.alloc(4);b.writeUInt32LE(v>>>0);return wr(a,b.toString('hex'));};
const w2s=(a,...v)=>{const b=Buffer.alloc(2*v.length);v.forEach((x,i)=>b.writeInt16LE(x,2*i));return wr(a,b.toString('hex'));};
const set=(i,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:i,d1:v}});
const poke=async()=>{for(const action of ['down','up']){await post('/api/input',{type:'key',id:'s1',action});for(let i=0;i<50&&(await st()).queue;i++)await sleep(100);await sleep(400);}};
const REC=0xa1c00640,POOL=0x6182dd20,CONN=0xa1c00364;
const block=(await rd(0xa1c18af4,4)).readUInt32LE(0);if(block<3) throw Error('no feature block');
const free=async()=>(await rd(POOL+6,2)).readUInt16LE(0);
const lever=async v=>{await dbg({op:'call',fn:N(0x602a296d),frame:[0,4],regs:{d0:536,d1:v}});await sleep(1500);await poke();},off=()=>lever(1),on=()=>lever(0);
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${JSON.stringify(g)}${ok?'':' want '+JSON.stringify(w)}`);};
const distance=u=>dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0xe224,d1:3,a0:0,a1:0x504d0000+u}}); // side 1's, 5 mm units
const T14=[974,1161,1366,1593,1844,2124],table=(t,near,step=0)=>w2s(REC+22,...t).then(()=>w2s(REC+654+16*step,near)).then(()=>wr(REC+8,Buffer.from([step]).toString('hex')));
// what the drive should ask for: exact line through the table's points
const want=(t,near,mm)=>{if(!mm)return t[0];const x=5*near/mm;if(x>=5)return t[5];const i=Math.floor(x);return t[i]+Math.trunc((t[i+1]-t[i])*(x-i)+1e-9);};

await dbg({op:'call',fn:N(0x6016cef2),frame:[0xe0,16],regs:{}});           // the request pool
await wr(0x6014b295,'df200c');await wr(0x6014e751,'00dfe018');              // dispatcher: ret; sender: clr d0 / ret
const polling=on=>wr(0x60174071,(on?'8001':'0000')+'df8008');await polling(1);       // live view polls the lens, or not (om-emu: never)
await wr(0x6182dcd6,'0100');await wr(0xa1c09848,'0200');await w4(REC+4,0xa0a0);await wr(CONN,'0100');
await dbg({op:'probe',pcs:[N(0x6014e751),N(0x6014b295)],mem:[]});
let msg=[];
const sent=async()=>{const h=(await dbg({op:'hits',limit:1000})).hits,r=[];for(const e of h){const a=+e.regs.a0;const b=await rd(a,148);msg.push([a,b.readUInt16LE(16)===0x60]);
  r.push(b.readUInt16LE(16)===0x60?b.readInt16LE(40):'dst '+b.readUInt16LE(18)*5);}return r;};
const answer=async(code=0)=>{for(const [a,pos] of msg.splice(0)) await dbg({op:'call',fn:pos?hx(block+S.premf_done-0x10021020):N(0x6016a6f5),frame:[0,0],regs:{a0:a,d0:code}});};
for(const [i,v] of [[536,0],[290,0],[1019,0],[1024,0],[2001,0],[537,0],[538,0],[539,0],[2002,0]]) await set(i,v);
const ID=REC+576,id=h=>wr(ID,h);
const k=async()=>(await rd(block+S.premf_k,2)).readUInt16LE(0);
// the lens gets there and reports mm: position now = the one sent, distance = mm
const land=async(pos,mm)=>{await w2s(REC+38,pos);await w4(REC+12,mm);};
await id('02002010');await table(T14,300);await distance(2000);await poke();await sent();   // 10 m, the 12-32
await set(2001,1);await poke();let a=await sent();chk('10 m: the table\'s position',a,[want(T14,300,10000)]);await answer();
await poke();chk('lens not there yet: no correction',[await sent(),await k()],[[],0]);
await land(a[0],10300);await poke();chk('lands 3% off: left alone',[await sent(),await k()],[[],0]);
await land(a[0],15000);await poke();a=await sent();
chk('lands at 15 m: correction 1024 x 15/10, sent again nearer the table\'s 10 m x 1.5',[await k(),a],[1536,[want(T14,450,10000)]]);await answer();
await land(a[0],10000);await poke();chk('then lands right: stays',[await sent(),await k()],[[],1536]);
await off();await distance(100);await on();a=await sent();chk('0.5 m with it: the corrected position at once',a,[want(T14,450,500)]);await answer();
await land(a[0],600);await poke();a=await sent();const k2=Math.trunc(1536*600/500);chk('lands at 0.6 m: corrected again',[await k(),a],[k2,[want(T14,Math.trunc(300*k2/1024),500)]]);await answer();
await land(a[0],900);await poke();chk('now at the nearest end: left alone',[await sent(),await k()],[[],k2]);
await off();await distance(0xffff);await on();a=await sent();chk('infinity: the table\'s end, untouched',a,[T14[0]]);await answer();
await land(a[0],40000);await poke();chk('infinity reported far off: no correction',[await sent(),await k()],[[],k2]);
await off();await distance(2000);await on();a=await sent();await answer();
await land(a[0],1000000);await poke();chk('lens reports beyond 65 m: ignored',[await sent(),await k()],[[],k2]);
await land(a[0],2000);await poke();a=await sent();chk('reports 2 m for 10 m: capped at x 1/2',[await k(),a.length],[512,1]);await answer();
await land(0,0);await wr(CONN,'0000');await poke();await wr(CONN,'0100');chk('lens off and on: correction gone',await k(),0);await poke();await sent();await answer();
await off();await id('02000710');await on();a=await sent();chk('the 14-42: by distance',a,['dst 10000']);await answer();
await land(0,15000);await poke();chk('a lens driven by distance: never corrected',[await sent(),await k()],[[],0]);
chk('pool at the end, camera running',[await free(),(await st()).phase],[16,'running']);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
