const [T,B,idA,ctorA]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const HT=0x60df49c8; const tab=Buffer.from((await dbg({op:'read',addr:'0x'+HT.toString(16),size:4096})).hex,'hex');
const id=parseInt(idA,16); let s=id&511; for(let n=0;n<512;n++,s=(s+1)&511){ const e=tab.readUInt32LE(8*s); if(e===id){console.log('already at slot',s.toString(16));break;} if(e===0){ const w=Buffer.alloc(8); w.writeUInt32LE(id,0); w.writeUInt32LE(parseInt(ctorA,16),4);
  const r=await dbg({op:'write',addr:'0x'+(HT+8*s).toString(16),hex:w.toString('hex')}); console.log('slot',s.toString(16),'@',(HT+8*s).toString(16),r.ok); break; } }
