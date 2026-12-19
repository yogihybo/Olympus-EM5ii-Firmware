// touchshoottest.mjs T B : does the half-press handler (release_ready_start, 0x60471ff2) start the lens focusing, for the shutter
// button (trigger type 1) and the touch shutter (type 4), per still AF mode and lever position, with the feature block loaded
// (ext/emuload.mjs). P-MF must not for either. The handler runs by itself on a module state of its own, as in locktest.mjs: om-emu's
// focus task never runs. Type: 0x60245a44 makes it from the capture code's 5 for the touch shutter. Restart om-emu afterwards.
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const set=(i,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:i,d1:v}});
const lever=async v=>{await dbg({op:'call',fn:N(0x602a296d),frame:[0,4],regs:{d0:536,d1:v}});await sleep(1200);};
const flags=v=>dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0xe224,d1:4,a0:0,a1:0x504d0000+v}});
const wr=(a,h)=>dbg({op:'write',addr:hx(a),hex:h}),rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex');
const ST=0x6187ba00,M=0x6187bc80;
let bad=0;
for(const up of [0,1]) for(const [n,raw,pm] of [['S-AF',0,0],['C-AF',2,0],['MF',1,0],['P-MF',0,1]]){
  await flags(0);await set(up?537:290,raw);await flags(pm<<up);await lever(up?0:1);await lever(up);
  for(const [who,type] of [['button',1],['touch ',4]]){
    await wr(ST,'00'.repeat(400));await wr(M,'00'.repeat(48));await wr(ST+11,'01');await wr(ST+59,'02');await wr(M+37,'0'+type);
    const p=Buffer.alloc(4);p.writeUInt32LE(ST);await wr(0xa1c1ce60,p.toString('hex'));
    await dbg({op:'probe',pcs:[0x60412f0c,0x604723c8,0x60472de4].map(N),mem:[]});          // AF start; the two no-AF branches
    try{await post('/api/debug?sync=1',{op:'call',fn:N(0x60471ff2),frame:[0xf0,60],regs:{a0:ST,a1:M}});}catch(e){}   // it may wait for the engine
    const h=JSON.stringify(await dbg({op:'hits'})),hit=a=>h.includes(N(a).slice(2)),t=(await rd(ST+56,1))[0];
    const af=hit(0x60412f0c),none=hit(0x604723c8)||hit(0x60472de4),want=n==='S-AF'||n==='C-AF',ok=af===want&&none===!want&&t===(pm?1:type);bad+=!ok;
    console.log(`[${ok?'PASS':'FAIL'}] lever ${up?'down':'up  '} ${n.padEnd(5)} ${who}: ${af?'focuses':'no focus'} (type ${t})`);
  }
}
await wr(0xa1c1ce60,'00000000');await flags(0);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
