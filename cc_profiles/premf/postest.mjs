// postest.mjs T B : P-MF's drive by motor position (notes/45 §37) in om-emu with the feature block loaded (as lensdroptest.mjs).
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
await id('02000710');await table(T14,300);await distance(200);await poke();await sent();
await poke();chk('S-AF: nothing sent, pool full',[await sent(),await free()],[[],16]);
// any lens but the 12-32: by distance, whatever its table; only a time-out (0x6c20) changes that, for as long as it is on
await set(2001,1);await poke();chk('14-42: by distance',await sent(),['dst 1000']);await answer();await poke();chk('answered: no more',await sent(),[]);
await off();await on();await sent();await answer(0x6413);await poke();chk('refused: not by position',await sent(),[]);
await off();await on();await sent();await answer(0x6c20);await poke();chk('never answered: by position',await sent(),[1263]);await answer(0x6c20);await poke();chk('that too: no more',await sent(),[]);
await off();await on();chk('from then on by position',await sent(),[1263]);await answer();
await wr(CONN,'0000');await poke();await wr(CONN,'0100');await poke();chk('lens off and on: by distance again',await sent(),['dst 1000']);await answer();
await off();await id('02002010');await on();                                // the 12-32's identity for the rest
let a=await sent();chk('P-MF at 1 m: one move, to the table\'s position',a,[want(T14,300,1000)]);
const m=await rd(msg[0][0],148);
chk('the message: kind 3, command 0x60, action 3, aperture kept, the rest 0',[m.readUInt16LE(12),m.readUInt16LE(16),m[24],m[25],m.readUInt16LE(26),m.subarray(42).every(x=>!x),m.subarray(28,40).every(x=>!x)],[3,0x60,3,254,65535,true,true]);
chk('its callback is ours',m.readUInt32LE(4)-block,S.premf_done);
await poke();await poke();chk('unanswered: no second one',await sent(),[]);
await answer();await poke();chk('answered, nothing changed: no more, request back',[await sent(),await free()],[[],16]);
for(const mm of [0,20000,3000,1500,700,305,300]){
  await distance(mm?mm/5:0xffff);await poke();a=await sent();await answer();const d=Math.round((mm?mm:0)/5)*5;
  chk(`${mm?mm+' mm':'infinity'}`,a,a.length?[want(T14,300,d)]:'a move');
  await poke();await sent();await answer();}
await distance(60);await poke();await sent();await answer();await distance(30);await poke();chk('150 mm, nearer than it can focus: stays at the nearest',await sent(),[]);
await distance(200);await poke();await sent();await answer();
const tele=[1225,1330,1445,1570,1705,1850];                                  // a made-up table for another zoom position
await table(tele,400,19);await poke();chk('zoomed: sent to the new table\'s position',await sent(),[want(tele,400,1000)]);await answer();
await w2s(REC+22,...tele.map(x=>x+2));await poke();chk('2 steps off: left alone',await sent(),[]);
await table(T14,300,0);await poke();chk('zoomed back: sent back',await sent(),[want(T14,300,1000)]);
await table(tele,400,19);await poke();chk('zoomed again before the answer: waits',await sent(),[]);
await answer();await poke();chk('then goes',await sent(),[want(tele,400,1000)]);await answer(0x6c20);
await poke();chk('failed with a time-out: not repeated, request back',[await sent(),await free()],[[],16]);
await table(T14.map(x=>x-2000),300,0);await poke();chk('negative positions',await sent(),[want(T14.map(x=>x-2000),300,1000)]);await answer();
await off();chk('lever to S-AF: nothing',await sent(),[]);await on();chk('and back: sent again',(await sent()).length,1);await answer();
await polling(0);await off();await on();await poke();chk('lens not polled: not sent, no request held',[await sent(),await free()],[[],16]);
await polling(1);await poke();chk('polled again: sent',(await sent()).length,1);await answer();
await wr(0x6014e751,'2c1364dfe018');await off();await on();         // sender: mov 0x6413,d0 / ret (lens power off)
chk('not taken: request given back each time',[(await sent()).length>0,await free()],[true,16]);msg=[];
await wr(0x6014e751,'00dfe018');await poke();a=await sent();msg=msg.slice(-1);                 // (one more refused try may come before the write)
await poke();chk('taken again: sent, and not repeated',[a.length>0,await sent()],[true,[]]);await answer();
await off();await w2s(REC+22,0,0,0,0,0,0);await on();chk('no table: by distance, as before (u16, mm / 5)',await sent(),['dst 1000']);await answer();
await off();await table(T14,0);await on();chk('no nearest focus known: by distance',(await sent()).length,1);await answer();
await off();await table(T14,300);await wr(0xa1c09848,'0a0b');await on();chk('an adapted Four Thirds lens: by distance',(await sent()).every(x=>(''+x).startsWith('dst')),true);await answer();
chk('pool at the end, camera running',[await free(),(await st()).phase],[16,'running']);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
