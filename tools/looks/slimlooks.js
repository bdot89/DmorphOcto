// Takes DMorph's looks out of the four spell tables and writes them as small files the helper reads when one is worn
// (helper/LookRows.h).   bun slimlooks.js <folder with the full tables> <folder with the server's own tables> <ItemDisplayInfo.dbc> <out>
// out\DBFilesClient\*.dbc (slim) and out\DMorph\Looks\*.lok. A look that isn't plain (one spell, one visual, one kit, known moulds) stays
// in the tables, and so does every row the server has or anything else still points at, and the highest number of each table
// (the game makes its number list that long).
const fs=require('fs'),path=require('path');
const [,,full,server,idi,out]=process.argv;
const load=(dir,n)=>{const b=fs.readFileSync(path.join(dir,n+'.dbc'));const r=b.readUInt32LE(4),c=b.readUInt32LE(8),s=b.readUInt32LE(12),t=b.readUInt32LE(16),st=20+r*s;if(b.toString('latin1',0,4)!=='WDBC'||s!==c*4||b.length!==st+t)throw new Error(n+': not a table');
  const u=new Uint32Array(b.buffer.slice(b.byteOffset+20,b.byteOffset+st)),m=new Map();for(let i=0;i<r;i++)m.set(u[i*c],i);if(m.size!==r)throw new Error(n+': a number twice');
  const str=o=>{let e=st+o;while(b[e])e++;return b.toString('latin1',st+o,e)};return{n,r,c,u,m,str,f:(i,k)=>u[i*c+k],max:[...m.keys()].reduce((a,x)=>Math.max(a,x),0)}};
const T=new Set();for(const a of[120,129,138,147])for(let i=0;i<8;i++)T.add(a+i);
const S=load(full,'Spell'),V=load(full,'SpellVisual'),K=load(full,'SpellVisualKit'),E=load(full,'SpellVisualEffectName');
if(S.c!==173||V.c!==16||K.c!==35||E.c!==5)throw new Error('unknown table shape');
const srv={};for(const n of['Spell','SpellVisual','SpellVisualKit','SpellVisualEffectName'])srv[n]=new Set(load(server,n).m.keys());
const count=(t,cols)=>{const m=new Map();for(let i=0;i<t.r;i++)for(const k of cols){const x=t.f(i,k);if(x&&x!==0xffffffff)m.set(x,(m.get(x)||0)+1)}return m};
const usesV=count(S,[115,116]),usesK=count(V,[...Array(15)].map((_,i)=>i+1)),I=load(path.dirname(idi),path.basename(idi,'.dbc')),itemV=count(I,[10]); // an item names a visual in column 10 (+0x28, read at 0x60D493)
// kit columns 3-13 are effects; the effect rows and kits other rows point at are found after the looks are known
const moulds=new Map(),kitMoulds=new Map(),looks=[],why={};let visualMould=null,effectMould=null;const no=w=>{why[w]=(why[w]||0)+1};
for(let i=0;i<S.r;i++){const id=S.f(i,0);if(id<950000)continue;if(srv.Spell.has(id)){no('server spell');continue}
  const v=S.f(i,115),vi=V.m.get(v);if(vi===undefined||S.f(i,116)||usesV.get(v)!==1||srv.SpellVisual.has(v)||itemV.has(v)){no('visual');continue}
  const k=V.f(vi,4),ki=K.m.get(k);if(ki===undefined||usesK.get(k)!==1||srv.SpellVisualKit.has(k)){no('kit');continue}
  if([id===S.max,v===V.max,k===K.max].some(Boolean)){no('highest number');continue}
  const vm=[];for(let c=0;c<16;c++)vm.push(c===0||c===4?0:V.f(vi,c));const vk=vm.join();if(visualMould===null)visualMould=vk;if(vk!==visualMould){no('other visual');continue}
  const fx=[],km=[0];let ok=true;for(let c=1;c<35;c++){const y=K.f(ki,c);if(y===0xfffffffe)ok=false;if(c>=3&&c<=13&&y&&y!==0xffffffff){const e=E.m.get(y);if(e===undefined||y===E.max){ok=false;break}const em=E.f(e,3)+','+E.f(e,4);if(effectMould===null)effectMould=em;if(em!==effectMould){ok=false;break}fx.push(y);km.push(0xfffffffe)}else km.push(y)}
  if(!ok){no('effects');continue}
  const name=S.str(S.f(i,120)),sm=[];for(let c=0;c<173;c++){if(c===0||c===115)sm.push(0);else if(T.has(c)){const x=S.str(S.f(i,c));sm.push(x===name?'\x01':x)}else sm.push(S.f(i,c))}
  const sk=sm.join('\x02'),kk=km.join();if(!moulds.has(sk))moulds.set(sk,{i:moulds.size,sm});if(!kitMoulds.has(kk))kitMoulds.set(kk,{i:kitMoulds.size,km});
  if(moulds.size>255||kitMoulds.size>255)throw new Error('too many moulds');looks.push({id,i,v,vi,k,ki,name,fx,m:moulds.get(sk).i,km:kitMoulds.get(kk).i})}
const goneS=new Set(looks.map(l=>l.i)),goneV=new Set(looks.map(l=>l.vi)),goneK=new Set(looks.map(l=>l.ki));
// whatever a row that stays points at (any column: missiles, areas, impact) stays as well
const need=new Set();for(const[t,g]of[[V,goneV],[K,goneK]])for(let i=0;i<t.r;i++)if(!g.has(i))for(let c=1;c<t.c;c++)need.add(t.f(i,c));
const goneE=new Set();for(const l of looks)for(const y of l.fx)if(!need.has(y)&&!srv.SpellVisualEffectName.has(y))goneE.add(E.m.get(y));
fs.mkdirSync(path.join(out,'DBFilesClient'),{recursive:true});fs.mkdirSync(path.join(out,'DMorph','Looks'),{recursive:true});
const slim=(t,gone,texts)=>{const n=t.r-gone.size,rows=Buffer.alloc(n*t.c*4),parts=['\0'],at=new Map([['',0]]);let size=1,w=0;for(let i=0;i<t.r;i++){if(gone.has(i))continue;for(let c=0;c<t.c;c++){let x=t.f(i,c);if(texts.has(c)){const s=t.str(x);let o=at.get(s);if(o===undefined){o=size;at.set(s,o);parts.push(s+'\0');size+=s.length+1}x=o}rows.writeUInt32LE(x,w);w+=4}}
  const h=Buffer.alloc(20);h.write('WDBC',0,'latin1');h.writeUInt32LE(n,4);h.writeUInt32LE(t.c,8);h.writeUInt32LE(t.c*4,12);h.writeUInt32LE(size,16);fs.writeFileSync(path.join(out,'DBFilesClient',t.n+'.dbc'),Buffer.concat([h,rows,Buffer.from(parts.join(''),'latin1')]));return[t.n,t.r,'->',n,'rows,',((20+n*t.c*4+size)/1048576).toFixed(1),'MB'].join(' ')};
console.log(slim(S,goneS,T));console.log(slim(V,goneV,new Set()));console.log(slim(K,goneK,new Set()));console.log(slim(E,goneE,new Set([1,2])));
const texts=()=>{const parts=['\0'],at=new Map([['',0]]);let size=1;return{put(s){let o=at.get(s);if(o===undefined){o=size;at.set(s,o);parts.push(s+'\0');size+=s.length+1}return o},buf:()=>Buffer.from(parts.join(''),'latin1')}};
const u32=a=>{const b=Buffer.alloc(a.length*4);a.forEach((x,i)=>b.writeUInt32LE(x>>>0,i*4));return b};
{const t=texts(),nums=[];for(const{sm}of moulds.values())sm.forEach((x,c)=>nums.push(T.has(c)?(x==='\x01'?0xffffffff:t.put(x)):x));nums.push(...visualMould.split(',').map(Number));for(const{km}of kitMoulds.values())nums.push(...km);nums.push(...effectMould.split(',').map(Number));const tb=t.buf();fs.writeFileSync(path.join(out,'DMorph','Looks','base.lok'),Buffer.concat([Buffer.from('LOKB'),u32([1,moulds.size,kitMoulds.size,tb.length]),u32(nums),tb]))}
looks.sort((a,b)=>a.id-b.id);let files=0,bytes=0;for(let a=0;a<looks.length;){const g=looks[a].id>>>10;let z=a;while(z<looks.length&&looks[z].id>>>10===g)z++;const t=texts(),L=Buffer.alloc((z-a)*24),F=[];
  for(let q=a;q<z;q++){const l=looks[q],o=(q-a)*24;[l.id,l.v,l.k,t.put(l.name),F.length/2].forEach((x,i)=>L.writeUInt32LE(x,o+i*4));L[o+20]=l.m;L[o+21]=l.km;L[o+22]=l.fx.length;for(const y of l.fx){const e=E.m.get(y),n=E.str(E.f(e,1)),f=E.str(E.f(e,2)),w=n.slice(2);if(n==='ew'+w&&f==='spells\\'+w+'.mdx')F.push(y,(t.put(w)|0x80000000)>>>0);else F.push(y,t.put(n+'\0'+f))}}
  const tb=t.buf(),b=Buffer.concat([Buffer.from('LOKG'),u32([1,z-a,F.length/2,tb.length]),L,u32(F),tb]);fs.writeFileSync(path.join(out,'DMorph','Looks',g+'.lok'),b);files++;bytes+=b.length;a=z}
console.log(looks.length,'looks in',files,'files,',(bytes/1048576).toFixed(1),'MB |',moulds.size,'spell moulds,',kitMoulds.size,'kit moulds | left in the tables:',JSON.stringify(why));
// every number a row that stays points at must still be there, if it was
const left={V:0,K:0,E:0},look=(w,t,gone,x)=>{const i=t.m.get(x);if(i!==undefined&&gone.has(i))left[w]++};
for(let i=0;i<S.r;i++)if(!goneS.has(i))for(const c of[115,116])look("V",V,goneV,S.f(i,c));for(const v of itemV.keys())look("V",V,goneV,v);
for(let i=0;i<V.r;i++)if(!goneV.has(i))for(let c=1;c<16;c++){look("K",K,goneK,V.f(i,c));look("E",E,goneE,V.f(i,c))}for(let i=0;i<K.r;i++)if(!goneK.has(i))for(let c=3;c<=13;c++)look("E",E,goneE,K.f(i,c));
console.log("rows that stay but point at a look:",JSON.stringify(left));if(left.V||left.E)throw new Error("a row that stays lost what it points at");
