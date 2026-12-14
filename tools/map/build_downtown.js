// node tools/map/build_downtown.js -> assets/map/downtown.model.json (Rojo puts it in ServerStorage.Maps.Downtown).
// Static geometry and gameplay tags. DowntownMap.luau adds spawns, housing plots and the river water.
// Road top is y = 0, sidewalks 0.5. Every check at the bottom must pass.
const fs=require("fs"),path=require("path");const L=require("./layout.js"),D=require("./downtown.js"),K=require("./kit.js");
const{look,at,rot,part,face,billboard,tri,I}=K;
const C={asphalt:[52,54,58],walk:[176,174,168],pave:[158,155,148],grass:[88,122,66],white:[235,235,230],yellow:[238,190,50],metal:[62,66,72],steel:[150,154,158],stone:[205,198,182],brick:[134,72,56],dark:[40,44,50],glass:[58,78,98],sand:[196,180,140],concrete:[160,160,156],wood:[120,86,56]};
// The layout files are drawn at 0.34 m a stud. Next to a Roblox body that looks small, so land between roads grows by S and road
// widths stay (lanes are already generous). W() turns a layout point into a world one, SITE() gives the scale and shift for a whole block.
const S=4/3;
const X0=-904,X1=904,Z0=-900,Z1=2088,RIVER=[904,1168],WATER=-4; // world, river on the 4-stud terrain grid
const paint={ghost:true,noquery:true,flat:true};
// ---------------------------------------------------------------- streets
const clip=p=>p.filter(q=>q[0]>-686&&q[0]<686&&q[1]>-686&&q[1]<1586);
const fromCounty=(id,name)=>({name,w:L.W[L.R[id].type],C:clip(L.spline(L.R[id].pts,3))});
const roads=[fromCounty("main","Main St"),fromCounty("market","Market St"),fromCounty("union","Union Ave"),fromCounty("river_dr","Riverside Dr"),fromCounty("farm","Old Farm Rd"),
  ...["Foundry St","Court St","Harbor St","College Ave","Water St"].map(n=>{const s=D.streets.find(q=>q.name===n);return{name:n,w:s.w,C:L.spline(s.pts,3)};})];
{const s=D.streets.find(q=>q.name==="Cedar St");roads.push({name:"Cedar St",w:32,C:[...L.spline(s.pts,3).slice(0,-1),...L.spline(L.R.cedar.pts,3)]});}
const road=n=>roads.find(r=>r.name===n);
const axis=(names,i)=>names.map(n=>{const C=road(n).C,o=[...C].sort((a,b)=>a[1-i]-b[1-i]);return{w:road(n).w,n,at:t=>{if(t<=o[0][1-i])return o[0][i];for(let k=1;k<o.length;k++)if(t<=o[k][1-i]){const a=o[k-1],b=o[k];return a[i]+(b[i]-a[i])*(t-a[1-i])/(b[1-i]-a[1-i]||1);}return o.at(-1)[i];}};});
const NSa=axis(["Foundry St","Cedar St","Main St","Court St","Harbor St"],0),EWa=axis(["Union Ave","College Ave","Market St","Water St","Riverside Dr","Old Farm Rd"],1);
// shift along one axis: every road crossed on the way from the fixed one (Main, Market) gives back the third it did not grow
function shift(A,fix,v,t){const R=A.filter(a=>a.n===fix||fix!=="Main St"||a.n==="Cedar St"||t<620),f=R.findIndex(a=>a.n===fix),g=S-1;let c=0,e=v-R[f].at(t);if(Math.abs(e)<=R[f].w/2)return{c:-e*g,band:true};const d=Math.sign(e);c=-d*R[f].w/2*g;
  for(let i=f+d;i>=0&&i<R.length;i+=d){e=(v-R[i].at(t))*d;if(e<-R[i].w/2)break;if(e<=R[i].w/2)return{c:c-d*(e+R[i].w/2)*g,band:true};c-=d*R[i].w*g;}return{c,band:false};}
const SITE=(x,z)=>({s:S,c:[shift(NSa,"Main St",x,z).c,shift(EWa,"Market St",z,x).c]});
const W=(x,z)=>{const{c}=SITE(x,z);return[x*S+c[0],z*S+c[1]];};
let anchor=null;const layout=(x,z)=>anchor||SITE(x,z);           // layout coordinates -> world, for part()
const inLayout=f=>{const k=K.state.xf;K.state.xf=layout;try{return f();}finally{K.state.xf=k;}},inWorld=f=>{const k=K.state.xf;K.state.xf=null;try{return f();}finally{K.state.xf=k;}};
const anchored=(x,z,f)=>{anchor=SITE(x,z);try{return inLayout(f);}finally{anchor=null;}};   // for things that sit across the line of a road that ends before them
const P=(x,z)=>{if(!K.state.xf)return[x,z];const{s,c}=K.state.xf(x,z);return[x*s+c[0],z*s+c[1]];};const Sz=v=>K.state.xf?v*S:v;
for(const r of roads)r.C2=r.C.map(p=>W(...p));for(const r of roads)r.old=r.C;
const cells=[];{const n=NSa.map(a=>a.n),e=EWa.slice(0,5);for(let i=0;i<4;i++)for(let j=0;j<4;j++){const cx=(NSa[i].at(0)+NSa[i+1].at(0))/2,cz=(e[j].at(cx)+e[j+1].at(cx))/2;cells.push({x:cx,z:cz,c:SITE(cx,cz).c});}}
fs.writeFileSync(path.join(__dirname,"../blender/map/cells.json"),JSON.stringify({note:"written by tools/map/build_downtown.js, read by assemble.py: world = layout * scale + c of the nearest block",scale:S,cells},null,1)+"\n");
for(const r of roads)r.C=r.C2;
for(const r of roads){r.S=[0];for(let i=1;i<r.C.length;i++)r.S.push(r.S[i-1]+Math.hypot(r.C[i][0]-r.C[i-1][0],r.C[i][1]-r.C[i-1][1]));r.len=r.S.at(-1);}
function on(r,s){s=Math.max(0,Math.min(r.len,s));let i=1;while(i<r.S.length-1&&r.S[i]<s)i++;const a=r.C[i-1],b=r.C[i],k=(s-r.S[i-1])/(r.S[i]-r.S[i-1]||1),l=Math.hypot(b[0]-a[0],b[1]-a[1]);return{p:[a[0]+(b[0]-a[0])*k,a[1]+(b[1]-a[1])*k],d:[(b[0]-a[0])/l,(b[1]-a[1])/l]};}
const right=d=>[-d[1],d[0]];const off=(q,n)=>{const r=right(q.d);return[q.p[0]+r[0]*n,q.p[1]+r[1]*n];};
function nearest(r,p){let m=1e9,s=0,e=false;for(let i=1;i<r.C.length;i++){const a=r.C[i-1],b=r.C[i],l=r.S[i]-r.S[i-1];let k=((p[0]-a[0])*(b[0]-a[0])+(p[1]-a[1])*(b[1]-a[1]))/(l*l);const out=(i===1&&k<0)||(i===r.C.length-1&&k>1);k=Math.max(0,Math.min(1,k));const d=Math.hypot(p[0]-a[0]-k*(b[0]-a[0]),p[1]-a[1]-k*(b[1]-a[1]));if(d<m){m=d;s=r.S[i-1]+k*l;e=out;}}return{d:m,s,beyond:e};}
// crossings
const X=[];for(let i=0;i<roads.length;i++)for(let j=i+1;j<roads.length;j++){const a=roads[i],b=roads[j];const pts=L.cross(a.C,b.C);for(const[e,o]of[[a,b],[b,a]])for(const q of[e.C[0],e.C.at(-1)])if(nearest(o,q).d<12&&!pts.some(z=>Math.hypot(z[0]-q[0],z[1]-q[1])<60))pts.push(q);
  for(const p of pts)X.push({a,b,p,sa:nearest(a,p).s,sb:nearest(b,p).s});}
for(const x of X)for(const[r,s,o]of[[x.a,x.sa,x.b],[x.b,x.sb,x.a]]){(r.X=r.X||[]).push({s,o,x,ends:s<25||s>r.len-25});}
const SIGNALS=[["Main St","Union Ave"],["Main St","College Ave"],["Main St","Market St"],["Main St","Water St"],["Main St","Riverside Dr"],["Market St","Foundry St"],["Market St","Cedar St"],["Market St","Court St"],["Market St","Harbor St"],["Main St","Old Farm Rd"]];
for(const x of X)x.sig=SIGNALS.findIndex(k=>k.includes(x.a.name)&&k.includes(x.b.name));
// Douglas-Peucker, so long straight runs are one part
function slim(P,t=.35){if(P.length<3)return P;let m=0,k=0;const a=P[0],b=P.at(-1),l=Math.hypot(b[0]-a[0],b[1]-a[1])||1;P.forEach((p,i)=>{const d=Math.abs((b[0]-a[0])*(p[1]-a[1])-(b[1]-a[1])*(p[0]-a[0]))/l;if(d>m){m=d;k=i;}});return m<=t?[a,b]:[...slim(P.slice(0,k+1),t).slice(0,-1),...slim(P.slice(k),t)];}
function strip(g,name,P,w,top,t,color,mat,o={}){P=slim(P,o.tol);for(let i=1;i<P.length;i++){const a=P[i-1],b=P[i],l=Math.hypot(b[0]-a[0],b[1]-a[1]);if(l<.2)continue;const d=[(b[0]-a[0])/l,(b[1]-a[1])/l];
    const bend=(u,v)=>{if(!u||!v)return 0;const c=(u[0]*v[0]+u[1]*v[1])/(Math.hypot(...u)*Math.hypot(...v));return w/2*Math.tan(Math.acos(Math.min(1,c))/2)+.05;};
    const e0=bend(i>1&&[a[0]-P[i-2][0],a[1]-P[i-2][1]],d),e1=bend(d,i<P.length-1&&[P[i+1][0]-b[0],P[i+1][1]-b[1]]);
    const L2=l+e0+e1,k=l/2+(e1-e0)/2;let n=Math.ceil(L2/1900);for(let j=0;j<n;j++){const q=(j+.5)/n*L2-L2/2+k;
    part(g,name,[w,t,L2/n],look([a[0]+d[0]*q,top-t/2-(i%2)*.008,a[1]+d[1]*q],d),color,mat,{flat:true,...o});}}}
const run=(r,s0,s1,n=0,step=3)=>{const o=[];for(let s=s0;s<s1;s+=step)o.push(off(on(r,s),n));o.push(off(on(r,s1),n));return o;};
// ---------------------------------------------------------------- ground and river
const gnd=(x0,x1,z0,z1,top,t,c,m,n="Ground")=>part("Ground",n,[x1-x0,t,z1-z0],{p:[(x0+x1)/2,top-t/2,(z0+z1)/2],r:I},c,m,{flat:true});
gnd(X0,X1,Z0,RIVER[0],-.25,24,C.grass,"Grass");gnd(X0,X1,RIVER[1],Z1,-.25,24,C.grass,"Grass");gnd(X0,X1,RIVER[0],RIVER[1],-22,4,C.sand,"Sand","Riverbed");
for(const[z,s]of[[RIVER[0],1],[RIVER[1],-1]]){part("Ground","RiverWall",[X1-X0,13.7,2],{p:[0,-7.55,z+s*.9],r:I},C.stone,"Cobblestone");}
for(const[x,z,w,d]of[[X0,(Z0+Z1)/2,2,Z1-Z0],[X1,(Z0+Z1)/2,2,Z1-Z0],[0,Z0,X1-X0,2],[0,Z1,X1-X0,2]])for(const k of d>2000?[-1,1]:[0])part("Bounds","Boundary",[w,140,d>2000?d/2:d],{p:[x,50,z+k*d/4],r:I},[0,0,0],"SmoothPlastic",{clear:1,flat:true});
// ---------------------------------------------------------------- road surfaces
const rank=r=>r.w>=60?0:r.w>=44?.02:.04;
for(const r of roads){strip("Roads","Road",r.C,r.w,-rank(r)-(r.name==="Market St"?.01:0),1,C.asphalt,"Asphalt",{tags:["RoadSegment"]});}
const clearOf=(r,p,m)=>roads.every(o=>{if(o===r)return true;const n=nearest(o,p);return n.beyond||n.d>=o.w/2+m;});
// Sidewalks are wide where they face a downtown block (24 on Main and Market, 21 elsewhere), 14 on every other side.
const NS=["Foundry St","Cedar St","Main St","Court St","Harbor St"].map(road),EW=["Union Ave","College Ave","Market St","Water St","Riverside Dr"].map(road);
const xp=(a,b)=>X.find(q=>(q.a===a&&q.b===b)||(q.a===b&&q.b===a)).p;const blockQuads=[];
for(let i=0;i<4;i++)for(let j=0;j<4;j++){const P=[[i,j],[i+1,j],[i+1,j+1],[i,j+1]].map(([a,b])=>({p:xp(NS[a],EW[b]),n:NS[a].w/2+6,e:EW[b].w/2+6}));const sx=[1,-1,-1,1],sz=[1,1,-1,-1];blockQuads.push(P.map((c,k)=>[c.p[0]+sx[k]*c.n,c.p[1]+sz[k]*c.e]));}
const inQuad=(p,q)=>q.every((a,i)=>{const b=q[(i+1)%4];return(b[0]-a[0])*(p[1]-a[1])-(b[1]-a[1])*(p[0]-a[0])>0;});
const walkW=(r,s,side)=>{const p=off(on(r,s),side*(r.w/2+12));return blockQuads.some(q=>inQuad(p,q))?(r.w>=60?24:21):14;};
const walks=[];
for(const r of roads){for(const side of[-1,1]){let s0=null,wide=14;for(let s=0;s<=r.len+1;s++){const q=on(r,s),w=walkW(r,Math.min(s,r.len),side),ok=s<=r.len&&clearOf(r,off(q,side*(r.w/2+.2)),0)&&clearOf(r,off(q,side*(r.w/2+w-.2)),0)&&(s0===null||w===wide);if(ok&&s0===null){s0=s;wide=w;}if((!ok||s>r.len)&&s0!==null){if(s-1-s0>6){walks.push({r,side,s0,s1:s-1,w:wide});const line=run(r,s0,s-1,side*(r.w/2+wide/2));strip("Sidewalks","Sidewalk",line,wide-.8,.5,1.4,C.walk,"Concrete");strip("Sidewalks","Curb",run(r,s0,s-1,side*(r.w/2+.4)),.8,.52,1.4,[196,194,188],"Concrete");}s0=null;}}}}
// Corners: sidewalks stop where the other road's line starts, so pave the square between them (a hair lower, it tucks under both)
for(const x of X){const da=on(x.a,x.sa).d,db=on(x.b,x.sb).d,sn=Math.abs(da[0]*db[1]-da[1]*db[0]);
  for(const i of[-1,1])for(const j of[-1,1]){if((i<0?x.sa:x.a.len-x.sa)<x.b.w/2+25||(j<0?x.sb:x.b.len-x.sb)<x.a.w/2+25)continue;
    const c=(u,v)=>{const m=i*(x.b.w/2+v)/sn,n=j*(x.a.w/2+u)/sn;return[x.p[0]+da[0]*m+db[0]*n,x.p[1]+da[1]*m+db[1]*n];},q=[c(.2,.2),c(10,.2),c(10,10),c(.2,10)];
    for(const k of q)for(let t=0;t<4;t++)for(const r of[x.a,x.b]){const e=nearest(r,k),m=r.w/2+.2-e.d;if(m<=0)continue;const o=on(r,e.s).p,l=e.d||1;k[0]+=(k[0]-o[0])/l*m;k[1]+=(k[1]-o[1])/l*m;} // roads bend: push back to the curb line
    for(const k of q)for(const r of roads){const e=nearest(r,k);if(!e.beyond&&e.d<r.w/2-.4)throw Error("corner of "+x.a.name+" and "+x.b.name+" is "+(r.w/2-e.d).toFixed(1)+" into "+r.name);}
    K.tri("Sidewalks","Corner",q[0],q[1],q[2],.48,1.4,C.walk,"Concrete");K.tri("Sidewalks","Corner",q[0],q[2],q[3],.48,1.4,C.walk,"Concrete");}}
// ---------------------------------------------------------------- markings, crosswalks, stop control
let signalId=0;
for(const r of roads){const cuts=r.X.map(c=>({...c,h:c.o.w/2+14})).sort((a,b)=>a.s-b.s);let s=0;const runs=[];for(const c of cuts){if(c.s-c.h>s+4)runs.push([s,c.s-c.h]);s=Math.max(s,c.s+c.h);}if(r.len>s+4)runs.push([s,r.len]);
  for(const[a,b]of runs){for(const n of[-.6,.6])strip("Markings","CenterLine",run(r,a,b,n),.4,.05,.1,C.yellow,"SmoothPlastic",paint);
    if(r.w>=44){const e=r.w/2-(r.w>=60?5:2.5);for(const n of[-e,e])strip("Markings","EdgeLine",run(r,a,b,n),.35,.05,.1,C.white,"SmoothPlastic",paint);}
    if(r.w>=60)for(let q=a+4;q+10<b;q+=32)for(const n of[-13,13]){const o=on(r,q+5);part("Markings","LaneDash",[.45,.1,10],look([off(o,n)[0],0,off(o,n)[1]],o.d),C.white,"SmoothPlastic",paint);}}
  for(const c of cuts)for(const dir of[1,-1]){const st=c.s-dir*(c.o.w/2+5);if(st<4||st>r.len-4)continue;const q=on(r,st),d=[q.d[0]*dir,q.d[1]*dir],rt=right(d);
    const signal=c.x.sig>=0,other=c.o.X.find(k=>k.x===c.x);const stops=signal||c.ends||(!other.ends&&c.o.w>=r.w);
    if(signal)for(let n=-r.w/2+2.5;n<=r.w/2-2;n+=4.2)part("Markings","Crosswalk",[2,.1,7.5],look([q.p[0]+rt[0]*n,0,q.p[1]+rt[1]*n],d),C.white,"SmoothPlastic",paint);
    else if(stops)for(const k of[-3.6,3.6])part("Markings","Crosswalk",[r.w-2,.1,.6],look([q.p[0]+d[0]*k,0,q.p[1]+d[1]*k],d),C.white,"SmoothPlastic",paint);
    if(!stops)continue;const sl=on(r,c.s-dir*(c.o.w/2+12.2)),inb=r.w/2-2,mid=1+inb/2;part("Markings","StopLine",[inb,.1,1.4],look([sl.p[0]+rt[0]*mid,0,sl.p[1]+rt[1]*mid],d),C.white,"SmoothPlastic",paint);
    c.stop={d,rt,sl};
    if(!signal){const p=[sl.p[0]+rt[0]*(r.w/2+2),sl.p[1]+rt[1]*(r.w/2+2)];const f=look([p[0],0,p[1]],[-d[0],-d[1]]);part("Signs","SignPost",[.3,8,.3],at(f,[0,4.4,0]),C.steel,"Metal");
      const s0=part("Signs","StopSign",[2.6,2.6,.2],at(f,[0,8.2,-.25]),[190,30,35],"SmoothPlastic",{ghost:true});face(s0,"STOP",[255,255,255],{max:200});}}}
// signals: mast arm on the far right corner, heads over the inbound lanes
for(const x of X.filter(q=>q.sig>=0)){const id="DT"+(x.sig+1),ctr={Vector3:[K.R(x.p[0]),0,K.R(x.p[1])]};
  for(const[r,o]of[[x.a,x.b],[x.b,x.a]]){const c=r.X.find(q=>q.x===x);for(const dir of[1,-1]){const before=c.s-dir*30;if(before<0||before>r.len)continue;const q=on(r,c.s),d=[q.d[0]*dir,q.d[1]*dir],rt=right(d);
    const axis=Math.abs(d[1])>Math.abs(d[0])?"NS":"EW",ap=axis==="NS"?(d[1]>0?"N":"S"):(d[0]>0?"W":"E"),A={IntersectionId:id,Axis:axis,Approach:ap,Center:ctr};
    const f=look([x.p[0],0,x.p[1]],[-d[0],-d[1]]); // looks back at the drivers: local +X = driver's left, -Z = toward driver
    const cp=[x.p[0]+d[0]*(o.w/2+3.5)+rt[0]*(r.w/2+3.5),x.p[1]+d[1]*(o.w/2+3.5)+rt[1]*(r.w/2+3.5)]; // corner, pushed clear of both roads
    for(let k=0;k<40;k++)for(const q2 of[r,o]){const n=nearest(q2,cp),a=on(q2,n.s).p;if(n.d<q2.w/2+3.2){cp[0]+=(cp[0]-a[0])/n.d*.3;cp[1]+=(cp[1]-a[1])/n.d*.3;}}
    const lat=(cp[0]-x.p[0])*rt[0]+(cp[1]-x.p[1])*rt[1],fwd=(cp[0]-x.p[0])*d[0]+(cp[1]-x.p[1])*d[1],arm=lat-2;part("Signals","SignalPole",[20,1,1],at(f,[-lat,10.5,fwd],rot("z",90)),C.metal,"Metal",{shape:"Cylinder"});part("Signals","PoleBase",[1.2,2,2],at(f,[-lat,1.1,fwd],rot("z",90)),C.metal,"Metal",{shape:"Cylinder"});
    part("Signals","MastArm",[arm,.6,.6],at(f,[-lat+arm/2,19.4,fwd]),C.metal,"Metal",{shape:"Cylinder",ghost:true});
    for(const n of r.w>=60?[7,19]:[r.w/4]){const h=part("Signals","SignalHead",[1.8,5.6,1.2],at(f,[-n,17.6,fwd-.9]),[30,31,34],"Metal",{ghost:true,tags:["TrafficSignal"],attrs:A});part("Signals","Backplate",[3,6.8,.2],at(f,[-n,17.6,fwd-.3]),[22,22,24],"SmoothPlastic",{ghost:true});
      ["Red","Yellow","Green"].forEach((nm,i)=>{const lf=at(f,[-n,19.3-i*1.7,fwd-1.6],rot("y",90));const l=part("Signals",nm,[.3,1.3,1.3],lf,[35,35,38],"SmoothPlastic",{shape:"Cylinder",ghost:true});const g=K.G("Signals");g.Children.splice(g.Children.indexOf(l),1);K.child(h,l);});}
    const ns=part("Signs","StreetName",[9,1.6,.2],at(f,[-lat+6.5,18,fwd-.5]),[20,95,60],"SmoothPlastic",{ghost:true});face(ns,o.name,[255,255,255],{max:350});
    if(c.stop||1){const sl=on(r,c.s-dir*(o.w/2+12.2)),inb=r.w/2-2,m=1+inb/2;part("Signals","SignalStopLineZone",[inb,10,2],look([sl.p[0]+rt[0]*m,5,sl.p[1]+rt[1]*m],d),[255,255,255],"SmoothPlastic",{ghost:true,noquery:true,flat:true,clear:1,tags:["SignalStopLine"],attrs:A});}}}}
// road ends
for(const r of roads)for(const[s,k]of[[3,1],[r.len-3,-1]]){const q=on(r,s);if(r.X.some(c=>Math.abs(c.s-s)<40))continue;const f=look([q.p[0],0,q.p[1]],[q.d[0]*k,q.d[1]*k]);for(let n=-r.w/2+5;n<r.w/2;n+=10)part("Signs","Barrier",[9,3.2,1.6],at(f,[n,1.6,0]),C.concrete,"Concrete");const b=part("Signs","RoadClosed",[14,4,.4],at(f,[0,6,0]),[235,130,30],"SmoothPlastic");face(b,"ROAD WORK AHEAD",[20,20,20],{max:300});for(const n of[-5,5])part("Signs","SignPost",[.5,5,.5],at(f,[n,3,.4]),C.steel,"Metal");}
// ---------------------------------------------------------------- blocks
for(const q of blockQuads){
  tri("Blocks","Block",q[0],q[1],q[2],.44,1.2,C.pave,"Concrete");tri("Blocks","Block",q[0],q[2],q[3],.44,1.2,C.pave,"Concrete");}
// ---------------------------------------------------------------- lots, driveways, pads
const driveways=[];const lots=[];
function lot(x0,x1,z0,z1,o={}){part("Lots","Lot",[x1-x0,1.2,z1-z0],{p:[(x0+x1)/2,.56-.6,(z0+z1)/2],r:I},o.color||C.asphalt,o.mat||"Asphalt",{flat:true});lots.push([...P(x0,z0),...P(x1,z1)].map((v,i,a)=>[a[0],a[2],a[1],a[3]][i]));
  if(o.stalls)for(const[ax,fix,a,b,len]of o.stalls)for(let k=a;k<=b+.01;k+=11)part("Markings","Stall",ax==="x"?[.35,.1,len]:[len,.1,.35],{p:ax==="x"?[k,.56,fix]:[fix,.56,k],r:I},C.white,"SmoothPlastic",paint);}
function drive(name,p,w=24,toLot=0){p=P(...p);w=Sz(w);toLot=Sz(toLot);inWorld(()=>driveIn(name,p,w,toLot));}
function driveIn(name,p,w,toLot){const r=road(name),n=nearest(r,p),q=on(r,n.s),side=Math.sign((p[0]-q.p[0])*right(q.d)[0]+(p[1]-q.p[1])*right(q.d)[1]);const out=right(q.d).map(v=>-v*side),a=off(q,side*(r.w/2-.9));
  part("Lots","Ramp",[w,.56,1.8],look([a[0],.28,a[1]],out),C.walk,"Concrete",{cls:"WedgePart",flat:true});// run on until the whole width sits on the lot, so there is no gap to drop into
  const inLot=t=>[-1,0,1].every(k=>{const p=off(q,side*(r.w/2+14+t)),x=p[0]+q.d[0]*k*(w/2-1),z=p[1]+q.d[1]*k*(w/2-1);return lots.some(l=>x>l[0]&&x<l[1]&&z>l[2]&&z<l[3]);});let t=0;while(t<40&&!inLot(t))t+=.5;if(t<40)toLot=Math.max(toLot,t+.5);
  const b=off(q,side*(r.w/2+(14+toLot)/2));part("Lots","Driveway",[w,1.2,14+toLot],look([b[0],.57-.6,b[1]],out),[120,120,118],"Concrete",{flat:true});driveways.push({r,s:n.s,side,w,toLot,reach:t<40});}
const pads=[];function pad(x,z,d,teams,o={}){const n=part("Pads","VehicleSpawn",[14,.2,24],look([x,.68,z],d),[230,200,40],"SmoothPlastic",{ghost:true,flat:true,clear:.6,tags:["VehicleSpawn"],attrs:teams?{Teams:teams}:{}});billboard(n,"Vehicles (V)",3,120);{const q=P(x,z);pads.push({x:q[0],z:q[1],d});}}
const hook=(kind,x,z,attrs,y=.5)=>part("Hooks",kind,[1,1,1],{p:[x,y,z],r:I},[255,0,255],"SmoothPlastic",{ghost:true,noquery:true,flat:true,clear:1,attrs});
const spot=(tag,x,z,attrs)=>part("Hooks",tag,[1,1,1],{p:[x,1,z],r:I},[255,0,255],"SmoothPlastic",{ghost:true,noquery:true,flat:true,clear:1,tags:[tag],attrs});
function kiosk(name,tag,x,z,size,color,text,attrs={},d=[0,1]){const n=part("Props",name,size,look([x,.5+size[1]/2,z],d),color,"SmoothPlastic",{tags:[tag],attrs});if(text)billboard(n,text,size[1]/2+2,160);return n;}
// ---------------------------------------------------------------- buildings
const ST={brick:[[136,74,58],"Brick",[206,198,184]],red:[[150,62,50],"Brick",[220,212,196]],stone:[[200,192,174],"Limestone",[222,216,202]],slate:[[92,100,112],"Concrete",[60,66,76]],tan:[[186,160,126],"Brick",[226,216,198]],cream:[[212,204,186],"Concrete",[150,110,86]],concrete:[[158,158,154],"Concrete",[118,120,122]]};
const DIR={E:[1,0],W:[-1,0],N:[0,-1],S:[0,1]};const solid=[];
function building(g,name,x,z,w,d,floors,dir,style,sign,o={}){const[c,m,trim]=ST[style];const B=.44,h=14+(floors-1)*12+2,f0={p:[x,B,z],r:I};{const q=P(x,z);solid.push({name,x:q[0],z:q[1],w:Sz(w),d:Sz(d)});}
  // hollow: world height kept clear for a real ground floor (tools/map/interiors). Its walls, windows and doors come from there
  const lo=o.hollow?(o.hollow-B)/S:0;part(g,o.partName||name,[w,h-lo,d],at(f0,[0,(h+lo)/2,0]),c,m,{tags:o.essential?["EssentialFacility"]:undefined});if(!lo)part(g,"Base",[w+.8,2.6,d+.8],at(f0,[0,1.3,0]),trim,"Concrete");
  part(g,"Cornice",[w+2,1.6,d+2],at(f0,[0,h+.4,0]),trim,"Concrete");part(g,"Roof",[w-2,.4,d-2],at(f0,[0,h+1.3,0]),[70,70,72],"Concrete",{flat:true});
  for(const s of[-1,1]){part(g,"Parapet",[w+1,2.6,1],at(f0,[0,h+2.4,s*(d/2)]),c,m);part(g,"Parapet",[1,2.6,d+1],at(f0,[s*(w/2),h+2.4,0]),c,m);}
  part(g,"RoofUnit",[Math.min(14,w/4),5,Math.min(12,d/4)],at(f0,[w/6,h+3.9,-d/6]),C.steel,"Metal");if(w>50)part(g,"RoofUnit",[8,4,8],at(f0,[-w/4,h+3.4,d/5]),C.steel,"Metal");
  for(let i=1;i<floors;i++){part(g,"Windows",[w+.3,6.6,d+.3],at(f0,[0,14+(i-1)*12+6,0]),o.open?[34,36,40]:C.glass,o.open?"SmoothPlastic":"Glass",{refl:o.open?0:.12});part(g,"Sill",[w+1.3,.6,d+1.3],at(f0,[0,14+(i-1)*12+2.3,0]),trim,"Concrete");}
  const sides=[["E",w/2,d],["W",w/2,d],["N",d/2,w],["S",d/2,w]];
  for(const[k,n,l]of sides){const fr=look([x+DIR[k][0]*n,B,z+DIR[k][1]*n],DIR[k]);const bays=Math.max(2,Math.round(l/13)),bw=l/bays;const front=k===dir;
    if(floors>1)for(let i=0;i<=bays;i++){const u=Math.max(-l/2+1.6,Math.min(l/2-1.6,-l/2+i*bw));part(g,"Pier",[i===0||i===bays?3.4:bw*.42,h-14+.2,1],at(fr,[u,14+(h-14)/2,-.1]),c,m);}
    // ground floor: storefront glass on the street side, plain openings elsewhere
    if(front){const gw=Math.min(l-6,o.wide||l-6);if(!lo){part(g,"Storefront",[gw,8.4,.5],at(fr,[0,6.6,-.35]),C.glass,"Glass",{refl:.15});const mm=Math.max(2,Math.round(gw/8));for(let i=0;i<=mm;i++)part(g,"Mullion",[.5,8.4,.5],at(fr,[-gw/2+i*gw/mm,6.6,-.7]),C.dark,"Metal");
      part(g,"Door",[7,8.2,.4],at(fr,[0,4.4,-.95]),[46,60,74],"Glass",{refl:.2});part(g,"DoorFrame",[8.4,.8,.8],at(fr,[0,8.9,-1]),C.dark,"Metal");part(g,"DoorFrame",[.5,8.2,.7],at(fr,[0,4.4,-1]),C.dark,"Metal");for(const s of[-1,1])part(g,"DoorFrame",[.6,8.6,.8],at(fr,[s*3.9,4.5,-1]),C.dark,"Metal");}
      part(g,"Awning",[Math.min(gw,26),.7,5],at(fr,[0,11.2,-3]),o.awning||trim,"SmoothPlastic");
      if(sign){const sw=Math.min(l-4,sign.length*2.3+5);const b=part(g,"NameSign",[sw,3.2,.5],at(fr,[0,13.6,-1]),C.dark,"SmoothPlastic");face(b,sign,[250,248,240],{glow:true});}}
    else if(!lo)for(let i=0;i<bays;i++)if(i%2===0||floors>1)part(g,"SideWindow",[bw*.5,5.2,.3],at(fr,[-l/2+(i+.5)*bw,7.4,-.2]),o.open?[34,36,40]:C.glass,"Glass",{refl:.1});}
  return{f0,h};}
const NAMES={"Corner Store":"QUIK MART","Garage":"CITY PARKING","Bank":"GREENVILLE SAVINGS BANK","Offices":"CAPE RIVER TOWER","Diner":"MAIN ST DINER","Realty":"OCEAN COUNTY REALTY","Fire Station 1":"OCEAN COUNTY FIRE STATION 1","Shops":"CAROLINA JEWELERS","Courthouse":"OCEAN COUNTY COURTHOUSE","Restaurants":"HARBOR GRILL","Pawn + Arms":"CAROLINA ARMS","Brewery":"FOUNDRY BREWING CO","SBI Office":"STATE BUREAU OF INVESTIGATION","Theater":"THE GRAND THEATER","City Hall":"GREENVILLE CITY HALL","Job Center":"JOB CENTER","Bus Terminal":"BUS TERMINAL","Hotel":"HOTEL GREENVILLE","Lofts":"CEDAR LOFTS"};
K.state.xf=layout;
for(const[n,x,z,w,d,kind,fl,dir,style]of D.buildings){if(!fl||n==="GPD HQ")continue;building(K.group(n,K.G("Buildings")),n,x,z,w,d,fl,dir,style,n==="Apartments"?["PELICAN APARTMENTS","CEDAR COURT","RIVERFRONT APARTMENTS"][["E","W"].indexOf(dir)+(z>300?1:0)]:(/Courthouse|City Hall/.test(n)?null:NAMES[n]),{essential:/Fire|SBI/.test(n),hollow:n==="Fire Station 1"?18.02:0,open:n==="Garage",awning:kind==="shop"?[[150,44,40],[36,82,66],[40,62,104]][Math.abs(x+z)%3]:undefined});}
// civic columns
for(const[n,dir]of[["Courthouse","W"],["City Hall","S"]]){const b=D.buildings.find(q=>q[0]===n),l=dir==="W"?b[4]:b[3],u=dir==="W"?b[3]/2:b[4]/2;const fr=look([b[1]+DIR[dir][0]*u,.44,b[2]+DIR[dir][1]*u],DIR[dir]);const g=K.G("Buildings").Children.find(q=>q.Name===n);const H=26;
  for(let i=-3;i<=3;i++)if(i)part(g,"Column",[H,2.4,2.4],at(fr,[i*7,H/2+.4,-6.5],rot("z",90)),[226,220,206],"Limestone",{shape:"Cylinder"});part(g,"Portico",[50,3,9],at(fr,[0,H+1.9,-4.4]),[222,216,202],"Limestone");part(g,"Steps",[50,.8,10],at(fr,[0,.4,-5]),[214,208,194],"Limestone");part(g,"Steps",[54,.4,13],at(fr,[0,.2,-6.5]),[206,200,186],"Limestone");
  const ns=part(g,"PorticoSign",[44,2.2,.3],at(fr,[0,H+1.9,-9]),[222,216,202],"Limestone");face(ns,NAMES[n],[50,46,40]);}
// fire station bay doors
{const b=D.buildings.find(q=>q[0]==="Fire Station 1"),g=K.G("Buildings").Children.find(q=>q.Name==="Fire Station 1"),fr=look([b[1],.44,b[2]+b[4]/2],[0,1]);if(0)for(const n of[-54,-32,32,54]){part(g,"BayDoor",[18,11.5,.6],at(fr,[n,5.9,-.9]),[176,40,36],"Metal");for(let k=0;k<3;k++)part(g,"BayRail",[18,.25,.3],at(fr,[n,3+k*3,-1.3]),[230,226,220],"Metal");part(g,"BayGlass",[15,2,.2],at(fr,[n,8,-1.3]),C.glass,"Glass");}}
module.exports={S,W,P,layout,inLayout,inWorld,anchored,benches:[],lamps:[],stops:[],trees:[],C,K,L,D,X0,X1,Z0,Z1,RIVER,WATER,roads,road,on,off,right,nearest,X,run,strip,paint,walks,walkW,driveways,lots,pads,lot,drive,pad,hook,spot,kiosk,building,solid,blockQuads,DIR,ST,slim};
require("./downtown_places.js");require("./downtown_finish.js");
