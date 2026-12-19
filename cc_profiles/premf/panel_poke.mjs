import fs from 'node:fs';
const [T,B]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:'0x'+(a>>>0).toString(16),size:n})).hex,'hex');
const wr=async(a,b)=>{ const r=await dbg({op:'write',addr:'0x'+(a>>>0).toString(16),hex:b.toString('hex')}); if(!r.ok) throw new Error(JSON.stringify(r)); };
const code=fs.readFileSync('premf_panel.bin');
const desc=await rd(0x60df33c0,44); desc.writeUInt16LE(0x60f0,0);
code.set(desc,0x1c);                       // premf_desc at 0x603f914c = base + 0x1c
console.log('slot 240 before', (await rd(0x60df5d88,4)).toString('hex'));
await wr(0x603f9130,code);
const w=Buffer.alloc(4); w.writeUInt32LE(0x603f9130); await wr(0x60df5d88,w);
console.log('code', (await rd(0x603f9130,72)).toString('hex')); console.log('slot 240 now', (await rd(0x60df5d88,4)).toString('hex'));
