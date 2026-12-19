// locktest.mjs T B : runs the focus task's settings snapshot (0x6047d4d0), release judgement (0x6047e20a) and half-press
// handler (release_ready_start, 0x60471ff2) in om-emu on a module state of its own (om-emu's focus task never runs), and
// tells which branch the handler took: AF (0x604721f5) or none (0x604723c8, MF's).
const [T,B]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async q=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(40000)})).json();
const N=a=>'0x'+((a-0x10021020)>>>0).toString(16), hx=a=>'0x'+(a>>>0).toString(16);
const rd=async(a,n)=>{const r=await dbg({op:'read',addr:hx(a),size:n}); if(!r.hex) throw Error(JSON.stringify(r)); return Buffer.from(r.hex,'hex');};
const wr=async(a,h)=>{const r=await dbg({op:'write',addr:hx(a),hex:h}); if(!r.ok) throw Error(JSON.stringify(r));};
let st=(await rd(0xa1c1ce60,4)).readUInt32LE(0); let tmp=false;
if(!st){ st=0x6187ba00; tmp=true; const b=Buffer.alloc(4); b.writeUInt32LE(st); await wr(0xa1c1ce60,b.toString('hex')); }
await wr(st+5,'eeee'); await wr(st+13,'00'); await wr(st+59,'02');
const s=await dbg({op:'call',fn:N(0x6047d4d0),frame:[0,4],regs:{}}); const b=await rd(st+5,6);
const j=await dbg({op:'call',fn:N(0x6047e20a),frame:[0xe0,16],regs:{}});
console.log('  snapshot ok',s.ok,'lock',b[0],'mode',b[1],'| release without focus ->',j.regs?.d0);
if(process.argv[4]){ // the handler itself: it may wait for the engine, so restart om-emu afterwards
  await wr(st+11,'01'); await wr(st+33,'00'); await wr(st+15,'00');
  const M=0x6187bc80; await wr(M,'00'.repeat(48)); await wr(M+37,'01');
  await dbg({op:'probe',pcs:[0x604721f5,0x604723c8].map(N),mem:[]});
  let r; try{ r=await dbg({op:'call',fn:N(0x60471ff2),frame:[0xf0,60],regs:{a0:st,a1:M}}); }catch(e){ r={ok:String(e.name)}; }
  const h=JSON.stringify(await dbg({op:'hits'})); console.log('  handler',r.ok,'AF branch',h.includes(N(0x604721f5).slice(2)),'no-AF branch',h.includes(N(0x604723c8).slice(2))); }
if(tmp) await wr(0xa1c1ce60,'00000000');
