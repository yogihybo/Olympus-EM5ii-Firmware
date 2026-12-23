// editcheck.mjs T B LOOKS.BIN [shots dir] : saturation, glow, WB shift, the tints and the B&W filter on the look info panel in om-emu (edit.s, notes/55):
// what each step writes, against a model of the records; the two parts; cancelling; every arrow; and all of it back to the file's bytes.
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
const s8=v=>v<<24>>24,sg=v=>(v>0?'+':'')+v,own=await all(),off=i=>i<29?64+64*i:64+64*32+64*(i-29),rec=async i=>(await all()).subarray(off(i),off(i)+64),orig=i=>own.subarray(off(i),off(i)+64);
const diff=async()=>{const a=await all(),r=[];for(let i=0;i<a.length;i++)if(a[i]!==own[i])r.push(i);return r;};
const plain=t=>t.replace(/@A[0-9A-F]{3}@/g,'>').replace(/[^\x20-\x7e]/g,'>').trimEnd(),box=async()=>plain(await text(S2.W_PT+1)),ownl=async()=>await vis(S2.W_PT+3)?await text(S2.W_PT+3):'',arrows=async()=>[await vis(S2.W_PT),await vis(S2.W_PT+2)],row=async k=>text(S2.W_VAL+k);
const sat=r=>[...Array(12).keys()].map(k=>r[44]===1?(r[38+(k>>1)]>>(k&1?4:0)&15)<<28>>28:0),clip=v=>Math.max(-5,Math.min(5,v)),avg=s=>{const u=s.reduce((a,b)=>a+b,0),t=Math.floor((10*Math.abs(u)+6)/12);return t?`${u<0?'-':'+'}${(t/10).toFixed(1)}`:'0';};
const press=async(k,n)=>{for(let i=0;i<n;i++)await key(k);},to=async n=>{for(let k=0;k<10&&await li('li_sel')!==n;k++)await key(await li('li_sel')<n?'down':'up');};
const bars=async()=>{const r=[];for(let i=0;i<12;i++){const w=await u32(B2+S2.li_w+4*(S2.W_BAR+i)),b=await rd(w+8,8),y=b.readInt16LE(2),h=b.readInt16LE(6);r.push(await vis(S2.W_BAR+i)?(y<144?h/5:-h/5):0);}return r;};
// saturation
await to(0);const s0=sat(orig(3)),lo=Math.min(...s0),hi=Math.max(...s0);
await key('right');chk('Saturation: the box, one part',[await box(),await li('tn_two'),await arrows()],[avg(s0),0,[1,1]]);
let s1=s0.map(v=>clip(v+1));await key('up');chk('UP: all 12 by one, the bars too',[sat(await rec(3)),await bars(),await box(),await row(0)],[s1,s1,`${avg(s1)} (${avg(s0)})`,`${avg(s1)}*`]);await shot('10-sat');
await press('up',4-lo);chk('up to all at +5: no arrow up',[sat(await rec(3)),await arrows()],[Array(12).fill(5),[0,1]]);await key('up');chk('and no further',sat(await rec(3)),Array(12).fill(5));
await press('down',5-lo);chk('back by as many: its own, clipped or not, no *',[sat(await rec(3)),await diff(),await box()],[s0,[],avg(s0)]);
await press('down',5+hi);chk('down to all at -5: no arrow down',[sat(await rec(3)),await arrows()],[Array(12).fill(-5),[1,0]]);await key('left');chk('LEFT: its own again',[await diff(),await li('gr_open'),await row(0)],[[],0,avg(s0)]);
await key('right','up','ok');await goto(5,0);chk('the next slot is as it was',await row(0),avg(sat(orig(4))));await goto(4,0);await key('right','up');s1=s0.map(v=>clip(v+2));chk('opened again: goes on from +1',sat(await rec(3)),s1);await key('menu');s1=s0.map(v=>clip(v+1));chk('MENU: +1 again',sat(await rec(3)),s1);
await key('right','down','ok');chk('and back to its own',await diff(),[]);
// glow
const gl=async i=>{const r=await rec(i);return [r[28],r[29],r[47]];};
await to(2);await key('right');chk('Glow, Off: one part, no arrow down',[await box(),await li('tn_two'),await arrows()],['Off',0,[1,0]]);await key('right');chk('RIGHT does nothing there',await li('tn_part'),0);
await key('up');chk('Bloom',[await box(),await gl(3),await ownl(),await row(2)],['Bloom >',[1,3,0],'(Off)','Bloom 3*']);await shot('11-glow');
await key('up');chk('Halation',[await box(),await gl(3)],['Halation >',[2,3,0]]);await key('up');chk('Clarity, the last',[await box(),await gl(3),await arrows()],['Clarity >',[3,3,0],[0,1]]);
await key('right');chk('RIGHT: its strength',[await box(),await li('tn_part'),await li('tn_two')],['Clarity 3',1,0]);await shot('12-strength');await press('up',2);chk('5 is the most',[await gl(3),await arrows()],[[3,5,0],[0,1]]);await press('down',4);chk('1 the least',[await gl(3),await arrows()],[[3,1,0],[1,0]]);
await key('left');chk('LEFT: back to the kind',[await box(),await li('gr_open'),await gl(3)],['Clarity >',2,[3,1,0]]);await key('left');chk('LEFT again leaves, as it was',[await li('gr_open'),await diff()],[0,[]]);
await key('right','up','right','up','ok');chk('OK keeps Bloom 4',[await gl(3),await row(2)],[[1,4,0],'Bloom 4*']);await key('right','down','ok');chk('Off: its own, byte for byte',[await row(2),await diff()],['Off',[]]);
await goto(14,0);chk('CineStill 800: Bloom 4 with a tint',await gl(13),[1,4,1]);await key('right','up');chk('Halation: plain (red)',await gl(13),[2,4,0]);await key('down');chk('Bloom again: with its tint',[await gl(13),await diff()],[[1,4,1],[]]);await key('ok');
// WB shift
const wb=async i=>{const r=await rec(i);return [r[25],s8(r[26]),s8(r[27])];};
await to(3);await key('right');chk('WB shift: A-B',[await box(),await li('tn_two')],['A-B -2 >',1]);await key('up');chk('A-B -1',[await wb(13),await box(),await ownl()],[[1,-1,0],'A-B -1 >','(A-B -2)']);
await key('right','up','up');chk('G-M +2',[await wb(13),await box(),await row(3)],[[1,-1,2],'G-M +2','A-B -1  G-M +2*']);await shot('13-wb');await press('up',5);chk('+7 is the most',[await wb(13),await arrows()],[[1,-1,7],[0,1]]);
await key('menu');chk('MENU: both as they were',[await wb(13),await diff()],[[1,-2,0],[]]);
await goto(4,0);await key('right');chk('a look without a shift',[await box(),await wb(3)],['A-B 0 >',[0,0,0]]);await press('down',7);chk('-7 is the least; the flag set',[await wb(3),await arrows()],[[1,-7,0],[1,0]]);await press('up',7);chk('0 again: its own bytes, flag and all',await diff(),[]);await key('ok');
// tints
const TN=['Yellow','Orange','Vermilion','Red','Magenta','Violet','Blue','Azure','Cyan','Teal','Green','Lime'],ti=async(i,o)=>{const b=(await rec(i))[o];return [b&15,s8(b)>>4];};
await to(7);await key('right');chk('Highlight tint: Magenta',[await box(),await li('li_gy'),await li('tn_top')<=300],['Magenta >',356,true]);
{const seen=[];for(let k=0;k<13;k++){await key('up');seen.push((await box()).replace(' >',''));}chk('UP: the 12 colours and Off, round',seen,[...TN.slice(5),'Off',...TN.slice(0,5)]);}chk('its own again after a round',await diff(),[]);
await key('up','right');chk('Violet, its strength',[await box(),await ti(3,62)],['Violet +1',[5,1]]);await shot('14-tint');await press('down',1);chk('0 is left out',await ti(3,62),[5,-1]);await press('down',5);chk('-5 the least',[await ti(3,62),await arrows()],[[5,-5],[1,0]]);await press('up',9);chk('+5 the most',[await ti(3,62),await arrows(),await ownl()],[[5,5],[0,1],'(Magenta +1)']);
await key('ok');chk('kept',await row(7),'Violet +5*');await to(8);chk('Shadow tint is the last row',[await li('li_sel'),await li('li_gy')],[8,384]);await key('down');chk('DOWN stays',await li('li_sel'),8);
await key('right','down');chk('Shadow tint',[await ti(3,61),await box()],[[8,1],'Cyan >']);await shot('15-shadow');await key('info');chk('INFO puts it back, the panel stays',[await ti(3,61),await li('li_mode')],[[9,1],1]);
await goto(2,0);await key('right');chk('a look without a tint',[await box(),await arrows()],['Off',[1,1]]);await key('up');chk('the first: strength 1',await ti(1,61),[0,await li('tn_st')]);await key('left');
await goto(4,0);await to(7);await key('right','right');await press('down',4);await key('left','down','ok');chk('all its own again',await diff(),[]);
// the B&W filter
await goto(9,-4);await to(0);const F9=[...orig(37).subarray(0,3)],MIX=[[38,76,14],[58,66,4],[24,94,10],[96,30,2]],NM=['None','Yellow','Green','Red'],n9=MIX.findIndex(m=>JSON.stringify(m)===JSON.stringify(F9)),mix=async()=>[...(await rec(37)).subarray(0,3)];
await key('right');chk('B&W 09: its filter',[await box(),n9>=0,await li('tn_two')],[NM[n9],true,0]);await press('down',n9);chk('None, the first',[await mix(),await arrows()],[MIX[0],[1,0]]);
for(let k=1;k<4;k++){await key('up');chk(NM[k],[await mix(),await box()],[MIX[k],k===n9?NM[k]:`${NM[k]} (${NM[n9]})`]);}await shot('16-filter');chk('Red the last',await arrows(),[0,1]);await key('left');chk('LEFT: its own',await diff(),[]);
// the rows from one layout to the other
await goto(4,0);await to(2);await goto(9,-4);chk('from Glow to a B&W stock: Grain',[await li('li_sel'),await li('li_gy'),await vis(S2.W_MARK)],[1,117,1]);await goto(4,0);
// waiting
const U=0xa1c29170,u0=await u32(U);await to(0);await w32(U,1);await key('right','up');chk('a photo in work: it waits, grey',[await diff(),await colour(S2.W_VAL),await li('gr_pend')],[[],25,1]);await w32(U,0);await key('up');chk('then both steps at once',[sat(await rec(3)),await colour(S2.W_VAL),await li('gr_pend')],[s0.map(v=>clip(v+2)),1,0]);await key('left');await w32(U,u0);
chk('the end: the pack byte for byte as loaded, running',[await diff(),(await st()).phase],[[],'running']);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
