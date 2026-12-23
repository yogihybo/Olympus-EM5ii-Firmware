// tonecheck.mjs T B LOOKS.BIN [shots dir] : highlights, midtones and shadows on the look info panel in om-emu (edit.s, notes/53): the rows, the box, what
// reaches the records at every step, cancelling, waiting while a photo is in work (pool bits set by hand), and the live view key (P + 3084).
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
if(!await li('li_on')){await goto(1,0);await key('info');}
await goto(4,0);const before=await all(),KEY=P+3084;
const s8=v=>v<<24>>24,rec=(b,i)=>i<29?64+64*i:64+64*32+64*(i-29),tn=async i=>{const b=await all(),o=rec(b,i);return [35,36,37].map(k=>s8(b[o+k]));};
const diff=async()=>{const a=await all(),r=[];for(let i=0;i<a.length;i++)if(a[i]!==before[i])r.push(i);return r;};
const sg=v=>(v>0?'+':'')+v;
const val=async()=>[await text(S2.W_PT),await text(S2.W_PT+1),await text(S2.W_PT+2)],vis3=async()=>[await vis(S2.W_PT),await vis(S2.W_PT+1),await vis(S2.W_PT+2)];
const row=async(bw,k)=>text(S2.W_VAL+(bw?2:4)+k),gui=async()=>(await st()).gui;
const own=await tn(3);chk('Classic Neg as in the file',own,[4,1,-2]);
chk('the bar starts on Saturation',[await li('li_sel'),await li('li_gy')],[0,89]);
await key('up');chk('UP there stays',await li('li_sel'),0);await key('down','down','down','down');chk('DOWN: Highlights, after Grain, Glow and WB',[await li('li_sel'),await li('li_gy'),await vis(S2.W_MARK),await vis(S2.W_ARW)],[4,266,1,1]);await shot('1-highlights');
await key('down','down');chk('Shadows',[await li('li_sel'),await li('li_gy')],[6,322]);await key('up','up');chk('the wheel has not moved, nothing written',[await get(617),await get(618),await diff()],[4,0,[]]);
await key('right');chk('RIGHT: the box, on +4',[await gui(),await li('gr_open'),(await val())[1],await vis3(),await vis(S2.W_PF),await vis(S2.W_ARW)],['0x0202',2,'+4',[1,1,1],1,0]);
await w32(KEY,0x1234);await shot('2-box');
await key('up');chk('UP: +5*, written, live view told',[(await val())[1],await row(0,0),await tn(3),(await u32(KEY))>>>0],['+5 (+4)','+5*',[5,1,-2],0xffffffff]);
await key('up','up','up','up');chk('stops at +7, no arrow up',[(await val())[1],await tn(3),await vis3()],['+7 (+4)',[7,1,-2],[0,1,1]]);await shot('3-top');
await key('down','down','down');chk('back on its own +4: no *',[(await val())[1],await tn(3),await diff()],['+4',own,[]]);
await key('down','ok');chk('OK keeps +3*',[await gui(),await li('gr_open'),await row(0,0),await tn(3),(await diff()).length,await vis(S2.W_PF),await vis(S2.W_ARW)],['0x0202',0,'+3*',[3,1,-2],1,0,1]);await shot('4-kept');
for(const k of ['left','menu','info']){await key('right','down','down');const mid=await tn(3);await key(k);chk(`${k.toUpperCase()} puts +3 back`,[mid,await tn(3),await gui(),await li('gr_open'),await li('li_mode'),await row(0,0)],[[1,1,-2],[3,1,-2],'0x0202',0,1,'+3*']);}
await key('right','down');await dial('sub',-1);chk('a dial puts it back too and turns the wheel',[await li('gr_open'),await get(617),await tn(3)],[0,5,[3,1,-2]]);
chk('the next slot is as it was',[await row(0,0),await tn(4)],['0',[0,-1,-1]]);await goto(4,0);chk('back: +3*',await row(0,0),'+3*');
await key('down','right');for(let k=0;k<9;k++)await key('down');chk('Midtones: down to -7, no arrow down',[(await val())[1],await tn(3),await vis3()],['-7 (+1)',[3,-7,-2],[1,1,0]]);await key('ok');
await key('right');chk('opened again: still tells its own +1',(await val())[1],'-7 (+1)');await key('left');
await key('down','right','up');await shot('7-shadows');await key('ok');chk('Shadows -1*',[await row(0,2),await tn(3)],['-1*',[3,-7,-1]]);
await key('up','up','up','up','up','right');await shot('6-list');chk('the grain list still opens on its row',[await li('li_sel'),await li('gr_open'),await vis(S2.W_PT+3)],[1,1,1]);await key('down','down','down','ok');chk('grain and tones side by side',[await tn(3),(await pack())[3],(await diff()).length],[[3,-7,-1],2,4]);
// waiting
const U=0xa1c29170,u0=await u32(U);await key('down','down','down');await w32(U,1);await key('right','up');
chk('a photo in work: +4 waits (its own value: no *)',[(await val())[1],await tn(3),await li('gr_pend')],['+4',[3,-7,-1],1]);await key('up');chk('+5*, grey',[(await val())[1],await colour(S2.W_VAL+4),await tn(3)],['+5 (+4)',25,[3,-7,-1]]);
await key('ok');await key('ok');await sleep(600);chk('the wheel closed, still waiting',[await gui(),await li('gr_pend')],['0x0108',1]);await w32(U,0);await key('s1');chk('then written from live view',[await tn(3),await li('gr_pend')],[[5,-7,-1],0]);await w32(U,u0);
for(let k=0;k<4&&await gui()!=='0x0202';k++){await key('exp');await sleep(900);}
chk('opened again: the row kept, +5* in yellow',[await li('li_sel'),await row(0,0),await colour(S2.W_VAL+4)],[4,'+5*',1]);
// B&W
await goto(9,-4);const bw=await tn(37);await key('right','up');chk('B&W 09: highlights up by one',[(await tn(37))[0],(await val())[1],await li('li_gy')],[bw[0]+1,`${sg(bw[0]+1)} (${sg(bw[0])})`,151]);await shot('5-bw');await key('left');chk('and back',await tn(37),bw);
await goto(4,0);
// all the way back
await key('right','down','ok','down','right');for(let k=0;k<8;k++)await key('up');await key('ok','down','right','down','ok','up','up','up','up','up','right','up','up','up','ok');chk('every value its own again: the pack byte for byte as loaded',[await tn(3),await diff()],[own,[]]);
// a record without tones
const o=B2+S2.want_rec+64*4+32;await dbg({op:'write',addr:hx(o),hex:'00'});await goto(5,0);await key('down','down','down','right');chk('an old record without tones: RIGHT does nothing',[await li('gr_open'),await gui()],[0,'0x0202']);await dbg({op:'write',addr:hx(o),hex:'01'});
await goto(0,0);await key('right');chk('no look: the arrows are the wheel\'s',[await get(617),await li('gr_open')],[1,0]);
chk('running',(await st()).phase,'running');
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
