// packsmenu.mjs T B LOOKS.BIN PACKS [shots dir] : Custom Features' six rows (notes/49, 56) in om-emu, on packcards.mjs's card: all four switches by the keys,
// the page Extra Look Packs (packpage.s), and what its switch does: the packs load with the next half-press, and go again.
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
// the menu: six rows, four switches
chk('at first: Distance Bar on, the others off',await opts(),[1,0,0,0]);
const menu=async()=>{await key('menu',1200);for(let i=0;i<5;i++)await key('down',400);await key('right',500);},flip=async v=>{await key('right',600);await key(v?'down':'up',400);await key('ok',700);};
await menu();await shot('menu0');
await key('down',400);await flip(1);chk('row 2 on: Stacking',await opts(),[1,1,0,0]);await key('down',400);await flip(1);chk('row 3 on: Movie Time Limit',await opts(),[1,1,1,0]);
await key('down',400);await key('right',700);chk('Looks Pack: nothing to choose',await opts(),[1,1,1,0]);await shot('menu1');
// the page: its texts and which rows are grey, +3 .. -3
const page=async()=>{const t=await rd(b2+S2.pp_txt,72),g=await rd(b2+S2.pp_grey,16);return [...Array(6).keys()].map(i=>(g.readUInt16LE(2+2*i)?'~':'')+t.subarray(12*i,12*i+12).toString('latin1').replace(/\0.*$/s,''));},pn=async()=>(await st()).panel;
await key('down',400);await shot('menu3');await key('right',900);chk('row 5 opens its page',await pn(),219);chk('no pack is loaded yet',await page(),Array(6).fill('~Not loaded'));
await flip(1);await shot('menu4');chk('Use Rear Dial on',await opts(),[1,1,1,1]);for(const k of ['down','up'])await key(k,400);await flip(0);chk('every pack grey: the cursor stays on the switch',await opts(),[1,1,1,0]);await flip(1);chk('and on again',await opts(),[1,1,1,1]);await key('menu',700);
await key('ok',900);chk('OK opens the page too',await pn(),219);await key('menu',700);chk('MENU: back in Custom Features',await pn(),211);
for(let i=0;i<4;i++)await key('up',400);await flip(0);chk('row 1 off: Distance Bar',await opts(),[0,1,1,1]);await flip(1);await key('down',400);await flip(0);await key('down',400);await flip(0);chk('1 on, 2 and 3 off again',await opts(),[1,0,0,1]);
await key('menu',900);if((await st()).gui!=='0x0108')await key('menu',900);chk('back in live view',(await st()).gui,'0x0108');
chk('nothing is loaded yet',await tab(),'00000000');await key('s1',2500);chk('after a half-press: -1, -2, +1',await tab(),'01000011');
await key('menu',1200);await key('down',400);await key('down',400);await shot('menu5');await key('right',900);await shot('page');
chk('the page: what is known of each file',await page(),['~Not valid','~No file','32 looks','32 looks','5 looks','~Not valid']);
await key('down',400);await key('ok',600);chk('a pack\'s row: nothing to choose',await opts(),[1,0,0,1]);if(await pn()===211)await key('right',900);
for(let i=0;i<3;i++)await key('down',400);await shot('page-last');await key('down',400);await flip(0);chk('down from the last good pack: past grey -3 to the switch',await opts(),[1,0,0,0]);

chk('off again on the page',[await opts(),await page()],[[1,0,0,0],['~Not valid','~No file','32 looks','32 looks','5 looks','~Not valid']]);await key('menu',700);await key('menu',900);if((await st()).gui!=='0x0108')await key('menu',900);await key('s1',2000);
chk('the table is empty',await tab(),'00000000');
chk('running',(await st()).phase,'running');console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
