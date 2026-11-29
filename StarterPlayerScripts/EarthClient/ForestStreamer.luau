--!strict
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Region=require(Shared.ForestRegion)
local Placement=require(Shared.FoliagePlacement)
local Grounding=require(Shared.FoliageGrounding)
local Transport=require(Shared.FoliageTransport)
local Http=game:GetService("HttpService")
local Visibility=require(script.Parent.FoliageVisibility)
local Streamer={}
Streamer.__index=Streamer
Streamer.MaxCachedTiles=64

function Streamer.New()
 Region.Preload()
 return setmetatable({Cache={},Focus=nil},Streamer)
end

function Streamer:Reset()
 self.Cache={};self.Focus=nil
end

function Streamer:Collect(Data,Root,Settings,Density,Budget,Radius,Checkpoint,View)
 local Folder=Data:FindFirstChild("CanopyGrounding")
 local Options,Total,Pending,Ready={},0,0,0
 if not Folder then return Options,Total,Pending,Ready end
 local S=Settings.StudsPerMeter
 local X,Z=(Root.Position.X-Settings.WorldOffsetX)/S,(Root.Position.Z-Settings.WorldOffsetZ)/S
 if not self.Focus or (X-self.Focus.X)^2+(Z-self.Focus.Z)^2>80^2 then self.Focus={X=X,Z=Z} end
 local Sources={}
 for _,Source in Folder:GetChildren() do
  local Mask=Region.Tile(Source.Name)
  if not Mask then continue end
  local Tile=Mask.Data
  local DX=math.max(Tile.MinX-X,0,X-Tile.MinX-Tile.Size)
  local DZ=math.max(Tile.MinZ-Z,0,Z-Tile.MinZ-Tile.Size)
  if (DX*DX+DZ*DZ)*S*S>Radius*Radius then continue end
  local Priority=0
  if View then
   local MinY=Settings.WorldOffsetY+(-500-Settings.ElevationOriginMeters)*S*Settings.ElevationExaggeration
   local MaxY=Settings.WorldOffsetY+(2500-Settings.ElevationOriginMeters)*S*Settings.ElevationExaggeration
   Priority=View:Classify("forest-tile:"..Source.Name,
    Vector3.new(Settings.WorldOffsetX+Tile.MinX*S,MinY,Settings.WorldOffsetZ+Tile.MinZ*S),
    Vector3.new(Settings.WorldOffsetX+(Tile.MinX+Tile.Size)*S,MaxY,Settings.WorldOffsetZ+(Tile.MinZ+Tile.Size)*S),false)
   if Priority==nil then continue end
  end
  local FX=math.max(Tile.MinX-self.Focus.X,0,self.Focus.X-Tile.MinX-Tile.Size)
  local FZ=math.max(Tile.MinZ-self.Focus.Z,0,self.Focus.Z-Tile.MinZ-Tile.Size)
  table.insert(Sources,{Source=Source,Mask=Mask,Priority=Priority,Distance=FX*FX+FZ*FZ})
 end
 table.sort(Sources,function(A,B) return if A.Priority~=B.Priority then A.Priority<B.Priority elseif A.Distance~=B.Distance then A.Distance<B.Distance else A.Source.Name<B.Source.Name end)
 local Retained={}
 -- Keep a bounded pool of nearby candidates; the shared renderer applies the
 -- visible budget. Low does not generate or retain the full Ultra population.
 local PoolLimit=math.max(1200,Budget*2)
 for _,Item in Sources do
  if #Options>=PoolLimit then break end
  local Source=Item.Source
  Retained[Source]=true
  local Entry=self.Cache[Source]
  if not Entry then
   local Payload=Transport.Read(Source)
   if not Payload then Pending+=1;continue end
   local Terrain=Http:JSONDecode(Payload)
   local Layer=Region.Data()
   assert(Terrain.Version==Region.Version and Terrain.RegionId==Layer.Id and Terrain.MinX==Item.Mask.Data.MinX
    and Terrain.MinZ==Item.Mask.Data.MinZ and Terrain.Size==1920,"Forest terrain identity mismatch")
   Region.IndexTerrain(Terrain,Checkpoint)
   Entry={Terrain=Terrain};self.Cache[Source]=Entry
  end
  if Entry.Density~=Density then
   Entry.Candidates=Region.Generate(Item.Mask,Entry.Terrain,Settings,Density,Placement,Grounding,Checkpoint)
   Entry.Density=Density
   local All={}
   for Index,C in Entry.Candidates do
    table.insert(All,{Key=C[10],Tier=C[9],Candidate=C,Position=Vector3.new(Settings.WorldOffsetX+C[2]*S,
     Settings.WorldOffsetY+(C[3]-Settings.ElevationOriginMeters)*S*Settings.ElevationExaggeration,
     Settings.WorldOffsetZ+C[4]*S),CanopyTerrain=Entry.Terrain})
    if Index%128==0 then Checkpoint() end
   end
   Entry.Cells=Visibility.Cells(All,"forest:"..Source.Name,Checkpoint)
  end
  Entry.UsedAt=os.clock()
  Ready+=1;Total+=#Entry.Candidates
  local Selected={}
  if View then View:Append(Entry.Cells,Selected,Checkpoint)
  else for _,Cell in Entry.Cells do for _,Option in Cell.Options do table.insert(Selected,table.clone(Option)) end end end
  for Index,Option in Selected do
   Option.Distance=(Option.Position-Root.Position).Magnitude
   if Option.Distance<=Radius then table.insert(Options,Option) end
   if Index%128==0 then Checkpoint() end
  end
  Checkpoint()
 end
 -- Keep a bounded warm population outside the current camera selection.
 -- Looking away must not throw away decoded terrain and generated candidates.
 local Warm={}
 local ActiveTiles=0
 for Source,Entry in self.Cache do
  if Retained[Source] then ActiveTiles+=1
  else table.insert(Warm,{Source=Source,Entry=Entry}) end
 end
 table.sort(Warm,function(A,B) return (A.Entry.UsedAt or 0)>(B.Entry.UsedAt or 0) end)
 local Count,Candidates=ActiveTiles,0
 local WarmBudget=math.min(240000,Budget*2)
 for _,Item in Warm do
  local Size=#(Item.Entry.Candidates or {})
  if Count<Streamer.MaxCachedTiles and Candidates+Size<=WarmBudget then Count+=1;Candidates+=Size
  else self.Cache[Item.Source]=nil end
 end
 self.WarmCandidates=Candidates
 return Options,Total,Pending,Ready
end

function Streamer.Ground(Terrain,Candidate,Settings)
 return Region.GroundAt(Terrain,Candidate[2],Candidate[4],Settings.FootprintStuds/Settings.StudsPerMeter)
end

return Streamer
