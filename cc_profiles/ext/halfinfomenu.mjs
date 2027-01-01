// halfinfomenu.mjs T B [shots dir] : Custom Features' row Hide Info on Half-Press (id 2317, bits 0x60): name, Off / In Image Only / In All Screens, store (notes/62).
import fs from 'node:fs';
const [T,B,D]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const {block:S}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),u32=async a=>(await rd(a,4)).readUInt32LE(0);
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const prop=async i=>+(await dbg({op:'call',fn:N(0x60076bc6),frame:[0xc0,12],regs:{d0:i,d1:2,a0:0}})).regs.d0|0;
const key=async(id,ms=250)=>{for(const action of ['down','up'])await post('/api/input?sync=1',{type:'key',id,action});await sleep(ms);};
const frame=async n=>{if(D)fs.writeFileSync(`${D}/menu-${n}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));};
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}${ok?'':'  '+JSON.stringify(g)+' want '+JSON.stringify(w)}`);};
await set(0x6f,21);await set(0x31,437);await set(437,6);if(await u32(0xa1c18afc)===0)await key('s1',2500);
const menu=async()=>{await key('menu',1200);for(let i=0;i<5;i++)await key('down',400);await key('right',500);};
const down=async n=>{for(let i=0;i<n;i++)await key('down',300);};
// row 6, above Firmware, reads Off; the others are untouched
await menu();await down(5);
chk('row 6 by getter: Off',await get(2317),0);
chk('the other rows as before',await Promise.all([2287,2288,2289,2290,2291,2292,2298].map(get)),[1,0,0,0,0,0,0]);
// the row's name and help, in the second heap block's copies (cf_names/cf_helps there; ext_init builds them)
const B1=await u32(0xa1c18af4),B2=await u32(B1+S.big_ptr);
const name=async n=>(await rd(n,90)).toString('latin1').replace(/\0.*$/s,'');
chk('name',await name(await u32(B2+S.cf_names+5*12+8)),'Hide Info on Half-Press');
chk('help',await name(await u32(B2+S.cf_helps+5*12+8)),'Choose where a half-press\nhides info. Turn a dial\nto see the exposure.');
// each value by the keys, the other bits kept: the picker opens at the current one
const pick=async(way,n)=>{await key('right',600);await frame('picker');for(let i=0;i<n;i++)await key(way,400);await key('ok',700);};
for(const [name,way,n,v,p] of [['Image Only','down',1,1,0x5021],['All Screens','down',1,2,0x5041],['Image Only again','up',1,1,0x5021],['Off','up',1,0,0x5001],['All Screens from Off','down',2,2,0x5041],['Off from All Screens','up',2,0,0x5001]]){
  await pick(way,n);await frame('row-'+v);chk(name,[await get(2317),await prop(0x9192)],[v,p]);}
await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5041}});chk('bit 0x40 reads as All Screens',await get(2317),2);await set(2317,1);chk('a value replaces both bits',await prop(0x9192),0x5021);
await set(2288,0);await prop(0x9192);await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5001}});await set(2317,1);await set(2288,1);chk('beside another row',[await get(2317),await get(2288),await prop(0x9192)],[1,1,0x5023]);
await set(2288,0);await set(2317,0);
await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5011}});
chk('Reduce AF Hunting On: its row only',[await get(2317),await get(2298)],[0,1]);
await set(2317,1);chk('both On',[await get(2317),await get(2298),await prop(0x9192)],[1,1,0x5031]);
await set(2298,0);chk('Reduce AF Hunting Off leaves ours',[await get(2317),await prop(0x9192)],[1,0x5021]);
await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5001}});chk('all back',await prop(0x9192),0x5001);
chk('running',(await st()).phase,'running');
console.log(bad?`${bad} FAILED`:'ALL PASS');
process.exitCode=bad?1:0;
