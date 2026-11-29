--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("EarthShared")
local Grounding = require(Shared:WaitForChild("FoliageGrounding"))
local Placement = require(Shared:WaitForChild("FoliagePlacement"))
local Transport = require(Shared:WaitForChild("FoliageTransport"))
local Variation = require(script.Parent:WaitForChild("FoliageVariation"))
local ForestStreamer = require(script.Parent:WaitForChild("ForestStreamer"))
local Visibility = require(script.Parent:WaitForChild("FoliageVisibility"))
local Pool = require(script.Parent:WaitForChild("FoliagePool"))
local Selection = require(script.Parent:WaitForChild("FoliageSelection"))
local CanopyTrial = require(script.Parent:WaitForChild("CanopyTrial"))
local CanopyStream = require(script.Parent:WaitForChild("CanopyStream"))
local FoliageStress=require(script.Parent:WaitForChild("FoliageStress"))
local Foliage = {}
Foliage.__index = Foliage
local Radius = 2350 -- Retain the current Studio viewing radius.
local Budgets = {[1] = 600, [2] = 2500, [4] = 10000, [8] = 120000}
local BuildBudgets = {[1]=1,[2]=1.5,[4]=2,[8]=3}
local function CanopyRole(Candidate, Distance, Previous)
 -- Pine crowns use the same Inner variant at every distance and forest edge.
 -- Outer assets remain authored references for placement/support metadata.
 return if Candidate[1]=="Pine" then "Inner" else "Outer"
end

function Foliage.New()
 local Folder = Instance.new("Folder")
 Folder.Name = "EarthLocalFoliage"
 Folder:SetAttribute("VisualRules", Variation.Version)
 Folder:SetAttribute("DensityRules", Placement.DensityVersion)
 Folder.Parent = workspace
 print("[Foliage client] started | " .. Variation.Version)
 local Self = setmetatable({Folder=Folder,Active=nil,Sources={},GroundSources={},Visible={},WarnedModels={},Destroyed=false,LastLog=nil,Density=1},Foliage)
 Self.Forest=ForestStreamer.New()
 Self.Pool=Pool.New();Self.View=Visibility.New();Self.Records={}
 Self.AssetCache={};Self.PlanCache={};Self.ModeEpoch=0
 Self.InnerVisible=0;Self.OuterVisible=0;Self.Swaps=0;Self.Budget=600
 Self.Trial=CanopyTrial.New(Self)
 Self.Stream=CanopyStream.New(Self);Self.Stream:Publish()
 Self.Stress=FoliageStress.New(Self)
 local Player = Players.LocalPlayer
 if Player:GetAttribute("FoliageDensity")==nil then Player:SetAttribute("FoliageDensity",1) end
 task.spawn(function()
  while not Self.Destroyed do
   local Epoch=Self.ModeEpoch
   local Success,Message = pcall(function() Self:Update() end)
   Self.Selecting=false;Self.SelectionAdds=nil;Self.SelectionRemoves=nil
   if not Success and Epoch==Self.ModeEpoch and not Self.Stress.Enabled then warn("[Earth foliage] " .. tostring(Message)) end
   task.wait(0.25)
  end
 end)
 task.spawn(function()
  while not Self.Destroyed do
   local Success,Message=pcall(function() Self:Step() end)
   if not Success then warn("[Earth foliage build] "..tostring(Message)) end
   task.wait()
  end
 end)
 return Self
end

function Foliage:SetDensity(Value)
 Players.LocalPlayer:SetAttribute("FoliageDensity",Placement.Density(Value))
end

function Foliage:SetCanopyTest(Enabled)
 if Enabled then self:SetFoliageStress(false);self:SetCanopyStreaming(false) end
 Players.LocalPlayer:SetAttribute("FoliageCanopyTest",Enabled==true)
 self.Trial:Request(Enabled)
end

function Foliage:SetCanopyIsolation(Enabled)
 if Enabled then self:SetFoliageStress(false);self:SetCanopyStreaming(false) end
 Players.LocalPlayer:SetAttribute("FoliageCanopyIsolate",Enabled==true)
 self.Trial:RequestIsolation(Enabled)
end

function Foliage:SetCanopyStreaming(Enabled)
 if Enabled then
  self:SetFoliageStress(false)
  self:SetCanopyTest(false);self:SetCanopyIsolation(false);self.Trial:Reset()
 end
 self.Stream:Request(Enabled)
end

function Foliage:SetFoliageStress(Enabled)
 if Enabled==self.Stress.Enabled then return end
 if Enabled then
  self:SetCanopyStreaming(false);self:SetCanopyTest(false);self:SetCanopyIsolation(false);self.Trial:Reset()
 end
 self.ModeEpoch+=1
 self.Stress:Request(Enabled)
 self.Pending=nil;self.Stream:Reset();self.Pool:Reset();self.View:Reset()
 self.Records={};self.Visible={};self.InnerVisible=0;self.OuterVisible=0;self.Active=nil
 self.PlanCache={};self.Forest:Reset();self:Publish()
end

function Foliage:PauseFoliageStress(Paused)
 self.Stress:Pause(Paused)
end

function Foliage:SetCanopyMeshSource(Live)
 self.Trial:RequestSource(Live)
end

function Foliage:SetCanopyScope(Cells)
 return self.Trial:RequestScope(Cells)
end

function Foliage:SetCanopyProbeSize(Limit)
 return self.Trial:RequestTreeLimit(Limit)
end

function Foliage:Template(Candidate, Distance, RoleOverride)
 local Assets = ReplicatedStorage:FindFirstChild("Foliage")
 local Script = if Assets then Assets:FindFirstChild("Catalog") else nil
 local Models = if Assets then Assets:FindFirstChild("Models") else nil
 if not Script or not Models then return nil,nil,"Missing asset folder/catalog" end
 if self.AssetRoot~=Assets or self.CatalogScript~=Script then self.AssetCache={};self.AssetRoot=Assets;self.CatalogScript=Script end
 local Definition = require(Script).Species[Candidate[1]]
 if not Definition then return nil,nil,"Unconfigured species" end
 for _, Name in Definition.Path do Models=Models:FindFirstChild(Name); if not Models then return nil,nil,"Missing species folder" end end
 local Index = math.floor(Placement.Random(math.floor(Candidate[2]*100),math.floor(Candidate[4]*100),0,7)*#Definition.Variants)+1
 local Name = Definition.Variants[Index]
 local CacheKey=Candidate[1]..":"..Index
 local Cached=self.AssetCache[CacheKey]
 local Outer = if Cached then Cached.Outer else Models:FindFirstChild(Name)
 if not Outer or not Outer:IsA("Model") then return nil,nil,"Missing " .. Name end
 local Role = RoleOverride or CanopyRole(Candidate,Distance)
 if Role=="Inner" and Definition.InnerVariants then Name=Definition.InnerVariants[Index] end
 local Template = if Cached then (if Role=="Inner" and Definition.InnerVariants then Cached.Inner or Models:FindFirstChild(Name) else Cached.Outer) else Models:FindFirstChild(Name)
 if Cached and Template and Role=="Inner" and Definition.InnerVariants then Cached.Inner=Template end
 if not Template or not Template:IsA("Model") then return nil,nil,"Missing " .. Name end
 -- The outer model defines transforms and support for both members of a pair.
 local Parameters,Issues = Variation.Resolve(Outer,Candidate,Definition)
 if #Issues>0 and not self.WarnedModels[Template] then
  self.WarnedModels[Template]=true
  warn("[Foliage client] " .. Template.Name .. ": " .. table.concat(Issues,"; "))
 end
 local Geometry=if Cached then Cached.Geometry else Variation.TrunkGeometry(Outer,Definition.GroundPart)
 if not Cached and Geometry then
  self.AssetCache[CacheKey]={Outer=Outer,Inner=if Definition.InnerVariants then Models:FindFirstChild(Definition.InnerVariants[Index]) else nil,Geometry=Geometry}
 end
 local Bounds = Variation.TrunkBounds(Outer,Definition.GroundPart,Parameters,Geometry)
 if not Bounds then return nil,nil,"Missing Wood BasePart" end
 return Template,Bounds,nil,Parameters,Definition.ColorPart or "Foliage",Definition,Role
end

local function SameView(A,B)
 return A and B and (A.Position-B.Position).Magnitude<4 and A.LookVector:Dot(B.LookVector)>0.995
end

local function SourceStamp(Data)
 local Canopy=Data:FindFirstChild("CanopyGrounding")
 return #Data:GetChildren(),if Canopy and Canopy.GetChildren then #Canopy:GetChildren() else 0
end

function Foliage:RememberPlan(Data,Root)
 local P=self.Pending
 if not P.Frame or not P.AcceptedOptions or self.Trial.Enabled or self.Trial.Isolated then return end
 local DataCount,CanopyCount=SourceStamp(Data)
 local Saved={Frame=P.Frame,Root=Root.Position,Desired=P.Desired,Options=P.Options,Accepted=P.AcceptedOptions,
  TrialOptions=P.TrialOptions,StreamOptions=P.StreamOptions,Settings=P.Settings,Schema=P.Schema,
  Generation=self.Active,Density=self.Density,Budget=self.Budget,Streaming=self.Stream.Enabled,DataCount=DataCount,CanopyCount=CanopyCount}
 local Cache={Saved}
 for _,Old in self.PlanCache do
  if not SameView(Old.Frame,Saved.Frame) or (Old.Root-Saved.Root).Magnitude>=4 then
   table.insert(Cache,Old);if #Cache==2 then break end
  end
 end
 self.PlanCache=Cache
end

function Foliage:ReusePlan(Data,Root,Settings)
 local Camera=workspace.CurrentCamera
 if not Camera or not self.Pending or SameView(Camera.CFrame,self.Pending.Frame) or self.Trial.Enabled or self.Trial.Isolated then return false end
 local DataCount,CanopyCount=SourceStamp(Data)
 for _,Saved in self.PlanCache do
  local Compatible=Saved.Schema==Data:GetAttribute("GroundSchema") and Saved.Streaming==self.Stream.Enabled
  for Key,Value in Saved.Settings do if Settings[Key]~=Value then Compatible=false;break end end
  if Compatible and Saved.Generation==self.Active and Saved.Density==self.Density and Saved.Budget==self.Budget
   and Saved.DataCount==DataCount and Saved.CanopyCount==CanopyCount and (Root.Position-Saved.Root).Magnitude<4 and SameView(Camera.CFrame,Saved.Frame) then
   local Desired=table.clone(Saved.Desired)
   local Releases={}
   for Key in self.Visible do if not Desired[Key] then table.insert(Releases,Key) end end
   self.Pending={Desired=Desired,Queue=table.clone(Saved.Accepted),Index=1,Releases=Releases,ReleaseIndex=1,
    Options=Saved.Options,AcceptedOptions=Saved.Accepted,TrialOptions=Saved.TrialOptions,StreamOptions=Saved.StreamOptions,
    ReserveIndex=#Saved.Accepted+1,Settings=Saved.Settings,Schema=Saved.Schema,Frame=Camera.CFrame}
   self.Stream:Reconcile(self.Pending)
   self.Folder:SetAttribute("SelectionCacheHits",(self.Folder:GetAttribute("SelectionCacheHits") or 0)+1)
   -- This is a one-pass warm handoff. The next ordinary update performs a
   -- fresh selection, incorporating any newly replicated sources/settings.
   return true
  end
 end
 return false
end

function Foliage:Update()
 local Epoch=self.ModeEpoch
 if self.Stress.Enabled then self.Stress:Update();return end
 local Player=Players.LocalPlayer
 local PreviousDensity,PreviousBudget=self.Density,self.Budget
 self.Density=Placement.Density(Player:GetAttribute("FoliageDensity"))
 local Budget=Player:GetAttribute("FoliageMaxVisible")
 if type(Budget)~="number" or Budget~=Budget or math.abs(Budget)==math.huge then Budget=Budgets[self.Density] end
 Budget=math.clamp(math.floor(Budget),1,200000)
 self.Budget=Budget
 if PreviousDensity~=self.Density or PreviousBudget~=Budget then self.Pending=nil end
 local ViewRadius=if self.Density==1 then 600 else Radius
 self.Folder:SetAttribute("Density",self.Density)
 self.Folder:SetAttribute("MaxVisible",Budget)
 local World,Active = workspace:FindFirstChild("EarthWorld"),nil
 if World then for _, Model in World:GetChildren() do
  if Model:GetAttribute("FoliageReady") and (not Active or (Model:GetAttribute("Generation") or 0)>(Active:GetAttribute("Generation") or 0)) then Active=Model end
 end end
 if Active~=self.Active then
  self.Stream:Reset()
  self.Pending=nil;self.Pool:Reset();self.View:Reset();self.Records={}
  self.AssetCache={};self.PlanCache={}
  self.InnerVisible=0;self.OuterVisible=0
  self.Folder:ClearAllChildren()
  self.Sources,self.GroundSources,self.Visible,self.Active,self.LastLog={},{},{},Active,nil
  self.Forest:Reset()
 end
 local Data = if Active then Active:FindFirstChild("FoliageData") else nil
 -- Inspect settings/generation above even when isolated measurements pause.
 if self.Trial:IsPaused() then self.Trial:Sync();return end
 local Desired,Options,Alive={},{},{}
 local Total,Missing,Pending,Rejected,Nearest=0,0,0,0,math.huge
 local Duplicates=0
 self.CycleCreated=self.Pool.Created;self.CycleReused=self.Pool.Reused;self.Swaps=0
 local ForestTiles=0
 local NearestPine,PinePosition=math.huge,nil
 local NearestForest,ForestPosition=math.huge,nil
 local Reason=""
 local Planned=false
 local Character=Players.LocalPlayer.Character
 local Root=if Character then Character:FindFirstChild("HumanoidRootPart") else nil
 local Settings={}
 if not Active then Reason="Waiting for server foliage readiness"
 elseif not Data then Reason="Waiting for FoliageData"
 elseif Data:GetAttribute("Rules")==nil then Reason="Waiting for foliage rules"
 elseif Data:GetAttribute("Rules")~="foliage-v1" then Reason="Unsupported foliage rules"
 elseif not Root then Reason="Waiting for player character"
 else
  for _, Name in {"StudsPerMeter","ElevationOriginMeters","ElevationExaggeration","WorldOffsetX","WorldOffsetY","WorldOffsetZ","FootprintStuds"} do
   Settings[Name]=Data:GetAttribute(Name)
   if type(Settings[Name])~="number" then Reason="Waiting for foliage settings: " .. Name; break end
  end
 end
 if Reason=="" and self:ReusePlan(Data,Root,Settings) then self:Step();self:Publish();return end
 if Reason=="" then
  self.Selecting=true
  self.SelectionAdds={}
  self.SelectionRemoves={}
  local SelectionStarted=os.clock()
  local LastYield=SelectionStarted
  local MaxSlice=0
  local function ForestStep()
   if self.Destroyed or Epoch~=self.ModeEpoch or self.Stress.Enabled then error("Foliage selection cancelled") end
   local Elapsed=os.clock()-LastYield
   if Elapsed>=0.003 then
    MaxSlice=math.max(MaxSlice,Elapsed);task.wait();LastYield=os.clock()
   end
  end
  local Trace
  if workspace.CurrentCamera and workspace.Raycast then
   local Params=RaycastParams.new()
   Params.FilterType=Enum.RaycastFilterType.Include;Params.FilterDescendantsInstances={Active}
   Trace=function(From,To)
    local Direction=To-From
    local Hit=workspace:Raycast(From,Direction,Params)
    return Hit~=nil and Hit.Distance<Direction.Magnitude-Visibility.PaddingStuds
   end
  end
  self.View:Begin(workspace.CurrentCamera,Root.Position,os.clock(),Trace)
  local GroundFolder=Data:FindFirstChild("Grounding")
  local Decoded=0
  for _, Source in Data:GetChildren() do
   if not Source:IsA("StringValue") and not (Source:IsA("Folder") and Source:GetAttribute("TransportVersion")==1) then continue end
   Alive[Source]=true
   if not self.Sources[Source] then
    local Payload=Transport.Read(Source)
    if not Payload then Reason="Waiting for candidate data"; continue end
    self.Sources[Source]=HttpService:JSONDecode(Payload)
    Decoded+=1
   end
   local GroundSource=if GroundFolder then GroundFolder:FindFirstChild(Source.Name) else nil
   if GroundSource and not self.GroundSources[GroundSource] then
    local Payload=Transport.Read(GroundSource)
    if Payload then self.GroundSources[GroundSource]=HttpService:JSONDecode(Payload); Decoded+=1 end
   end
   if Decoded>=4 then Decoded=0; task.wait();LastYield=os.clock(); if self.Destroyed then return end end
   local Grounds=if GroundSource then self.GroundSources[GroundSource] else nil
   for Index,Candidate in self.Sources[Source] do
    if Index%128==0 then ForestStep() end
    Total+=1
    local Tier=Placement.Tier(Candidate)
    if Tier>self.Density then continue end
    local S=Settings.StudsPerMeter
    local Position=Vector3.new(Settings.WorldOffsetX+Candidate[2]*S,Settings.WorldOffsetY+(Candidate[3]-Settings.ElevationOriginMeters)*S*Settings.ElevationExaggeration,Settings.WorldOffsetZ+Candidate[4]*S)
    local Distance=(Position-Root.Position).Magnitude
    Nearest=math.min(Nearest,Distance)
    if Candidate[1]=="Pine" and Distance<NearestPine then NearestPine,PinePosition=Distance,Position end
    if Candidate[11] and Distance<NearestForest then NearestForest,ForestPosition=Distance,Position end
    if Distance<=ViewRadius then table.insert(Options,{Key=if Candidate[10] then Candidate[10] else Source.Name .. ":" .. Index,Tier=Tier,Candidate=Candidate,Position=Position,Distance=Distance,Grounds=Grounds,GroundIndex=Index}) end
   end
  end
  for Source in self.Sources do if not Alive[Source] then self.Sources[Source]=nil end end
  for Source in self.GroundSources do if Source.Parent~=GroundFolder then self.GroundSources[Source]=nil end end
  local Filtered={}
  self.View:Append(Visibility.Cells(Options,"baseline",ForestStep),Filtered,ForestStep)
  Options=Filtered
  local Canopy,CanopyTotal,CanopyPending,ReadyTiles=self.Forest:Collect(Data,Root,Settings,self.Density,Budget,ViewRadius,ForestStep,self.View)
  Total+=CanopyTotal;Pending+=CanopyPending;ForestTiles=ReadyTiles
  for Index,Option in Canopy do
   if Index%128==0 then ForestStep() end
   Nearest=math.min(Nearest,Option.Distance)
   if Option.Candidate[1]=="Pine" and Option.Distance<NearestPine then NearestPine,PinePosition=Option.Distance,Option.Position end
   if Option.Distance<NearestForest then NearestForest,ForestPosition=Option.Distance,Option.Position end
   table.insert(Options,Option)
  end
  -- Test doubles/legacy collectors can return options without cell metadata.
  for Index,Option in Options do
   Option.Priority=Option.Priority or 0;Option.CellDistance=Option.CellDistance or Option.Distance;Option.CellKey=Option.CellKey or Option.Key
   if Index%128==0 then ForestStep() end
  end
  self.Folder:SetAttribute("OcclusionRays",self.View:ProbeQueued())
  self.Folder:SetAttribute("EligibleCells",self.View.SelectedCells)
  self.Folder:SetAttribute("CulledCells",self.View.CulledCells)
  if self.Trial.Pin then self.Trial:Pin(Options,Root.Position,ViewRadius,Budget) end
  Selection.Order(Options,ForestStep)
  local Accepted=0
  local SeenKeys,SeenPositions={},{}
  local Queue,Unique,AcceptedOptions={},{ },{}
  local TrialOptions={}
  local StreamOptions,StreamCells,StreamCellCount={},{},0
  for Index, Option in Options do
   if Index%128==0 then ForestStep() end
   if self.Destroyed then return end
   local X,Z=Option.Candidate[2],Option.Candidate[4]
   local Row=SeenPositions[X]
   if SeenKeys[Option.Key] or (Row and Row[Z]) then Duplicates+=1;continue end
   SeenKeys[Option.Key]=true
   Row=Row or {};SeenPositions[X]=Row;Row[Z]=true
   table.insert(Unique,Option)
   if Accepted>=Budget then continue end
   local Existing=self.Visible[Option.Key]
   local DesiredRole=CanopyRole(Option.Candidate,Option.Distance,if Existing then Existing:GetAttribute("CanopyRole") else nil)
   Desired[Option.Key]=Option
   Accepted+=1;table.insert(AcceptedOptions,Option)
   if self.Stream.Enabled and DesiredRole=="Inner" and CanopyStream.Eligible(Option) then
    if not StreamCells[Option.CellKey] and StreamCellCount<CanopyStream.MaxCells then StreamCells[Option.CellKey]=0;StreamCellCount+=1 end
    if StreamCells[Option.CellKey] and StreamCells[Option.CellKey]<CanopyStream.TreesPerCell then
     table.insert(StreamOptions,Option);StreamCells[Option.CellKey]+=1
    end
   end
   if #TrialOptions<4096 and Option.CanopyTerrain and Option.Priority==1 and Option.Distance>=80 and (Option.Candidate[11] or 0)>8 then
    table.insert(TrialOptions,Option)
   end
   if not Existing or Existing:GetAttribute("CanopyRole")~=DesiredRole then table.insert(Queue,Option) end
  end
  ForestStep() -- Reject a selection from a previous rendering mode before commit.
  local Releases={}
  local ReleaseScan=0
  for Key in self.Visible do
   if not Desired[Key] then table.insert(Releases,Key) end
   ReleaseScan+=1;if ReleaseScan%128==0 then ForestStep() end
  end
  -- Trees built during a yielded scan may not have been visited by the scan.
  -- Reconcile those additions at commit; duplicate releases are harmless.
  for Key in self.SelectionAdds do
   local Option=Desired[Key]
   if not Option then table.insert(Releases,Key)
   else
    local Model=self.Visible[Key]
    if Model and Model:GetAttribute("CanopyRole")~=CanopyRole(Option.Candidate,Option.Distance,Model:GetAttribute("CanopyRole")) then
     table.insert(Queue,Option)
    end
   end
  end
  for Key in self.SelectionRemoves do
   local Option=Desired[Key]
   if Option and not self.Visible[Key] then table.insert(Queue,Option) end
  end
  self.SelectionAdds=nil;self.SelectionRemoves=nil
  self.Folder:SetAttribute("SelectionWallMilliseconds",(os.clock()-SelectionStarted)*1000)
  self.Folder:SetAttribute("SelectionMaxSliceMilliseconds",math.max(MaxSlice,os.clock()-LastYield)*1000)
  self.Pending={Queue=Queue,Index=1,Releases=Releases,ReleaseIndex=1,Desired=Desired,
   Options=Unique,AcceptedOptions=AcceptedOptions,TrialOptions=TrialOptions,StreamOptions=StreamOptions,ReserveIndex=Accepted+1,Settings=Settings,Schema=Data:GetAttribute("GroundSchema"),Frame=self.View.Frame}
  self:RememberPlan(Data,Root)
  Planned=true
  if Reason=="" and #Options==0 then
   Reason=if Total==0 then "No foliage candidates received" else string.format("No foliage within %d studs; check nearest pine distance",ViewRadius)
  end
 end
 if not Planned then
  local Releases={};for Key in self.Visible do table.insert(Releases,Key) end
  self.Pending={Queue={},Index=1,Releases=Releases,ReleaseIndex=1,Desired={},Options={},ReserveIndex=1,Settings=Settings}
 end
 self.Stream:Reconcile(self.Pending)
 self.Diagnostics={Missing=Missing,Pending=Pending,Rejected=Rejected,Reason=Reason}
 self.Selecting=false
 self:Step()
 self:Publish()
 Missing,Pending,Rejected,Reason=self.Diagnostics.Missing,self.Diagnostics.Pending,self.Diagnostics.Rejected,self.Diagnostics.Reason
 local Visible=self.Pool.Total-self.Pool.Idle
 for Name,Value in {Candidates=Total,Nearby=#Options,NearestStuds=if Nearest==math.huge then -1 else math.floor(Nearest)} do self.Folder:SetAttribute(Name,Value) end
 self.Folder:SetAttribute("NearestPineStuds",if NearestPine==math.huge then -1 else math.floor(NearestPine))
 self.Folder:SetAttribute("NearestPinePosition",PinePosition)
 self.Folder:SetAttribute("NearestForestStuds",if NearestForest==math.huge then -1 else math.floor(NearestForest))
 self.Folder:SetAttribute("NearestForestPosition",ForestPosition)
 self.Folder:SetAttribute("DuplicateCandidates",Duplicates)
 self.Folder:SetAttribute("ForestTiles",ForestTiles)
 local Signature=string.format("%d/%d/%d/%d/%d/%d/%d/%s",self.Density,Total,#Options,Visible,Missing,Pending,Rejected,Reason)
 local LogTime=os.clock()
 if Signature~=self.LastLog and (not self.LastLogTime or LogTime-self.LastLogTime>=3) then
  self.LastLog=Signature
  self.LastLogTime=LogTime
  print(string.format("[Foliage client] %dx | nearby/total %d/%d | visible %d/%d | missing/pending/rejected %d/%d/%d | nearest %d studs%s",self.Density,#Options,Total,Visible,Budget,Missing,Pending,Rejected,if Nearest==math.huge then -1 else math.floor(Nearest),if Reason~="" then " | " .. Reason else ""))
 end
end

function Foliage:Release(Key,Reserve)
 local Record=self.Records[Key]
 if not Record then return end
 self.Stream:Released(Key)
 if Record.Model:GetAttribute("CanopyRole")=="Inner" then self.InnerVisible-=1 else self.OuterVisible-=1 end
 if not self.Stream:Hold(Key,Record) then self.Pool:Release(Record,Reserve) end
 self.Records[Key]=nil;self.Visible[Key]=nil
 if self.SelectionRemoves then self.SelectionRemoves[Key]=true end
 self.Trial:Released(Key,Record.Model)
end

function Foliage:Publish()
 local D=self.Diagnostics or {Missing=0,Pending=0,Rejected=0,Reason=""}
 for Name,Value in {Visible=self.Pool.Total-self.Pool.Idle,PoolIdle=self.Pool.Idle,PoolTotal=self.Pool.Total,
  InnerVisible=self.InnerVisible,OuterVisible=self.OuterVisible,CreatedThisUpdate=self.Pool.Created-(self.CycleCreated or 0),
  ReusedThisUpdate=self.Pool.Reused-(self.CycleReused or 0),ReplacedThisUpdate=self.Swaps,
  MissingAssets=D.Missing,PendingGround=D.Pending,RejectedFootprints=D.Rejected,LastIssue=D.Reason,
  QueuedTrees=if self.Pending then math.max(0,#self.Pending.Queue-self.Pending.Index+1) else 0} do self.Folder:SetAttribute(Name,Value) end
 self.Trial:Sync();self.Stream:Publish()
end

function Foliage:Step()
 if self.Destroyed or self.Stress.Enabled or self.Stress.Worker or not self.Pending then return end
 if self.Trial:IsPaused() then return end
 self.Stream:Step()
 local P=self.Pending
 local Budget=self.Budget
 local Reserve=math.min(8192,math.max(1,math.floor(Budget*0.1)))
 local Milliseconds=Players.LocalPlayer:GetAttribute("FoliageBuildBudgetMilliseconds")
 if type(Milliseconds)~="number" or Milliseconds~=Milliseconds or math.abs(Milliseconds)==math.huge then Milliseconds=BuildBudgets[self.Density] end
 Milliseconds=math.clamp(Milliseconds,0.25,6)
 local Started=os.clock()
 local function Expired() return (os.clock()-Started)*1000>=Milliseconds end
 -- A camera turn must not stall all creation during a yielded selection.
 -- The committed plan remains immutable until the next selection replaces it.
 local Warm=P.Index<=#P.Queue
 local TransferReserve=if Warm then Budget else Reserve
 local Changed=false
 local Released=0
 local Reducing=self.Pool.Total>Budget
 while P.ReleaseIndex<=#P.Releases do
  self:Release(P.Releases[P.ReleaseIndex],TransferReserve);P.ReleaseIndex+=1;Changed=true
  Released+=1
  if Reducing then
   if Expired() then self:Publish();return end
  elseif Released>=32 or (os.clock()-Started)*1000>=Milliseconds*0.6 then break end
 end
 while self.Pool.Total>Budget or (not Warm and self.Pool.Idle>Reserve) do
  if not self.Pool:Evict() then break end
  Changed=true;if Expired() then self:Publish();return end
 end
 while P.Index<=#P.Queue do
  local Option=P.Queue[P.Index]
  local Character=Players.LocalPlayer.Character
  local Root=if Character then Character:FindFirstChild("HumanoidRootPart") else nil
  local Distance=if Root then (Option.Position-Root.Position).Magnitude else Option.Distance
  if Distance>(if self.Density==1 then 600 else Radius) then
   P.Index+=1
   if Expired() then break end
   continue
  end
  local Existing=self.Visible[Option.Key]
  local DesiredRole=CanopyRole(Option.Candidate,Distance,if Existing then Existing:GetAttribute("CanopyRole") else nil)
  if Existing and Existing:GetAttribute("CanopyRole")==DesiredRole then
   P.Index+=1
   if Expired() then break end
   continue
  end
  local Template,Bounds,Issue,Parameters,ColorPart,Definition,Role=self:Template(Option.Candidate,Distance,DesiredRole)
  local D=self.Diagnostics
  local Ground,Y
  if not Template then D.Missing+=1
  else
   Ground=if Option.CanopyTerrain then ForestStreamer.Ground(Option.CanopyTerrain,Option.Candidate,P.Settings)
    elseif Option.Grounds then Transport.GroundFor(Option.Grounds,Option.GroundIndex) else nil
   if (P.Schema~=1 and P.Schema~=2) or not Ground then D.Pending+=1;Issue="Waiting for grounding data"
   else
    local Seat=if Definition.GroundAtPivot then Grounding.PivotSeat else Grounding.Seat
    Y,Issue=Seat(Option.Candidate,Ground,Bounds,P.Settings)
    if Y==nil then D.Rejected+=1 end
   end
  end
  if Y~=nil then
   if Existing then self:Release(Option.Key,TransferReserve);self.Swaps+=1 end
   local Record=self.Pool:Acquire(Template,Budget)
   if not Record and self.Stream:EvictOldest() then Record=self.Pool:Acquire(Template,Budget) end
   if not Record then if Changed then self:Publish() end;return end
   local Model=Record.Model
   Variation.Apply(Model,Template,Parameters,ColorPart,Record.Defaults)
   if Role=="Inner" then
    for _,Part in Model:GetDescendants() do
     if Part:IsA("BasePart") then Part.Material=Enum.Material.Grass;Part.MaterialVariant="" end
    end
   end
   Model:PivotTo(CFrame.new(Option.Position.X,Y,Option.Position.Z)*Parameters.Orientation)
   Model:SetAttribute("CandidateId",Option.Key);Model:SetAttribute("Species",Option.Candidate[1])
   Model:SetAttribute("DensityTier",Option.Tier);Model:SetAttribute("CanopyRole",Role)
   Model.Parent=if self.Trial:HideNew(Option.Key,Model) then nil else self.Folder
   self.Visible[Option.Key]=Model;self.Records[Option.Key]=Record
   if self.SelectionAdds then self.SelectionAdds[Option.Key]=true end
   if Role=="Inner" then self.InnerVisible+=1 else self.OuterVisible+=1 end
  else
   if D.Reason=="" then D.Reason=Issue or "Tree unavailable" end
   if not Existing then
    P.Desired[Option.Key]=nil
    local Next=P.Options[P.ReserveIndex]
    if Next then P.ReserveIndex+=1;P.Desired[Next.Key]=true;table.insert(P.Queue,Next) end
   end
  end
  P.Index+=1;Changed=true
  if Expired() then break end
 end
 if P.Index>#P.Queue then
  while self.Pool.Idle>Reserve do
   self.Pool:Evict();Changed=true
   if Expired() then break end
  end
 end
 if Changed or not self.Folder:GetAttribute("PoolTotal") then self:Publish() end
end

function Foliage:Destroy()
 self.Destroyed=true
 self.Stress:Destroy()
 self.Stream:Destroy()
 self.Trial:Destroy()
 self.Forest:Reset()
 self.Pool:Reset();self.View:Reset();self.Pending=nil
 self.Folder:Destroy()
end
return Foliage
