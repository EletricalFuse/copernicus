local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local Batch=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/CanopyBatch.luau"),{environment={Vector3=R.Vector3,CFrame=R.CFrame}})()
local Tasks,Made={},{}
local Fail=false
local BakeFallback=false
local BuildCalls=0
local FailAtCall
local function Part()
 local P={Color=R.Color3.new(0.2,0.3,0.2),Transparency=0,Material="Grass",MaterialVariant="",Size=R.Vector3.one,CFrame=R.CFrame.new(),CastShadow=false,Reflectance=0}
 function P:FindFirstChildOfClass()return nil end
 function P:SetAttribute(K,V) self[K]=V end
 function P:Destroy()self.Destroyed=true end
 return P
end
local Builder={Build=function(Group,Checkpoint,Live)
 BuildCalls+=1
 Checkpoint();if Fail or BuildCalls==FailAtCall then error("allocation failed")end
 local P=Part();table.insert(Made,P)
 local Editable=if Live then {Destroy=function(Self)Self.Destroyed=true end} else nil
 return {Part=P,Editable=Editable,Static=not Live and not BakeFallback,Milliseconds=1}
end}
local Crown=Part()
local Template={Name="Pine_1_Inner",GetPivot=function()return R.CFrame.new()end,FindFirstChild=function()return Crown end}
local Data={Version=1,Variants={Pine_1_Inner={ExportCFrame={0,0,0,1,0,0,0,1,0,0,0,1},ExportSize={1,1,1},
 Positions={{0,0,0},{1,0,0},{0,2,0}},Normals={{0,0,1}},UVs={{0,0},{1,0},{0,1}},Triangles={{1,2,3,1,1,1,1,2,3}}}}}
local Signal={}
function Signal:Connect(Callback) self.Callback=Callback;return {Disconnect=function()self.Disconnected=true end}end
local Storage={FindFirstChild=function()return {FindFirstChild=function()return Data end}end}
local Trial=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/CanopyStream.luau"),{environment={
 game={GetService=function(_,N)if N=="RunService" then return {RenderStepped=Signal}elseif N=="ReplicatedStorage" then return Storage else return {}end end},
 script={Parent={CanopyBatch=Batch,CanopyMeshBuilder=Builder}},require=function(V)return V end,
 task={spawn=function(F)table.insert(Tasks,F)end,wait=function()end},warn=function()end}})()
local Folder={Attributes={}}
function Folder:SetAttribute(K,V)self.Attributes[K]=V end
local Owner={Folder=Folder,Active={},Density=8,Budget=120000,Visible={}}
function Owner:Template()return Template,{},nil,{Scale=1},"Foliage" end
local Options={}
local function Fill(Count)
Owner.Visible={};Options={}
for I=1,Count do
 local Key="tree:"..I
 local Placed=Part()
 local Model={Parent=Folder}
 function Model:Destroy()self.Destroyed=true end
 function Model:GetAttribute(Name)return if Name=="CanopyRole" then "Inner" elseif Name=="VariationScale" then 1 else Key end
 function Model:GetPivot()return R.CFrame.new(I,0,-100)end
 function Model:FindFirstChild()return Placed end
 Owner.Visible[Key]=Model
 Options[I]={Key=Key,Candidate={[11]=20},Position=R.Vector3.new(I*0.01,0,-100),CanopyTerrain={},Priority=1,Distance=100,CellKey="cell:"..math.ceil(I/1024)}
end
end

local function Plan(Count,PerCell)
 Fill(Count)
 local Desired={}
 for Index,Option in Options do
  Option.Candidate[1]="Pine";Option.CellKey="cell:"..math.ceil(Index/PerCell)
  Desired[Option.Key]=Option
 end
 Owner.Pending={Options=Options,Desired=Desired}
 return Owner.Pending
end
local function Finish() assert(#Tasks==1);table.remove(Tasks,1)() end
local Self=Trial.New(Owner)
local P=Plan(256,128)
Self:Request(true);Owner.Selecting=true;Self:Step()
assert(Self.Worker and Owner.Visible['tree:1'].Parent==Folder,"trees stay visible while uploading")
Self:Step();assert(#Tasks==1,"uploads must be serialized")
Owner.Selecting=false
Finish();assert(Self.Cells['cell:1'].Ready and Owner.Visible['tree:1'].Parent==nil)
local FirstParts=Self.Cells['cell:1'].Parts
Self:Step();Finish()
assert(Folder.Attributes.StreamCells==2 and Folder.Attributes.StreamTrees==256 and Folder.Attributes.StreamMeshes==2)
Self:Reconcile(P);Self:Step();assert(#Tasks==0 and Self.Cells['cell:1'].Parts==FirstParts,"unchanged selection must reuse meshes")
local Reversed={};for Index=#P.Options,1,-1 do table.insert(Reversed,P.Options[Index]) end
Self:Reconcile({Options=Reversed,Desired=P.Desired});Self:Step();assert(#Tasks==0,"ordering changes must not rebuild an unchanged cell")
local Hits=Self.CacheHits
P.Desired['tree:1'].Distance=0;P.Desired['tree:1'].Candidate[11]=0
Self:Reconcile(P);Self:Step()
assert(#Tasks==0 and FirstParts[1].Part.Parent==Folder and Owner.Visible['tree:1'].Parent==nil,"nearby and edge Inner crowns remain meshed")
assert(Self.CacheHits==Hits,"unchanged membership must not detach/restore meshes")
local Old=Self.Cells['cell:1'].Parts
Self:Released('tree:1');assert(Old[1].Part.Parent==nil and not Old[1].Part.Destroyed and Owner.Visible['tree:2'].Parent==Folder,"pool reassignment invalidates the entire cell")
Self:Reconcile(P);Self:Step()
Self:Request(false);if #Tasks>0 then Finish() end
assert(not Self.Worker and Folder.Attributes.StreamMeshes==0 and Owner.Visible['tree:1'].Parent==Folder,"disable cancels upload and restores originals")
Fail=true;Self:Request(true);Self:Step();Finish()
assert(Self.Failures==1 and Owner.Visible['tree:1'].Parent==Folder and #Self.Cells['cell:1'].Parts==0)
Self:Step();Finish();assert(Self.Failures==2,"one failed cell must not block a different ready cell")
Self:Step();assert(#Tasks==0,"failed cells need retry backoff")
Fail=false;Self:Reset()
BakeFallback=true;Self:Reconcile(P);Self:Step();Finish()
assert(Owner.Visible['tree:1'].Parent==Folder and not Self.Cells['cell:1'].Ready,"nonstatic bake fallback cannot hide originals")
BakeFallback=false;Self:Reset()

P=Plan(5000,150);Self:Reconcile(P)
assert(#Self.Order==32)
for _=1,32 do Self:Step();Finish() end
assert(Folder.Attributes.StreamTrees==4096 and Folder.Attributes.StreamCells==32 and Folder.Attributes.StreamMeshes<=128)
local Saved=Self.Cells[Self.Order[1]].Parts
Owner.Active={};Self:Step()
assert(Saved[1].Part.Destroyed and Folder.Attributes.StreamMeshes~=nil)
Self:Publish();assert(Folder.Attributes.StreamMeshes==0)
Self:Destroy()
print('PASS canopy streaming during yielded selection: atomic commit, stable selection reuse, near transitions, pool reassignment, cancellation, fallback, retry backoff and bounded 32-cell lifecycle')

local Pending=Plan(150,150)
Owner.Records={};Owner.InnerVisible=150;Owner.OuterVisible=0
local PoolReleases=0
Owner.Pool={Release=function(_,Record) PoolReleases+=1;Record.Model:Destroy() end}
for Key,Model in Owner.Visible do Owner.Records[Key]={Model=Model} end
local Warm=Trial.New(Owner)
Warm:Request(true);Warm:Step();Finish()
local Entry=Warm.Cells['cell:1']
local OriginalParts=Entry.Parts
local Built=BuildCalls
local Reorder={};for Index=#Pending.Options,1,-1 do table.insert(Reorder,Pending.Options[Index]) end
Owner.Pending={Options=Reorder,Desired=Pending.Desired}
local CacheHitsBefore=Warm.CacheHits
Warm:Reconcile(Owner.Pending);Warm:Step()
assert(Warm.CacheHits==CacheHitsBefore and OriginalParts[1].Part.Parent==Folder,"crowded-cell reorder must not detach/restore meshes")
assert(BuildCalls==Built and Warm.Cells['cell:1'].Parts==OriginalParts,"moving inside a crowded cell must keep a stable captured subset")
local Empty={Options={},Desired={}}
Owner.Pending=Empty;Warm:Reconcile(Empty)
for _,Option in Entry.Options do
 local Key=Option.Key
 local Record=Owner.Records[Key]
 assert(Warm:Hold(Key,Record))
 Owner.Records[Key]=nil;Owner.Visible[Key]=nil;Owner.InnerVisible-=1
end
Warm:Publish()
assert(Folder.Attributes.StreamHeldTrees==128 and PoolReleases==0 and not OriginalParts[1].Part.Destroyed)
Owner.Pending=Pending;Warm:Reconcile(Pending);Warm:Step()
assert(BuildCalls==Built and Warm.CacheHits>=1 and Warm.Cells['cell:1'].Parts==OriginalParts)
assert(Owner.InnerVisible==150 and Owner.Visible[Entry.Options[1].Key]==Entry.Models[Entry.Options[1].Key])
Owner.Pending=Empty;Warm:Reconcile(Empty)
for _,Option in Entry.Options do
 local Key=Option.Key
 assert(Warm:Hold(Key,Owner.Records[Key]))
 Owner.Records[Key]=nil;Owner.Visible[Key]=nil;Owner.InnerVisible-=1
end
assert(Warm:EvictOldest() and PoolReleases==128 and OriginalParts[1].Part.Destroyed,"warm cache eviction must release its held pool records and meshes")
Warm:Destroy()
print('PASS warm cache: stable crowded-cell membership, immediate same-mesh return, held-record accounting and budget-pressure eviction')

local PartialPlan=Plan(128,128)
Owner.Visible['tree:128']=nil
local Partial=Trial.New(Owner);Partial:Request(true);Partial:Step();Finish()
assert(Partial.Cells['cell:1'].Trees==127 and Partial.WaitingTrees==1,"one unavailable model must not block a complete cell")
local PartialParts=Partial.Cells['cell:1'].Parts
Partial:Reconcile(PartialPlan);Partial:Step()
assert(#Tasks==0 and Partial.Cells['cell:1'].Parts==PartialParts,"a persistently unavailable source cannot force rebaking a ready subset")
Partial:Destroy()
print('PASS partial readiness: unavailable/rejected source models do not block cells or churn stable ready subsets')
