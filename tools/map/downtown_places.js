// GPD HQ facade (rooms are in interiors/gpd.js), the town square, riverfront, bridges, stand-in places and gameplay spots.
const B=require("./build_downtown.js"),GPD=require("./interiors/gpd.js"),IN=require("./interiors/county.js");const{C,K,X0,X1,RIVER,roads,road,on,off,right,run,strip,lot,drive,pad,hook,spot,kiosk,building,solid,DIR}=B;const{look,at,rot,part,face,billboard,I}=K;
// Coordinates here are layout ones (see W in build_downtown.js), except inside B.inWorld.
K.state.xf=B.layout;const put=(x,z,...o)=>[...B.P(x,z),...o];
// ================================================================ GPD HQ. Front faces Main St (east).
{const g=K.group("GPD HQ",K.G("Buildings"));const x=-112,z=-390,w=104,d=90,FH=13,H=FH*3+2,by=.44;const BR=[128,66,52],LS=[214,206,190],NAVY=[24,38,72],FR=[36,40,46];
  {const q=B.P(x,z);solid.push({name:"GPD HQ",x:q[0],z:q[1],w:w*B.S,d:d*B.S});}const f0={p:[x,by,z],r:I};
  // Interior axes: its x is this z, its z is minus this x
  const HQ={ROLL:GPD.ROLL.map(([m,t])=>[-m,t]),ROLL_H:GPD.ROLL_H,WINDOWS:{E:GPD.WINDOWS.front,N:GPD.WINDOWS.left.map(m=>-m),S:GPD.WINDOWS.right.map(m=>-m)}};
  // walls, upper floors and rooms. The plinth and belt are rings, so the inside stays clear
  {const[wx,wz]=B.P(x,z);GPD.build([wx,wz],[1,0]);
    // the upper floors are solid until they get built. The lobby is open up to 36.6, the rest of the ground floor to 17
    B.inWorld(()=>{const up=(a,b,y,e,f,o)=>part(g,"UpperFloors",[b-a,54.5-y,f-e],{p:[wx+(a+b)/2,(54.5+y)/2+.62,wz+(e+f)/2],r:I},BR,"Brick",o);const X=w*B.S/2,Z=d*B.S/2;
      up(-X,31.5,17,-Z,Z,{tags:["EssentialFacility"]});for(const s of[-1,1]){up(31.5,X,17,Math.min(s*20.5,s*Z),Math.max(s*20.5,s*Z));up(X-1.2,X,17,Math.min(s*20.5,s*GPD.FRONT),Math.max(s*20.5,s*GPD.FRONT));}up(31.5,X,37.1,-20.5,20.5);});}
  const ring=(n,v,h,out,gapE,gapS)=>{const X=w/2+out,Z=d/2+out,seg=(x0,x1,z0,z1)=>part(g,n,[x1-x0,h,z1-z0],at(f0,[(x0+x1)/2,v,(z0+z1)/2]),LS,"Limestone");seg(-X,X,-Z,-d/2);seg(-X,-w/2,-d/2,d/2);seg(w/2,X,-d/2,-gapE);seg(w/2,X,gapE,d/2);if(gapS){seg(-X,gapS[0],d/2,Z);seg(gapS[1],X,d/2,Z);}else seg(-X,X,d/2,Z);};
  ring("Plinth",1.5,3,.95,17,[-25,41]);ring("Belt",FH+1,1,.6,17);part(g,"Cornice",[w+2.4,1.6,d+2.4],at(f0,[0,H-.4,0]),LS,"Limestone");part(g,"CornicePipe",[w+1.4,.8,d+1.4],at(f0,[0,H-2,0]),LS,"Limestone");
  part(g,"Roof",[w-2,.4,d-2],at(f0,[0,H+.3,0]),[66,67,70],"Concrete",{flat:true});for(const s of[-1,1]){part(g,"Parapet",[w,3.4,1.2],at(f0,[0,H+1.9,s*(d/2-.6)]),BR,"Brick");part(g,"Parapet",[1.2,3.4,d],at(f0,[s*(w/2-.6),H+1.9,0]),BR,"Brick");part(g,"Coping",[w+1,.5,2],at(f0,[0,H+3.8,s*(d/2-.6)]),LS,"Limestone");part(g,"Coping",[2,.5,d+1],at(f0,[s*(w/2-.6),H+3.8,0]),LS,"Limestone");}
  const win=(fr,u,v,open,ww=6.4,hh=7.4)=>{if(open){for(const s of[-1,1]){part(g,"WindowFrame",[.5,hh+1,.5],at(fr,[u+s*(ww/2+.25),v,-.2]),FR,"Metal");part(g,"WindowFrame",[ww,.5,.5],at(fr,[u,v+s*(hh/2+.25),-.2]),FR,"Metal");}}else part(g,"WindowFrame",[ww+1,hh+1,.5],at(fr,[u,v,-.2]),FR,"Metal");part(g,"Window",[ww,hh,.3],at(fr,[u,v,-.42]),C.glass,"Glass",{refl:.14,...(open?{clear:.45}:{})});part(g,"Mullion",[.3,hh,.3],at(fr,[u,v,-.55]),FR,"Metal");part(g,"Transom",[ww,.3,.3],at(fr,[u,v+hh*.2,-.55]),FR,"Metal");part(g,"Sill",[ww+2,.7,1.2],at(fr,[u,v-hh/2-.8,-.4]),LS,"Limestone");part(g,"Lintel",[ww+2,1.1,.8],at(fr,[u,v+hh/2+1,-.3]),LS,"Limestone");};
  const side=(k)=>look([x+DIR[k][0]*w/2,by,z+DIR[k][1]*d/2],DIR[k]);
  const E=side("E"),W=side("W"),N=side("N"),S=side("S");
  // skip(u) leaves out ground floor windows (and pilasters start above them there), glass = middles of the real windows, in studs along u
  const bays=(fr,l,n,skip,glass=[])=>{const bw=l/n;for(let i=0;i<=n;i++){const u=-l/2+i*bw;if(skip&&skip(u)==="all")continue;const b=skip&&skip(u)?13.6:1;part(g,"Pilaster",[2.2,H-2-b,1],at(fr,[Math.max(-l/2+1.1,Math.min(l/2-1.1,u)),(H-2+b)/2,-.3]),[118,60,48],"Brick");}for(let f=0;f<3;f++)for(let i=0;i<n;i++){const u=-l/2+(i+.5)*bw,k=skip&&skip(u);if(k==="all"||(k&&!f))continue;win(fr,u,f?f*FH+8.2:6.9,!f&&glass.some(m=>Math.abs(m-u*B.S)<.5));}};
  bays(E,d,8,(u)=>Math.abs(u)<16?"all":Math.abs(u)<18,HQ.WINDOWS.E);bays(N,w,9,null,HQ.WINDOWS.N);bays(W,d,8);bays(S,w,9,(u)=>u>-41&&u<30,HQ.WINDOWS.S.map(m=>-m));
  // entrance: limestone portal with a two storey glass front
  for(const s of[-1,1])part(g,"Portal",[4.5,H+3,7],at(E,[s*14.75,(H+3)/2,-2.6]),LS,"Limestone");part(g,"Portal",[25,H+3-27.6,7],at(E,[0,(H+3+27.6)/2,-2.6]),LS,"Limestone");part(g,"PortalCap",[37,1.6,9],at(E,[0,H+3.6,-2.8]),LS,"Limestone");
  // glass front: the middle 9.6 is the walk-through doors (interiors/gpd.js), real glass around them
  const GL=[120,160,184],pane=(u,v,ww,hh)=>part(g,"CurtainGlass",[ww,hh,.3],at(E,[u,v,-6.3]),GL,"Glass",{clear:.5,refl:.1});for(const s of[-1,1]){part(g,"CurtainFrame",[.6,27.6,.8],at(E,[s*12.2,13.8,-6.3]),FR,"Metal");pane(s*8.5,13.8,7.2,27.4);for(const[u,a]of[[4.9,0],[9.6,0]])part(g,"Mullion",[.4,27.4-a,.6],at(E,[s*u,(27.4+a)/2,-6.3]),FR,"Metal");}pane(0,18.2,9.6,18.2);part(g,"CurtainFrame",[24.6,.6,.8],at(E,[0,27.2,-6.3]),FR,"Metal");part(g,"DoorHeader",[9.8,.6,1],at(E,[0,9,-6.3]),FR,"Metal");part(g,"Mullion",[.4,18.2,.6],at(E,[0,18.2,-6.3]),FR,"Metal");for(const v of[11,16,21])part(g,"Transom",[24,.4,.5],at(E,[0,v,-6.3]),FR,"Metal");
  part(g,"Canopy",[28,1.2,8],at(E,[0,11,-10]),NAVY,"Metal");part(g,"CanopyTrim",[28.4,.4,8.4],at(E,[0,11.7,-10]),C.steel,"Metal");for(const s of[-1,1])part(g,"CanopyPost",[10.6,.9,.9],at(E,[s*12.6,5.4,-13],rot("z",90)),C.steel,"Metal",{shape:"Cylinder"});
  face(part(g,"CanopySign",[24,1.2,.2],at(E,[0,11,-14.1]),NAVY,"SmoothPlastic"),"POLICE",[255,255,255],{glow:true});
  face(part(g,"MainSign",[30,4.6,.5],at(E,[0,31.4,-6.3]),NAVY,"SmoothPlastic"),"GREENVILLE POLICE",[255,255,255],{glow:true,max:900});
  // badge: the city shield, cut from thin strips so the curve reads smooth. No star, that's the sheriff's.
  {const H0=8.4,W0=7,N0=28,top=42.6,prof=t=>t<.42?1:Math.pow(Math.cos((t-.42)/.58*Math.PI/2),.72);
    const shield=(n,k,z,col,mat)=>{for(let i=0;i<N0;i++){const t=(i+.5)/N0,h=H0*k/N0;part(g,n,[Math.max(.2,W0*k*prof(t)),h+.02,.3],at(E,[0,top-H0*(1-k)*.42-(i+.5)*h,z]),col,mat,{flat:true,ghost:true});}};
    shield("BadgeRim",1,-6.35,[196,160,70],"Metal");shield("BadgeField",.88,-6.5,NAVY,"SmoothPlastic");
    part(g,"BadgeBand",[W0*.88,1.5,.3],at(E,[0,top-1.45,-6.62]),[196,160,70],"Metal",{flat:true,ghost:true});
    face(part(g,"BadgeCity",[W0*.86,1.4,.1],at(E,[0,top-1.45,-6.85]),NAVY,"SmoothPlastic",{clear:1,ghost:true}),"GREENVILLE",[20,28,52]);
    face(part(g,"BadgeName",[5.2,3,.1],at(E,[0,top-4.1,-6.85]),NAVY,"SmoothPlastic",{clear:1,ghost:true}),"GPD",[240,214,130],{glow:true});}
  part(g,"Step",[34,.34,11],at(E,[0,-.04,-12.1]),[200,194,180],"Concrete");
  for(const s of[-1,1]){part(g,"WallLight",[1.2,2.4,1],at(E,[s*14.6,8,-6.6]),[255,240,200],"Neon",{ghost:true});const l=part(g,"BlueLamp",[1.8,1.8,1.8],at(E,[s*19.5,9.2,-2]),[60,120,255],"Neon",{shape:"Ball",ghost:true,tags:["BuildingLight"]});K.child(l,{Name:"Glow",ClassName:"PointLight",Properties:{Range:8,Brightness:1.4,Color:[.35,.55,1]}});part(g,"LampArm",[.4,.4,2],at(E,[s*19.5,8.2,-1]),FR,"Metal");}
  // front yard on Main: planters, flags, monument sign (sidewalk ends at x = -48)
  for(const s of[-1,1]){part(g,"PlanterWall",[9.5,2,22],{p:[-54.25,1.4,z+s*31],r:I},BR,"Brick");part(g,"PlanterCap",[10.5,.5,23],{p:[-54.25,2.5,z+s*31],r:I},LS,"Limestone");part(g,"Hedge",[8,2.2,20],{p:[-54.25,3.6,z+s*31],r:I},[62,96,50],"Grass");}
  face(part(g,"Monument",[18,5,1.6],look([-48.7,3.4,z+31],[1,0]),LS,"Limestone"),"GREENVILLE POLICE\nHEADQUARTERS",NAVY,{max:300});
  [[-18,[40,66,140]],[-22,[176,44,48]],[-26,NAVY]].forEach(([u,c],i)=>{const px=-49.5,pz=z+u,h=i?30:34;part(g,"FlagPole",[h,.5,.5],{p:[px,h/2+.4,pz],r:rot("z",90)},C.steel,"Metal",{shape:"Cylinder"});part(g,"PoleBall",[1,1,1],{p:[px,h+.8,pz],r:I},[210,180,90],"Metal",{shape:"Ball"});part(g,"Flag",[.2,4.4,0.2+3.4],{p:[px,h-3,pz-2],r:I},c,"Fabric",{ghost:true});});
  for(let i=-3;i<=3;i++)part(g,"Bollard",[3,.9,.9],{p:[-48.8,1.9,z+i*4.6],r:rot("z",90)},C.metal,"Metal",{shape:"Cylinder"});
  // south side: sally port and garage doors onto the lot
  {const[lo,hi]=[-41,25],o=HQ.ROLL.map(([m])=>[-m/B.S-9,-m/B.S+9]).sort((a,b)=>a[0]-b[0]),top=HQ.ROLL_H/B.S+.14;let a=lo;for(const[p,q]of[...o,[hi,hi]]){if(p-a>.05)part(g,"GarageSurround",[p-a,13.6,1.2],at(S,[(a+p)/2,6.8,-.6]),LS,"Limestone");a=q;}for(const[p,q]of o)part(g,"GarageSurround",[q-p,13.6-top,1.2],at(S,[(p+q)/2,(13.6+top)/2,-.6]),LS,"Limestone");}
  for(const[m,t]of HQ.ROLL)face(part(g,"DoorSign",[14,1.6,.2],at(S,[-m/B.S,12.4,-1.3]),NAVY,"SmoothPlastic"),t,[255,255,255]);
  // roof: stair house, AC units, radio mast
  part(g,"StairHouse",[18,9,14],at(f0,[-22,H+4.8,10]),BR,"Brick");part(g,"StairRoof",[20,.8,16],at(f0,[-22,H+9.6,10]),LS,"Limestone");for(const[a,b]of[[14,-20],[26,-20],[14,16]]){part(g,"ACUnit",[9,4.4,8],at(f0,[a,H+2.7,b]),C.steel,"Metal");part(g,"ACFan",[.4,5,5],at(f0,[a,H+5,b],rot("z",90)),C.dark,"Metal",{shape:"Cylinder"});}
  part(g,"Mast",[34,.8,.8],at(f0,[-38,H+17,-30],rot("z",90)),[200,60,50],"Metal",{shape:"Cylinder"});for(const v of[10,18,26])part(g,"MastArm",[6,.3,.3],at(f0,[-38,H+v,-30]),C.steel,"Metal");part(g,"Beacon",[1.2,1.2,1.2],at(f0,[-38,H+34.4,-30]),[255,60,50],"Neon",{shape:"Ball"});part(g,"Dish",[.6,5,5],at(f0,[-30,H+4,-34],rot("y",40)),[220,222,224],"SmoothPlastic",{shape:"Cylinder"});
  // patrol lot south of the building
  lot(-203,-49,-338,-247,{stalls:[["x",-261,-190,-146,22],["x",-261,-100,-56,22]]});drive("College Ave",[-123,-240],26);drive("Cedar St",[-206,-300],26);
  const fence=(x0,z0,x1,z1)=>{const l=Math.hypot(x1-x0,z1-z0),f=look([(x0+x1)/2,.5,(z0+z1)/2],[(x1-x0)/l,(z1-z0)/l]);part(g,"FenceRail",[.3,.3,l],at(f,[0,5.6,0]),FR,"Metal");part(g,"FenceRail",[.3,.3,l],at(f,[0,1,0]),FR,"Metal");part(g,"FencePanel",[.1,5,l],at(f,[0,3.2,0]),FR,"DiamondPlate",{clear:.55});for(let k=0;k<=l+.1;k+=l/Math.max(1,Math.round(l/12)))part(g,"FencePost",[.6,6.4,.6],at(f,[0,3.2,-l/2+k]),FR,"Metal");};
  fence(-50,-336,-50,-248);fence(-50,-247.5,-109,-247.5);fence(-137,-247.5,-202,-247.5);fence(-202.5,-248,-202.5,-286);fence(-202.5,-314,-202.5,-338);
  face(part(g,"LotSign",[10,3,.3],look([-104,5,-247],[0,1]),NAVY,"SmoothPlastic"),"POLICE VEHICLES ONLY",[255,255,255],{max:150});
  pad(-95.5,-261,[0,-1],"GPD");pad(-73.5,-261,[0,-1],"GPD");hook("TeamSpawn",-50,z,{Team:"GPD"},1.2);
  }
// ================================================================ town square
{const g=K.group("Town Square",K.G("Buildings")),cx=103,cz=-82,T=.44;part(g,"Lawn",[114,.5,173],{p:[cx+3,.45,cz-3.5],r:I},[92,132,68],"Grass",{flat:true});
  part(g,"Path",[10,.5,173],{p:[cx,.5,cz-3.5],r:I},[190,178,158],"Brick",{flat:true});part(g,"Path",[114,.5,10],{p:[cx+3,.51,cz],r:I},[190,178,158],"Brick",{flat:true});part(g,"Plaza",[.6,50,50],{p:[cx,.5,cz],r:rot("z",90)},[200,188,168],"Brick",{shape:"Cylinder",flat:true});
  part(g,"FountainBase",[2.4,24,24],{p:[cx,1.8,cz],r:rot("z",90)},C.stone,"Limestone",{shape:"Cylinder"});part(g,"FountainWater",[.4,21,21],{p:[cx,2.9,cz],r:rot("z",90)},[90,160,200],"Glass",{shape:"Cylinder",clear:.2});part(g,"FountainStem",[8,3,3],{p:[cx,5,cz],r:rot("z",90)},C.stone,"Limestone",{shape:"Cylinder"});part(g,"FountainBowl",[1,10,10],{p:[cx,8,cz],r:rot("z",90)},C.stone,"Limestone",{shape:"Cylinder"});part(g,"FountainTop",[3,3,3],{p:[cx,9.4,cz],r:I},[120,180,215],"Glass",{shape:"Ball",clear:.3});
  // bandstand
  const bz=cz-62;part(g,"StageBase",[2,26,26],{p:[cx,1.6,bz],r:rot("z",90)},BRK(),"Brick",{shape:"Cylinder"});function BRK(){return[140,78,60];}for(let i=0;i<6;i++){const a=i*Math.PI/3;part(g,"StagePost",[11,.9,.9],{p:[cx+Math.cos(a)*11,8,bz+Math.sin(a)*11],r:rot("z",90)},[236,232,222],"Wood",{shape:"Cylinder"});}part(g,"StageRoof",[1.2,29,29],{p:[cx,14,bz],r:rot("z",90)},[58,82,78],"Metal",{shape:"Cylinder"});part(g,"StageRoof",[2,18,18],{p:[cx,15.4,bz],r:rot("z",90)},[58,82,78],"Metal",{shape:"Cylinder"});part(g,"StageStep",[10,1,5],{p:[cx,1,bz+14],r:I},C.stone,"Concrete");
  face(part(g,"ParkSign",[16,3.4,1],look([cx-52,2.4,cz+14],[-1,0]),C.stone,"Limestone"),"TOWN SQUARE",[60,52,44],{max:250});
  for(const[a,b]of[[30,20],[-30,20],[30,-20],[-30,-20]])B.benches=(B.benches||[]).concat([put(cx+a,cz+b,[-Math.sign(a),0])]);
  for(const a of[-48,-26,26,48])for(const b of[-74,-44,38,72])B.trees.push(put(cx+a,cz+b,1.2));hook("TeamSpawn",cx,cz+36,{Team:"Civilian"},1.2);}
// civilian lot off Court St, between Job Center and Realty
lot(238,344,-106,-62,{stalls:[["x",-74,262,306,22]]});drive("Court St",[234,-84],26);pad(267.5,-75,[0,-1],"Civilian");pad(289.5,-75,[0,-1],"Civilian");
kiosk("JobBoard","JobBoard",233.5,-122,[8,6,1],[90,60,30],"Job Board",{},[-1,0]);kiosk("Realty","Realty",256,5.5,[6,5,2],[200,120,40],"Realty Desk");
// public lot
lot(268,438,352,520,{stalls:[["x",364,276,430,22],["x",436,276,430,40],["x",508,276,430,22]]});drive("Harbor St",[440,398],26);drive("Court St",[266,474],26,16);pad(303.5,508,[0,-1],"Civilian");pad(325.5,508,[0,-1],"Civilian");
kiosk("DropPoint","DropPoint",420,470,[6,.4,6],[255,140,0],"Delivery",{DisplayName:"Harbor St lot"});
// fire station apron
lot(-410,-264,186,262);for(const x of[-393,-371,-307,-285])drive("Water St",[x,274],20,18);pad(-371,214,[0,1],"OCFD");pad(-307,214,[0,1],"OCFD");hook("TeamSpawn",-339,212,{Team:"OCFD"},1.4);
IN.fire([-431.333,180.667],[0,1]); // world studs: lines up with the uploaded mesh in MeshBlockData
// SBI lot off Main
lot(50,112,-357,-305);drive("Main St",[42,-331],26);pad(88,-331,[-1,0],"SBI");hook("TeamSpawn",64,-350,{Team:"SBI"},1.2);
// ================================================================ stand-ins around the edge (move out when their districts are built)
const SI=K.G("Buildings");const stand=(n,...a)=>building(K.group(n,SI),n,...a);
const open=18.82; // world height of the hollow ground floors below
B.anchored(-620,-180,()=>{ // the hospital sits across the line of College Ave
stand("Ocean County Medical Center",-620,-250,84,100,3,"E","stone","MEDICAL CENTER",{essential:true,hollow:open});IN.hospital(B.P(-620,-250),[1,0]);lot(-574,-508,-310,-190);drive("Foundry St",[-508,-250],28,6);pad(-560,-216,[0,-1],"OCEMS");hook("TeamSpawn",-566,-250,{Team:"OCEMS"},1.2);
billboard(part("Pads","Hospital",[30,.3,22],{p:[-548,.8,-292],r:I},[200,40,40],"SmoothPlastic",{ghost:true,flat:true,clear:.6,tags:["Hospital"]}),"Ambulance Bay",4,160);});
stand("Greenville Auto Repair",-610,210,80,60,1,"E","concrete","GREENVILLE AUTO REPAIR");lot(-568,-476,160,290);drive("Foundry St",[-476,220],28,2);
billboard(part("Pads","RepairBay",[20,.3,28],{p:[-520,.8,268],r:I},[60,160,200],"SmoothPlastic",{ghost:true,flat:true,clear:.5,tags:["RepairBay"]}),"Repair Bay",4,160);
kiosk("ModShop","ModShop",-560,262,[6,5,2],[180,40,120],"Mod Shop",{},[1,0]);kiosk("RepairStation","RepairStation",-560,180,[4,3,4],[80,80,85],"Mechanic Workstation");kiosk("RepairDesk","RepairDesk",-560,240,[4,3,4],[60,160,200],"Repair Desk");
stand("Greenville Motors",612,-130,86,80,1,"W","slate","GREENVILLE MOTORS");lot(492,562,-200,-60);drive("Harbor St",[492,-130],28,10);kiosk("Dealership","Dealership",558,-96,[6,5,2],[40,90,200],"Dealership",{},[-1,0]);pad(540,-182,[-1,0],"Civilian");pad(540,-160,[-1,0],"Civilian");
stand("Coastal Fuel",630,236,60,60,1,"W","red","COASTAL FUEL");lot(502,594,176,296);drive("Harbor St",[502,200],26,4);drive("Harbor St",[502,270],26,4);
part("Props","PumpCanopy",[34,1.4,64],{p:[546,16,236],r:I},[235,235,232],"Metal");part("Props","CanopyBand",[34.6,1,64.6],{p:[546,15.6,236],r:I},[230,170,40],"Metal");for(const z of[214,236,258]){part("Props","PumpIsland",[6,.8,10],{p:[546,.9,z],r:I},C.walk,"Concrete");part("Props","CanopyPost",[1.4,15,1.4],{p:[546,8,z+4],r:I},C.steel,"Metal");kiosk("FuelPump","FuelPump",546,z,[3,6,4],[200,40,40],"Fuel");}
// construction site
part("Lots","Dirt",[150,.6,130],{p:[600,.1,440],r:I},[140,110,80],"Ground",{flat:true});for(const a of[-36,0,36])for(const b of[-26,26])part("Props","Frame",[2,40,2],{p:[610+a,20,440+b],r:I},[190,110,50],"Metal");for(const y of[13,26,39]){part("Props","FrameDeck",[76,1,56],{p:[610,y,440],r:I},[150,150,146],"Concrete");}
for(let i=0;i<4;i++)kiosk("WorkSpot","WorkSpot",545,405+i*18,[4,2,4],[200,160,60],null,{Job:"Construction"});for(let i=0;i<3;i++)kiosk("WorkSpot","WorkSpot",58+i*12,-251.4,[3,5,1],[220,220,220],null,{Job:"Stocker"});
// ================================================================ south of the river: sheriff, jail, impound, depot
stand("Ocean County Sheriff's Office",206,1056,100,64,2,"W","tan","OCEAN COUNTY SHERIFF",{essential:true,hollow:open});IN.sheriff(B.P(206,1056),[-1,0]);lot(84,150,1010,1236);drive("Main St",[84,1110],28,14);pad(104,1040,[0,1],"OCSO");pad(126,1040,[0,1],"OCSO");hook("TeamSpawn",142,1072,{Team:"OCSO"},1.2);
// The detention center. Its transport bay opens south onto the side drive. JailService finds CellSpawn and ReleasePoint by name
{const J=K.G("Jail"),jx=211,jz=1176;stand("Ocean County Detention Center",jx,jz,110,72,2,"W","concrete","DETENTION CENTER",{essential:true,hollow:open});IN.jail(B.P(jx,jz),[-1,0],J);lot(150,206,1212,1236);
  part(J,"ReleasePoint",[8,.2,8],{p:[143,.66,1150],r:I},[80,200,120],"SmoothPlastic",{ghost:true,flat:true,clear:.6});}
lot(-116,-30,1000,1084);drive("Main St",[-30,1042],28,18);billboard(part("Pads","Impound",[44,.3,28],{p:[-86,.8,1022],r:I},[240,140,20],"SmoothPlastic",{ghost:true,flat:true,clear:.6,tags:["Impound"]}),"Impound Lot",6,200);pad(-60,1068,[1,0],"Civilian");
stand("Public Works Depot",-200,1186,96,44,1,"S","concrete","PUBLIC WORKS");lot(-286,-152,1212,1290);drive("Cedar St",[-290,1250],28,20);pad(-200,1262,[-1,0],"Civilian");
stand("CSHP Troop B Post",-120,1308,70,30,1,"S","slate","HIGHWAY PATROL",{essential:true,hollow:open});IN.highway(B.P(-120,1308),[0,1]);lot(-170,-70,1326,1378);drive("Old Farm Rd",[-120,1380],28,14);pad(-142,1352,[0,1],"CSHP");hook("TeamSpawn",-96,1346,{Team:"CSHP"},1.2);
stand("Ocean County Freight",260,1330,90,40,1,"S","concrete","OCEAN COUNTY FREIGHT");lot(205,315,1346,1388);drive("Old Farm Rd",[260,1420],30,24);pad(234,1370,[0,1],"Civilian");kiosk("DropPoint","DropPoint",296,1378,[6,.4,6],[255,140,0],"Delivery",{DisplayName:"Ocean County Freight"});
for(let i=0;i<6;i++)part("Props","Crops",[90,1,4],{p:[-520,.3,1080+i*12],r:I},[110,150,50],"Grass",i%2?{}:{tags:["WorkSpot"],attrs:{Job:"Farmer"}});
for(let i=0;i<10;i++){const x=470+(i%5)*22,z=1060+Math.floor(i/5)*24;B.trees.push(put(x,z,1.5));if(i%2===0)kiosk("WorkSpot","WorkSpot",x+3,z,[2,2,2],[100,70,45],null,{Job:"Logger"});}
// ================================================================ riverfront and bridges (world coordinates)
face(part("Riverfront","ParkSign",[20,3.4,1],look([-300,2.4,598],[0,-1]),C.stone,"Limestone"),"RIVERFRONT PARK",[60,52,44],{max:250});
K.state.xf=null;const xAt=(r,z)=>{const p=r.C.reduce((a,b)=>Math.abs(b[1]-z)<Math.abs(a[1]-z)?b:a);return p[0];};
{const z=RIVER[0];// the walk stops at each road so there is no step across the lanes
  {let a=X0+12;const cuts=[road("Main St"),road("Cedar St")].map(r=>{return{x:xAt(r,z-12),h:r.w/2+13.5};}).sort((p,q)=>p.x-q.x);
  for(const k of[...cuts,{x:X1-12,h:0}]){const b=k.x-k.h;part("Riverfront","Promenade",[b-a,.6,16],{p:[(a+b)/2,.18,z-12],r:I},[186,172,150],"Brick",{flat:true});a=k.x+k.h;}}
  const gapsAt=z=>[road("Main St"),road("Cedar St")].map(r=>{return{x:xAt(r,z),h:r.w/2+15.5};});const gaps=gapsAt(z);
  for(const s of[0,1]){const zz=s?RIVER[1]+.6:RIVER[0]-.6;let a=X0+2;for(const k of gapsAt(zz).sort((p,q)=>p.x-q.x).concat([{x:X1-2,h:0}])){const b=k.x-k.h;const l=b-a;if(l>4){part("Riverfront","WallCap",[l,1.6,3.4],{p:[(a+b)/2,0,s?RIVER[1]-.6:RIVER[0]+.6],r:I},C.stone,"Concrete");part("Riverfront","RailTop",[l,.4,.5],{p:[(a+b)/2,4.4,zz],r:I},C.metal,"Metal");part("Riverfront","RailMid",[l,.25,.25],{p:[(a+b)/2,2.6,zz],r:I},C.metal,"Metal");const n=Math.ceil(l/14);for(let i=0;i<=n;i++)part("Riverfront","RailPost",[.5,4,.5],{p:[a+i*l/n,2.6,zz],r:I},C.metal,"Metal");}a=k.x+k.h;}}
  for(let x=-840;x<=840;x+=70)if(gaps.every(k=>Math.abs(x-k.x)>k.h+14)){B.trees.push([x,z-62,1.4]);(B.benches=B.benches||[]).push([x+30,z-21.5,[0,1]]);B.lamps=(B.lamps||[]).concat([[x+12,z-18]]);}}
for(const[n,light]of[["Main St",[190,182,166]],["Cedar St",[146,84,66]]]){const r=road(n);let s0=0,s1=0;for(let s=0;s<r.len;s++){const z=on(r,s).p[1];if(z<RIVER[0]-2)s0=s;if(z<RIVER[1]+2)s1=s+1;}const w=r.w+30;const g=K.group(n+" Bridge",K.G("Bridges"));
  strip(g,"Deck",run(r,s0,s1),w,-.6,2.6,C.concrete,"Concrete",{});for(const k of[-.36,-.12,.12,.36])strip(g,"Girder",run(r,s0,s1,k*w),2,-3,3.4,light,"Concrete",{});
  for(const side of[-1,1]){strip(g,"Parapet",run(r,s0,s1,side*(w/2-.6)),1.2,3.2,3.6,light,"Concrete",{});strip(g,"Rail",run(r,s0,s1,side*(w/2-.6)),.5,4.6,.5,C.metal,"Metal",{});for(let s=s0+4;s<s1;s+=12){const q=off(on(r,s),side*(w/2-.6));part(g,"RailPost",[.5,1.4,.5],{p:[q[0],3.8,q[1]],r:I},C.metal,"Metal");}}
  for(const k of[.2,.4,.6,.8]){const q=on(r,s0+(s1-s0)*k),f=look([q.p[0],0,q.p[1]],q.d);part(g,"PierCap",[w-4,3,7],at(f,[0,-6,0]),light,"Concrete");for(const u of n==="Main St"?[-28,0,28]:[-18,18])part(g,"Pier",[16,5,5],at(f,[u,-14.5,0],rot("z",90)),light,"Concrete",{shape:"Cylinder"});}}
// ================================================================ gameplay spots
K.state.xf=B.layout;
kiosk("Register","Robbable",45.6,-262,[4,4,2],[60,60,60],null,{DisplayName:"Quik Mart",Tier:"store"},[-1,0]);kiosk("Register","Robbable",597,252,[4,4,2],[60,60,60],null,{DisplayName:"Coastal Fuel",Tier:"store"},[-1,0]);
kiosk("Register","Robbable",-46.8,-62,[4,4,2],[60,60,60],null,{DisplayName:"Greenville Savings Bank",Tier:"bank"},[1,0]);kiosk("Register","Robbable",-46.8,160,[4,4,2],[60,60,60],null,{DisplayName:"Carolina Jewelers",Tier:"commercial"},[1,0]);
kiosk("GunCounter","GunStore",-342,362,[4,4,2],[50,50,50],"Carolina Arms",{},[0,-1]);
for(let[n,x,z]of[["Main St",-36,-190],["Main St",36,330],["Market St",180,14],["Market St",-200,87],["Union Ave",-300,-447],["Riverside Dr",150,590]])B.inWorld(()=>{[x,z]=B.W(x,z);const r=road(n),q=B.nearest(r,[x,z]),o=on(r,q.s),sd=Math.sign((x-o.p[0])*right(o.d)[0]+(z-o.p[1])*right(o.d)[1]);const p=off(o,sd*(r.w/2+6.5)),inw=right(o.d).map(v=>-v*sd),f=look([p[0],.5,p[1]],inw);
  billboard(part("Props","BusStop",[8,.3,4],at(f,[0,.15,0]),[40,120,200],"SmoothPlastic",{ghost:true,tags:["BusStop"]}),"Bus Stop",5,140);part("Props","ShelterBack",[10,7.5,.3],at(f,[0,3.8,2.4]),C.glass,"Glass",{clear:.4});part("Props","ShelterRoof",[11,.4,5],at(f,[0,7.8,.4]),C.metal,"Metal");for(const s of[-1,1])part("Props","ShelterPost",[.4,7.6,.4],at(f,[s*4.8,3.8,2.3]),C.metal,"Metal");B.stops=(B.stops||[]).concat([p]);});
for(const[n,x,z]of[["Quik Mart",45.5,-294],["Foundry Brewing Co",-46.8,470],["Harbor Grill",443,150],["Greenville Auto Repair",-490,284]])kiosk("DropPoint","DropPoint",x,z,[6,.4,6],[255,140,0],"Delivery",{DisplayName:n});
for(const[x,z]of[[-36,470],[36,470],[110,30+80],[-203,180],[443,-60],[350,470],[-420,-95],[-520,1150]])B.inWorld(()=>spot("FireSpot",...B.W(x,z)));
for(const[n,x,z]of[["the Town Square",40,-110],["Main and Market",38,12],["the Riverfront Park",-380,660],["the bus terminal",-355,-322],["Harbor Grill",441,200],["the Harbor St parking lot",350,480],["College Ave",330,-236],["the Cedar St lofts",-250,480],["the Main St bridge approach",40,930],["Old Farm Rd",-40,1378]])B.inWorld(()=>spot("PoliceCallSpot",...B.W(x,z),{DisplayName:n}));
[[-235,-215],[205,-215],[-450,52],[467,62],[-225,300],[215,300],[0,560]].map(p=>B.W(...p)).forEach(([x,z],i)=>B.inWorld(()=>part("Hooks","PatrolCheckpoint",[6,.2,6],{p:[x,.12,z],r:I},[80,170,255],"Neon",{ghost:true,flat:true,clear:.5,tags:["PatrolCheckpoint"],attrs:{CheckpointId:"cp"+(i+1)}})));
for(let[n,x,z]of[["Main St",36,-560],["Market St",-560,26],["Market St",560,110],["Main St",60,960]])B.inWorld(()=>{[x,z]=B.W(x,z);const r=road(n),q=B.nearest(r,[x,z]),o=on(r,q.s),sd=Math.sign((x-o.p[0])*right(o.d)[0]+(z-o.p[1])*right(o.d)[1]),p=off(o,sd*(r.w/2+3));part("Props","CameraPole",[.8,15,.8],{p:[p[0],8,p[1]],r:I},C.metal,"Metal");part("Props","TrafficCamera",[2,1.8,3],{p:[p[0],15.8,p[1]],r:I},[40,40,45],"Metal",{tags:["TrafficCamera"],attrs:{Radius:40,Powered:true}});});
K.state.xf=null;part("Hooks","SpeedZone",[B.X1-B.X0-20,1,B.RIVER[0]-B.Z0-20],{p:[0,30,(B.RIVER[0]+B.Z0)/2],r:I},[0,0,0],"SmoothPlastic",{ghost:true,noquery:true,flat:true,clear:1,tags:["SpeedZone"],attrs:{Limit:58}});
// housing plots along Union Ave, fronts face the street
{const W={apartment:30,small:26,suburban:36,luxury:48};const order=["apartment","small","suburban","luxury","small","apartment","apartment","suburban","small","luxury","suburban","apartment"],n={};let x=-668;const U=road("Union Ave");B.plots=[];for(const t of order){const w=W[t];if(x<40&&x+w+18>-44)x=46;const bx=x+w/2,uz=Math.min(...[x,x+w+16].map(q=>U.C.reduce((a,b)=>Math.abs(b[0]-q*B.S)<Math.abs(a[0]-q*B.S)?b:a)[1]));const bz=uz-22-14-28*B.S; // the plot's own frame: x scaled, z from the yard front
  n[t]=(n[t]||0)+1;K.state.xf=()=>({s:B.S,c:[0,bz]});hook("PropertyPlot",bx,0,{Tier:t,PropertyId:t+"_"+n[t]});lot(bx+w/2-1,bx+w/2+15,1,27);drive("Union Ave",[x+w+7,26],16,3);B.plots.push({name:t+n[t],x:bx*B.S,z:bz-21*B.S,w:w*B.S,d:30*B.S});K.state.xf=null;x+=w+14+30;}
  if(x*B.S>B.X1-10)throw Error("plots run off the map "+x);}
