const [T,B]=process.argv.slice(2); const H={'X-Token':T,'Content-Type':'application/json'};
const dbg=async(q)=>(await fetch(B+'/api/debug?sync=1',{method:'POST',headers:H,body:JSON.stringify(q)})).json();
const g=async id=>parseInt((await dbg({op:'call',fn:'0x502b5bad',frame:[0xe0,20],regs:{d0:id}})).regs.d0,16);
const grp=(await dbg({op:'setting',setting:290,read:true})).setting.value;
const e4=Buffer.from((await dbg({op:'read',addr:'0x61b52980',size:4})).hex,'hex').readUInt32LE(0).toString(16);
console.log('  raw290',await g(290),'1019',await g(1019),'1024',await g(1024),'2001',await g(2001),'e22[4]',e4,'group',grp);
