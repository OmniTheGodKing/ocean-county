// Writes src/server/MeshBlockData.luau: what MeshBlocks.luau needs to put the uploaded downtown buildings in place.
// Roblox's importer turns models and drops their colors, so positions come from the .glb and colors from the .json.
// Run after assemble.py or after adding an id to assets/map/blocks/assets.json:  node tools/map/build_mesh_blocks.js
const fs=require("fs"),path=require("path"),DIR=path.join(__dirname,"../../assets/map/blocks"),read=f=>fs.readFileSync(path.join(DIR,f));
const ids=JSON.parse(read("assets.json"));delete ids.note;const R=n=>+n.toFixed(3),q=s=>JSON.stringify(s),v=a=>"{ "+a.map(R).join(", ")+" }";
// Buildings with working doors: these meshes have rails and panes stuck across the doorways, so their windows are rebuilt as
// plain parts without the pieces inside the doorways. Drop an entry once its .glb is uploaded again without them.
const REBUILD={"Fire Station 1":{slots:["Frame","Glass"],doorways:[...[-503.333,-471.333,-391.333,-359.333].map(x=>[x-6.8,x+6.8,0,14,230,238]),[-443,-435.6,0,10.7,230,235]]}};
function pieces(b,g,node){const bin=20+b.readUInt32LE(12)+8,p=g.meshes[node.mesh].primitives[0],get=i=>{const a=g.accessors[i],w=g.bufferViews[a.bufferView];return{a,o:bin+(w.byteOffset||0)+(a.byteOffset||0),st:w.byteStride};};
  const P=get(p.attributes.POSITION),N=get(p.indices),pos=[...Array(P.a.count)].map((_,i)=>[0,4,8].map(k=>b.readFloatLE(P.o+i*(P.st||12)+k))),idx=[...Array(N.a.count)].map((_,i)=>N.a.componentType===5125?b.readUInt32LE(N.o+i*4):b.readUInt16LE(N.o+i*2));
  const up=pos.map((_,i)=>i),f=i=>{while(up[i]!==i)i=up[i]=up[up[i]];return i;},same={};pos.forEach((q,i)=>{const k=q.map(v=>v.toFixed(3)).join();if(k in same)up[f(i)]=f(same[k]);else same[k]=i;});for(let i=0;i<idx.length;i+=3){up[f(idx[i])]=f(idx[i+1]);up[f(idx[i+1])]=f(idx[i+2]);}
  const box={};pos.forEach((q,i)=>{const e=box[f(i)]=box[f(i)]||{lo:[...q],hi:[...q]};q.forEach((v,k)=>{e.lo[k]=Math.min(e.lo[k],v);e.hi[k]=Math.max(e.hi[k],v);});});return Object.values(box);}
function rebuilt(b,g,node,slot,rule){const a=g.accessors[g.meshes[node.mesh].primitives[0].attributes.POSITION],mid=a.min.map((m,i)=>(m+a.max[i])/2);
  return pieces(b,g,node).map(e=>({c:e.lo.map((v,i)=>(v+e.hi[i])/2),s:e.lo.map((v,i)=>e.hi[i]-v)})).filter(e=>!rule.doorways.some(d=>e.c[0]>d[0]&&e.c[0]<d[1]&&e.c[1]>d[2]&&e.c[1]<d[3]&&e.c[2]>d[4]&&e.c[2]<d[5]))
    .map(e=>{const t=e.s[0]<e.s[2]?0:2,o=Math.sign(e.c[t]-mid[t]),back=e.c[t]-o*e.s[t]/2,deep=slot==="Glass"?.2:.16;e.s[t]=deep;e.c[t]=back+o*deep/2;return[...e.c,...e.s];});}
const out=[],seen={};let meshes=0,buildings=0;
for(const file of fs.readdirSync(DIR).filter(f=>f.endsWith(".glb")).map(f=>f.slice(0,-4)).sort()){
  const b=read(file+".glb"),g=JSON.parse(b.subarray(20,20+b.readUInt32LE(12))),data=JSON.parse(read(file+".json"));
  if(!ids[file]){console.log("no asset id yet:",file);continue;}
  const by={};for(const n of g.nodes){if(n.translation||n.rotation||n.scale||n.matrix)throw Error(n.name+" has a transform, positions would be wrong");
    const a=g.accessors[g.meshes[n.mesh].primitives[0].attributes.POSITION],k=n.name.indexOf("_"),name=n.name.slice(0,k);
    (by[name]=by[name]||[]).push({node:n,name:n.name,slot:n.name.slice(k+1).replace(/_\d+$/,""),c:a.min.map((m,i)=>(m+a.max[i])/2),s:a.min.map((m,i)=>a.max[i]-m)});}
  out.push(`\t{\n\t\tname = ${q(data.name)},\n\t\tasset = ${ids[file]},\n\t\treplaces = { ${data.replaces.map(q).join(", ")} },\n\t\tbuildings = {`);
  for(const d of data.buildings){const key=d.name.replace(/ /g,""),list=by[key];if(!list)throw Error("no meshes for "+d.name);delete by[key];buildings++;
    if(seen[d.name])throw Error("two buildings called "+d.name);seen[d.name]=1;
    out.push(`\t\t\t{\n\t\t\t\tname = ${q(d.name)},\n\t\t\t\tmeshes = {`);
    const rule=REBUILD[d.name],boxes=[];for(const m of list){const p=d.palette[m.slot];if(!p)throw Error(m.name+" has no color");if(rule&&rule.slots.includes(m.slot)){boxes.push([m.slot,p,rebuilt(b,g,m.node,m.slot,rule)]);continue;}meshes++;out.push(`\t\t\t\t\t{ name = ${q(m.name)}, at = ${v(m.c)}, size = ${v(m.s)}, color = ${v(p.color)}, material = ${q(p.material)}, shine = ${p.reflectance} },`);}
    out.push("\t\t\t\t},\n\t\t\t\tcollision = {");for(const c of d.collision)out.push(`\t\t\t\t\t${v(c)},`);
    out.push("\t\t\t\t},\n\t\t\t\tsigns = {");for(const s of d.signs)out.push(`\t\t\t\t\t{ text = ${q(s.text)}, at = ${v(s.pos)}, face = ${v(s.dir)}, size = ${v(s.size)}, color = ${v(s.color)} },`);
    out.push("\t\t\t\t},");if(boxes.length){out.push("\t\t\t\tboxes = {");for(const[n,p,l]of boxes)out.push(`\t\t\t\t\t{ name = ${q(n)}, color = ${v(p.color)}, material = ${q(p.material)}, shine = ${p.reflectance}, list = {\n${l.map(c=>"\t\t\t\t\t\t"+v(c)+",").join("\n")}\n\t\t\t\t\t} },`);out.push("\t\t\t\t},");}out.push("\t\t\t},");}
  if(Object.keys(by).length)throw Error("meshes without a building in "+file+": "+Object.keys(by));
  out.push("\t\t},\n\t},");}
fs.writeFileSync(path.join(__dirname,"../../src/server/MeshBlockData.luau"),`--!strict
-- GENERATED by tools/map/build_mesh_blocks.js. Do not edit by hand.
-- at = world center, size = studs, collision = { x, y, z, sizeX, sizeY, sizeZ }

export type Mesh = { name: string, at: { number }, size: { number }, color: { number }, material: string, shine: number }
export type Sign = { text: string, at: { number }, face: { number }, size: { number }, color: { number } }
-- boxes: windows rebuilt as plain parts, same numbers as collision
export type Boxes = { name: string, color: { number }, material: string, shine: number, list: { { number } } }
export type Building = { name: string, meshes: { Mesh }, collision: { { number } }, signs: { Sign }, boxes: { Boxes }? }
export type Block = { name: string, asset: number, replaces: { string }, buildings: { Building } }

local blocks: { Block } = {
${out.join("\n")}
}

return blocks
`);
console.log(Object.keys(ids).length+" blocks, "+buildings+" buildings, "+meshes+" meshes");
