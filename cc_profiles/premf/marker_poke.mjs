// om-emu prototype: our fields after hud_dof's block (P + 7484..), then render's two colour calls -> premf_colour.
// Usage: marker_poke.mjs T B PREMF_COLOUR_HEX [saved_5mm_hex]
const [T,B,PC,SAVED]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:'0x'+(a>>>0).toString(16),size:n})).hex,'hex');
const wr=async(a,b)=>{ const r=await dbg({op:'write',addr:'0x'+(a>>>0).toString(16),hex:b.toString('hex')}); if(!r.ok) throw new Error(JSON.stringify(r)); };
const p=(await rd(0xa1c18afc,4)).readUInt32LE(0); if(!p) throw new Error('no pack yet');
const f=Buffer.alloc(12); f.writeUInt32LE(0x31464d50,0); f.writeUInt16LE(SAVED?parseInt(SAVED,16):0xffff,4); f.writeUInt16LE(0xffff,6); f.writeUInt32LE(0x10000000,8);
await wr(p+7360+124,f);
const pc=parseInt(PC,16);
for (const site of [0x60d94e45,0x60d94e60]) { const ins=await rd(site,7); if(ins[0]!==0xdd || ![0x6064ac70,pc,0x603f9f7b].includes(ins.readInt32LE(1)+site)) throw new Error('site '+site.toString(16)+' '+ins.toString('hex')); ins.writeInt32LE(pc-site,1); await wr(site,ins); }
console.log('fields at', (p+7484).toString(16), 'saved', f.readUInt16LE(4).toString(16), '; render -> premf_colour', PC);
