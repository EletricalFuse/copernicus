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
local Trial=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/CanopyTrial.luau"),{environment={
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
 function Model:GetAttribute(Name)return if Name=="CanopyRole" then "Inner" elseif Name=="VariationScale" then 1 else Key end
 function Model:GetPivot()return R.CFrame.new(I,0,-100)end
 function Model:FindFirstChild()return Placed end
 Owner.Visible[Key]=Model
 Options[I]={Key=Key,Candidate={[11]=20},Position=R.Vector3.new(I*0.01,0,-100),CanopyTerrain={},Priority=1,Distance=100,CellKey="cell:"..math.ceil(I/1024)}
end
end
Fill(2)
Owner.Pending={Queue={{Key="background-still-loading"}},Index=1,Releases={},ReleaseIndex=1,Options=Options,Desired={["tree:1"]=true,["tree:2"]=true}}
local Self=Trial.New(Owner)
Self:Request(true);assert(Self.Building and Owner.Visible["tree:1"].Parent==Folder,"trees stay visible during construction")
Self:Request(false);table.remove(Tasks,1)()
assert(#Self.Parts==1 and Owner.Visible["tree:1"].Parent==Folder and not Made[1].Parent,"build finishing after toggle must stay hidden")
Self:Request(true)
assert(Owner.Visible["tree:1"].Parent==nil and Made[1].Parent==Folder and Self.TreeCount==2)
local FrozenGroups,FrozenKeys,OldParts=Self.Groups,Self.Keys,Self.Parts
Self:RequestSource(true)
assert(Self.Building and OldParts[1].Part.Parent==Folder,"previous source stays visible until the replacement is complete")
table.remove(Tasks,1)()
assert(Self.AppliedLive and Self.StaticCount==0 and Self.Groups==FrozenGroups and Self.Keys==FrozenKeys and Self.TreeCount==2)
assert(OldParts[1].Part.Destroyed and Self.Parts[1].Part.Parent==Folder)
local LiveParts=Self.Parts
Fail=true;Self:RequestSource(false);table.remove(Tasks,1)()
assert(Self.Parts==LiveParts and Self.AppliedLive and Self.Live and Self.SourceIssue and not LiveParts[1].Editable.Destroyed,"failed source replacements retain the working source")
Fail=false;Self:RequestSource(false);table.remove(Tasks,1)()
assert(not Self.AppliedLive and Self.StaticCount==1 and LiveParts[1].Editable.Destroyed and Self.Groups==FrozenGroups)
local Pinned={}
Self:Pin(Pinned,R.Vector3.zero,2350,120000)
assert(#Pinned==2 and Pinned[1].Priority==-1 and Pinned[1]~=Options[1] and Options[1].Priority==1,"trial target stays selected without mutating its captured options")
local Far={};Self:Pin(Far,R.Vector3.new(10000,0,0),2350,120000);assert(#Far==2 and Far[1].Distance==Options[1].Distance,"inspection must not drop the fixed snapshot outside the original viewing radius")
local Close={};Self:Pin(Close,Options[1].Position,2350,120000);assert(#Close==2 and Close[1].Distance>=80,"close inspection must preserve captured Inner roles")
local Small={};Self:Pin(Small,R.Vector3.zero,2350,1);assert(#Small==0,"trial cannot exceed normal budget")
local Background={Parent=Folder}
Owner.Visible.background=Background
Self:RequestIsolation(true);table.remove(Tasks,1)()
assert(Background.Parent==nil and Self.IsolationReady)
assert(Self:IsPaused() and Folder.Attributes.TrialBackgroundPaused,"isolated meshes pause the background")
Self:Request(false);assert(Self:IsPaused(),"switching to trees must keep background paused")
Self:Request(true)
local NewBackground={Parent=Folder}
assert(Self:HideNew("new",NewBackground))
Self:Released("new",NewBackground);assert(Self.Outside.new==nil)
Self:RequestIsolation(false);assert(Background.Parent==Folder and not Self:IsPaused(),"Full forest resumes background work")
Self:Request(false);assert(Owner.Visible["tree:1"].Parent==Folder and not Self.Parts[1].Part.Parent)
Self:Request(true)
Owner.Pending.Desired={};Self:RequestIsolation(true);Self:Sync()
assert(not Self:IsPaused(),"an incomplete snapshot must allow its trees to recover")
assert(Owner.Visible["tree:1"].Parent==Folder and not Self.Parts[1].Part.Parent,"whole cached cell must not display excluded trees")
Owner.Pending.Desired={["tree:1"]=true,["tree:2"]=true};Self:Sync()
table.remove(Tasks,1)();assert(Self:IsPaused() and Self.Status=="Meshes","re-entry must resume the same meshes once records recover")
Self:RequestIsolation(false)
local Previous=Owner.Visible["tree:1"]
Owner.Visible["tree:1"]=nil;Self:Sync();assert(Previous.Parent==nil,"pooled/released records must not be restored as phantom trees")
Owner.Visible["tree:1"]=Previous
local CurrentPart=Self.Parts[1].Part
Self:Reset();assert(CurrentPart.Destroyed and Previous.Parent==nil)
Self:Request(true)
Owner.Pending=nil;Owner.Active={};Self:Sync()
table.remove(Tasks,1)();assert(#Self.Parts==0 and not Self.Building,"cancelled generation must not commit stale meshes")
Owner.Pending={Queue={},Index=1,Releases={},ReleaseIndex=1,Options=Options,Desired={["tree:1"]=true,["tree:2"]=true}}
Self:Request(false);Fail=true;Self:Request(true);table.remove(Tasks,1)()
assert(Self.Failed and #Self.Parts==0 and next(Self.Hidden)==nil)
Self:Request(false)
for I=1,360 do Signal.Callback(1/60)end
Signal.Callback(0.1)
for I=1,65 do Signal.Callback(1/60)end
assert(Folder.Attributes.TrialFrameSamples==240 and Folder.Attributes.TrialFrameMax==100 and Folder.Attributes.TrialSlowFrames==1)
Self:Destroy();assert(Signal.Disconnected)
Fill(4096)
Fail=false
local Desired={};for _,Option in Options do Desired[Option.Key]=true end
Owner.Pending={Queue={},Index=1,Releases={},ReleaseIndex=1,Options=Options,TrialOptions=Options,Desired=Desired}
local Large=Trial.New(Owner)
local Missing=Owner.Visible["tree:4096"];Owner.Visible["tree:4096"]=nil
Large:Request(true);assert(not Large.Building,"large patch waits for every included tree")
Owner.Visible["tree:4096"]=Missing;Large:Request(true);table.remove(Tasks,1)()
assert(Large.TreeCount==4096 and #Large.Keys==4096 and Large.Status=="Meshes","comparison must include multiple cells, not just the first")
Large:RequestIsolation(true);table.remove(Tasks,1)()
Large:Request(false);assert(Large:IsPaused() and Large.TreeCount==4096)
Large:RequestSource(true)
Owner.Active={};Large:Sync()
table.remove(Tasks,1)()
assert(Large.Building,"a cancelled source job must not clear the newer generation's build flag")
table.remove(Tasks,1)()
assert(Large.AppliedLive and Large.TreeCount==4096 and #Large.Parts>0,"the replacement generation must commit independently")
Owner.Budget=600;assert(not Large:IsPaused(),"budget changes must unblock selection")
Large:Sync();assert(#Large.Parts==0,"budget changes discard the old oversized snapshot")
Large:Destroy()
while #Tasks>0 do table.remove(Tasks,1)() end
Fill(500);Owner.Budget=120000
Data.Variants.Pine_1_Inner.Triangles=table.create(150,Data.Variants.Pine_1_Inner.Triangles[1])
Desired={};for _,Option in Options do Desired[Option.Key]=true end
Owner.Pending={Queue={},Index=1,Releases={},ReleaseIndex=1,Options=Options,TrialOptions=Options,Desired=Desired}
local Probe=Trial.New(Owner)
Probe:RequestSource(true)
assert(Folder.Attributes.TrialMeshSource=="Live (waiting)","pre-generation source requests must be visible")
local BeforeCalls=BuildCalls
Probe:Request(true);table.remove(Tasks,1)()
assert(BuildCalls==BeforeCalls+2 and #Probe.Parts==2 and Probe.TreeCount==132 and #Probe.Keys==132 and #Probe.Pinned==132 and Probe.Triangles==19800,"the full captured batch is split without dropping trees")
assert(Probe.Groups[1].TriangleCount==12000 and Probe.Groups[2].TriangleCount==7800)
assert(Probe.AppliedLive and Probe.StaticCount==0)
local ProbeKeys,ProbeGroups=Probe.Keys,Probe.Groups
Probe:RequestSource(false);table.remove(Tasks,1)()
assert(not Probe.AppliedLive and Probe.StaticCount==2 and Probe.TreeCount==132 and Probe.Triangles==19800 and Probe.Keys==ProbeKeys and Probe.Groups==ProbeGroups,"both sources must compare identical split groups and trees")
local SplitParts,FirstNew=Probe.Parts,#Made+1
FailAtCall=BuildCalls+2;Probe:RequestSource(true);table.remove(Tasks,1)()
assert(Probe.Parts==SplitParts and not Probe.AppliedLive and Probe.SourceIssue,"a second-group failure must retain the entire previous renderer")
assert(Made[FirstNew].Destroyed and not SplitParts[1].Part.Destroyed and not SplitParts[2].Part.Destroyed,"partially built split replacements must be disposed")
FailAtCall=nil;Probe:RequestSource(false);table.remove(Tasks,1)()
assert(Probe.StaticCount==2 and not Probe.SourceIssue)
local Dense=Probe.DenseGroup
Probe:RequestIsolation(true);table.remove(Tasks,1)()
local DenseParts=Probe.Parts
assert(Probe:RequestTreeLimit(1) and Probe.Building and Probe.Parts==DenseParts)
table.remove(Tasks,1)();table.remove(Tasks,1)()
assert(Probe.TreeCount==1 and Probe.Triangles==150 and #Probe.Keys==1 and Probe.Keys[1]==ProbeKeys[1])
assert(Folder.Attributes.TrialProbeVariants=="Pine_1_Inner")
assert(#Probe.Pinned==132 and Probe:IsPaused() and Probe.DenseGroup==Dense,"small probes retain the full immutable snapshot")
assert(Owner.Visible[ProbeKeys[2]].Parent==nil,"trees outside the small probe remain isolated")
local Single=Probe.Parts
Fail=true;Probe:RequestTreeLimit(8);table.remove(Tasks,1)()
assert(Probe.TreeLimit==1 and Probe.Parts==Single and not Single[1].Part.Destroyed and Probe.SourceIssue)
Fail=false;Probe:RequestTreeLimit(8);table.remove(Tasks,1)();table.remove(Tasks,1)()
assert(Probe.TreeCount==8 and Probe.Triangles==1200 and Probe.Keys[8]==ProbeKeys[8])
local Prefix=Probe.Keys
Probe:RequestSource(true);table.remove(Tasks,1)()
assert(Probe.AppliedLive and Probe.Keys==Prefix and Probe.TreeCount==8,"Baked and Live reuse the same prefix")
Probe:RequestTreeLimit(0);table.remove(Tasks,1)();table.remove(Tasks,1)()
assert(Probe.TreeCount==132 and Probe.Triangles==19800 and Probe.DenseGroup==Dense)
assert(#Probe.Parts==2 and Folder.Attributes.TrialLargestMeshTriangles==12000)
assert(Folder.Attributes.TrialProbeLimit==0 and Folder.Attributes.TrialProbeCapacity==132)
assert(not pcall(function() Probe:RequestTreeLimit(-1) end))
assert(not pcall(function() Probe:RequestTreeLimit(1.5) end))
Probe:RequestTreeLimit(32)
Owner.Active={};Probe:Sync()
table.remove(Tasks,1)()
assert(Probe.Building,"cancelled size work must not clear a replacement generation's build flag")
table.remove(Tasks,1)();table.remove(Tasks,1)()
assert(Probe.TreeCount==32 and Probe.TreeLimit==32 and Probe:IsPaused(),"replacement generation retains the requested diagnostic size")
Probe:Destroy()
print("PASS fixed-patch trial: 4,096 trees across cells, ready gate, same-tree toggles, background pause/resume, budget/generation invalidation, isolation, failure cleanup and frame metrics")

Fill(1200)
for Index,Option in Options do Option.CellKey="region:"..math.ceil(Index/100) end
Owner.Pending={Options=Options,Desired={},Releases={},ReleaseIndex=1}
for _,Option in Options do Owner.Pending.Desired[Option.Key]=true end
local Regional=Trial.New(Owner)
Regional:RequestScope(4);Regional:Request(true);table.remove(Tasks,1)()
assert(Regional.TreeCount==400 and Regional.CapturedCells==4 and #Regional.Parts==8)
assert(Regional.StaticCount==8 and #Regional.Pinned==400)
for _,Group in Regional.Groups do
 local Cell=Group.Items[1].CellKey
 for _,Item in Group.Items do assert(Item.CellKey==Cell,"regional meshes cannot bridge cells") end
 assert(Group.TriangleCount<=12000 and Group.VertexCount<=30000)
end
Regional:RequestSource(true)
assert(not Regional.Live and not Regional.Building and Regional.SourceIssue)
Regional:RequestScope(8);table.remove(Tasks,1)()
assert(Regional.TreeCount==800 and Regional.CapturedCells==8 and #Regional.Parts==16)
local RegionalParts=Regional.Parts
BakeFallback=true;Regional:RequestSource(false);table.remove(Tasks,1)()
assert(Regional.Parts==RegionalParts and Regional.SourceIssue and not RegionalParts[1].Part.Destroyed,"regional fallback must retain working renderer")
BakeFallback=false
Regional:Destroy()
for _,Option in Options do Option.CellKey="region:"..math.ceil(tonumber(string.match(Option.Key,"%d+"))/150) end
local Capped=Trial.New(Owner);Capped:RequestScope(8);Capped:Request(true);table.remove(Tasks,1)()
assert(Capped.TreeCount==1024 and #Capped.Pinned==1024 and #Capped.Parts<=16,"tree ceiling must bound excessive capture")
Capped:Destroy()
print("PASS regional capture: cell boundaries, 4/8 scopes, mesh ceiling and Live guard")
