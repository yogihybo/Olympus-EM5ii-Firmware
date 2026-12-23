// lookinfocheck.mjs T B LOOKS.BIN : every look's panel in om-emu against the file (notes/51): the texts the labels hold, and the 12 bars' rectangles.
// Then INFO, opening and closing over and over, and stock behaviour where the panel does not belong.
import fs from 'node:fs';
const [T,B,F]=process.argv.slice(2), H={'X-Token':T,'Content-Type':'application/json'};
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
const colour=n=>{const r=f.subarray(64*n,64*n+64), s=sat(r), sum=s.reduce((a,b)=>a+b,0), t=Math.floor((10*Math.abs(sum)+6)/12);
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

if((await st()).gui!=='0x0108'&&(await st()).gui!=='0x0202') throw Error('start from live view');
await set(0x6f,21);await set(0x31,437);await set(437,6);
if(await u32(0xa1c18afc)===0){await key('s1',2500);}
await open(); for(let k=0;k<8&&await get(618)!==0;k++) await vivid(await get(618)<0?1:-1);
for(let k=0;k<31&&await get(617)!==1;k++) await slot(1);
if(!await li('li_on')) await key('info');
let ok=0;
for(let n=1;n<=29;n++){ if(await get(617)!==n) throw Error('slot '+await get(617)+' not '+n);
  const g=await panel(9,1),c=colour(n),wnt={text:c.text,bars:c.bars}; if(JSON.stringify(g)===JSON.stringify(wnt)) ok++; else chk('colour '+n,g,wnt); await slot(1); }
chk('29 colour looks: names, values, bars',ok,29);
for(let k=0;k<8&&await get(618)!==-4;k++) await vivid(-1); // on slot 0 now
await slot(1); ok=0;
for(let n=1;n<=10;n++){ if(await get(617)!==n) throw Error('slot'); const g=await panel(7,0),c=mono(n); if(JSON.stringify(g)===JSON.stringify(c)) ok++; else chk('B&W '+n,g,c); await slot(1); }
chk('10 B&W stocks: names, values',ok,10);
chk('B&W slot 11: nothing shown, no hint',[await li('li_mode'),await li('li_have'),await shown(0),await shown(S2.W_HINT)],[0,0,false,false]);
await key('info');chk('INFO there does nothing',[(await st()).gui,await li('li_on')],['0x0202',1]);
await slot(-1);chk('back on slot 10: the panel again',[await li('li_mode'),await shown(0),await shown(S2.W_HINT)],[2,true,true]);
await key('info');chk('INFO hides it, the hint stays',[(await st()).gui,await li('li_mode'),await shown(0),await shown(S2.W_HINT)],['0x0202',0,false,true]);
await key('info');chk('and shows it again',[await li('li_mode'),await shown(0)],[2,true]);
// dials as fast as they come
for(let k=0;k<20;k++) await post('/api/input',{type:'dial',id:k%3?'main':'sub',detents:k%2?3:-5}); await sleep(4000);
chk('after 20 fast dial turns: running, still the wheel',[(await st()).phase,(await st()).gui],['running','0x0202']);
// over and over
const at=new Set(); for(let k=0;k<25;k++){ at.add(await w(0)); at.add(await w(S2.NWID-1)); await key(k%2?'menu':'ok',500); if((await st()).gui!=='0x0108'){chk('closed '+k,(await st()).gui,'0x0108');break;} await open(); if(k%5===4) await key('info'); }
chk('25 times closed and opened: running, widgets there',[(await st()).phase,(await st()).gui,(await rd(await w(0)+4,4)).readUInt32LE(0)],['running','0x0202',0x03108010]);
console.log('  the first and last widget were at',at.size,'addresses'); chk(`their memory is given back (25 x ${S2.NWID} labels)`,at.size<=8,true);
await key('s1',1500);chk('a half-press on the wheel',(await st()).phase,'running');
if((await st()).gui==='0x0202') await key('ok',800);
// another Multifunction screen in the same state: stock
// function 1 (383, panel 18) is served by the same state: its INFO does nothing in stock firmware (the same run on 1.2.0-alpha.1)
await set(437,1); await key('exp',1200); const on=await li('li_on'); await key('info',800);
chk('another function in state 0x0202: INFO is stock, our switch untouched',[(await rd(0x615f7730,2)).readUInt16LE(0),(await st()).gui,(await st()).panel,await li('li_on')],[383,'0x0202',18,on]);
await key('ok',900);
await set(437,6);
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
