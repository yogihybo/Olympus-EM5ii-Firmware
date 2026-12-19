// emutest.mjs T B k1,k2,.. : taps keys in om-emu, prints the auto-release calls / flags after each, and checks our code region is unchanged (no image stores)
import {execFileSync} from 'node:child_process'; import fs from 'node:fs';
const [T,B='http://127.0.0.1:8765']=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async q=>{const r=await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)}); return r.json();};
const N=a=>'0x'+((a-0x10021020)>>>0).toString(16);
const rd=async(a,n)=>{const r=await dbg({op:'read',addr:'0x'+(a>>>0).toString(16),size:n}); if(!r.hex) throw Error(JSON.stringify(r)); return r.hex;};
const region=async()=>{let s='';for(let a=0x603f9000;a<0x603fc000;a+=512) s+=await rd(a,512); return s;};
const sy={}; for(const l of execFileSync('C:/msys64/opt/mn10300/bin/mn10300-elf-nm.exe',['premf_af.elf']).toString().split('\n')){const p=l.trim().split(/\s+/); if(p[2]) sy[p[2]]=parseInt(p[0],16);}
const names={0x60b939c5:'REL_ON',0x60b93bfb:'on-ok',0x60b93c2c:'REL_OFF',0x60b93c84:'off-ok',0x6076f662:'startMF',[sy.premf_drive]:'DRIVE'};
const before=await region();
await dbg({op:'probe',pcs:Object.keys(names).map(a=>N(+a)),mem:[]}); await dbg({op:'hits',limit:1000});
for(const k of process.argv[4].split(',')){
  const o=execFileSync('node',['keys.mjs',T,B,k],{timeout:60000}).toString().trim().split('\n').pop();
  const h=await dbg({op:'hits',limit:1000});
  console.log(o.padEnd(66),'|',(h.hits||[]).map(x=>names[(parseInt(x.pc)+0x10021020)>>>0]).join(' '),'| rel cached',await rd(0x61983c58,4),'unc',await rd(0xa1983c58,4),'fl',await rd(0xa1c18afa,1));
}
await dbg({op:'probe',pcs:[]});
const after=await region(); let n=0; for(let i=0;i<before.length;i+=2) if(before.substr(i,2)!==after.substr(i,2)){ if(n++<10) console.log('CHANGED',(0x603f9000+i/2).toString(16)); }
console.log('code region bytes changed:',n);
