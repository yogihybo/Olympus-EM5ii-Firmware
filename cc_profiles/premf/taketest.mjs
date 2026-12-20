// taketest.mjs T B : what a half-press on the Preset MF screen takes as the distance (notes/45 §38), in om-emu with the feature
// block loaded (ext/emuload.mjs). om-emu runs no AF, so the lens's distance (record + 12, mm) is written between press and release.
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const set=(i,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:i,d1:v}}),get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0;
const act=async(id,action)=>{await post('/api/input',{type:'key',id,action});for(let i=0;i<50&&(await st()).queue;i++)await sleep(100);await sleep(400);};
const key=async(...k)=>{for(const id of k){await act(id,'down');await act(id,'up');await sleep(600);}};
const saved=async()=>(+(await dbg({op:'call',fn:N(0x60076bc6),frame:[0xc0,12],regs:{d0:0xe224,d1:3,a0:0}})).regs.d0)&0xffff;
let bad=0,first=true;const chk=(n,g,w)=>{const ok=g===w;bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${g}${ok?'':' want '+w}`);};
for(const [i,v] of [[536,0],[290,0],[1019,0],[1024,0],[2001,1]]) await set(i,v);await key('s1');
const rec=Buffer.from((await dbg({op:'read',addr:'0xa1c00608',size:4})).hex,'hex').readUInt32LE(0);
for(const [n,mm,w] of [['3 m',3000,600],['infinity (0xffffffff)',0xffffffff,0xffff],['1 m',1000,200],['no distance (0): kept',0,200],['30 m',30000,6000],['81 m',81000,16200],['82 m: infinity',82000,0xffff],['0.5 m',500,100],['400 m: infinity',400000,0xffff]]){
  await key('ok');if(first){await key('right','right','down','down');first=false;}await key('ok');if((await st()).panel!==190||await get(262)!==290) throw Error('not the AF bar');
  for(let i=0;i<6&&await get(290)!==1&&await get(2001)!==1;i++) await key('right');
  await key('info');if((await st()).gui!=='0x0205') throw Error('not the Preset MF screen');
  await act('s1','down');const b=Buffer.alloc(4);b.writeUInt32LE(mm);await dbg({op:'write',addr:hx(rec+12),hex:b.toString('hex')});await act('s1','up');
  await key('ok');await sleep(800);chk(n,await saved(),w);}
chk('camera running',(await st()).phase,'running');
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
