// premf_af_poke.mjs T B : PreMF as the AF mode list's sixth item (notes/45 §11), everything in patch space:
// premf_af.bin at 0x603fa700 (image lookup, GetString, the SCP cell, bar-screen icon and INFO hooks, the P-MF icons),
// jmps at the three hook sites, then the AF group's records / values and key 11's icon and label lists, copied.
import fs from 'node:fs';
const [T,B]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:'0x'+(a>>>0).toString(16),size:n})).hex,'hex');
const wr=async(a,b)=>{ const r=await dbg({op:'write',addr:'0x'+(a>>>0).toString(16),hex:b.toString('hex')}); if(!r.ok) throw new Error(JSON.stringify(r)); };
const AF=0x603fa700, bin=fs.readFileSync('premf_af.bin');
const sym=Object.fromEntries(fs.readFileSync(0,'utf8').trim().split('\n').map(l=>l.split(' ')).map(([a,,n])=>[n,parseInt(a,16)]));
const CELL=+(process.env.PMF_CELL||3301), ICON=+(process.env.PMF_ID||4400), LABEL=+(process.env.PMF_LABEL||3300);
await wr(AF,bin);
const jmp=async(at,to)=>{ const b=Buffer.alloc(5); b[0]=0xdc; b.writeInt32LE(to-at,1); await wr(at,b); };
await jmp(0x60bc57a3,sym.premf_img); await jmp(0x602d6bcd,sym.premf_get); await jmp(0x602d6c2e,sym.premf_set); await jmp(0x6047d4f0,sym.premf_lock); await jmp(0x6047e226,sym.premf_judge); await jmp(0x6076f662,sym.premf_mfs); await jmp(0x60bc57e0,sym.premf_str); await jmp(0x60cd8fa0,sym.premf_idx); await jmp(0x60c53a6c,sym.premf_lvcode);   // GetString: ours, then the L6 hook
let p=(AF+bin.length+15)&~15; const R=p, V=R+384, TA=V+24, TB=TA+72, TS=TB+72, CA=TS+72, CB=CA+72, SC=CB+72, END=SC+96;
const nr=Buffer.alloc(64); nr.writeUInt32LE(1,12);           // 290 = 0 (S-AF), 1019 = 0, 1024 = 0, flag 2001 = 1: PreMF
await wr(R,Buffer.concat([await rd(0x6039fa20,320),nr]));
// member row of 290 (0x6034671e: {u16 group, u16 member[16]}, 2000 ends the list): 290 290 1019 1024 -> + 2001 (our flag), 2000
const mr=Buffer.alloc(4); mr.writeUInt16LE(2001,0); mr.writeUInt16LE(2000,2); await wr(0x60346726,mr);
const v=Buffer.alloc(24); [0,1,2,3,5,9].forEach((x,i)=>v.writeUInt32LE(x,4*i)); await wr(V,v);
const row=(type,id)=>{ const b=Buffer.alloc(12); b.writeUInt32LE(9,0); b.writeUInt16LE(type,4); b.writeUInt16LE(id,6); b.writeUInt32LE(0x60f5ef74,8); return b; };
await wr(TA,Buffer.concat([await rd(0x60f61030,60),row(3,ICON)]));
await wr(TB,Buffer.concat([await rd(0x60f6106c,60),row(3,ICON)]));
await wr(TS,Buffer.concat([await rd(0x60f610a8,60),row(4,LABEL)]));
// setting 290's icon lists (0x60f6c6f4: {u16 290, u16 5, ptr A, ptr B}; the bar screen's top-left icon): + a value-9 row
await wr(CA,Buffer.concat([await rd(0x60f6c124,60),row(3,ICON)])); await wr(CB,Buffer.concat([await rd(0x60f6c160,60),row(3,ICON)]));
const e=await rd(0x60f6c6f4,12); e.writeUInt16LE(6,2); e.writeUInt32LE(CA,4); e.writeUInt32LE(CB,8); await wr(0x60f6c6f4,e);
// the SCP cell's short names (0x60f9f278, 7 rows, used by records {ptr, n 7}): + a value-9 row "P-MF"
await wr(SC,Buffer.concat([await rd(0x60f9f278,84),row(4,CELL)]));
const blk=await rd(0x60f9f400,0x100); let nrec=0;
for(let o=0;o+8<=blk.length;o+=4) if(blk.readUInt32LE(o)===0x60f9f278 && blk.readUInt32LE(o+4)===7){ blk.writeUInt32LE(SC,o); blk.writeUInt32LE(8,o+4); nrec++; }
await wr(0x60f9f400,blk);
// the SCP's AF Mode cell (image item descriptor 0x60ec3cc8: {u8 mode 2, u8 count 5, .., ptr list 0x60ec0b7c}, entries
// {0xffff, 0, 7, 0, 7, 0, image, 0}): our copy with a sixth entry, P-MF (image ICON+1); premf_idx picks it
const ent=Buffer.alloc(16); [0xffff,0,7,0,7,0,ICON+1,0].forEach((v,i)=>ent.writeUInt16LE(v,2*i));
await wr(sym.premf_scpl,Buffer.concat([await rd(0x60ec0b7c,80),ent]));
const sd=await rd(0x60ec3cc8,8); sd[1]=6; sd.writeUInt32LE(sym.premf_scpl,4); await wr(0x60ec3cc8,sd);
// the bar screen's top-left AF icon (descriptor 0x60f03204: {u8 mode 2, u8 count 5, .., ptr list 0x60f02608}): + P-MF
const ent2=Buffer.alloc(16); [0xffff,0,7,0,7,0,ICON,0].forEach((v,i)=>ent2.writeUInt16LE(v,2*i));
await wr(sym.premf_lvl,Buffer.concat([await rd(0x60f02608,80),ent2]));
const ld=await rd(0x60f03204,8); ld[1]=6; ld.writeUInt32LE(sym.premf_lvl,4); await wr(0x60f03204,ld);
// the same icon elsewhere, live view first (five more descriptors with the same five images): our list too
for(const a of [0x60e888d8,0x60e89194,0x60e8a5b8,0x60eb3504,0x60eb96b8]){ const x=await rd(a,8); if(x.readUInt16LE(0)!==0x0502) throw new Error('icon descriptor '+a.toString(16)); x[1]=6; x.writeUInt32LE(sym.premf_lvl,4); await wr(a,x); }
const d=await rd(0x603ad020,16); d.writeUInt32LE(R,4); d.writeUInt32LE(V,8); d.writeUInt16LE(384,12); await wr(0x603ad020,d);
const k=await rd(0x60f64184,52); k.writeUInt32LE(TA,4); k.writeUInt32LE(TB,8); k.writeUInt32LE(6,12); k.writeUInt32LE(TS,36); k.writeUInt32LE(6,40); await wr(0x60f64184,k);

console.log('scp records',nrec); console.log('af hooks', AF.toString(16), 'tables', R.toString(16), '..', END.toString(16));
