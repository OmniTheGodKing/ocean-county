// Downtown Greenville: local streets and buildings. Same units and axes as layout.js (studs, x east, z south).
// Main, Market, Union, Riverside and the Cedar St bridge road come from layout.js.
const streets=[
  {name:"Foundry St",w:32,pts:[[-480,-470],[-470,-150],[-455,45],[-440,300],[-420,560]]},
  {name:"Cedar St",w:32,pts:[[-235,-480],[-235,0],[-225,300],[-215,560]]},
  {name:"Main St",w:60,pts:[[0,-600],[0,0],[0,640]]},
  {name:"Court St",w:32,pts:[[205,-480],[205,0],[215,300],[225,565]]},
  {name:"Harbor St",w:32,pts:[[460,-460],[455,-150],[470,60],[475,300],[480,570]]},
  {name:"Union Ave",w:44,pts:[[-640,-450],[-480,-470],[-235,-480],[0,-475],[205,-480],[460,-460],[640,-430]]},
  {name:"College Ave",w:32,pts:[[-475,-235],[-235,-215],[0,-215],[205,-215],[456,-205]]},
  {name:"Market St",w:60,pts:[[-640,65],[-450,45],[0,50],[465,60],[640,85]]},
  {name:"Water St",w:32,pts:[[-440,315],[-225,300],[0,300],[215,300],[475,315]]},
  {name:"Riverside Dr",w:44,pts:[[-640,550],[-420,560],[0,560],[480,570],[640,570]]},
];
// [name, x, z, width, depth, kind, floors, faces, style]  faces = the street side with the door and sign
const buildings=[
  ["GPD HQ",-112,-390,104,90,"law",3,"E"],
  ["Bus Terminal",-355,-375,130,80,"svc",1,"S","stone"],
  ["SBI Office",81,-396,60,74,"law",5,"W","slate"],["Corner Store",81,-278,60,50,"shop",2,"W","brick"],["Theater",147,-345,48,150,"shop",2,"E","tan"],
  ["City Hall",330,-345,150,130,"gov",4,"S","stone"],
  ["Garage",-355,-95,130,140,"svc",5,"E","concrete"],
  ["Bank",-76,-62,52,116,"shop",6,"E","stone"],["Offices",-166,-138,66,80,"shop",8,"W","slate"],["Diner",-166,-35,66,50,"shop",1,"S","red"],
  ["Town Square",103,-82,120,180,"park",0],
  ["Job Center",277,-143,78,72,"gov",2,"W","tan"],["Realty",277,-31,78,60,"shop",3,"S","cream"],["Apartments",390,-86,60,168,"home",6,"E","brick"],
  ["Fire Station 1",-339,140,146,90,"law",2,"S","red"],
  ["Shops",-80,177,60,156,"shop",3,"E","cream"],["Apartments",-162,182,62,164,"home",4,"W","brick"],
  ["Courthouse",116,178,116,130,"gov",3,"W","stone"],
  ["Hotel",291,182,84,150,"shop",7,"N","tan"],["Restaurants",404,185,70,146,"shop",2,"E","red"],
  ["Pawn + Arms",-355,430,76,130,"shop",2,"N","concrete"],["Lofts",-282,430,50,160,"home",4,"E","brick"],
  ["Brewery",-116,430,132,150,"shop",2,"E","red"],["Apartments",111,430,122,150,"home",5,"W","cream"],
  ["Parking lot",350,435,180,140,"svc",0],
];
module.exports={streets,buildings};
