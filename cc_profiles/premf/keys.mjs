// keys.mjs TOKEN BASE key1 key2 ... : tap each key, waiting until om-emu has processed it; prints state after each.
const [T,B,...ks]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const send=async(id,action)=>fetch(B+'/api/input',{method:'POST',headers:H,body:JSON.stringify({type:'key',id,action})});
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
const settle=async(tok)=>{ for(let i=0;i<100;i++){ const s=await st(); const last=s.log_tail?.at(-1)?.record?.token; if(s.queue===0&&last===tok) return s; await sleep(200);} return st(); };
const dial=async(id,n)=>{ await fetch(B+'/api/input',{method:'POST',headers:H,body:JSON.stringify({type:'dial',id,detents:n})}); for(let i=0;i<50;i++){ const s=await st(); if(s.queue===0) break; await sleep(200);} await sleep(1000); };
for(const k of ks){ const m=/^(md|sd)([+-]\d+)$/.exec(k); if(m){ await dial(m[1]==='md'?'main':'sub',+m[2]); const s2=await st(); console.log(k.padEnd(6),'gui',s2.gui,s2.gui_name??'','panel',s2.panel); continue; } await send(k,'down'); await settle(`key ${k} down`); await sleep(300); await send(k,'up'); const s=await settle(`key ${k} up`); await sleep(800); const s2=await st(); console.log(k.padEnd(6),'gui',s2.gui,s2.gui_name??'','panel',s2.panel); }
