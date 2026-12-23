// dialcheck.mjs T B LOOKS.BIN [shots dir] : the two dials' words on the Color Creator wheel in om-emu (lookinfo.s li_dials, notes/53): "Look" and "Color" /
// "B&W" with a look, stock's pictures at slot 0, over dials, INFO, the panel's boxes, a half-press and the wheel closed and opened again.
import fs from 'node:fs';
const [T,B,F,DIR]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'},{block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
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
const shot=async n=>{if(DIR)fs.writeFileSync(`${DIR}/${n}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));};
const pics=async()=>{const p=await li('li_panel'),r=[];for(const id of [0x908,0x90a,0x909,0x7d0,0x90b,0x90c,0x90d]){const a=(await dbg({op:'call',fn:N(0x60bb9838),frame:[0xf0,24],regs:{a0:p,d0:id}})).regs.a0>>>0;r.push(a?await u32(a+16)&1:-1);}return r.join('');};
const say=async()=>[await pics(),await vis(S2.W_DF)?await text(S2.W_DF):'',await vis(S2.W_DR)?await text(S2.W_DR):''];
const ours=v=>['1100000','Look',v],stock=['1111111','','']   /* the dials' own icons first: always there */;
if(await li('li_on'))await key('info');
await goto(0,0);chk('slot 0: stock',await say(),stock);await shot('d0-slot0');
await dial('sub',-1);chk('slot 1: ours',[await get(617),...await say()],[1,...ours('Color 0')]);await shot('d1-look');
await dial('main',1);chk('rear dial +1',await say(),ours('Color +1'));for(const v of [0,-1,-2,-3]){await dial('main',-1);chk(`rear dial ${v}`,await say(),ours(v?`Color ${v}`:'Color 0'));}
await dial('main',-1);chk('-4: B&W',await say(),ours('B&W -4'));await shot('d2-bw');
await goto(11,-4);chk('B&W 11, no look: still ours',await say(),ours('B&W -4'));
await goto(0,-4);chk('slot 0 at -4: stock',await say(),stock);await goto(29,0);chk('slot 29',await say(),ours('Color 0'));
await goto(4,0);await key('info');chk('with the panel',await say(),ours('Color 0'));await shot('d3-panel');
await key('down','right');chk('with the grain list',await say(),ours('Color 0'));await key('left','down','down','down','right','up');chk('with a tone box',await say(),ours('Color 0'));await key('left','up','up','up');
await dial('sub',-1);await dial('sub',1);await key('info');chk('panel off',await say(),ours('Color 0'));
for(let i=0;i<15;i++)await post('/api/input?sync=1',{type:'dial',id:'sub',detents:i%2?2:-3});await sleep(500);{const h=await get(617);chk('after fast turns',await say(),h?ours('Color 0'):stock);}
await goto(4,0);await key('ok');await sleep(700);chk('OK closes',(await st()).gui,'0x0108');
for(let k=0;k<4&&(await st()).gui!=='0x0202';k++){await key('exp');await sleep(900);}chk('opened on a look: ours at once',await say(),ours('Color 0'));await sleep(1500);chk('and later',await say(),ours('Color 0'));
await goto(0,0);chk('and slot 0: stock',await say(),stock);await shot('d4-slot0-again');
chk('running',(await st()).phase,'running');console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
