// packscheck.mjs T B LOOKS.BIN PACKS [shots dir] : the extra look packs (packs.s, notes/56) in om-emu, on a card made by packcards.mjs (PACKS = its OUTDIR):
// which files are taken, every rear-dial position and slot through find_look, the colour stages, the names, switching on and off, a photo in work.
import fs from 'node:fs';
const [T,B,F,D,DIR]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'},{block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms)),st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>{const r=[];for(let o=0;o<n;o+=1024)r.push(Buffer.from((await dbg({op:'read',addr:hx(a+o),size:Math.min(1024,n-o)})).hex,'hex'));return Buffer.concat(r);};
const wr=async(a,b)=>{for(let o=0;o<b.length;o+=256)await dbg({op:'write',addr:hx(a+o),hex:b.subarray(o,o+256).toString('hex')});};
const u32=async a=>(await rd(a,4)).readUInt32LE(0),w32=(a,v)=>{const b=Buffer.alloc(4);b.writeUInt32LE(v>>>0);return wr(a,b);};
const call=async(fn,frame,regs)=>(await dbg({op:'call',fn:N(fn),frame,regs})).regs,get=async id=>+(await call(0x602d6bc4,[0,4],{d0:id})).d0|0,set=(id,v)=>call(0x602a6050,[0xc0,12],{d0:id,d1:v});
const key=async(...ks)=>{for(const id of ks){for(const action of ['down','up'])await post('/api/input?sync=1',{type:'key',id,action});await sleep(300);}},dial=async(id,detents)=>{await post('/api/input?sync=1',{type:'dial',id,detents});await sleep(300);};
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}${ok?'':'  '+JSON.stringify(g).slice(0,400)+' want '+JSON.stringify(w).slice(0,400)}`);};
const shot=async n=>{if(DIR)fs.writeFileSync(`${DIR}/${n}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));};
const option=async on=>{await call(0x60076c9d,[0x80,28],{d0:0x9192,d1:2,a0:0,a1:0x5001|(on?8:0)});},half=async()=>{await key('s1');await sleep(1500);};
await set(0x6f,21);await set(0x31,437);await set(437,6);if(await u32(0xa1c18afc)===0)await half();
const P=await u32(0xa1c18afc),B1=await u32(0xa1c18af4),B2=await u32(await u32(B1+S.big_ptr)+S.B_SS_ENT+4)-S2.wheel_enter,tab=B2+S2.pk_tab+0x40000000;
const table=async()=>{const b=await rd(tab,32);return [...Array(8).keys()].map(i=>b.readUInt32LE(4*i));},slots=async()=>{const b=await rd(0xa1c15c3c,8);let n=0;for(const x of b)for(let k=0;k<8;k++)n+=x>>k&1;return n;};
const file=fs.readFileSync(F),n=file.readUInt16LE(24),pack=k=>fs.readFileSync(`${D}/LOOKS_${k}.BIN`),POS={'-1':'M1','-2':'M2','1':'P1'};
const VIV=[-4,-3,-2,-1,0,1,2,3],look=async(h,v)=>{const r=await call(0x603f8304,[0,4],{d0:h,d1:v&255});return [r.a0>>>0,r.a1>>>0,r.d0>>>0];};
// what find_look must give: [pack, record] ; at[v] = the pack's address there, or none
const model=(h,v,at)=>{const p=at[v]??P,m=v===-4?10:at[v]?pack(POS[v]).readUInt16LE(24):n;return h===0||h>m?null:[p,(v===-4?P+6400:p+64)+64*(h-1)];};
const every=async at=>{const w=[];for(const v of VIV)for(const h of [...Array(32).keys()]){const g=await look(h,v),m=model(h,v,at);if(m?g[0]!==m[0]>>>0||g[1]!==m[1]>>>0||g[2]!==h-1:g[1]!==0)w.push([v,h,g.map(hx),m&&m.map(hx)]);}return w;};
const text=async a=>{const b=await rd(a,64);let t='';for(let k=0;k<32;k++){const c=b.readUInt16LE(2*k);if(!c)break;t+=String.fromCharCode(c);}return t;},str=async id=>text((await call(0x60bc57e0,[0x80,8],{d0:id})).a0>>>0);
const nm=(b,h)=>b.toString('latin1',112+64*(h-1),124+64*(h-1)).replace(/[ \0]+$/,''),live=async(h,v)=>{await set(617,h);await set(618,v);};
const main=async()=>Buffer.concat([await rd(P,file.length),await rd(P+6400,640)]),main0=await main();
// the colour stages (0x604e02c6) on a request of our own: the matrix, the hue records, the curves
const A=(await call(0x60023452,[0,4],{d0:16384})).a0>>>0,A2=(await call(0x60023452,[0,4],{d0:16384})).a0>>>0;if(!A||!A2)throw Error('no memory for the stages');
const stage=async(h,v)=>{const CTX=A,REQ=A+0x400,G=A2,O=A+0x1400,z=Buffer.alloc(0x3400),q=(o,x)=>z.writeUInt32LE(x>>>0,o),s=(o,x)=>z.writeInt16LE(x,0x400+o);q(4,REQ);q(8,G);q(12,O);q(48,9);q(56,0xffffffff);
  s(10,9);s(996,5184);s(998,3888);s(1000,5184);s(1002,3888);z[0x400+1074]=h;z[0x400+1075]=v&255;[160,-24,-8,-16,152,-8,-4,-20,152].forEach((x,i)=>s(1020+2*i,x));
  await wr(A,z);await wr(A2,Buffer.alloc(0x3000));await call(0x604e02c6,[0xf0,0x28],{a0:CTX});const o=await rd(O,0x2000),out=[o.subarray(88,108),o.subarray(676,968),o.subarray(4660,5172),o.subarray(5172,5212)];
  for(const k of [4644,4648,4652]){const p=o.readUInt32LE(k);out.push(p?await rd(p,512):Buffer.alloc(0));}return Buffer.concat(out).toString('hex');};
// off
await option(false);await half();chk('off: no pack in the table',await table(),Array(8).fill(0));chk('off: every position as 1.2.0',await every({}),[]);
const c0=await slots();const ref={};for(const h of [1,2,4,5,10,16,20,28,29])ref[h]=await stage(h,0);chk('off: the stages at -1 as at 0',await stage(2,-1),ref[2]);
await live(2,-1);chk('off: the name',await str(1270),nm(file,2));
// on: nothing before a half-press; not with a photo in work
await option(true);chk('on: not before a half-press',await table(),Array(8).fill(0));
const U=0xa1c29170,u0=await u32(U);await w32(U,1);await half();chk('on, a photo in work: it waits',[await table(),await li('pk_on')],[Array(8).fill(0),0]);await w32(U,u0);
await w32(P+3084,0x1234567);await half();const t=await table(),at={'-1':t[7],'-2':t[6],'1':t[1]};
chk('the next half-press: -1, -2 and +1; not the damaged, the missing or the too large file',t.map(x=>x>0),[false,true,false,false,false,false,true,true]);chk('one heap slot more',await slots(),c0+1);
for(const [v,k] of Object.entries(POS))chk(`${v}: ${k} byte for byte`,(await rd(at[v],pack(k).length)).equals(pack(k)),true);
chk("live view's tone curve is made anew",await u32(P+3084)!==0x1234567,true);
chk('every position and slot, 8 x 32',await every(at),[]);
// the stages: M1 is LOOKS.BIN in reverse
let k=0;for(const h of Object.keys(ref).map(Number)){const m=n+1-h;if(m>29)continue;k++;chk(`stages: -1 slot ${m} = 0 slot ${h}`,await stage(m,-1)===ref[h],true);}
chk('enough slots compared, and they differ',[k>=6,new Set(Object.values(ref)).size],[true,Object.keys(ref).length]);chk('stages: -2 slot 1 is not 0 slot 1',await stage(1,-2)===ref[1],false);
chk('stages: -3 (damaged) as 0; +2 (no file) as 0',[await stage(2,-3)===ref[2],await stage(2,2)===ref[2]],[true,true]);chk('stages: 0 as before',await stage(2,0)===ref[2],true);
// the names
for(const [h,v,w] of [[1,-1,'M1 look 1'],[29,-1,'M1 look 29'],[5,-2,'M2 look 5'],[3,1,'P1 look 3'],[3,0,nm(file,3)],[3,-3,nm(file,3)],[3,2,nm(file,3)]]){await live(h,v);chk(`name at ${v} slot ${h}`,[await str(1270),await str(2323)],[w,'@A07D@'+w]);}
await live(7,-2);const s7=await str(1270);await live(0,0);chk('past the last look of a pack: stock, as slot 0',s7,await str(1270));chk('another string still comes through',(await str(1259)).length>0,true);
// on the screen: the wheel, turned by the dials
await live(1,0);for(let i=0;i<4&&(await st()).gui!=='0x0202';i++){await key('exp');await sleep(900);}chk('the wheel is open',(await st()).gui,'0x0202');
for(const v of [0,-1,-2,-3,1]){for(let i=0;i<9&&await get(618)!==v;i++)await dial('main',await get(618)<v?1:-1);await sleep(400);chk(`the rear dial at ${v}`,await get(618),v);await shot(`wheel${v}`);}
await key('ok');await sleep(500);
// a photo on an extra pack
await live(4,-1);await post('/api/input?sync=1',{type:'key',id:'s1',action:'down'});await sleep(400);await key('s2');await post('/api/input?sync=1',{type:'key',id:'s1',action:'up'});await sleep(6000);await shot('after-photo');
chk('after a photo: running',(await st()).phase,'running');
const same=async()=>{const r=[(await main()).equals(main0)];for(const [v,k] of Object.entries(POS))r.push((await rd(at[v],pack(k).length)).equals(pack(k)));return r;};chk('LOOKS.BIN, the B&W stocks and the packs in memory unchanged',await same(),[true,true,true,true]);
// off and on again
await option(false);await half();chk('off again: the table empty, as 1.2.0',[await table(),await every({})],[Array(8).fill(0),[]]);await option(true);await half();chk('on again: the same packs, no more memory',[await table(),await slots()],[t,c0+1]);
for(const a of [A,A2])await call(0x60023491,[0,4],{a0:a});chk('running at the end',(await st()).phase,'running');
async function li(s){return (await rd(B2+S2[s],4)).readInt32LE(0);}
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
