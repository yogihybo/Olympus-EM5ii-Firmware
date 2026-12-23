// graincheck.mjs T B LOOKS.BIN : the grain list on the look info panel in om-emu (grain.s, notes/52): its keys, what reaches the records the engine
// reads, one slot at a time, waiting while a photo is in work (the pool's bits set by hand: om-emu runs no processing), and Default.
import fs from 'node:fs';
const [T,B,F]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'},{block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms)),st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'),u32=async a=>(await rd(a,4)).readUInt32LE(0),w32=(a,v)=>{const b=Buffer.alloc(4);b.writeUInt32LE(v>>>0);return dbg({op:'write',addr:hx(a),hex:b.toString('hex')});};
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0,set=(id,v)=>dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});
const key=async(...ks)=>{for(const id of ks){for(const action of ['down','up'])await post('/api/input?sync=1',{type:'key',id,action});await sleep(300);}},dial=async(id,detents)=>{await post('/api/input?sync=1',{type:'dial',id,detents});await sleep(300);};
let bad=0;const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}${ok?'':'  '+JSON.stringify(g)+' want '+JSON.stringify(w)}`);};
await set(0x6f,21);await set(0x31,437);await set(437,6);if(await u32(0xa1c18afc)===0){await key('s1');await sleep(2500);}
for(let k=0;k<4&&(await st()).gui!=='0x0202';k++){await key('exp');await sleep(900);}
const B2=await u32(await u32(await u32(0xa1c18af4)+S.big_ptr)+S.B_SS_ENT+4)-S2.wheel_enter,P=await u32(0xa1c18afc),li=async s=>(await rd(B2+S2[s],4)).readInt32LE(0);
const goto=async(h,v)=>{for(let k=0;k<12&&await get(618)!==v;k++)await dial('main',await get(618)<v?1:-1);for(let k=0;k<32&&await get(617)!==h;k++)await dial('sub',(h-await get(617)+30)%30<=15?-1:1);};
const text=async i=>{const b=await rd(await u32(await u32(B2+S2.li_w+4*i)+0x9c),40);let t='';for(let k=0;k<20;k++){const c=b.readUInt16LE(2*k);if(!c)break;t+=String.fromCharCode(c);}return t;};
const vis=async i=>await u32(await u32(B2+S2.li_w+4*i)+16)&1,colour=async i=>u32(await u32(B2+S2.li_w+4*i)+0x84);
const file=fs.readFileSync(F),pack=async()=>{const c=await rd(P+64,64*29),m=await rd(P+6400,640);return [...Array(29).keys()].map(i=>c[64*i+24]).concat([...Array(10).keys()].map(i=>m[64*i+24]));},all=async()=>Buffer.concat([await rd(P,64+64*32),await rd(P+6400,640)]);
const gv=async bw=>text(S2.W_VAL+(bw?1:1)),ui=async()=>[(await st()).gui,await li('gr_open'),await vis(S2.W_PF),await vis(S2.W_PT+3)];
if(!await li('li_on')){await goto(1,0);await key('info');}
await goto(4,0);await key('down');const first=await pack(),before=await all();
chk('the records as in the file',first.slice(0,29),[...Array(29).keys()].map(i=>file[64+64*i+24]));
chk('Classic Neg: Fine, the arrow shown, no list',[await gv(),await vis(S2.W_ARW),...(await ui())],['Fine',1,'0x0202',0,0,0]);
await key('up','down','left');chk('the arrows neither change the slot nor Vivid nor open it',[await get(617),await get(618),await li('gr_open')],[4,0,0]);
await key('right');chk('RIGHT opens it, on Default',[...(await ui()),await li('gr_pick'),await Promise.all([0,1,2,3].map(i=>text(S2.W_PT+i)))],['0x0202',1,1,1,0,['Default (Fine)','Off','Fine','Film']]);
await key('up');chk('UP stays on the first',await li('gr_pick'),0);await key('down','down','down','down');chk('DOWN stops at the last',await li('gr_pick'),3);
for(const k of ['left','menu','info']){await key(k);chk(`${k.toUpperCase()} leaves it: nothing changed, the panel and the wheel stay`,[...(await ui()),await li('li_mode'),await gv(),Buffer.compare(before,await all())],['0x0202',0,0,0,1,'Fine',0]);await key('right');}
await key('down','down','down','ok');
let want=first.slice();want[3]=2;chk('OK on Film: Film*, only that slot\'s byte written, the wheel still open',[await gv(),await colour(S2.W_VAL+1),await pack(),...(await ui())],['Film*',1,want,'0x0202',0,0,0]);
{const a=await all();let n=0;for(let i=0;i<a.length;i++)n+=a[i]!==before[i];chk('one byte of the pack changed',n,1);}
await goto(5,0);chk('the next slot is as it was',[await gv(),await get(617)],['Fine',5]);await goto(4,0);chk('back: Film*',await gv(),'Film*');
await key('right');chk('the list opens on the choice made, Default still names Fine',[await li('gr_pick'),await text(S2.W_PT)],[3,'Default (Fine)']);await dial('sub',-1);chk('a dial leaves the list and turns the wheel',[await li('gr_open'),await get(617)],[0,5]);
await goto(4,0);await key('right','up','up','ok');want[3]=0;chk('Off*',[await gv(),await colour(S2.W_VAL+1),await pack()],['Off*',1,want]);
// a photo in work: a unit of the pool in use, and the effects' 8 as in a burst on the camera
const U=0xa1c29170,K=0xa1c291ac,u0=await u32(U),k0=await u32(K);console.log('  the pool here: in use',hx(u0),'kept',hx(k0));
await w32(K,0xff0);await w32(U,0xff1);await key('right','down','ok');
chk('a photo in work: the choice (its own: no *) waits, the record untouched',[await gv(),await pack(),await li('gr_pend')],['Fine',want,1]);
await key('down','up');chk('still waiting on the next message',await li('gr_pend'),1);
await key('ok');await sleep(600);chk('the wheel closed with the choice waiting',[(await st()).gui,await li('gr_pend')],['0x0108',1]);
await w32(U,0xff0);await key('s1');chk('only the effects\' units still in use: it waits',[await pack(),await li('gr_pend')],[want,1]);
await w32(U,0);await key('s1');want[3]=1;chk('every unit free: written from live view',[await pack(),await li('gr_pend')],[want,0]);
await w32(U,u0);await w32(K,k0);
for(let k=0;k<4&&(await st()).gui!=='0x0202';k++){await key('exp');await sleep(900);}
chk('opened again: Fine, in yellow',[await gv(),await colour(S2.W_VAL+1)],['Fine',1]);
await key('right');chk('the look\'s own value is Default',await li('gr_pick'),0);await key('ok');want[3]=first[3];chk('Default: the look\'s own value back, no *',[await gv(),await pack()],['Fine',want]);
await goto(9,-4);await key('right','down','down','down','ok');want[29+8]=2;chk('B&W 09 Sepia Print: Film*, only its byte',[await gv(),await pack()],['Film*',want]);
await key('right','up','up','up','ok');want[37]=first[37];chk('and Default again: the pack byte for byte as loaded',[await pack(),Buffer.compare(before,await all())],[want,0]);
await goto(0,0);await key('right');chk('no look in the slot: the arrows are the wheel\'s again',[await li('gr_open'),await get(617)],[0,1]);
await key('info');await key('right');chk('the panel hidden: RIGHT turns the wheel',[await li('li_mode'),await get(617)],[0,2]);await key('info');
await key('right','down');await key('ok');await key('ok');chk('OK once for the list, once more for the wheel',(await st()).gui,'0x0108');
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
