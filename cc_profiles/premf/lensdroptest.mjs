// lensdroptest.mjs T B : P-MF's lens drive and a lens that drops out, never answers or isn't ready (notes/45 §36), in om-emu with the
// feature block loaded (ext/emuload.mjs T B). om-emu has no lens task: the camera's own pool set-up (0x6016cef2; 16 requests of 256 B,
// shared by every lens command) is called here, the dispatcher (0x6014b295) only returns, and an answer is the camera's own
// done-handler (0x6016a6f5) called on the message. The dispatcher takes a third slot per drive, not counted here. Restart afterwards.
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,600));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),wr=(a,h)=>dbg({op:'write',addr:hx(a),hex:h});
const w4=(a,v)=>{const b=Buffer.alloc(4);b.writeUInt32LE(v>>>0);return wr(a,b.toString('hex'));};
const set=(i,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:i,d1:v}});
const poke=async()=>{for(const action of ['down','up']){await post('/api/input',{type:'key',id:'s1',action});for(let i=0;i<50&&(await st()).queue;i++)await sleep(100);await sleep(400);}};
const CONN=0xa1c00364,POOL=0x6182dd20,LFLAG=0xa1c00644;
const free=async()=>(await rd(POOL+6,2)).readUInt16LE(0),conn=v=>wr(CONN,v?'0100':'0000');
// P-MF off and on as the camera does it, by the Fn lever (its other side is S-AF); a clear of 2001 in live view is ignored (premf_set)
const lever=async v=>{await dbg({op:'call',fn:N(0x602a296d),frame:[0,4],regs:{d0:536,d1:v}});await sleep(1500);await poke();},off=()=>lever(1),on=()=>lever(0);
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${JSON.stringify(g)}${ok?'':' want '+JSON.stringify(w)}`);};
await dbg({op:'call',fn:N(0x6016cef2),frame:[0xe0,16],regs:{}});await wr(0x6014b295,'df200c');
await wr(0x6182dcd6,'0100');await wr(0xa1c09848,'0200');await w4(LFLAG,0xa000); // lens power on, an electronic lens, ready (the camera's own dump)
await dbg({op:'probe',pcs:[N(0x6014b295)],mem:[]});
let msg=[];const drives=async()=>{const h=(await dbg({op:'hits',limit:1000})).hits;msg.push(...h.map(e=>+e.regs.a0));return h.length;};
const answer=async(code=0)=>{for(const m of msg.splice(0)) await dbg({op:'call',fn:N(0x6016a6f5),frame:[0,0],regs:{a0:m,d0:code}});};
const drop=async(n=1)=>{for(let i=0;i<n;i++){await conn(0);await poke();await conn(1);await poke();}};
for(const [i,v] of [[536,0],[290,0],[1019,0],[1024,0],[2001,0],[537,0],[538,0],[539,0],[2002,0]]) await set(i,v);
await poke();await drives();chk('pool at the start',await free(),16);
await drop(2);chk('S-AF, 2 drop-outs: no drives',[await drives(),await free()],[0,16]);
await set(2001,1);await poke();chk('P-MF chosen: one drive',[await drives(),await free()],[1,14]);
await poke();await poke();chk('lens steady: no more',await drives(),0);
await drop(4);chk('silent lens, 4 drop-outs: no second drive',[await drives(),await free()],[0,14]);
await off();await on();chk('silent lens, P-MF chosen again: still none',[await drives(),await free()],[0,14]);
await answer();chk('the lens answers: slots back',await free(),16);
await poke();chk('and the waiting drive goes',[await drives(),await free()],[1,14]);await answer();
await drop();chk('lens that answers, off and on: driven again',await drives(),1);
await answer(25603);chk('refused with an error: slots back, no retry',[await free(),(await poke(),await drives())],[16,0]);
for(const [n,v] of [['not ready',0x2000],['collapsed by hand',0x102000],['collapsed by motor',0x202000]]){
  await off();await w4(LFLAG,v);await on();await poke();const a=await drives();
  await w4(LFLAG,0xa000);await poke();const b=await drives();await answer();chk(`${n}: no drive; once ready, one`,[a,b],[0,1]);}
await w4(LFLAG,0x102000);await poke();await w4(LFLAG,0xa000);await poke();chk('collapsed and extended again in P-MF: driven again',await drives(),1);await answer();
await off();await on();await drives();await answer();
let t=0;for(let i=0;i<12;i++){await drop();t+=await drives();await answer();}
chk('lens that answers but drops out 12 times: stops after 7 more',[t,await free()],[7,16]);
await off();await on();chk('P-MF chosen again: driven',await drives(),1);await answer();
chk('pool at the end, camera running',[await free(),(await st()).phase],[16,'running']);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
