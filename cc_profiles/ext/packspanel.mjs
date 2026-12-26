// packspanel.mjs T B LOOKS.BIN PACKS [shots dir] : the extra look packs on the Color Creator wheel (notes/56) in om-emu, on packcards.mjs's card: the word for
// each rear-dial position, and the look info panel, which shows an extra pack's look but changes nothing there.
import fs from 'node:fs';
const [T,B,F,D,DIR]=process.argv.slice(2), H={'X-Token':T,'Content-Type':'application/json'};
const {block:S,block2:S2}=JSON.parse(fs.readFileSync(new URL('../../build/ext/symbols.json',import.meta.url)));
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q); if(r.ok===false) throw Error(JSON.stringify([q,r]).slice(0,300)); return r;};
const hx=a=>'0x'+(a>>>0).toString(16), N=a=>hx(a-0x10021020), sleep=ms=>new Promise(r=>setTimeout(r,ms));
const st=async()=>(await fetch(B+'/api/status?after=-1',{headers:H})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:hx(a),size:n})).hex,'hex'), u32=async a=>(await rd(a,4)).readUInt32LE(0);
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const key=async(id,ms=250)=>{for(const action of ['down','up']) await post('/api/input?sync=1',{type:'key',id,action}); await sleep(ms);};
const dial=async(id,detents)=>{await post('/api/input?sync=1',{type:'dial',id,detents});await sleep(250);}, slot=n=>dial('sub',-n), vivid=n=>dial('main',n); // the arrows are the panel's
let bad=0; const chk=(n,g,w)=>{const ok=JSON.stringify(g)===JSON.stringify(w);bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}${ok?'':'  '+JSON.stringify(g)+' want '+JSON.stringify(w)}`);};
const BLK=async()=>u32(0xa1c18af4), BIG=async()=>u32(await BLK()+S.big_ptr), B2=async()=>await u32(await BIG()+S.B_SS_ENT+4)-S2.wheel_enter; // the second block, by the enter hook it gave
const li=async s=>(await rd(await B2()+S2[s],4)).readInt32LE(0);
const open=async()=>{for(let k=0;k<4&&(await st()).gui!=='0x0202';k++) await key('exp',1200);};

// what the panel should say, from the file alone
const f=fs.readFileSync(F), s8=v=>v<<24>>24, sg=v=>v?(v>0?'+':'-')+Math.abs(v):'0';
const TINT=['Yellow','Orange','Vermilion','Red','Magenta','Violet','Blue','Azure','Cyan','Teal','Green','Lime'];
const tint=b=>{const c=b&15,v=s8(b)>>4;return c<12&&v&&Math.abs(v)<=5?`${TINT[c]} ${sg(v)}`:'Off';};
const tone=r=>[35,36,37].map(o=>r[32]===1&&Math.abs(s8(r[o]))<=7?sg(s8(r[o])):'0');
const grain=r=>['Off','Fine','Film'][r[24]]??'Off';
const sat=r=>[...Array(12).keys()].map(i=>{const v=r[44]===1?((r[38+(i>>1)]>>(i&1?4:0)&15)<<28>>28):0;return Math.abs(v)<=5?v:0;});
const p2=n=>String(n).padStart(2,'0'), name=r=>r.subarray(48,60).toString('latin1').replace(/\0.*$/,'');
const colour=(n,q=f)=>{const r=q.subarray(64*n,64*n+64), s=sat(r), sum=s.reduce((a,b)=>a+b,0), t=Math.floor((10*Math.abs(sum)+6)/12);
  const ab=(r[25]&0x81)===1?s8(r[26]):0, gm=(r[25]&0x81)===1?s8(r[27]):0;
  return {bars:s, text:[`${p2(n)}: ${name(r)}`,t?`${sum<0?'-':'+'}${(t/10).toFixed(1)}`:'0',grain(r),r[28]>=1&&r[28]<=3&&r[29]>=1&&r[29]<=5?`${['Bloom','Halation','Clarity'][r[28]-1]} ${r[29]}`:'Off',
    [ab&&`A-B ${sg(ab)}`,gm&&`G-M ${sg(gm)}`].filter(Boolean).join('  ')||'0',...tone(r),tint(r[62]),tint(r[61])]};};
// the built-in stocks: our table in cc_stub.s
const src=fs.readFileSync(new URL('../cc_stub.s',import.meta.url),'utf8').split('bw_table:')[1], bw=[...src.matchAll(/\.byte\s+([^\n]+)\n\s*\.ascii\s+"([^"]+)"/g)].slice(0,10);
const mono=n=>{const v=bw[n-1][1].split(',').map(Number), F={24:'Green',38:'None',58:'Yellow',96:'Red'};
  return {text:[`BW ${p2(n)}: ${bw[n-1][2].trimEnd()}`,F[v[0]],['Off','Fine','Film'][v[3]],...v.slice(4,7).map(sg),tint(v[8]),tint(v[7])]};};
const w=async i=>u32(await B2()+S2.li_w+4*i);
const text=async i=>{const p=await u32(await w(i)+0x9c), b=await rd(p,80);let t='';for(let k=0;k<40;k++){const c=b.readUInt16LE(2*k);if(!c)break;t+=String.fromCharCode(c);}return t;};
const shown=async i=>!!(await u32(await w(i)+16)&1); // GControl flags, bit 0
const rect=async i=>{const b=await rd(await w(i)+8,8);return [0,2,4,6].map(o=>b.readInt16LE(o));};
const panel=async(rows,bars)=>{const t=[(await text(S2.W_HEAD)).trimEnd()];for(let i=0;i<rows;i++)t.push(await text(S2.W_VAL+i));const o={text:t};
  if(bars){o.bars=[];for(let i=0;i<12;i++){const [,y,,h]=await rect(S2.W_BAR+i);o.bars.push(await shown(S2.W_BAR+i)?(y<144?h/5:-h/5):0);}}return o;};

const shot=async n=>{if(DIR)fs.writeFileSync(`${DIR}/${n}.png`,Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer()));};
const pack=k=>fs.readFileSync(`${D}/LOOKS_${k}.BIN`),opts=async()=>[await get(2287),await get(2288),await get(2289),await get(2290)];
await set(0x6f,21);await set(0x31,437);await set(437,6);if(await u32(0xa1c18afc)===0)await key('s1',2500);
const P=await u32(0xa1c18afc),b2=await B2(),tab=async()=>{const b=await rd(b2+S2.pk_tab+0x40000000,32);return [...Array(8).keys()].map(i=>b.readUInt32LE(4*i)?1:0).join('');};
// the wheel's word; the panel
await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5009}});await key('s1',2500);chk('the packs',await tab(),'01000011');
await set(617,2);await set(618,0);await open();if(await li('li_on'))await key('info');
const goV=async v=>{for(let k=0;k<9&&await get(618)!==v;k++)await vivid(await get(618)<v?1:-1);},goH=async h=>{for(let k=0;k<31&&await get(617)!==h;k++)await slot(await get(617)<h?1:-1);};
const W={'0':'Pack 0','-1':'Pack -1','-2':'Pack -2','-3':'Empty -3','-4':'B&W -4','1':'Pack +1','2':'Empty +2','3':'Empty +3'};
for(const v of [0,1,2,3,-1,-2,-3,-4]){await goV(v);chk(`the word at ${v}`,await text(S2.W_DR),W[v]);await shot(`word${v}`);}
await goV(0);await key('info');// a B&W look in a colour slot (M1's first three): the B&W rows; no weights of its own in this file, so no filter
const bwl=(n,q)=>{const r=q.subarray(64*n,64*n+64);if(r[0]+r[1]+r[2]===128)throw Error('weights: extend the test');return {text:[`BW ${p2(n)}: ${name(r).trimEnd()}`,'None',grain(r),...tone(r),tint(r[62]),tint(r[61])]};};
const sig=async()=>JSON.stringify(await li('li_mode')===2?await panel(7,0):await panel(9,1)),want=(n,q)=>{if(q[64*n+45]===1)return JSON.stringify(bwl(n,q));const c=colour(n,q);c.text[0]=c.text[0].trimEnd();return JSON.stringify({text:c.text,bars:c.bars});};
const FILE={'0':f,'1':pack('P1'),'-1':pack('M1'),'-2':pack('M2'),'-3':f,'2':f};
for(const [v,hs] of [[0,[2,5]],[-1,[1,3,8,14,20,29]],[-2,[1,5]],[1,[4,17]],[-3,[4]],[2,[4]]]){await goV(v);for(const h of hs){await goH(h);chk(`the panel at ${v} slot ${h}`,await sig(),want(h,FILE[v]));}
  chk(`  and ${v===-1||v===-2||v===1?'only to look at':'to change'}`,[await li('li_ro'),await shown(S2.W_MARK),await shown(S2.W_ARW)],v===-1||v===-2||v===1?[1,false,false]:[0,true,true]);await shot(`panel${v}`);}
await goV(-2);await goH(7);chk('past the last look of -2: no panel',await li('li_mode'),0);
// no key changes anything there, and LOOKS.BIN's looks stay as they are
const recs=async()=>{const r=[];for(let o=0;o<64+64*29;o+=960)r.push(await rd(P+o,Math.min(960,64+64*29-o)));return Buffer.concat(r).toString('hex');},r0=await recs();
await goV(-1);await goH(3);const s0=await sig();for(const k of ['down','right','up','up','right','down','left','right','ok'].slice(0,8))await key(k,400);
chk('the arrows change nothing at -1',[await sig()===s0,await recs()===r0,(await st()).gui,await get(617),await get(618),await li('gr_open')],[true,true,'0x0202',3,-1,0]);
// an edit of LOOKS.BIN's look 3 does not show at -1, and is still there at 0
await goV(0);await key('right',500);await key('down',400);await key('ok',600);const e=await sig();chk('at 0 a change is made',[e!==want(3,f),await recs()!==r0],[true,true]);await shot('edited0');
const r1=await recs();await goV(-1);chk('at -1: its own values',await sig(),want(3,pack('M1')));chk('  LOOKS.BIN\'s copy as edited',await recs()===r1,true);await shot('edited-1');await goV(0);chk('back at 0: the change',await sig()===e,true);
// an open list, then the rear dial: closed, nothing kept
await key('right',500);await key('down',400);await vivid(-1);chk('the dial closes an open list; nothing kept',[await li('gr_open'),await recs()===r1,await sig()===want(3,pack('M1'))],[0,true,true]);
await goV(0);await key('info');await key('ok',800);await dbg({op:'call',fn:N(0x60076c9d),frame:[0x80,28],regs:{d0:0x9192,d1:2,a0:0,a1:0x5001}});await key('s1',2000);
await open();await goV(-1);chk('off: the word as before',await text(S2.W_DR),'Color -1');
chk('running',(await st()).phase,'running');console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
