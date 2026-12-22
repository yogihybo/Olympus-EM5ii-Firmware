// SPDX-License-Identifier: Apache-2.0
// boot_choice.mjs PIN FLAG [stock|blank] [million steps]: runs our own bootloader dump (firmware/, gitignored) from reset in
// om-emu's core, to see what stage 2 loads (notes/50). GO=1 goes on into the updater and prints its console.
// Skipped or faked: DRAM timing calibration, the bad-block table (identity), core 1 (reported idle). Reads files only.
import fs from 'node:fs';
import {fileURLToPath} from 'node:url';
const R=new URL('../om-emu/emu/src/core/',import.meta.url).href;
const M=await import(R+'mem.mjs'),C=await import(R+'cpu.mjs');
const [PIN,FLAG,MAIN='stock',MAXM='60']=process.argv.slice(2);
const F=fileURLToPath(new URL('../',import.meta.url));
const boot=fs.readFileSync(F+'firmware/em5ii_bootloader.byteswap.bin'),main=fs.readFileSync(F+'em5ii_4.1/00_0100_40300020.decoded.bin');
const hx=x=>'0x'+(x>>>0).toString(16);
M.initMemory(64<<20);
const D=M.DRAM_OFF;
M.addRegion({name:'dram_c',base:0x60000000,size:0x2000000,kind:M.K_RAM,off:D});
M.addRegion({name:'dram_u',base:0xa0000000,size:0x2000000,kind:M.K_RAM,off:D});
M.addRegion({name:'chip',base:0x47000000,size:0x10000,kind:M.K_RAM,off:D+0x2100000});
M.U8.set(boot.subarray(0,0x1000),D+0x2101000);M.markDirty(D+0x2100000,0x10000);
const reads=[];let n=0,cur=-1,nand={sel:0,seq:[]};
function page(p,dst){const o=p*2048;const b=Buffer.alloc(2048,0xff);
  if(o<boot.length)boot.copy(b,0,o,o+2048);
  else if(MAIN==='stock'&&o>=0x300000){const s=o-0x300020;if(s<0){main.copy(b,0x20,0,2048-0x20);b.fill(0,0,0x20);}else if(s<main.length)main.copy(b,0,s,Math.min(s+2048,main.length));}
  M.U8.set(b,D+(dst&0x1ffffff));M.markDirty(D+(dst&0x1ffffff),2048);M.invalidateRange?.(D+(dst&0x1ffffff),2048);
  const l=reads.at(-1);if(l&&l.p1+1===p)l.p1=p;else reads.push({p0:p,p1:p,dst,pc:C.R[C.PC]>>>0});}
const regs=new Map(),log=[];let t=0x3fffffff,pinReads=0,tog=0,skipped=0,iolog=[],lastw=[],irqs={},TICK=+(process.env.TICK||20000),con='',flagv=+FLAG?0x200:0;regs.set(0x98e00000,flagv);
const unk=new Map();
const pend=new Set();const lvlOf=i=>{const v=regs.get(0x99200000+4*i)??0;return v?31-Math.clz32(v):-1;};
const lineOf=L=>{for(const i of pend)if(lvlOf(i)===L)return i;return -1;};
const dev={read(a,w){a>>>=0;const pc=C.R[C.PC]>>>0;
  if(a>=0x99200200&&a<0x9920021c&&(a&3)===0){const i=lineOf((a-0x99200200)>>2);return i<0?0:(i+1)*4;}   // presented interrupt per level
  if(a>=0x8940&&a<=0x8958&&(a&3)===0){const L=(a-0x8940)>>2;return ((regs.get(a)??0)&0xff00)|(lineOf(L)>=0?0x10:0);}
  if(a===0x9b8002fc){pinReads++;log.push('pin 16 read = '+PIN+' at '+hx(pc));return +PIN?0x10:0;}
  if(a===0x99e00010||a===0x99e10010){tog^=1;return tog;}   // memory controller: ready bit follows each command
  if(a===0x9870001c)return 1;                        // UART: see below
  if(a===0x98d01104)return -1;                       // NAND done bits
  if(a===0x98d01194)return 0;                        // no ECC errors
  if(a===0x98d01804)return 0xe0;                     // NAND status: ready
  if(a===0x9c100004)return 1;                        // DMA done
  if(a===0x98e000a4)return 0;                        // power controller idle
  if(a===0x98900074){t=(t-50)&0x3fffffff;return t;}
  unk.set(a,(unk.get(a)||0)+1);
  return regs.get(a)??0;},
 write(a,v,w){a>>>=0;if(a===0x98d01800){nand={sel:v>>>0,seq:[]};return;}
  if(a===0x98d01804){nand.seq.push(v>>>0);if((nand.sel>>>27)===1&&nand.seq.length===3&&nand.seq[0]===0x01402001)page(nand.sel&0x7ffffff,nand.seq[1]);return;}
  if(a===0x98e00000&&regs.get(a)!==v)log.push('flag register '+hx(regs.get(a)??0)+' -> '+hx(v)+' at '+hx(C.R[C.PC]));
  if(process.env.IO&&n>864900&&((a>=0x99200000&&a<0x99400000)||(a>=0x98900000&&a<0x98901000)))iolog.push(hx(a)+'='+hx(v)+'@'+hx(C.R[C.PC]));
  if(a===0x99200310&&(v&1))pend.add(121);
  if(a===0x99200314&&(v&1))pend.delete(121);
  if(a===0x9890007c&&(v&1))pend.delete(58);
  lastw.push(hx(a)+'='+hx(v)+'@'+hx(C.R[C.PC]));if(lastw.length>40)lastw.shift();
  regs.set(a,v);}};
M.addRegion({name:'cpu',base:0,size:0x10000,kind:M.K_MMIO,dev});
M.addRegion({name:'idm',base:0x8ff00000,size:0x10000,kind:M.K_RAM,off:D+0x2200000});M.addRegion({name:'idm2',base:0x8fe00000,size:0x10000,kind:M.K_RAM,off:D+0x2210000});M.addRegion({name:'io',base:0x90000000,size:0x8000000,kind:M.K_MMIO,dev});
M.addRegion({name:'io9',base:0x98000000,size:0x8000000,kind:M.K_MMIO,dev});
C.resetCpu(0);C.R[C.PC]=0x47001010;
C.S.intc={level(){for(let L=0;L<7;L++)if(lineOf(L)>=0&&((regs.get(0x8940+4*L)??0)&0x100))return L;return -1;},held(){return false;},accepted(l){irqs[l]=(irqs[l]||0)+1;}};
const poll=()=>{if(n%TICK===0&&(regs.get(0x98900078)??0)&1)pend.add(58);if(pend.size&&(C.R[C.PSW]&0x800)&&C.S.intc.level()>=0)try{C.execInterrupt();}catch(e){}};
const marks={0x60001600:'stage 2 main',0x60000eef:'load call',0x60021020:'MAIN FIRMWARE ENTRY',0x6005cc7f:'STAGE 3 (UPDATER) ENTRY',0x60045d1b:'updater task starts',0x60045af0:'near DCOLYMP',0x60050900:'x'};
const ORCH=new Set([0x6005093d,0x60050942,0x60050947,0x6005094e,0x60050953,0x60050958,0x6005095d,0x60050962,0x60050967,0x60050970,0x60050975,0x6005097a,0x6005097f,0x60050991,0x6005099f,0x600509a6,0x600509b4,0x600509c2,0x600509d2,0x600509d9,0x600509e2,0x600509f0,0x600509fe,0x60050a03,0x60045b80]);let end='step limit';n=0;const max=+MAXM*1e6;
for(;n<max;n++){poll();const pc=C.R[C.PC]>>>0;
  if(pc===0x47001504){C.R[C.D0]=0;C.R[C.PC]=0x47001642;skipped++;continue;}   // DRAM timing calibration: straight to its ret
  if(pc===0x600612d5){C.R[C.PC]=0x6006130d;log.push('core 1 handshake skipped');continue;}
  if(pc===0x6005f507){M.st16(0x8ff00000,C.R[C.D0+1]);if(log.at(-1)!=='core 1 checked in'){log.push('core 1 checked in');M.st32(0x8ff00008,0x8ff0f000);M.st32(0x8ff0f000+332,0x8ff0f800);M.st32(0x8ff0f800,-1);}}
  if(ORCH.has(pc))log.push('init step '+hx(pc)+' @'+(n/1e6).toFixed(1)+'M');
  if(pc===0x600004ad){C.R[C.PC]=0x600004eb;continue;}   // bad-block remap: identity (the table's flash area isn't in the dump)
  if(pc===0x6005ce07){con+=String.fromCharCode(C.R[C.D0]&0xff);}
  if(pc===0x60045d18||pc===0x6005d08d)log.push((pc===0x6005d08d?'start task id ':'empty firmup call ')+(C.R[C.D0]&0xffff));
  if(marks[pc]){if(pc===0x60000eef)log.push(`load: flash ${hx(C.R[C.A0])} -> ${hx(C.R[C.A0+1])}, ${hx(C.R[C.D0+1])} B`);else if(log.at(-1)!==marks[pc])log.push(marks[pc]);
    if(pc===0x60021020){end='jumped to the main firmware';break;}
    if(pc===0x6005cc7f&&!process.env.GO){end='entered the updater (stage 3)';break;}}
  try{C.step();}catch(e){end='fault: '+(e.message??JSON.stringify(e))+' at '+hx(pc)+' '+JSON.stringify(e).slice(0,100);break;}}
console.log(`PIN=${PIN} FLAG=${FLAG} main=${MAIN}: ${end} after ${n} instructions; pc ${hx(C.R[C.PC])}`);
if(process.env.TAIL)console.log('    last reads:',reads.length,reads.slice(-12).map(r=>`${hx(0x40000000+r.p0*2048)}..${hx(0x40000000+r.p1*2048+2047)}->${hx(r.dst)}`).join('  '));
if(process.env.TAIL)console.log('    at 0x60021000:',Buffer.from(M.U8.subarray(D+0x21000,D+0x21040)).toString('hex'),'want',main.subarray(0,32).toString('hex'),'table',Buffer.from(M.U8.subarray(D+0x1b38980,D+0x1b389a0)).toString('hex'));
for(const l of log.slice(0,80))console.log('   ',l);
console.log('    flash read:',reads.slice(0,30).map(r=>`${hx(0x40000000+r.p0*2048)}..${hx(0x40000000+r.p1*2048+2047)}->${hx(r.dst)}`).join('  '));
if(process.env.UNK)console.log('    other io reads:',[...unk].sort((a,b)=>b[1]-a[1]).slice(0,25).map(([a,c])=>hx(a)+'x'+c).join(' '));
const has=(o,b)=>Buffer.compare(Buffer.from(M.U8.subarray(D+o,D+o+64)),b)===0;
console.log('    calibration calls skipped:',skipped);
console.log('    memory: updater at 0x60030000:',has(0x30000,boot.subarray(0x20000,0x20040)),'| main firmware at 0x60021020:',has(0x21020,main.subarray(0,64)));

if(process.env.GO){console.log('--- console'); console.log(con.slice(-3500));
 const h=new Map();for(let i=0;i<200000;i++){const p=C.R[C.PC]>>>0;h.set(p,(h.get(p)||0)+1);try{C.step();}catch(e){console.log('step fault',e.message);break;}}
 console.log('--- where it spins:',[...h].sort((a,b)=>b[1]-a[1]).slice(0,14).map(([a,c])=>hx(a)+'x'+c).join(' '),'PSW',hx(C.R[C.PSW]));}

if(process.env.IO)console.log('--- irq/timer writes',iolog.length,iolog.filter(x=>!/=0x0@/.test(x)).slice(0,120).join(' '));

console.log('--- interrupts taken per level',JSON.stringify(irqs));console.log('--- last io writes',lastw.slice(-16).join(' '));
