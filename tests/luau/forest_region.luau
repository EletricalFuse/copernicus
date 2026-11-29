local fs,luau,serde,process,R=require("@lune/fs"),require("@lune/luau"),require("@lune/serde"),require("@lune/process"),require("@lune/roblox")
local Parallel,Modules=false,{}
local Parent=setmetatable({}, {__index=function(_,Name) return Name end})
local function Load(Name)
 assert(not Parallel,"require in parallel")
 if not Modules[Name] then Modules[Name]=luau.load(fs.readFile("ReplicatedStorage/EarthShared/"..Name..".luau"),{environment={script={Parent=Parent},require=Load}})() end
 return Modules[Name]
end
local Region,P,G,T=Load("ForestRegion"),Load("FoliagePlacement"),Load("FoliageGrounding"),Load("FoliageTransport")
local Step=function() end
for _,Sample in serde.decode("json",fs.readFile("tests/luau/fixtures/forest_hash.json")) do
 assert(P.Random(Sample[1],Sample[2],1,31)==Sample[3] and P.Random(Sample[1],Sample[2],1,32)==Sample[4],"Python/Luau jitter hash mismatch")
end
local Data=Region.Data()
local Staged=serde.decode("json",fs.readFile("resources/terrain/alps-forests-20km.json"))
assert(#Data.Tiles==247 and Data.PotentialTrees==3288152)
local Count,Names=0,{}
for Index,Tile in Data.Tiles do
 assert(not Names[Tile.Name]);Names[Tile.Name]=true
 assert(serde.encode("json",Tile.Rows)==serde.encode("json",Staged.Tiles[Index].Rows))
 local Total,LastRow=0,-1
 for _,Line in Tile.Rows do
  assert(Line[1]>LastRow and Line[1]>=0 and Line[1]<240);LastRow=Line[1]
  assert((#Line-1)%3==0)
  local Last=-1
  for I=2,#Line,3 do
   assert(Line[I]>Last and Line[I]<=Line[I+1] and Line[I+1]<240 and (Line[I+2]==2 or Line[I+2]==3));Last=Line[I+1]
   Total+=Line[I+1]-Line[I]+1
   for _,C in {Line[I],Line[I+1]} do
    local Col,Row=Tile.MinX/8+C,Tile.MinZ/8+Line[1]
    local X=(Col+0.4+0.2*P.Random(Col,Row,1,31))*8
    local Z=(Row+0.4+0.2*P.Random(Col,Row,1,32))*8
    assert(Region.Mask(X,Z)==Line[I+2] and X*X+Z*Z<=20000^2+1e-6)
   end
  end
 end
 assert(Total==Tile.Count);Count+=Total
end
assert(Count==Data.PotentialTrees)
local Settings=table.clone(Load("TestPresets").GetStartup())
assert(Region.Matches(Settings))
local Other=table.clone(Settings);Other.TerrainSeed=2;assert(not Region.Matches(Other))
Other=table.clone(Settings);Other.Longitude=0;assert(not Region.Matches(Other))
Other=table.clone(Settings);Other.ChunkSizeMeters=960;assert(not Region.Matches(Other))
Other=table.clone(Settings);Other.AppearanceMode="Palette";assert(not Region.Matches(Other))
print("PASS all 247 staged Luau/JSON masks agree: unique rows/runs, world seams, circular bounds, counts and origin/seed isolation")
local Root=assert(process.args[1],"cached real terrain directory required")
local Manifest=serde.decode("json",fs.readFile(Root.."/manifest.json"))
local Biome=Load("BiomeRules").Resolve(Settings.Latitude,Settings.Longitude)
local StreamSource=luau.load(fs.readFile("ServerStorage/EarthData/AlpsStreams20km.luau"),{environment={script={Parent=Parent},require=function(Name) return luau.load(fs.readFile("ServerStorage/EarthData/"..Name..".luau"))() end}})()
local Worker=luau.load(fs.readFile("ServerScriptService/EarthServer/FoliageTask.luau"),{environment={require=function(V)return V end,
 game={GetService=function(_,Name) return if Name=="HttpService" then {JSONEncode=function(_,V)return serde.encode("json",V) end} else {WaitForChild=function()return {FoliagePlacement=P,FoliageTransport=T,ForestRegion=Region}end} end}}})()
Worker.Preload()
local Sources,RealTerrain,Total,Edge,Inner,Bytes,UnpackedBytes={}, {},0,0,0,0,0
for _,Pair in {{-1,-1},{-1,0},{0,0},{1,1},{-4,-7},{4,-7}} do
 local Tile
 for _,Item in Load("TileMath").Plan(Settings) do if Item.Column==Pair[1] and Item.Row==Pair[2] then Tile=Item end end
 assert(Tile)
 local Pack=serde.decode("json",fs.readFile(Root..string.format("/pack-%d-%d.json",math.floor(Pair[1]/2),math.floor(Pair[2]/2))))
 local Grid
 for _,Item in Pack.Tiles do if Item.Column==Pair[1] and Item.Row==Pair[2] then Grid=Item.Grid end end
 local Mesh=Load("TerrainMesher").Build({Tile=Tile,Grid=Grid,Water=Load("WaterData").ForTile(Manifest.Water,Tile,Settings.ShorelineBlendMeters),Streams=Load("StreamData").ForTile(StreamSource,Tile)},Settings,Step)
 Parallel=true
 local Result=Worker.Build(Mesh,Settings,Biome,Step)
 Parallel=false
 for _,C in serde.decode("json",Result.CandidatePayload) do assert(C[1]~="Pine" or Region.Mask(C[2],C[4])==0) end
 local Mask=Region.Tile("Tile_"..Pair[1].."_"..Pair[2])
 if not Mask then assert(Result.CanopyPayload==nil);continue end
 local Terrain=serde.decode("json",assert(Result.CanopyPayload))
 Bytes+=#Result.CanopyPayload
 local FaceCount=Mesh.SurfaceTriangleCount+(if Mesh.StreamMesh then Mesh.StreamMesh.SurfaceTriangleCount else 0)
 assert(Terrain.Version==2 and Terrain.RegionId==Data.Id and #Terrain.Faces<=FaceCount)
 local RetainedFaces=#Terrain.Faces
 Region.IndexTerrain(Terrain,Step)
 assert(#Terrain.Triangles==RetainedFaces and Terrain.Vertices==nil and Terrain.Faces==nil)
 local Original={}
 local function AddOriginal(Source,Stream)
  for Face=1,Source.SurfaceTriangleCount do
   local T={}
   for Corner=1,3 do
    local Position=Source.Positions[Source.Indices[(Face-1)*3+Corner]]
    table.insert(T,Position.X+Mesh.Tile.MinX);table.insert(T,Position.Y);table.insert(T,Position.Z+Mesh.Tile.MinZ)
   end
   T[10]=if Stream or Source.FaceSurfaces[Face]=="Water" then 1 else 0
   T[11]=if Stream then 80 else Source.FaceLandCover[Face]
   T[12]=if Stream then "Water" else Source.FaceSurfaces[Face]
   T[13]=if Stream then -1 else Source.FaceRgb[Face]
   table.insert(Original,T)
  end
 end
 AddOriginal(Mesh,false);if Mesh.StreamMesh then AddOriginal(Mesh.StreamMesh,true)end
 UnpackedBytes+=#serde.encode("json",Original)
 Original=serde.decode("json",serde.encode("json",Original))
 local OriginalFaces={};for _,T in Original do OriginalFaces[serde.encode("json",T)]=true end
 for _,T in Terrain.Triangles do assert(OriginalFaces[serde.encode("json",T)],"Support face changed during packing")end
 local FullTerrain=table.clone(Terrain);FullTerrain.Triangles=Original;FullTerrain.Buckets=nil;Region.IndexTerrain(FullTerrain,Step)
 local Before=os.clock()
 local High=Region.Generate(Mask,Terrain,Settings,8,P,G,Step)
 local Full=Region.Generate(Mask,FullTerrain,Settings,8,P,G,Step)
 assert(serde.encode("json",High)==serde.encode("json",Full),"Support pruning changed placement")
 local Seen={}
 for Index,C in High do
  assert(not Seen[C[10]] and C[1]=="Pine" and C[3]<=2100 and C[7]=="Grass")
  Seen[C[10]]=C
  local Y,Water=G.Height(Region.GroundAt(Terrain,C[2],C[4],0),C[2],C[4]);assert(math.abs(Y-C[3])<1e-6 and not Water)
  if Index%997==1 then
   local SeatSettings=table.clone(Settings);SeatSettings.FootprintStuds=Settings.FoliageFootprintStuds or 8
   local Bounds={MinX=-0.3,MaxX=0.3,MinZ=-0.3,MaxZ=0.3,MinY=0,BaseMaxY=0}
   local Radius=SeatSettings.FootprintStuds/Settings.StudsPerMeter
   local Pruned,PrunedIssue=G.PivotSeat(C,Region.GroundAt(Terrain,C[2],C[4],Radius),Bounds,SeatSettings)
   local Complete,CompleteIssue=G.PivotSeat(C,Region.GroundAt(FullTerrain,C[2],C[4],Radius),Bounds,SeatSettings)
   assert(PrunedIssue==CompleteIssue and ((Pruned==nil and Complete==nil) or math.abs(Pruned-Complete)<1e-9),"Support pruning changed trunk seating")
  end
  if C[11]==0 then Edge+=1 else Inner+=1 end
 end
 for _,C in Region.Generate(Mask,Terrain,Settings,1,P,G,Step) do assert(Seen[C[10]] and serde.encode("json",C)==serde.encode("json",Seen[C[10]])) end
 assert(not pcall(Region.Generate,Mask,Terrain,Settings,8,P,G,function()error("cancelled")end))
 local Source={Name=Mask.Data.Name,Value=Result.CanopyPayload,IsA=function(_,Class)return Class=="StringValue"end}
 table.insert(Sources,Source);RealTerrain[Source]=Terrain
 Total+=#High
 print(string.format("PASS regional real tile %s: %d accepted; Ultra+Low generate/check %.1fms (no waits)",Source.Name,#High,(os.clock()-Before)*1000))
end
assert(Total>3000 and Edge>0 and Inner>0)
local Visibility=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageVisibility.luau"),{environment={Vector3=R.Vector3}})()
local Streamer=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/ForestStreamer.luau"),{environment={
 script={Parent={FoliageVisibility=Visibility}},
 Vector3=R.Vector3,require=function(V)return V end,game={GetService=function(_,Name)
  return if Name=="HttpService" then {JSONDecode=function(_,V)return serde.decode("json",V)end} else {WaitForChild=function()return {ForestRegion=Region,FoliagePlacement=P,FoliageGrounding=G,FoliageTransport=T}end}
 end}}})()
local Client=Streamer.New()
local Folder={GetChildren=function()return Sources end}
local World={FindFirstChild=function(_,Name)return if Name=="CanopyGrounding" then Folder else nil end}
local ClientSettings=table.clone(Settings);ClientSettings.FootprintStuds=Settings.FoliageFootprintStuds
local RootPart={Position=R.Vector3.new(0,Settings.WorldOffsetY,0)}
local Options,Population,Pending,Ready=Client:Collect(World,RootPart,ClientSettings,8,50000,2350,Step)
assert(#Options>1000 and Population>=#Options and Pending==0 and Ready>0)
local Saved={};for Source,Entry in Client.Cache do Saved[Source]=Entry.Candidates end
local Repeat=Client:Collect(World,RootPart,ClientSettings,8,50000,2350,Step)
assert(#Repeat==#Options)
for Source,Entry in Client.Cache do assert(Entry.Candidates==Saved[Source],"stationary regeneration")end
local FirstFocus=Client.Focus
local View=Visibility.New()
local CameraPosition=RootPart.Position+R.Vector3.new(0,50,0)
local Direction=(Options[1].Position-CameraPosition).Unit
local Camera={CFrame=R.CFrame.new(CameraPosition)*R.CFrame.Angles(0,math.atan2(-Direction.X,-Direction.Z),0)*R.CFrame.Angles(math.asin(Direction.Y),0,0),FieldOfView=40,ViewportSize=R.Vector2.new(1600,900)}
assert(Camera.CFrame.LookVector:Dot(Direction)>0.999,"test camera must point at target")
View:Begin(Camera,RootPart.Position,0,nil)
local Front=Client:Collect(World,RootPart,ClientSettings,8,120000,2350,Step,View)
assert(#Front>0 and #Front<#Options,"camera must filter real regional terrain cells: "..#Front.."/"..#Options..", cells culled "..View.CulledCells)
local FrontIds={}
for _,Option in Front do
 assert(Option.Priority==0 or Option.Priority==1)
 FrontIds[Option.Key]=serde.encode("json",Option.Candidate)
end
local FrontCache={};for Source,Entry in Client.Cache do FrontCache[Source]=Entry.Candidates end
View:Begin(Camera,RootPart.Position,0.25,nil)
local Stationary=Client:Collect(World,RootPart,ClientSettings,8,120000,2350,Step,View)
assert(#Stationary==#Front)
for Source,Entry in Client.Cache do assert(Entry.Candidates==FrontCache[Source],"camera selection must reuse stationary regional candidates") end
local Frame=Camera.CFrame
Camera.CFrame=Frame*R.CFrame.Angles(0,math.pi,0)
View:Begin(Camera,RootPart.Position,9,nil)
Client:Collect(World,RootPart,ClientSettings,8,120000,2350,Step,View)
Camera.CFrame=Frame
View:Begin(Camera,RootPart.Position,18,nil)
local Returned=Client:Collect(World,RootPart,ClientSettings,8,120000,2350,Step,View)
assert(#Returned==#Front)
for _,Option in Returned do assert(FrontIds[Option.Key]==serde.encode("json",Option.Candidate),"camera return changed deterministic placement") end
print(string.format("PASS real regional camera cells: %d/%d selected; stationary cache and turn-return placement preserved",#Front,#Options))
RootPart.Position+=R.Vector3.new(1,0,0)
Client:Collect(World,RootPart,ClientSettings,8,50000,2350,Step);assert(Client.Focus==FirstFocus)
local Low=Client:Collect(World,RootPart,ClientSettings,1,600,600,Step)
for _,Option in Low do assert(Option.Tier==1 and Option.Distance<=600)end
Client:Reset();assert(next(Client.Cache)==nil and Client.Focus==nil)
local Original=Sources[1].Value;Sources[1].Value=""
local _,_,Waiting=Client:Collect(World,RootPart,ClientSettings,8,50000,2350,Step);assert(Waiting>=1)
Sources[1].Value=Original
RootPart.Position=R.Vector3.new(100000,0,100000)
local Far=Client:Collect(World,RootPart,ClientSettings,8,50000,2350,Step);assert(#Far==0 and (Client.WarmCandidates or 0)<=100000,"far visits retain only a bounded warm candidate cache")
Client:Reset();assert(next(Client.Cache)==nil)
assert(Bytes<UnpackedBytes/2,"Indexed support payload failed to shrink repeated coordinates")
print(string.format("PASS real regional terrain: %d trees (%d edge/%d inner), %.1f -> %.1fKiB tile supports; worker requires preloaded; nested tiers, cancellation, client cache reuse/eviction and incomplete transport",Total,Edge,Inner,UnpackedBytes/1024,Bytes/1024))
