// halfinfoops.mjs T B series|timer|menu|lever|info [shots dir] : Hide Info on Half-Press (notes/62) in a series, with the 12 s self timer, with MENU pressed while S1 is
// held and just after it, with INFO pressed just after a half press on Image Only, and with the Fn lever down and MF there. Off and On in turn; the live view around the release must be Off's.
import fs from 'node:fs';
import zlib from 'node:zlib';
const [T,B,OP,D]=process.argv.slice(2),H={'X-Token':T,'Content-Type':'application/json'};
const post=async(p,q)=>(await fetch(B+p,{method:'POST',headers:H,body:JSON.stringify(q),signal:AbortSignal.timeout(60000)})).json();
const dbg=async q=>{const r=await post('/api/debug?sync=1',q);if(r.ok===false)throw Error(JSON.stringify([q,r]).slice(0,300));return r;};
const hx=a=>'0x'+(a>>>0).toString(16),N=a=>hx(a-0x10021020),sleep=ms=>new Promise(r=>setTimeout(r,ms));
const get=async id=>+(await dbg({op:'call',fn:N(0x602d6bc4),frame:[0,4],regs:{d0:id}})).regs.d0|0;
const set=async(id,v)=>{await dbg({op:'call',fn:N(0x602a6050),frame:[0xc0,12],regs:{d0:id,d1:v}});};
const press=(id,action)=>post('/api/input?sync=1',{type:'key',id,action}),key=async(id,ms=300)=>{await press(id,'down');await press(id,'up');await sleep(ms);};
const gui=async()=>(await(await fetch(B+'/api/status?after=-1',{headers:H})).json()).gui;
const pictures=async()=>(JSON.stringify(await(await fetch(B+'/api/card',{headers:H})).json()).match(/\w+\.JPG/gi)??[]).length;
const BAR=[156,372,574,410],bar=f=>{let n=0;for(let y=BAR[1];y<BAR[3];y++)for(let x=BAR[0];x<BAR[2];x++)n+=f.p[(y*f.w+x)*f.c+2]>150;return n>200;};
const blank=(f,[x0,y0,x1,y1])=>{const p=Buffer.from(f.p);for(let y=y0;y<y1;y++)p.fill(f.p.subarray(0,f.c),(y*f.w+x0)*f.c,(y*f.w+x1)*f.c);return {...f,p};},noBar=f=>blank(f,BAR),SECS=[672,205,718,250],   // SECS: the countdown's seconds
  LEFT=[640,440,714,472];   // the number of pictures left: a series takes as many as it takes
let bad=0;const chk=(n,ok,x='')=>{bad+=!ok;console.log(`[${ok?'PASS':'FAIL'}] ${n}  ${x}`);};
function raw(png){let o=8,w,h,c,d=[];while(o<png.length){const n=png.readUInt32BE(o),t=png.toString('latin1',o+4,o+8),b=png.subarray(o+8,o+8+n);if(t==='IHDR'){w=b.readUInt32BE(0);h=b.readUInt32BE(4);c={2:3,6:4,0:1}[b[9]];}if(t==='IDAT')d.push(b);o+=12+n;}
  const z=zlib.inflateSync(Buffer.concat(d)),s=w*c,p=Buffer.alloc(s*h);
  for(let y=0;y<h;y++){const f=z[y*(s+1)];for(let i=0;i<s;i++){const a=i<c?0:p[y*s+i-c],u=y?p[(y-1)*s+i]:0,k=i<c||!y?0:p[(y-1)*s+i-c],q=a+u-k,pa=Math.abs(q-a),pb=Math.abs(q-u),pc=Math.abs(q-k);
    p[y*s+i]=z[y*(s+1)+1+i]+[0,a,u,(a+u)>>1,pa<=pb&&pa<=pc?a:pb<=pc?u:k][f];}}
  return {w,h,c,p};}
const diff=(a,b)=>{let n=0,x0=1e9,y0=1e9,x1=-1,y1=-1;for(let i=0;i<a.w*a.h;i++){let e=0;for(let k=0;k<a.c;k++)e|=a.p[i*a.c+k]^b.p[i*b.c+k];if(e){n++;const x=i%a.w,y=i/a.w|0;x0=Math.min(x0,x);x1=Math.max(x1,x);y0=Math.min(y0,y);y1=Math.max(y1,y);}}return n?`${n} px in ${x0},${y0}-${x1},${y1}`:'';};
const snap=async n=>{const png=Buffer.from(await(await fetch(B+'/api/frame',{headers:H})).arrayBuffer());if(D)fs.writeFileSync(`${D}/${OP}-${n}.png`,png);return raw(png);};
const live=async()=>{for(let k=0;k<5&&await gui()!=='0x0108';k++)await key('menu',800);await sleep(1200);};
if(D)fs.mkdirSync(D,{recursive:true});
await key('s1',6500);await set(28,1);                       // the blocks are loaded by then
const NAMES=['Off','On'],f0={};
if(OP==='series'||OP==='timer'){
  // until the camera leaves state 3 (half-pressed), which a series' pictures and the countdown prolong, more so on a busy computer
  const u32=async a=>Buffer.from((await dbg({op:'read',addr:hx(a),size:4})).hex,'hex').readUInt32LE(0),free=async()=>{for(let k=0;k<200&&await u32(await u32(0x615e78dc)+48)===3;k++)await sleep(200);};
  // the drive by the camera's menu: Shooting Menu 1, last row, first row, the list's 4th (series H) or 9th (12 s)
  await key('menu',1200);await key('right',500);for(let k=0;k<6;k++)await key('down');await key('right',800);await key('right',800);
  for(let k=0;k<(OP==='series'?3:8);k++)await key('down');await key('ok',800);await live();await sleep(5000);   // for a few seconds after the menu live view shows more icons
  const [id,want]=OP==='series'?[912,1]:[87,12];chk(`the drive is ${OP}`,await get(id)===want&&await get(0)===(OP==='timer'?1:0)&&await gui()==='0x0108',`${await get(id)} ${await get(0)}`);
  for(const v of [0,1]){
    await set(2317,v);await sleep(900);const f={},n=await pictures();f.before=await snap(v+'-before');
    await press('s1','down');await sleep(500);await press('s2','down');await sleep(OP==='series'?900:150);await press('s2','up');await press('s1','up');
    if(OP==='series')await free();await sleep(1500);f.after=await snap(v+'-after');if(OP==='timer')await free();await sleep(3500);f.end=await snap(v+'-end');const got=await pictures()-n;
    chk(`${NAMES[v]}, ${OP}: ${OP==='series'?'more than one picture':'one picture'}`,OP==='series'?got>1:got===1,got);
    for(const [k,w] of [['before','before'],['after','1.5 s after letting go'],['end','at the end']]){if(OP==='series'&&k==='after')continue;   // the camera may still show the last picture then, with any value
      if(!v){f0[k]=f[k];continue;}
      // the camera counts as half-pressed all through the countdown and hides its own information: On hides our bar with it
      const cd=v===1&&OP==='timer'&&k==='after',s=q=>OP==='timer'&&k==='after'?blank(q,SECS):OP==='series'&&k==='end'?blank(q,LEFT):q,x=diff(s(f[k]),s(cd?noBar(f0[k]):f0[k]));chk(`${NAMES[v]}, ${OP}: ${w} as Off${cd?', without the bar, but for the seconds':''}`,!x,x);}
  }
}
// MENU does nothing while S1 is held, on the stock camera too (the lab); just after letting go it opens the menu
if(OP==='menu')for(const v of [0,1]){
  await set(2317,v);await sleep(900);await press('s1','down');await sleep(500);await key('menu',900);const g=await gui();
  await press('s1','up');await key('menu',900);const m=await gui();await live();await sleep(5000);const b=await snap(v+'-back');
  chk(`${NAMES[v]}: MENU ignored while held, open after letting go`,g==='0x0108'&&m!=='0x0108',`${g} ${m}`);if(!v)f0.back=b;else chk(`${NAMES[v]}: back from the menu: as Off`,!diff(b,f0.back),diff(b,f0.back));
}
// the camera keeps the readout for 5 s after a half press on Image Only: INFO changes the screen in that time too
if(OP==='info')for(const v of [0,1]){
  await set(2317,v);await set(28,0);await sleep(1500);await press('s1','down');await sleep(500);await press('s1','up');await sleep(500);
  await key('info',1200);const n=await get(28),a=await snap(v+'-info');await sleep(6000);const b=await snap(v+'-late');await set(28,0);await sleep(1500);await press('s1','down');await sleep(500);await press('s1','up');await sleep(500);await set(28,1);await sleep(900);const c=await snap(v+'-set');   // and a change without the key
  if(!v){f0.info=a;f0.late=b;f0.n=n;f0.set=c;chk('Off: INFO leaves Image Only',n!==0,n);continue;}
  chk(`${NAMES[v]}: INFO just after a half press shows the next screen, as Off`,n===f0.n&&!diff(a,f0.info),`${n} ${diff(a,f0.info)}`);chk(`${NAMES[v]}: 7 s later as Off`,!diff(b,f0.late),diff(b,f0.late));
  chk(`${NAMES[v]}: another screen set just after a half press: as Off`,!diff(c,f0.set),diff(c,f0.set));
}
if(OP==='lever'){
  await dbg({op:'call',fn:N(0x602a296d),frame:[0,4],regs:{d0:536,d1:1}});await sleep(1500);await set(537,1);
  for(const v of [0,1]){await set(2317,v);await sleep(900);const a=await snap(v+'-before');await press('s1','down');await sleep(700);const h=await snap(v+'-held');await press('s1','up');await sleep(1000);
    chk(`${NAMES[v]}, lever down, MF there: the bar before, ${v?'not':'and'} while held`,bar(a)&&bar(h)===!v,`${bar(a)} ${bar(h)}`);}
}
console.log(bad?`${bad} FAILED`:'ALL PASS');process.exitCode=bad?1:0;
