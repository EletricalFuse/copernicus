--!strict
-- Opt-in finite-world accumulation experiment. No camera/radius selection,
-- model clones, hidden reference models, or eviction of committed meshes.
local Storage=game:GetService("ReplicatedStorage")
local Shared=Storage:WaitForChild("EarthShared")
local Region=require(Shared.ForestRegion)
local Placement=require(Shared.FoliagePlacement)
local Grounding=require(Shared.FoliageGrounding)
local Transport=require(Shared.FoliageTransport)
local Http=game:GetService("HttpService")
local Batch=require(script.Parent.CanopyBatch)
local Builder=require(script.Parent.CanopyMeshBuilder)
local Variation=require(script.Parent.FoliageVariation)
local Stress={}
Stress.__index=Stress
Stress.BatchTrees=128
local SettingNames={"StudsPerMeter","ElevationOriginMeters","ElevationExaggeration","WorldOffsetX","WorldOffsetY","WorldOffsetZ","FootprintStuds"}
local function Dispose(Parts)
 for _,Record in Parts do Record.Part:Destroy();if Record.Editable then Record.Editable:Destroy() end end
end
-- Validate replication completeness without joining every ready tile's large
-- payload again on every 128-tree batch. Decode only the current source.
local function PayloadReady(Source)
 if Source:IsA("StringValue") then return Source.Value~="" end
 if not Source:IsA("Folder") or Source:GetAttribute("TransportVersion")~=1 then return false end
 local Count,Characters=Source:GetAttribute("Parts"),Source:GetAttribute("Characters")
 if type(Count)~="number" or type(Characters)~="number" or Characters<1 or Characters%1~=0
  or Count~=math.ceil(Characters/Transport.PartCharacters) then return false end
 for Index=1,Count do
  local Part=Source:FindFirstChild("Part_"..Index)
  if not Part or not Part:IsA("StringValue") or #Part.Value~=math.min(Transport.PartCharacters,Characters-(Index-1)*Transport.PartCharacters) then return false end
 end
 return true
end
function Stress.New(Owner)
 Region.Preload()
 local Self=setmetatable({Owner=Owner,Enabled=false,Paused=false,Epoch=0,Parts={},Done={},Geometry={},Trees=0,Triangles=0,Vertices=0,JobsDone=0,Failures=0,Rejected=0,Unsupported=0},Stress)
 Self.Samples={}
 Self.FrameConnection=game:GetService("RunService").RenderStepped:Connect(function(Delta)
  if not Self.Enabled then return end
  table.insert(Self.Samples,Delta*1000);if #Self.Samples>240 then table.remove(Self.Samples,1) end
 end)
 Self:Publish();return Self
end
function Stress:Reset()
 self.Epoch+=1;Dispose(self.Parts)
 self.Parts={};self.Done={};self.Geometry={};self.Current=nil;self.Active=nil
 self.Samples={};self.PeakMemory=0
 self.Trees=0;self.Triangles=0;self.Vertices=0;self.JobsDone=0;self.Failures=0;self.Rejected=0;self.Unsupported=0;self.Issue=""
 -- A cancelled yielding upload retains the worker slot until cleanup.
end
function Stress:Request(Enabled)
 self:Reset();self.Enabled=Enabled==true;self.Paused=false;self:Publish()
end
function Stress:Pause(Paused)
 self.Paused=Paused==true;self:Publish()
end
function Stress:Publish()
 for Name,Value in {FoliageStress=self.Enabled,StressPaused=self.Paused,StressBuilding=self.Worker~=nil,
  StressTrees=self.Trees,StressMeshes=#self.Parts,StressTriangles=self.Triangles,StressVertices=self.Vertices,
  StressJobsDone=self.JobsDone,StressJobsReady=self.JobsReady or 0,StressPendingPayloads=self.PendingPayloads or 0,
  StressFailures=self.Failures,StressRejected=self.Rejected,StressUnsupported=self.Unsupported,StressIssue=self.Issue or "",
  StressTile=if self.Current then self.Current.Name else "",StressBatchTrees=Stress.BatchTrees,
  StressBuildMilliseconds=self.BuildMilliseconds or 0} do self.Owner.Folder:SetAttribute(Name,Value) end
end
function Stress:Item(Candidate,Terrain,Ground,Settings)
 if Candidate[1]~="Pine" then return nil,"unsupported" end
 local Template,Bounds,Issue,Parameters,ColorPart,Definition=self.Owner:Template(Candidate,0,"Inner")
 assert(Template,Issue)
 local Crown=assert(Template:FindFirstChild(ColorPart,true),"Missing Inner crown")
 assert(Crown.Transparency==0 and not Crown:FindFirstChildOfClass("SurfaceAppearance"),"Stress mode requires opaque material-only Inner crowns")
 local Support=if Terrain then Region.GroundAt(Terrain,Candidate[2],Candidate[4],Settings.FootprintStuds/Settings.StudsPerMeter) else Ground
 if not Support then return nil,"rejected" end
 local Seat=if Definition.GroundAtPivot then Grounding.PivotSeat else Grounding.Seat
 local Y=Seat(Candidate,Support,Bounds,Settings)
 if Y==nil then return nil,"rejected" end
 local Geometry=self.Geometry[Template]
 if not Geometry then
  local Data=require(assert(Storage.Foliage:FindFirstChild("CanopyGeometry"),"Missing canopy geometry"))
  assert(Data.Version==1,"Unsupported canopy geometry")
  Geometry=Batch.Geometry(assert(Data.Variants[Template.Name],"Missing exported Inner crown"),Template,Crown)
  self.Geometry[Template]=Geometry
 end
 local S=Settings.StudsPerMeter
 return {Key=Candidate[10],Geometry=Geometry,
  Frame=CFrame.new(Settings.WorldOffsetX+Candidate[2]*S,Y,Settings.WorldOffsetZ+Candidate[4]*S)*Parameters.Orientation,
  Scale=Parameters.Scale,Color=Variation.Color(Parameters.GroundColor or Crown.Color,Parameters.HueDegrees),
  Material=Enum.Material.Grass,MaterialVariant="",CastShadow=Crown.CastShadow,Reflectance=Crown.Reflectance}
end
function Stress:Start(Job,Settings,Density)
 local Epoch=self.Epoch
 self.Worker=Job
 task.spawn(function()
  local Parts={}
  local LastYield=os.clock()
  local Started=LastYield
  local function Valid()
   return self.Enabled and not self.Paused and not self.Destroyed and self.Epoch==Epoch
    and self.Active and self.Active.Parent~=nil and Job.Source.Parent~=nil
  end
  local function Checkpoint()
   assert(Valid(),"Stress generation paused or cancelled")
   if os.clock()-LastYield>=0.002 then task.wait();LastYield=os.clock();assert(Valid(),"Stress generation paused or cancelled") end
  end
  local Success,Issue=pcall(function()
   if not Job.Candidates then
    local Payload=assert(Transport.Read(Job.Source),"Incomplete tile payload")
    local Candidates,Terrain,Grounds
    if Job.Kind=="forest" then
     Terrain=Http:JSONDecode(Payload)
     local Mask=assert(Region.Tile(Job.Source.Name),"Missing regional mask")
     assert(Terrain.Version==Region.Version and Terrain.RegionId==Region.Data().Id and Terrain.MinX==Mask.Data.MinX
      and Terrain.MinZ==Mask.Data.MinZ and Terrain.Size==1920,"Forest terrain identity mismatch")
     Region.IndexTerrain(Terrain,Checkpoint)
     Candidates=Region.Generate(Mask,Terrain,Settings,Density,Placement,Grounding,Checkpoint)
    else
     Candidates=Http:JSONDecode(Payload)
     Grounds=Http:JSONDecode(assert(Transport.Read(Job.GroundSource),"Incomplete grounding payload"))
    end
    Checkpoint()
    Job.Candidates=Candidates;Job.Terrain=Terrain;Job.Grounds=Grounds;Job.Index=1
   end
   local Items={}
   local Index=Job.Index
   local Rejected,Unsupported=0,0
   while Index<=#Job.Candidates and #Items<Stress.BatchTrees do
    local Candidate=Job.Candidates[Index]
    if Placement.Tier(Candidate)<=Density then
     local Ground=if Job.Grounds then Transport.GroundFor(Job.Grounds,Index) else nil
     local Item,Reason=self:Item(Candidate,Job.Terrain,Ground,Settings)
     if Item then table.insert(Items,Item) elseif Reason=="unsupported" then Unsupported+=1 else Rejected+=1 end
    end
    Index+=1;Checkpoint()
   end
   local Groups=Batch.Pack(Items,Checkpoint,{Triangles=Batch.ProbeMaxTriangles,Vertices=Batch.ProbeMaxVertices})
   for _,Group in Groups do
    Checkpoint()
    local Record=Builder.Build(Group,Checkpoint,false)
    table.insert(Parts,Record)
    assert(Record.Static,"Stress static bake failed; batch not committed")
   end
   Checkpoint()
   -- Commit only complete batches, without yielding. No source models exist.
   for _,Record in Parts do
    Record.Part.Name="PersistentCanopy";Record.Part:SetAttribute("Tile",Job.Source.Name)
    Record.Part.Parent=self.Owner.Folder;table.insert(self.Parts,Record)
   end
   Parts={}
   for _,Group in Groups do self.Triangles+=Group.TriangleCount;self.Vertices+=Group.VertexCount end
   self.Trees+=#Items;self.Rejected+=Rejected;self.Unsupported+=Unsupported
   Job.Index=Index
   if Index>#Job.Candidates then
    self.Done[Job.Source]=true;self.JobsDone+=1;self.Current=nil
    Job.Candidates=nil;Job.Terrain=nil;Job.Grounds=nil
   end
  end)
  Dispose(Parts)
  if not Success and Valid() then self.Failures+=1;self.Issue=tostring(Issue);self.Paused=true end
  self.BuildMilliseconds=(os.clock()-Started)*1000
  self.Worker=nil;self:Publish()
 end)
end
function Stress:Update()
 if not self.Enabled or self.Destroyed then return end
 if not self.LastMetrics or os.clock()-self.LastMetrics>=1 then
  self.LastMetrics=os.clock()
  local Ok,Memory=pcall(function() return game:GetService("Stats"):GetTotalMemoryUsageMb() end)
  if Ok then self.PeakMemory=math.max(self.PeakMemory or 0,Memory);self.Owner.Folder:SetAttribute("StressClientMemoryMb",Memory);self.Owner.Folder:SetAttribute("StressClientPeakMb",self.PeakMemory) end
  if #self.Samples>0 then
   local Metrics=require(Shared.BenchmarkStats).Summarize(self.Samples)
   for Name,Value in {StressFrameMean=Metrics.meanMs,StressFrameP95=Metrics.p95Ms,StressFrameMax=Metrics.maxMs} do self.Owner.Folder:SetAttribute(Name,Value) end
  end
 end
 local World=workspace:FindFirstChild("EarthWorld")
 local Active
 if World then for _,Model in World:GetChildren() do
  if (Model:GetAttribute("FoliageIncrementalReady") or Model:GetAttribute("FoliageReady"))
   and (not Active or (Model:GetAttribute("Generation") or 0)>(Active:GetAttribute("Generation") or 0)) then Active=Model end
 end end
 local Density=Placement.Density(game:GetService("Players").LocalPlayer:GetAttribute("FoliageDensity"))
 if Active~=self.Active or Density~=self.Density then self:Reset();self.Active=Active;self.Density=Density end
 if not Active then self.Issue="Waiting for published tile foliage data";self:Publish();return end
 local Data=Active:FindFirstChild("FoliageData")
 if not Data or Data:GetAttribute("Rules")~="foliage-v1" then self.Issue="Waiting for foliage rules";self:Publish();return end
 local Settings={}
 for _,Name in SettingNames do
  Settings[Name]=Data:GetAttribute(Name)
  if type(Settings[Name])~="number" then self.Issue="Waiting for "..Name;self:Publish();return end
 end
 local Changed=false
 for Name,Value in self.Settings or {} do if Settings[Name]~=Value then Changed=true end end
 if Changed then self:Reset();self.Active=Active;self.Density=Density end
 self.Settings=Settings
 if self.Worker or self.Paused or (self.Owner.Stream and self.Owner.Stream.Worker)
  or (self.Owner.Trial and self.Owner.Trial.Building) then self:Publish();return end
 if self.Current and self.Current.Source.Parent==nil then self.Current=nil end
 local Jobs={}
 local Pending=0
 local function Add(Source,Kind,GroundSource)
  if self.Done[Source] then return end
  if not PayloadReady(Source) or (Kind=="baseline" and (not GroundSource or not PayloadReady(GroundSource))) then Pending+=1;return end
  table.insert(Jobs,{Source=Source,Kind=Kind,GroundSource=GroundSource,Name=Kind..":"..Source.Name})
 end
 local Canopy=Data:FindFirstChild("CanopyGrounding")
 if Canopy then for _,Source in Canopy:GetChildren() do if Region.Tile(Source.Name) then Add(Source,"forest") end end end
 local GroundingFolder=Data:FindFirstChild("Grounding")
 for _,Source in Data:GetChildren() do
  if Source:IsA("StringValue") or (Source:IsA("Folder") and Source:GetAttribute("TransportVersion")==1) then
   Add(Source,"baseline",if GroundingFolder then GroundingFolder:FindFirstChild(Source.Name) else nil)
  end
 end
 -- No player/camera preference: process each complete replicated source once.
 table.sort(Jobs,function(A,B) return A.Name<B.Name end)
 self.JobsReady=#Jobs;self.PendingPayloads=Pending
 local Job=self.Current or Jobs[1]
 if Job then self.Current=Job;self.Issue="";self:Start(Job,Settings,Density) end
 self:Publish()
end
function Stress:Destroy()
 self.Destroyed=true;self.Enabled=false;self.FrameConnection:Disconnect();self:Reset();self:Publish()
end
return Stress
