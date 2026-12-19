// touchtest.mjs T B : what a tap on live view does (getTouchAction, 0x606e80a1: 2 = move the AF frame and focus, 1 = move the frame
// only, 0 = target AF) per still AF mode, for both lever positions, with the feature block loaded (ext/emuload.mjs). P-MF must give MF's 1.
// The function is called by itself: om-emu's live-view tap handler (0x60d02478) takes every tap as outside the AF area.
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(90000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const get=async i=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:i}})).regs.d0;
const set=(i,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:i,d1:v}});
const lever=async v=>{await dbg({op:'call',fn:N(0x602a296d),frame:[0,4],regs:{d0:536,d1:v}});await sleep(1200);};
const flags=v=>dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0xe224,d1:4,a0:0,a1:0x504d0000+v}});
const P=0x6187bc80;                                                        // scratch, as locktest.mjs
const act=async()=>{await dbg({op:'write',addr:hx(P),hex:'eeeeeeee'});await dbg({op:'call',fn:N(0x606e80a1),frame:[0xf0,40],regs:{a0:0,a1:P}});
  return Buffer.from((await dbg({op:'read',addr:hx(P),size:4})).hex,'hex').readUInt32LE(0);};
let bad=0;
for(const up of [0,1]) for(const [n,raw,pm,want] of [['S-AF',0,0,2],['C-AF',2,0,2],['MF',1,0,1],['P-MF',0,1,1]]){
  await flags(0);await set(up?537:290,raw);await flags(pm<<up);await lever(up?0:1);await lever(up);
  const r=await act(),ok=r===want;bad+=!ok;
  console.log(`[${ok?'PASS':'FAIL'}] lever ${up?'down':'up  '} ${n.padEnd(5)} (mode in use ${await get(25)}): ${r}${ok?'':' want '+want}`);
}
await flags(0);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
