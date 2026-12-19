// mkslices.mjs T B OUTDIR : the Preset MF prototype as camera memload slices (notes/45 §22), taken from an om-emu that
// ran setup.sh, each image sector checked against the flashed L6n main (only our bytes may differ). Writes OUTDIR/<name>.
import fs from 'node:fs';
const [T,B,OUT]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async q=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const rd=async(a,n)=>{ let out=[]; for(let o=0;o<n;o+=512){ const r=await dbg({op:'read',addr:'0x'+(a+o).toString(16),size:Math.min(512,n-o)}); out.push(Buffer.from(r.hex,'hex')); } return Buffer.concat(out); };
const IMG=fs.readFileSync(new URL('../../build/L6n-ph2/main.decoded.bin',import.meta.url)), BASE=0x60021020;
const file=(a,n)=>IMG.subarray(a-BASE,a-BASE+n);
// the hash slot that now holds 0x60f0
const HT=0x60df49c8, ht=await rd(HT,4096); let hs=-1; for(let s=0;s<512;s++) if(ht.readUInt32LE(8*s)===0x60f0) hs=HT+8*s;
if(hs<0) throw new Error('0x60f0 not registered');
// our edits to the image: [address, length] windows that may differ from the flashed L6n main
const W=[
 [hs,8],                                  // object factory: {0x60f0, premf_ctor}
 [0x60df5d88,4],                          // panel jump table slot 240 -> premf_case
 [0x60f39ab8,4],[0x60f39ac0,4],           // GUI parents 2 (SS_REC) and 4 (the AF bar's route copy)
 [0x60d94e46,4],[0x60d94e61,4],           // render's two colour calls -> premf_colour
 [0x603ad020,16],                         // the AF group descriptor -> our records / values
 [0x60f64184,52],                         // key 11's icon and label lists
 [0x60f6c6f4,12],                         // setting 290's icon lists
 [0x60f9f400,0x100],                      // SCP short-name records -> our list (their ptr / count words)
 [0x60ec3cc8,8],[0x60f03204,8],           // the SCP cell and top-left icon descriptors
  [0x60346726,4],                         // 290's member row: + 2001 (our flag), 2000
 [0x602d6bcd,5],[0x602d6c2e,5],          // jmps: the getter and setter wrappers -> premf_get / premf_set
 [0x6076f662,5],                         // jmp: startMFsetting -> premf_mfs (not on our screen)
 [0x6047d4f0,5],[0x6047e226,5],          // jmps: the focus snapshot's lock byte -> premf_lock, the release judgement -> premf_judge
 [0x60e888d8,8],[0x60e89194,8],[0x60e8a5b8,8],[0x60eb3504,8],[0x60eb96b8,8],   // the live-view AF icon descriptors
 [0x60bc57a3,5],[0x60bc57e0,5],[0x60cd8fa0,5],[0x60c53a6c,5],   // jmps: image lookup, GetString, set-index, icon code
];
const HOOK=[0x60bb43dd,4];                // the GUI event filter's hook site -> premf_ev: loaded last
// name, sector start, length, the byte windows allowed to differ: the gap first (our code), then each edited sector
// (data before code jumps), the hook site last
const sec=a=>(a&~511)>>>0, bySec=new Map();
for(const w of W){ const k=sec(w[0]); if(sec(w[0]+w[1]-1)!==k) throw new Error('window spans sectors '+w[0].toString(16)); (bySec.get(k)??bySec.set(k,[]).get(k)).push(w); }
if(bySec.has(sec(HOOK[0]))) throw new Error('hook sector shared');
const S=[['PA',0x603f9000,5120,null],['PG',0x603fa400,5120,null],['PH',0x603fb800,2048,null]];
let i=0; for(const [k,ws] of bySec) S.push(['Q'+'0123456789ABCDEFGHIJKLMNOPQRSTUV'[i++],k,512,ws]);
S.push(['PF',sec(HOOK[0]),512,[HOOK]]);
const secs=new Set(); fs.mkdirSync(OUT,{recursive:true}); const cmds=[];
for(const [n,a,len,win] of S){
  for(let o=0;o<len;o+=512){ if(secs.has(a+o)) throw new Error('sector twice '+(a+o).toString(16)); secs.add(a+o); }
  const ram=await rd(a,len), img=file(a,len), d=[]; for(let i=0;i<len;i++) if(ram[i]!==img[i]) d.push(a+i);
  if(win){ const bad=d.filter(x=>!win.some(([w,l])=>x>=w&&x<w+l)); if(bad.length) throw new Error(n+': bytes outside our windows '+bad.map(x=>x.toString(16)).join(' ')); }
  else { if(a<0x603f8800||a+len>0x60411000) throw new Error('not in the gap'); if(!img.every(b=>b===0xff)) throw new Error(n+': image not blank');
    const end=0x603fb800+2048; if(a===0x603fb800 && (await rd(end,512)).some(b=>b!==0xff)) throw new Error('our bytes run past PH'); }
  fs.writeFileSync(OUT+'/'+n,ram); const unc=((a&0x1fffffff)|0xa0000000)>>>0;
  const c=`file memload ${n} ${unc.toString(16)} ${len}`; if(c.length>30) throw new Error('long '+c); cmds.push(c);
  console.log(n, a.toString(16), len, d.length+' B differ', win? d.length? d[0].toString(16)+'..'+d.at(-1).toString(16):'' : '(gap)');
}
fs.writeFileSync(OUT+'/commands.txt',cmds.join('\n')+'\n'); console.log(cmds.map(c=>'"'+c+'"').join(' '));
