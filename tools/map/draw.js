// node tools/map/draw.js  -> checks the layout and writes docs/map/county.svg + downtown.svg
const fs=require("fs"),path=require("path");const L=require("./layout.js"),D=require("./downtown.js");
const out=path.join(__dirname,"../../docs/map");const P=p=>"M"+p.map(q=>q.map(n=>Math.round(n)).join(",")).join("L");
let bad=0;const check=(ok,m)=>{if(!ok){bad++;console.log("PROBLEM",m)}};
// checks
const bridges=[];for(const r of L.roads){const wet=r.line.filter(q=>L.near(L.river.line,q)<L.river.width/2);const c=L.cross(r.line,L.river.line);if(c.length)bridges.push([r.name,c]);check(c.length<=1,r.name+" crosses the river "+c.length+"x");check(c.length||!wet.length,r.name+" touches the river without a bridge");
  for(const q of r.line){const c2=L.coast.reduce((a,b)=>Math.abs(b[1]-q[1])<Math.abs(a[1]-q[1])?b:a);check(q[0]<c2[0]-L.W[r.type],r.name+" in the sea at "+q.map(Math.round));}}
const junc=[];for(let i=0;i<L.roads.length;i++)for(let j=i+1;j<L.roads.length;j++){const a=L.roads[i],b=L.roads[j];for(const q of L.meets(a,b)){const ic=L.interchanges.find(k=>k.includes(a.id)&&k.includes(b.id));junc.push({a:a.id,b:b.id,q,ic});}}
for(const k of L.interchanges)check(junc.some(j=>j.ic===k),"interchange missing "+k[2]);
for(const j of junc)if([j.a,j.b].some(k=>L.R[k].type==="highway")&&!j.ic)console.log("highway junction with no interchange:",j.a,j.b,j.q.map(Math.round));
// routing: node graph along every road
const N=[],E=[];for(const r of L.roads){r.line.forEach((q,i)=>{N.push({r,q});E.push([]);if(i){const a=N.length-1,d=Math.hypot(q[0]-N[a-1].q[0],q[1]-N[a-1].q[1]);E[a].push([a-1,d]);E[a-1].push([a,d]);}});}
const idx=(id,q)=>{let b=-1,m=1e9;N.forEach((n,i)=>{if(n.r.id===id){const d=Math.hypot(n.q[0]-q[0],n.q[1]-q[1]);if(d<m){m=d;b=i}}});return b;};
for(const j of junc){if([j.a,j.b].some(k=>L.R[k].type==="highway")&&!j.ic)continue;const a=idx(j.a,j.q),b=idx(j.b,j.q);E[a].push([b,10]);E[b].push([a,10]);}
const mph={highway:60,boulevard:42,collector:42,rural:45};
function route(s,t,ban){const d=N.map(()=>1e9),pv=[];const Q=new Set([s]);d[s]=0;while(Q.size){let u,m=1e9;for(const k of Q)if(d[k]<m){m=d[k];u=k}Q.delete(u);if(u===t)break;for(const[v,w]of E[u]){if(ban&&ban(v))continue;const c=d[u]+w/(mph[N[u].r.type]/0.6);if(c<d[v]){d[v]=c;pv[v]=u;Q.add(v)}}}if(d[t]>1e8)return null;const via=[];for(let k=t;k!=null;k=pv[k])if(via.at(-1)!==N[k].r.name)via.push(N[k].r.name);return{s:Math.round(d[t]),via:via.reverse()};}
const home=idx("main",[0,50]);
for(const t of L.towns){const ins=L.roads.map(r=>r.id);let g=1e9,gi;N.forEach((n,i)=>{const d=Math.hypot(n.q[0]-t.at[0],n.q[1]-t.at[1]);if(d<g){g=d;gi=i}});const a=route(home,gi);check(a,t.name+" unreachable");
  const inner=q=>Math.abs(q[0]-t.at[0])<t.w/2&&Math.abs(q[1]-t.at[1])<t.h/2;const used=a.via.at(-1);const gid=N[gi];const b=route(home,idx(L.roads.find(r=>r.name!==used&&r.line.some(inner)).id,t.at),v=>N[v].r.name===used);check(b,t.name+" has no second route");console.log(t.name.padEnd(13),a.s+"s via "+a.via.join(" > "),"| backup "+(b&&b.s+"s via "+b.via.join(" > ")));}
console.log("bridges",bridges.map(b=>b[0]).join(", "));console.log("road studs",Math.round(L.roads.reduce((s,r)=>s+L.len(r.line),0)),"problems",bad);
// downtown checks
const half=s=>s.w/2+8;const rect=b=>[b[1]-b[3]/2,b[2]-b[4]/2,b[1]+b[3]/2,b[2]+b[4]/2];
for(const b of D.buildings){const r=rect(b);for(const s of D.streets)for(const q of L.spline(s.pts,6)){const dx=Math.max(r[0]-q[0],0,q[0]-r[2]),dz=Math.max(r[1]-q[1],0,q[1]-r[3]);if(Math.hypot(dx,dz)<half(s)){console.log("PROBLEM",b[0],"too close to",s.name,Math.round(Math.hypot(dx,dz)),"<",half(s));break;}}
  for(const c of D.buildings)if(c!==b&&D.buildings.indexOf(c)>D.buildings.indexOf(b)){const z=rect(c);if(r[0]<z[2]+4&&z[0]<r[2]+4&&r[1]<z[3]+4&&z[1]<r[3]+4)console.log("PROBLEM overlap",b[0],c[0]);}}
// airport must clear every road
for(const x of L.roads){const a=L.airport;for(const q of x.line){const dx=Math.max(Math.abs(q[0]-a.at[0])-a.w/2,0),dz=Math.max(Math.abs(q[1]-a.at[1])-a.h/2,0);if(Math.hypot(dx,dz)<L.W[x.type]/2+10){check(false,"airport touches "+x.name);break;}}}
// county svg
const T=(x,y,s,t,o={})=>`<text x="${x}" y="${y}" font-size="${s}" text-anchor="${o.a||"middle"}" font-weight="${o.w||600}" fill="${o.f||"#22262b"}" stroke="${o.h||"#fff"}" stroke-width="${s*.22}" paint-order="stroke" stroke-linejoin="round">${t}</text>`;
const col={highway:"#d9822b",boulevard:"#3d4650",collector:"#5d6873",rural:"#7d7364"};
let s=`<svg xmlns="http://www.w3.org/2000/svg" viewBox="-4000 -4000 8000 8000" width="1600" height="1600" font-family="Segoe UI,Arial,sans-serif"><rect x="-4000" y="-4000" width="8000" height="8000" fill="#dfe8cf"/>`;
s+=`<path d="${P(L.river.line)}" fill="none" stroke="#9cc8e6" stroke-width="${L.river.width}"/><path d="${P(L.coast)}" fill="none" stroke="#f1e0ae" stroke-width="170"/><path d="${P(L.coast)}L4000,4000L4000,-4000Z" fill="#9cc8e6"/><path d="M3040,1400 L3500,1440" stroke="#9cc8e6" stroke-width="240"/>`;
for(const[x,z,a,b]of L.lakes)s+=`<ellipse cx="${x}" cy="${z}" rx="${a}" ry="${b}" fill="#9cc8e6"/>`;
{const a=L.airport,[x,z]=a.at;s+=`<rect x="${x-a.w/2}" y="${z-a.h/2}" width="${a.w}" height="${a.h}" rx="60" fill="#d4d8db"/><rect x="${x-370}" y="${z-190}" width="740" height="70" fill="#4b535b"/><path d="M${x-340},${z-155}h680" stroke="#fff" stroke-width="9" stroke-dasharray="50 40"/>`+T(x,z+50,92,"Regional")+T(x,z+150,92,"Airport");}
for(const[n,x,z]of L.areas)s+=T(x,z,96,n,{w:500,f:"#2f6b3a"});
for(const[n,x,z,w,h]of L.districts)s+=`<rect x="${x-w/2}" y="${z-h/2}" width="${w}" height="${h}" rx="110" fill="${n==="Downtown"?"#f3b9a6":n==="Industrial"?"#cfc8dc":"#f2ddc4"}" opacity=".85"/>`;
for(const t of L.towns)s+=`<rect x="${t.at[0]-t.w/2}" y="${t.at[1]-t.h/2}" width="${t.w}" height="${t.h}" rx="140" fill="#f2ddc4" opacity=".85"/>`;
for(const ty of["rural","collector","boulevard","highway"])for(const r of L.roads.filter(r=>r.type===ty))s+=`<path d="${P(r.line)}" fill="none" stroke="#fff" stroke-width="${L.W[ty]+26}"/><path d="${P(r.line)}" fill="none" stroke="${col[ty]}" stroke-width="${L.W[ty]}"/>`;
for(const j of junc)if(j.ic)s+=`<circle cx="${j.q[0]}" cy="${j.q[1]}" r="75" fill="#fff" stroke="#d9822b" stroke-width="28"/>`;
for(const[n,c]of bridges)for(const q of c)s+=`<rect x="${q[0]-62}" y="${q[1]-62}" width="124" height="124" fill="none" stroke="#1f5f8b" stroke-width="24"/>`;
const sc={law:"#1f4fa3",med:"#b3282d"};for(const[n,x,z,k]of L.sites)s+=`<circle cx="${x}" cy="${z}" r="48" fill="${sc[k]}" stroke="#fff" stroke-width="14"/>`+T(x+70,z+32,92,n,{a:"start",f:sc[k]});
const dl={Downtown:[0,-120],Midtown:[-450,-960],Northside:[-480,-1960],"West End":[-1000,-230],Eastside:[960,-230],Industrial:[1180,420],"Market District":[-1770,310],Riverside:[-760,350]};
for(const[n]of L.districts)s+=T(...dl[n],n==="Downtown"?135:["Market District","Riverside"].includes(n)?92:118,n);
const tl={Millbrook:[-3080,-2640],Hardenville:[-3050,2640],"Pelican Cove":[2560,-2560],"Sandy Point":[2420,560],Dunmore:[480,3050]};
for(const t of L.towns){const[x,z]=tl[t.name];s+=T(x,z,150,t.name)+T(x,z+105,88,t.note,{w:400});}
for(const[x,z,t]of[[-2560,-3350,"I-40"],[-3560,-370,"US-74"],[1620,-660,"US-74"],[330,1800,"Rt 15"],[880,-3250,"Rt 15"],[-820,-2560,"Northside Loop"],[1780,360,"Market St"],[-1560,-1880,"Timber Rd"],[-3380,-1350,"Mill Creek Rd"],[-1100,1800,"Old Farm Rd"],[-1250,3230,"Depot Rd"],[1400,-2400,"Cove Rd"],[2430,-1500,"Coastal Hwy"],[900,-1600,"Ridge Ave"],[1980,900,"Riverside Dr"]])s+=T(x,z,92,t,{w:500,f:"#4a3f2f"});
s+=T(3600,-900,150,"Atlantic",{f:"#1f5f8b",h:"#9cc8e6"})+T(-1250,1330,105,"Cape River",{f:"#1f5f8b"});
s+=`<g transform="translate(-3880,3560)"><rect x="-40" y="-120" width="1600" height="440" rx="40" fill="#fff" opacity=".92"/><circle cx="60" cy="0" r="45" fill="#fff" stroke="#d9822b" stroke-width="22"/>${T(150,32,88,"highway exit",{a:"start",w:400})}<rect x="880" y="-45" width="90" height="90" fill="none" stroke="#1f5f8b" stroke-width="22"/>${T(1010,32,88,"bridge",{a:"start",w:400})}<path d="M20,190H1020" stroke="#22262b" stroke-width="18"/>${T(1060,222,88,"1,000 studs",{a:"start",w:400})}</g></svg>`;
fs.writeFileSync(path.join(out,"county.svg"),s);
// downtown svg
const kc={law:"#a9c1ea",gov:"#d5c6ea",shop:"#f4d9a8",home:"#f0bfae",svc:"#cdd3d8",park:"#a9d19a"};
let d=`<svg xmlns="http://www.w3.org/2000/svg" viewBox="-640 -640 1280 1520" width="1280" height="1520" font-family="Segoe UI,Arial,sans-serif"><rect x="-640" y="-640" width="1280" height="1520" fill="#e6e4dc"/><rect x="-640" y="592" width="1280" height="118" fill="#a9d19a"/><rect x="-640" y="705" width="1280" height="200" fill="#9cc8e6"/>`;
const st=D.streets.map(q=>({...q,l:L.spline(q.pts)}));st.push({name:"cb",w:44,l:[[-222,600],[-250,880]]});st.push({name:"br",w:60,l:[[0,560],[8,880]]});for(const q of st)d+=`<path d="${P(q.l)}" fill="none" stroke="#cfcabd" stroke-width="${q.w+16}"/>`;for(const q of st)d+=`<path d="${P(q.l)}" fill="none" stroke="#5a636c" stroke-width="${q.w}"/>`;for(const q of st)if(q.w>=44&&q.name!=="x")d+=`<path d="${P(q.l)}" fill="none" stroke="#f0cf5a" stroke-width="2.5"/>`;
for(const[n,x,z,w,h,k,f]of D.buildings){d+=`<rect x="${x-w/2}" y="${z-h/2}" width="${w}" height="${h}" rx="4" fill="${kc[k]}" stroke="#5a5f66" stroke-width="1.5"/>`;const ws=n.split(" ");const ln=w<90&&ws.length>1?ws:[n];ln.forEach((t,i)=>d+=T(x,z+(i-(ln.length-1)/2)*16-(f?3:-5),w<=90?11.5:14.5,t,{h:kc[k]}));if(f)d+=T(x,z+ln.length*8+9,12,f+(f>1?" floors":" floor"),{w:400,h:kc[k]});}
const sl=(x,z,t,r)=>`<g transform="translate(${x},${z}) rotate(${r||0})"><text y="5" font-size="15" font-weight="600" text-anchor="middle" fill="#fff" stroke="#5a636c" stroke-width="4" paint-order="stroke">${t}</text></g>`;
d+=sl(-479,-330,"Foundry St",-90)+sl(-235,-340,"Cedar St",-90)+sl(0,-350,"Main St",-90)+sl(205,-340,"Court St",-90)+sl(459,-340,"Harbor St",-90)+sl(105,-478,"Union Ave")+sl(330,-212,"College Ave",2)+sl(-340,43,"Market St")+sl(330,303,"Water St",2)+sl(340,567,"Riverside Dr")+sl(4,780,"Main St Bridge",-88);
d+=T(-430,655,22,"Riverfront Park")+T(330,810,24,"Cape River",{f:"#1f5f8b",h:"#9cc8e6"})+T(0,-612,17,"to US-74 and Midtown")+T(150,862,17,"to OCSO + jail",{h:"#9cc8e6"})+T(-565,110,15,"to West End, I-40")+T(565,130,15,"to the beach")+`</svg>`;
fs.writeFileSync(path.join(out,"downtown.svg"),d);process.exit(bad?1:0);
