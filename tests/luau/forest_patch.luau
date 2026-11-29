local fs,luau,serde,process=require("@lune/fs"),require("@lune/luau"),require("@lune/serde"),require("@lune/process")
local Parent=setmetatable({}, {__index=function(_,Name) return Name end})
local Modules,Load={},nil
Load=function(Name)
 if not Modules[Name] then Modules[Name]=luau.load(fs.readFile("ReplicatedStorage/EarthShared/"..Name..".luau"),{
  environment={script={Parent=Parent},require=Load}})() end
 return Modules[Name]
end
local Forest,Layer,P=Load("ForestPatch"),Load("ForestPatchData"),Load("FoliagePlacement")
local function Step() end
local Test={Id="test",Outer={{-120,-120},{120,-120},{120,120},{-120,120}},Holes={{{-12,-12},{12,-12},{12,12},{-12,12}}}}
assert(Forest.Distance(Test,0,0)==nil and Forest.Distance(Test,200,0)==nil)
assert(Forest.Distance(Test,20,0)==8 and Forest.Distance(Test,110,0)==10)
local Whole=Forest.Points(Test,{MinX=-120,MinZ=-120,Size=240},1,P.Random,Step)
local Seen={}
local Coordinates={}
for _,Point in Whole do
 assert(Forest.Distance(Test,Point.X,Point.Z)~=nil and not Seen[Point.Key])
 local Key=Point.X..":"..Point.Z
 assert(not Coordinates[Key],"Repeated tree position")
 Coordinates[Key]=true;Seen[Point.Key]=Point
end
for _,A in Whole do for _,B in Whole do
 if A~=B then assert((A.X-B.X)^2+(A.Z-B.Z)^2>=(Forest.SpacingMeters*0.8)^2-1e-8,"Spacing floor violated") end
end end
local Count=0
for X=-120,0,120 do for Z=-120,0,120 do
 for _,Point in Forest.Points(Test,{MinX=X,MinZ=Z,Size=120},1,P.Random,Step) do
  local Expected=assert(Seen[Point.Key]);assert(Point.X==Expected.X and Point.Z==Expected.Z and Point.Tier==Expected.Tier)
  Seen[Point.Key]=nil;Count+=1
 end
end end
assert(Count==#Whole and next(Seen)==nil,"Tile split changed/doubled points")
assert(not pcall(Forest.Points,Test,{MinX=-120,MinZ=-120,Size=240},1,P.Random,function() error("cancelled") end))
P.Preload()
local function Flat(Tile,Water)
 return {Tile=Tile,Positions={{X=0,Y=1500,Z=0},{X=Tile.Size,Y=1500,Z=0},{X=Tile.Size,Y=1500,Z=Tile.Size},{X=0,Y=1500,Z=Tile.Size}},
  Indices={1,2,3,1,3,4},SurfaceTriangleCount=2,FaceLandCover={10,10},FaceSurfaces={if Water then "Water" else "Grass",if Water then "Water" else "Grass"},FaceRgb={0x325A40,0x325A40}}
end
local Settings={Latitude=Layer.Latitude,Longitude=Layer.Longitude,TerrainSeed=1,ElevationExaggeration=1,StudsPerMeter=0.2,FoliageFootprintStuds=8,FoliageForestPatch=true}
local Biome=Load("BiomeRules").Resolve(Layer.Latitude,Layer.Longitude)
local Tile={MinX=-1920,MinZ=-1920,Size=3840}
local Candidates,Ground=P.Plan(Flat(Tile),Settings,Biome,Step)
assert(#Candidates==#Ground and #Candidates>3000)
local Counts={[1]=0,[2]=0,[4]=0,[8]=0}
for Index,Candidate in Candidates do
 if Candidate[11] then
  assert(Candidate[1]=="Pine" and Forest.Distance(Layer,Candidate[2],Candidate[4])==Candidate[11])
  for Tier in Counts do if P.Tier(Candidate)<=Tier then Counts[Tier]+=1 end end
  assert(#Ground[Index]>0)
 end
end
assert(Counts[1]<Counts[2] and Counts[2]<Counts[4] and Counts[4]<Counts[8])
assert(#P.Plan(Flat(Tile,true),Settings,Biome,Step)==0,"Water accepted trees")
local Raised=table.clone(Flat(Tile));for _,V in Raised.Positions do V.Y=4000 end
assert(#P.Plan(Raised,Settings,Biome,Step)==0,"High alpine terrain accepted trees")
local Off=table.clone(Settings);Off.FoliageForestPatch=false
local Other=table.clone(Settings);Other.Longitude=0
local Base=P.Plan(Flat(Tile),Off,Biome,Step)
local Elsewhere=P.Plan(Flat(Tile),Other,Biome,Step)
assert(serde.encode("json",Base)==serde.encode("json",Elsewhere),"Patch leaked to another origin")
print(string.format("PASS mapped patch, holes, edge distance, stable tile seams, nested tiers, water/elevation exclusions and origin isolation; dense 1/2/4/8 counts %d/%d/%d/%d",Counts[1],Counts[2],Counts[4],Counts[8]))

local Root=process.args[1]
if not Root then return end
local Manifest=serde.decode("json",fs.readFile(Root.."/manifest.json"))
local Live=Load("TestPresets").GetStartup()
Live=table.clone(Live);Live.FoliageForestRegion=false;Live.FoliageForestPatch=true
local function StreamLayer(Name)
 return luau.load(fs.readFile("ServerStorage/EarthData/"..Name..".luau"),{environment={script={Parent=Parent},
  require=function(Chunk) return luau.load(fs.readFile("ServerStorage/EarthData/"..Chunk..".luau"))() end}})()
end
local Streams=StreamLayer("AlpsStreams20km")
local Total,Edge,Interior,Bytes=0,0,0,0
local RealKeys,RealCoordinates={},{}
for _,T in Load("TileMath").Plan(Live) do
 local MinX,MinZ,MaxX,MaxZ=Forest.Bounds(Layer)
 if MaxX<T.MinX or MaxZ<T.MinZ or MinX>T.MinX+T.Size or MinZ>T.MinZ+T.Size then continue end
 local Pack=serde.decode("json",fs.readFile(Root..string.format("/pack-%d-%d.json",math.floor(T.Column/2),math.floor(T.Row/2))))
 local Grid
 for _,Entry in Pack.Tiles do if Entry.Column==T.Column and Entry.Row==T.Row then Grid=Entry.Grid end end
 local Mesh=Load("TerrainMesher").Build({Tile=T,Grid=Grid,Water=Load("WaterData").ForTile(Manifest.Water,T,Live.ShorelineBlendMeters),
  Streams=Load("StreamData").ForTile(Streams,T)},Live,Step)
 local Started=os.clock()
 local Planned,Grounds=P.Plan(Mesh,Live,Biome,Step)
 local Dense=0
 for Index,C in Planned do
  local Coordinate=C[2]..":"..C[4]
  assert(not RealKeys[C[10]] and not RealCoordinates[Coordinate],"Real tiles repeat an ID or tree position")
  RealKeys[C[10]]=true;RealCoordinates[Coordinate]=true
  if C[11] then
  assert(Forest.Distance(Layer,C[2],C[4])==C[11] and #Grounds[Index]>0)
  Dense+=1;if C[11]<=Forest.EdgeBandMeters then Edge+=1 else Interior+=1 end
  end
 end
 Total+=Dense
 Bytes+=#serde.encode("json",Planned)+#serde.encode("json",Load("FoliageTransport").PackGround(Grounds,Step))
 print(string.format("PASS real patch tile %s: %d dense/%d total; planning %.1fms (local no waits)",T.Id,Dense,#Planned,(os.clock()-Started)*1000))
end
assert(Total>1000 and Edge>0 and Interior>0,"Real patch did not form a dense usable forest")
print(string.format("PASS real mapped canopy: %d trees, %d edge/%d interior, %.1fKiB candidate+ground metadata for intersecting tiles",Total,Edge,Interior,Bytes/1024))
