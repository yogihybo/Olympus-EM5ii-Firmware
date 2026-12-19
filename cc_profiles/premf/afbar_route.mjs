// TEST: INFO in a given state -> our goto handler, by pointing that (code, child) entry at a handler slot holding premf_goto.
const [T,B,stateA]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const rd=async(a,n)=>Buffer.from((await dbg({op:'read',addr:'0x'+(a>>>0).toString(16),size:n})).hex,'hex');
const wr=async(a,b)=>{ const r=await dbg({op:'write',addr:'0x'+(a>>>0).toString(16),hex:b.toString('hex')}); if(!r.ok) throw new Error(JSON.stringify(r)); };
const st=parseInt(stateA,16), par=st>>8, ch=st&255;
const desc=(await rd(0x60f39ab4+4*(par-1),4)).readUInt32LE(0); const d=await rd(desc,32);
const n=d[0], nc=d.readUInt16LE(2), nh=d.readUInt16LE(4), idx=d.readUInt32LE(8), hnd=d.readUInt32LE(12), codes=d.readUInt32LE(16);
const cb=await rd(codes,8*nc); let x=-1; for(let k=0;k<nc;k++) if(cb.readUInt32LE(8*k)===0x9014) x=cb.readUInt32LE(8*k+4);
const cur=(await rd(idx+x*n+ch-1,1))[0]; console.log('parent',par,'desc',desc.toString(16),'children',n,'handlers',nh,'INFO idx',x,'-> handler',cur, (await rd(hnd+4*cur,4)).readUInt32LE(0).toString(16));
// find a handler slot already equal to an ignore stub to avoid touching shared ones: append past the table end instead is unsafe; so overwrite the entry's index to point at a free slot we create by copying the table
const old=await rd(hnd,4*nh); const nt=Buffer.alloc(4*(nh+1)); old.copy(nt); nt.writeUInt32LE(parseInt(process.env.PREMF_GOTO||"603f93b6",16),4*nh);
const NT=0x603f9400; await wr(NT,nt); const dd=Buffer.from(d); dd.writeUInt16LE(nh+1,4); dd.writeUInt32LE(NT,12); 
const ND=NT+nt.length+4; await wr(ND,dd); 
const ia=Buffer.from(await rd(idx,n*nc)); ia[x*n+ch-1]=nh; const NI=ND+32; await wr(NI,ia); dd.writeUInt32LE(NI,8); await wr(ND,dd);
const w=Buffer.alloc(4); w.writeUInt32LE(ND); await wr(0x60f39ab4+4*(par-1),w);
console.log('parent',par,'-> desc',ND.toString(16),'handlers',NT.toString(16),'(+premf_goto at',nh,') idx',NI.toString(16),'end',(NI+n*nc).toString(16));
