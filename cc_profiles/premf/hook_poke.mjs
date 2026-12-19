// hook_poke.mjs T B PREMF_HOOK_HEX : the GUI event filter's hook site 0x60bb43dc (`jmp hud_hook`) -> `jmp premf_hook` (om-emu RAM)
const [T,B,PH]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const SITE=0x60bb43dc, ph=parseInt(PH,16);
const cur=Buffer.from((await dbg({op:'read',addr:'0x60bb43dc',size:5})).hex,'hex');
if(cur[0]!==0xdc || ![0x60d94af0,ph].includes((cur.readInt32LE(1)+SITE)>>>0)) throw new Error('site '+cur.toString('hex'));
const j=Buffer.alloc(5); j[0]=0xdc; j.writeInt32LE(ph-SITE,1);
console.log('hook site -> premf_hook', PH, (await dbg({op:'write',addr:'0x60bb43dc',hex:j.toString('hex')})).ok);
