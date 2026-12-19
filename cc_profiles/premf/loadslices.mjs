// loadslices.mjs T B DIR : write the memload slices as the camera's batch would (commands.txt order), nothing else
import fs from 'node:fs';
const [T,B,DIR]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
for(const line of fs.readFileSync(DIR+'/commands.txt','utf8').trim().split('\n')){
  const [, , n, unc, len]=line.split(' '); const a=(parseInt(unc,16)&0x1fffffff|0x60000000)>>>0; const b=fs.readFileSync(DIR+'/'+n);
  if(b.length!==+len) throw new Error(n+' length');
  for(let o=0;o<b.length;o+=256){ const r=await (await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify({op:'write',addr:'0x'+(a+o).toString(16),hex:b.subarray(o,o+256).toString('hex')})})).json(); if(!r.ok) throw new Error(JSON.stringify(r)); }
  console.log('loaded',n,'at',a.toString(16),len);
}
