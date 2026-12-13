// Ocean County road layout, DRAFT until Kendrick approves it. Plan only, nothing here touches Roblox.
// Units are studs. x = east, z = south (same as Roblox). Downtown's Main/Market corner is near 0,0.
const W = { highway: 92, boulevard: 60, collector: 44, rural: 32, residential: 30 };

const river = { width: 240, pts: [[-4000,1500],[-3100,1250],[-2200,1120],[-1300,980],[-500,830],[200,820],[900,900],[1700,1130],[2500,1330],[3300,1420]] };
const coast = [[3000,-4000],[3150,-3200],[3080,-2500],[3230,-1700],[3120,-900],[3200,-200],[3130,500],[3180,1150],[3000,1420],[3120,1750],[2950,2500],[3050,3300],[2900,4000]];

const roads = [
  { id:"i40", name:"I-40", type:"highway", pts:[[-2380,-4000],[-2250,-2700],[-2120,-1600],[-2150,-680],[-2260,300],[-2200,1120],[-2020,2000],[-2080,3000],[-1950,4000]] },
  { id:"us74", name:"US-74", type:"highway", pts:[[-4000,-420],[-3000,-600],[-2150,-680],[-1200,-800],[0,-760],[1100,-660],[2000,-420],[2820,-260]] },
  { id:"main", name:"Main St / Rt 15", type:"boulevard", pts:[[860,-4000],[680,-3250],[470,-2500],[170,-1950],[60,-1650],[-30,-1200],[0,-760],[0,0],[0,560],[10,820],[60,1400],[240,2100],[480,2800],[530,3400],[500,4000]] },
  { id:"market", name:"Market St", type:"boulevard", pts:[[-2245,60],[-1600,-40],[-900,90],[-450,45],[0,50],[500,60],[1100,190],[1900,230],[2780,380]] },
  { id:"ridge", name:"Ridge Ave", type:"collector", pts:[[-1250,10],[-1330,-450],[-1180,-800],[-1080,-1300],[-600,-1580],[50,-1650],[700,-1500],[1150,-1150],[1230,-640],[1180,200],[1050,560]] },
  { id:"hospital", name:"Carver Rd", type:"collector", pts:[[-1110,-1150],[-560,-1110],[-30,-1180],[560,-1120],[1180,-1080]] },
  { id:"union", name:"Union Ave", type:"collector", pts:[[-1325,-400],[-900,-430],[-480,-470],[0,-475],[460,-460],[850,-480],[1225,-540]] },
  { id:"river_dr", name:"Riverside Dr", type:"collector", pts:[[-1250,10],[-1190,290],[-800,520],[-420,560],[0,560],[480,570],[1050,560],[1500,700],[1700,1130],[1640,1500]] },
  { id:"north", name:"Northside Loop", type:"collector", pts:[[-1080,-1300],[-1130,-1900],[-850,-2400],[-300,-2640],[470,-2500],[1060,-2060]] },
  { id:"cedar", name:"Cedar St", type:"collector", pts:[[-215,560],[-250,830],[-330,1150],[-300,1425]] },
  { id:"timber", name:"Timber Rd", type:"rural", pts:[[-1080,-1300],[-1600,-1720],[-2140,-1950],[-2600,-2300],[-3050,-2500]] },
  { id:"mill", name:"Mill Creek Rd", type:"rural", pts:[[-3050,-2500],[-3250,-1900],[-3050,-1200],[-3000,-600],[-3120,200],[-2960,700],[-2990,1220],[-3270,1700],[-3000,2350]] },
  { id:"farm", name:"Old Farm Rd", type:"rural", pts:[[-3000,2350],[-2500,2150],[-2030,1950],[-1400,1700],[-700,1500],[60,1400],[800,1540],[1640,1500],[2300,1800],[2620,1850]] },
  { id:"depot", name:"Depot Rd", type:"rural", pts:[[-3000,2350],[-2600,2850],[-2080,3000],[-1200,3050],[-400,2850],[480,2800],[1300,2700],[2000,2350],[2620,1850]] },
  { id:"cove", name:"Cove Rd", type:"rural", pts:[[60,-1650],[800,-1950],[1500,-2250],[2100,-2250],[2740,-2420]] },
  { id:"coastal", name:"Coastal Hwy", type:"collector", pts:[[2740,-2420],[2880,-1800],[2740,-1000],[2820,-260],[2780,380],[2800,900],[2760,1370],[2620,1850]] },
];
const interchanges = [["i40","us74","I-40 / US-74"],["i40","market","Market St exit"],["i40","timber","Millbrook exit"],["i40","farm","Hardenville exit"],["i40","depot","Truck exit"],["us74","main","Downtown exit"],["us74","ridge","Ridge Ave exits"],["us74","mill","Mill Creek exit"]];
const towns = [
  { name:"Millbrook", at:[-3050,-2500], w:800,h:800, note:"lumber mill, homes" },
  { name:"Hardenville", at:[-3000,2400], w:1000,h:1000, note:"farms, barns" },
  { name:"Pelican Cove", at:[2700,-2400], w:700,h:600, note:"marina, coast homes" },
  { name:"Sandy Point", at:[2790,330], w:620,h:850, note:"beach, boardwalk" },
  { name:"Dunmore", at:[480,2800], w:700,h:700, note:"trucking, homes" },
];
const districts = [
  ["Downtown",0,10,1040,1060],["Midtown",20,-1180,1500,620],["Northside",60,-1960,1900,640],["West End",-1080,-230,900,960],["Eastside",1150,-280,1050,820],["Industrial",1120,480,900,420],["Market District",-1770,200,420,420],["Riverside",-760,330,560,330],
];
const sites = [["OCSO HQ + jail",250,1230,"law"],["Highway Patrol",-2060,-250,"law"],["GPD HQ",-120,-350,"law"],["Hospital + EMS",330,-1000,"med"],["Fire 1",-340,185,"med"],["Fire 2",560,-860,"med"],["Fire 3",620,2640,"med"]];
// Added from Kendrick's draft map (Dec 13)
const areas = [["Cedar Ridge Forest",-250,-3250],["Pinecrest Logging",-3150,-3400],["Quarry",-3640,-1900],["Ocean Marshlands",2080,-1150],["Saltwick Wetlands",2150,3150],["Fairview Farms",-1050,2420]];
const lakes = [[1950,-3250,330,260],[-1500,-2950,210,160],[-1650,700,130,90]];
const airport = { name:"Regional Airport", at:[-2640,1660], w:820, h:520 };

// ---- helpers ----
function spline(p, step=14){const o=[];for(let i=0;i<p.length-1;i++){const a=p[i-1]||[2*p[0][0]-p[1][0],2*p[0][1]-p[1][1]],b=p[i],c=p[i+1],d=p[i+2]||[2*c[0]-b[0],2*c[1]-b[1]];
  const n=Math.ceil(Math.hypot(c[0]-b[0],c[1]-b[1])/step);
  for(let k=0;k<n;k++){const t=k/n,t2=t*t,t3=t2*t;o.push([0,1].map(j=>.5*(2*b[j]+(c[j]-a[j])*t+(2*a[j]-5*b[j]+4*c[j]-d[j])*t2+(3*b[j]-a[j]-3*c[j]+d[j])*t3)));}}
  o.push(p[p.length-1]);return o;}
const len=p=>p.slice(1).reduce((s,q,i)=>s+Math.hypot(q[0]-p[i][0],q[1]-p[i][1]),0);
function cross(A,B){const r=[];for(let i=1;i<A.length;i++)for(let j=1;j<B.length;j++){const[a,b,c,d]=[A[i-1],A[i],B[j-1],B[j]];
  const D=(b[0]-a[0])*(d[1]-c[1])-(b[1]-a[1])*(d[0]-c[0]);if(!D)continue;
  const t=((c[0]-a[0])*(d[1]-c[1])-(c[1]-a[1])*(d[0]-c[0]))/D,u=((c[0]-a[0])*(b[1]-a[1])-(c[1]-a[1])*(b[0]-a[0]))/D;
  if(t>=0&&t<=1&&u>=0&&u<=1){const q=[a[0]+t*(b[0]-a[0]),a[1]+t*(b[1]-a[1])];if(!r.some(z=>Math.hypot(z[0]-q[0],z[1]-q[1])<60))r.push(q);}}return r;}
const near=(P,q)=>Math.min(...P.map(p=>Math.hypot(p[0]-q[0],p[1]-q[1])));
roads.forEach(r=>r.line=spline(r.pts)); river.line=spline(river.pts); const coastLine=spline(coast);
const R=Object.fromEntries(roads.map(r=>[r.id,r]));
function meets(a,b){const c=cross(a.line,b.line);for(const[e,o]of[[a,b],[b,a]])for(const q of[e.pts[0],e.pts.at(-1)])if(near(o.line,q)<30&&!c.some(z=>Math.hypot(z[0]-q[0],z[1]-q[1])<60))c.push(q);return c;}

module.exports={W,river,coast:coastLine,roads,R,interchanges,towns,districts,sites,areas,lakes,airport,spline,len,cross,near,meets};
