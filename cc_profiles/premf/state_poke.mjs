import fs from 'node:fs';
const [T,B]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:'0x'+(a>>>0).toString(16),size:n})).hex,'hex');
const wr=async(a,b)=>{ for(let o=0;o<b.length;o+=256){ const r=await dbg({op:'write',addr:'0x'+(a+o).toString(16),hex:b.subarray(o,o+256).toString('hex')}); if(!r.ok) throw new Error(JSON.stringify(r)); } };
const BASE=0x603f91b8, HND=0x603f9200-BASE, IDX=0x603f9260-BASE;
const img=fs.readFileSync('premf_state.bin');
img.set(await rd(0x60f870c8,80),HND);                         // stock handlers 0..19
const codes=await rd(0x60f86fb0,35*8), old=await rd(0x60f87118,35*4);
const IGN=1, MENU=20, GOTO=21, DIAL=22, OK=23;
for(let k=0;k<35;k++){ const id=codes.readUInt32LE(8*k), x=codes.readUInt32LE(8*k+4);
  for(let c=0;c<4;c++) img[IDX+x*5+c]=old[x*4+c];
  let h=old[x*4+1];                                             // child 5 starts as Color Creator's column
  if(h===5) h=IGN;                                              // builder key passer -> ignore
  if(id===0x900e) h=MENU;
  if(id===0x9032) h=DIAL;
  if(id===0x900c) h=OK;
  img[IDX+x*5+4]=h;
}
// our own code list: the 35 stock codes plus the power switch (0x9033 as it moves; 0x9734, the power-off itself: the AF
// bar's handler 59 0x60cb7375 is PostEventToCA(14,3) and 0x0104, as premf_menu) and the mode dial (as the AF bar, handler 58 / 6:
// PostEventToCA(14,3), 0x0104 = premf_menu), ignored by SS_REC's four stock children (handler 1 returns 0, as an
// unlisted code; the caller 0x60bb43fa drops the dispatcher's result). notes/45 §22
const EXTRA=[[0x9033,MENU],[0x9030,MENU],[0x9734,MENU]], N=35+EXTRA.length, NCODES=0x603fa480, NIDX=0x603fa5b0;
const nc=Buffer.alloc(8*N); codes.copy(nc,0,0,35*8); const ni=Buffer.alloc(5*N); img.copy(ni,0,IDX,IDX+35*5);
EXTRA.forEach(([id,h],i)=>{ const x=35+i; nc.writeUInt32LE(id,8*x); nc.writeUInt32LE(x,8*x+4); for(let c=0;c<4;c++) ni[x*5+c]=IGN; ni[x*5+4]=h; });
if(NIDX+ni.length>0x603fa700 || NCODES+nc.length>NIDX) throw new Error('tables do not fit');
await wr(NCODES,nc); await wr(NIDX,ni);
img.writeUInt16LE(N,2); img.writeUInt16LE(N,6); img.writeUInt32LE(NIDX,8); img.writeUInt32LE(NCODES,16);
await wr(BASE,img);
const pt=(await rd(0x615e9970,4)).readUInt32LE(0); const m=await rd(pt,8); const tbl=m.readUInt32LE(4);
const cur=(await rd(tbl+4,4)).readUInt32LE(0); console.log('machine',pt.toString(16),'parent table',tbl.toString(16),'SS_REC entry',cur.toString(16));
if(cur!==0x60f871c4 && cur!==BASE) throw new Error('unexpected entry');
const w=Buffer.alloc(4); w.writeUInt32LE(BASE); await wr(tbl+4,w);
console.log('SS_REC ->', (await rd(tbl+4,4)).readUInt32LE(0).toString(16), '| row 5:', [...Array(35)].map((_,x)=>img[IDX+x*5+4]).join(','));
