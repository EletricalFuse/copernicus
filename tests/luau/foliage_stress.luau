local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local Batch=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/CanopyBatch.luau"),{environment={Vector3=R.Vector3,CFrame=R.CFrame}})()
local function Object(Class)
 local O={Class=Class,Attributes={},Children={},Parent=true}
 function O:IsA(Name)return Name==self.Class end
 function O:GetAttribute(Name)return self.Attributes[Name] end
 function O:SetAttribute(Name,Value)self.Attributes[Name]=Value end
 function O:FindFirstChild(Name)return self.Children[Name] end
 function O:GetChildren()local A={};for _,Child in self.Children do table.insert(A,Child) end;return A end
 return O
end
local Tasks,Made={},{}
local Fail,Cancel=false,nil
local Builder={Build=function(Group,Checkpoint)
 Checkpoint()
 local Part={Parent=nil,Frame=Group.Items[1].Frame}
 function Part:SetAttribute(K,V)self[K]=V end
 function Part:Destroy()self.Destroyed=true;self.Parent=nil end
 local Record={Part=Part,Static=not Fail};table.insert(Made,Record)
 if Cancel then Cancel() end
 return Record
end}
local Candidates={}
for I=1,260 do Candidates[I]={"Pine",I,0,0,0,1,"Grass",0,1,"tree:"..I,0} end
local Source=Object("StringValue");Source.Name="Tile_0_0";Source.Value="candidates"
local Ground=Object("StringValue");Ground.Value="ground"
local GroundFolder=Object("Folder");GroundFolder.Children[Source.Name]=Ground
local Data=Object("Folder");Data.Attributes={Rules="foliage-v1",StudsPerMeter=0.2,ElevationOriginMeters=0,ElevationExaggeration=1,WorldOffsetX=10,WorldOffsetY=0,WorldOffsetZ=0,FootprintStuds=8}
Data.Children={Grounding=GroundFolder,[Source.Name]=Source}
local Active=Object("Model");Active.Attributes={Generation=1,FoliageReady=false,FoliageIncrementalReady=true};Active.Children.FoliageData=Data
local World=Object("Folder");World.Children.Generation=Active
local Folder=Object("Folder")
local Crown={Transparency=0,Color=R.Color3.new(0.2,0.4,0.2),CastShadow=true,Reflectance=0}
function Crown:FindFirstChildOfClass()return nil end
local Template={}
function Template:FindFirstChild()return Crown end
local Owner={Folder=Folder,Pool={Total=0},Clones=0}
function Owner:Template()return Template,{},nil,{Scale=1,Orientation=R.CFrame.new(),HueDegrees=0},"Foliage",{GroundAtPivot=true} end
local Storage=Object("Folder");local Shared={ForestRegion={},FoliagePlacement={},FoliageGrounding={},FoliageTransport={},BenchmarkStats={}}
function Storage:WaitForChild()return Shared end
local Region={Preload=function()end,Tile=function()return nil end,GroundAt=function()return {} end}
local Placement={Density=function(V)return V end,Tier=function(C)return C[9] end}
local Grounding={PivotSeat=function()return 12 end}
local Transport={PartCharacters=60000,Read=function(S)return if S.Value~="" then S.Value else nil end,GroundFor=function()return {} end}
Shared.ForestRegion=Region;Shared.FoliagePlacement=Placement;Shared.FoliageGrounding=Grounding;Shared.FoliageTransport=Transport
local RenderFrame,Disconnected
Shared.BenchmarkStats=luau.load(fs.readFile("ReplicatedStorage/EarthShared/BenchmarkStats.luau"))()
local Signal={Connect=function(_,F)RenderFrame=F;return {Disconnect=function()Disconnected=true end} end}
local Player={GetAttribute=function()return 8 end}
local Services={ReplicatedStorage=Storage,HttpService={JSONDecode=function(_,V)return if V=="candidates" then Candidates else {} end},Players={LocalPlayer=Player},RunService={RenderStepped=Signal},Stats={GetTotalMemoryUsageMb=function()return 100 end}}
local Clock=0
local Stress=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageStress.luau"),{environment={
 game={GetService=function(_,Name)return assert(Services[Name]) end},workspace={FindFirstChild=function()return World end},
 script={Parent={CanopyBatch=Batch,CanopyMeshBuilder=Builder,FoliageVariation={Color=function(C)return C end}}},require=function(M)return M end,
 CFrame=R.CFrame,Vector3=R.Vector3,Enum=R.Enum,os={clock=function()Clock+=0.000001;return Clock end},
 task={spawn=function(F)table.insert(Tasks,F)end,wait=function()end}}})()
local Self=Stress.New(Owner)
Self.Geometry[Template]={Positions={R.Vector3.zero,R.Vector3.xAxis,R.Vector3.yAxis},Triangles={{1,2,3}}}
local function Step()
 Self:Update()
 if #Tasks>0 then assert(#Tasks==1);table.remove(Tasks,1)() end
end
Owner.Stream={Worker={}}
Self:Request(true);Self:Update();assert(#Tasks==0,"stress upload must wait for a cancelled normal worker")
Owner.Stream.Worker=nil;Self:Update()
-- Generation/density reset clears geometry. Seed it after first Update starts.
Self.Geometry[Template]={Positions={R.Vector3.zero,R.Vector3.xAxis,R.Vector3.yAxis},Triangles={{1,2,3}}}
table.remove(Tasks,1)()
assert(Self.Trees==128 and #Self.Parts==1 and Active:GetAttribute("FoliageReady")==false,"first batch must render during incremental world generation")
assert(Self.Parts[1].Part.Frame.Position==R.Vector3.new(10.2,12,0),"direct mesh transforms must use scaled world offsets and grounded pivot")
local Original=Self.Parts[1]
Step();Step()
assert(Self.Trees==260 and #Self.Parts==3 and Self.JobsDone==1 and Owner.Pool.Total==0)
Self:Pause(true);RenderFrame(1/60);Clock+=2;Step()
assert(Folder.Attributes.StressFrameMean>16 and Folder.Attributes.StressFrameP95<17 and Folder.Attributes.StressClientMemoryMb==100)
assert(#Tasks==0 and Self.Parts[1]==Original and Original.Part.Parent==Folder)
Self:Pause(false);Step();assert(Self.Trees==260 and #Tasks==0,"completed tiles must not regenerate")
-- Late/incomplete replication is held until the complete source is readable.
local Late=Object("StringValue");Late.Name="Tile_1_0";Late.Value="";Data.Children[Late.Name]=Late;GroundFolder.Children[Late.Name]=Ground
Step();assert(Self.PendingPayloads==1 and Self.Trees==260)
Late.Value="candidates";Fail=true;Step()
assert(Self.Paused and Self.Failures==1 and Self.Trees==260 and Made[#Made].Part.Destroyed,"failed static bake must dispose its parts without committing or advancing")
Fail=false;Self:Pause(false);Step();assert(Self.Trees==388 and Self.Parts[1]==Original,"resume must commit the same unadvanced batch once")
-- Cancel a yielded/in-flight batch without touching already committed state.
Cancel=function()Self:Request(false)end
Step();Cancel=nil
assert(Self.Trees==0 and #Self.Parts==0 and Original.Part.Destroyed and Made[#Made].Part.Destroyed and not Self.Worker)
Self:Request(true);Self:Update();Self.Geometry[Template]={Positions={R.Vector3.zero,R.Vector3.xAxis,R.Vector3.yAxis},Triangles={{1,2,3}}};table.remove(Tasks,1)()
local Old=Self.Parts[1]
World.Children={};Step();assert(Old.Part.Destroyed and #Self.Parts==0,"removed generation clears its persistent meshes")
Self:Destroy();assert(Disconnected)
print("PASS persistent foliage: incremental readiness, direct grounded transforms, no source models, accumulated batches, late payloads, pause/resume, no duplicate generation, failed static bake rollback and cancellation/generation cleanup")
