// Downtown Greenville blocks, DRAFT. Same units and axes as layout.js.
const streets=[
  {name:"Foundry St",w:32,pts:[[-480,-470],[-470,-150],[-455,45],[-440,300],[-420,560]]},
  {name:"Cedar St",w:32,pts:[[-235,-480],[-235,0],[-225,300],[-215,560],[-222,640]]},
  {name:"Main St",w:60,pts:[[0,-600],[0,0],[0,640]]},
  {name:"Court St",w:32,pts:[[205,-480],[205,0],[215,300],[225,565]]},
  {name:"Harbor St",w:32,pts:[[460,-460],[455,-150],[470,60],[475,300],[480,570]]},
  {name:"Union Ave",w:44,pts:[[-640,-450],[-480,-470],[-235,-480],[0,-475],[205,-480],[460,-460],[640,-430]]},
  {name:"College Ave",w:32,pts:[[-475,-235],[-235,-215],[0,-215],[205,-215],[456,-205]]},
  {name:"Market St",w:60,pts:[[-640,65],[-450,45],[0,50],[465,60],[640,85]]},
  {name:"Water St",w:32,pts:[[-440,315],[-225,300],[0,300],[215,300],[475,315]]},
  {name:"Riverside Dr",w:44,pts:[[-640,550],[-420,560],[0,560],[480,570],[640,570]]},
];
// [name, x, z, width, depth, kind, floors]
const B=[
  ["GPD HQ",-120,-350,140,150,"law",3],
  ["Bus Terminal",-355,-350,130,120,"svc",1],
  ["Courthouse",110,178,120,140,"gov",3],
  ["City Hall",330,-345,150,130,"gov",4],
  ["Garage",-355,-95,140,150,"svc",5],
  ["Bank",-65,-60,52,120,"shop",6],["Offices",-160,-140,70,80,"shop",8],["Diner",-160,-24,70,56,"shop",1],
  ["Town Square",103,-82,120,180,"park",0],
  ["Job Center",275,-145,80,80,"gov",2],["Realty",275,-25,80,70,"shop",3],["Apartments",385,-82,80,188,"home",6],
  ["Fire Station 1",-340,180,150,130,"law",2],
  ["Shops",-70,175,60,170,"shop",3],["Apartments",-168,180,65,170,"home",4],
  ["SBI Office",75,-390,70,80,"law",5],["Corner Store",75,-290,70,55,"shop",2],["Theater",153,-345,55,150,"shop",2],
  ["Hotel",290,180,90,150,"shop",7],["Restaurants",410,185,75,150,"shop",2],
  ["Pawn + Arms",-358,430,84,130,"shop",2],["Lofts",-275,430,55,160,"home",4],
  ["Brewery",-120,430,130,150,"shop",2],["Apartments",115,430,130,150,"home",5],
  ["Parking lot",350,435,180,140,"svc",0],
];
module.exports={streets,buildings:B};
