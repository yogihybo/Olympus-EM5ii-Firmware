// packnone.mjs T B : the extra look packs switched on (packs.s, notes/56) with no such file on the card: nothing changes and the memory goes back.
import fs from 'node:fs';
const [T,B]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'},{block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json(),dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms)),rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),u32=async a=>(await rd(a,4)).readUInt32LE(0);
const half=async()=>{for(const action of ['down','up'])await post('/api/input?sync=1',{type:'key',id:'s1',action});await sleep(1500);},bits=async()=>(await rd(0xa1c15c3c,8)).toString('hex');
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}${ok?'':'  '+JSON.stringify(g)+' want '+JSON.stringify(w)}`);};
if(await u32(0xa1c18afc)===0)await half();const P=await u32(0xa1c18afc),B1=await u32(0xa1c18af4),B2=await u32(await u32(B1+S.big_ptr)+S.B_SS_ENT+4)-S2.wheel_enter;
const c0=await bits();await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5009}});await half();
chk('tried, and on',[await u32(B2+S2.pk_tried),await u32(B2+S2.pk_on)],[1,1]);chk('the table empty',(await rd(B2+S2.pk_tab+0x40000000,32)).equals(Buffer.alloc(32)),true);chk('the memory given back',await bits(),c0);
const g=(await dbg({op:'call',fn:N(0x603f8304),frame:[0,4],regs:{d0:3,d1:255}})).regs;chk('-1 slot 3: LOOKS.BIN',[g.a0>>>0,g.a1>>>0],[P,P+64+128]);
chk('running',(await (await fetch(B+'/api/status?after=-1',{headers:H})).json()).phase,'running');console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
