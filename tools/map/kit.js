// Small part kit: collects Roblox parts as data, writes a Rojo .model.json. Frames are {p:[x,y,z], r:3x3 rows}.
const M={mul:(a,b)=>a.map(r=>[0,1,2].map(j=>r[0]*b[0][j]+r[1]*b[1][j]+r[2]*b[2][j])),vec:(a,v)=>a.map(r=>r[0]*v[0]+r[1]*v[1]+r[2]*v[2])};
const I=[[1,0,0],[0,1,0],[0,0,1]];
// Frame whose LookVector (local -Z) is the flat direction d
const look=(p,d)=>{const l=Math.hypot(d[0],d[1]),x=d[0]/l,z=d[1]/l;return{p,r:[[-z,0,-x],[0,1,0],[x,0,-z]]};};
const cols=(p,X,Y,Z)=>({p,r:[0,1,2].map(i=>[X[i],Y[i],Z[i]])});
const at=(f,v,r)=>({p:M.vec(f.r,v).map((q,i)=>q+f.p[i]),r:r?M.mul(f.r,r):f.r});
const rot=(ax,deg)=>{const a=deg*Math.PI/180,c=Math.cos(a),s=Math.sin(a);return ax==="x"?[[1,0,0],[0,c,-s],[0,s,c]]:ax==="y"?[[c,0,s],[0,1,0],[-s,0,c]]:[[c,-s,0],[s,c,0],[0,0,1]];};
const root={ClassName:"Folder",Children:[]};const parts=[];const groups={};
const R=n=>{const q=Math.round(n*1e4)/1e4;return Object.is(q,-0)?0:q;};
function group(name,parent=root){const g={Name:name,ClassName:"Folder",Children:[]};parent.Children.push(g);return g;}
const G=n=>groups[n]||(groups[n]=group(n));
// o: {shape, cls, ghost (no collide), clear (transparency), refl, tags, attrs, flat (no shadow)}
// state.xf: turns layout coordinates into world ones, {s, c:[x,z]} for a part at p (set by build_downtown.js). null = already world.
const state={xf:null},BASE=.44;
function part(g,name,size,f,color,mat="SmoothPlastic",o={}){
  if(state.xf){const{s,c}=state.xf(f.p[0],f.p[2]);size=size.map(v=>v*s);f={p:[f.p[0]*s+c[0],BASE+(f.p[1]-BASE)*s,f.p[2]*s+c[1]],r:f.r};}
  const P={Size:size.map(R),CFrame:[...f.p.map(R),...f.r.flat().map(R)],Color:color.map(c=>R(c/255)),Material:mat,Anchored:true,TopSurface:"Smooth",BottomSurface:"Smooth"};
  if(o.shape)P.Shape=o.shape;if(o.ghost){P.CanCollide=false;P.CanTouch=false;if(o.noquery)P.CanQuery=false;}if(o.flat)P.CastShadow=false;if(o.clear)P.Transparency=o.clear;if(o.refl)P.Reflectance=o.refl;
  if(o.tags)P.Tags=o.tags;
  const n={Name:name,ClassName:o.cls||"Part",Properties:P};if(o.attrs)n.attributes=o.attrs; // lowercase: Rojo drops "Attributes" without a warning
  
  (typeof g==="string"?G(g):g).Children=(typeof g==="string"?G(g):g).Children||[];(typeof g==="string"?G(g):g).Children.push(n);
  parts.push({n,name,size,f,color,mat,o});return n;}
const child=(n,c)=>{(n.Children=n.Children||[]).push(c);return c;};
const label=(text,color,o={})=>({Name:"Label",ClassName:"TextLabel",Properties:{Size:{UDim2:[[1,0],[1,0]]},BackgroundTransparency:1,Text:text,TextColor3:color.map(c=>R(c/255)),Font:o.font||"GothamBold",TextScaled:true,...(o.stroke?{TextStrokeTransparency:.3}:{})}});
// Text on the part's front (LookVector) face
function face(n,text,color=[255,255,255],o={}){child(n,{Name:"Text",ClassName:"SurfaceGui",Properties:{Face:o.face||"Front",SizingMode:"PixelsPerStud",PixelsPerStud:o.pps||24,LightInfluence:o.glow?0:.6,MaxDistance:o.max||600},Children:[label(text,color,o)]});parts.find(q=>q.n===n).text={text,color};return n;}
function billboard(n,text,h=4,max=250){child(n,{Name:"Sign",ClassName:"BillboardGui",Properties:{Size:{UDim2:[[0,200],[0,34]]},StudsOffsetWorldSpace:{Vector3:[0,h,0]},MaxDistance:Math.min(max,90)},Children:[label(text,[255,255,255],{stroke:true})]});return n;}
// Flat triangle (two wedges) with its top at y
function tri(g,name,a,b,c,top,t,color,mat,o={}){const L=(p,q)=>Math.hypot(p[0]-q[0],p[1]-q[1]);const s=[[a,b,c],[b,c,a],[c,a,b]].sort((p,q)=>L(q[1],q[2])-L(p[1],p[2]))[0];[a,b,c]=s;
  const e=[(c[0]-b[0])/L(b,c),(c[1]-b[1])/L(b,c)],k=(a[0]-b[0])*e[0]+(a[1]-b[1])*e[1],p=[b[0]+e[0]*k,b[1]+e[1]*k],h=L(a,p),Y=[(a[0]-p[0])/h,0,(a[1]-p[1])/h];
  for(const q of[b,c]){const l=L(p,q);if(l<.1)continue;const Z=[(p[0]-q[0])/l,0,(p[1]-q[1])/l],X=[Y[1]*Z[2]-Y[2]*Z[1],Y[2]*Z[0]-Y[0]*Z[2],Y[0]*Z[1]-Y[1]*Z[0]];
    part(g,name,[t,h,l],cols([p[0]+Y[0]*h/2-Z[0]*l/2,top-t/2,p[1]+Y[2]*h/2-Z[2]*l/2],X,Y,Z),color,mat,{cls:"WedgePart",flat:true,...o});}}
module.exports={state,M,I,look,cols,at,rot,root,parts,G,group,part,child,face,billboard,tri,R};
