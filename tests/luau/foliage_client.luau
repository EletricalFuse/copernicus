local fs,luau,serde,R=require("@lune/fs"),require("@lune/luau"),require("@lune/serde"),require("@lune/roblox")
local Grounding=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliageGrounding.luau"))()
local Placement=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliagePlacement.luau"))()
local Transport=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliageTransport.luau"))()
local Variation=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageVariation.luau"),{environment={
 game={GetService=function() return {WaitForChild=function() return {WaitForChild=function() return Placement end} end} end},
 require=function(V) return V end,Vector3=R.Vector3,CFrame=R.CFrame,Color3=R.Color3}})()
local Catalog=luau.load(fs.readFile("ReplicatedStorage/Foliage/Catalog.luau"))()
local Instances={}
local function New(Class)
 local V={ClassName=Class,Destroyed=false,Attributes={}}
 function V:SetAttribute(K,X) self.Attributes[K]=X end
 function V:GetAttribute(K) return self.Attributes[K] end
 function V:IsA(C) return self.ClassName==C or (C=="BasePart" and (self.ClassName=="MeshPart" or self.ClassName=="UnionOperation")) end
 function V:Destroy() self.Destroyed=true end
 function V:ClearAllChildren() for _,I in Instances do if I.Parent==self then I:Destroy() end end end
 table.insert(Instances,V)
 return V
end
local Templates={}
local Names=table.clone(Catalog.Species.Pine.Variants)
for _,Name in Catalog.Species.Pine.InnerVariants do table.insert(Names,Name) end
for _,Name in Catalog.Species.Temperate.Variants do table.insert(Names,Name) end
for _,Name in Names do
 local T=New("Model"); T.Name=Name
 for Key,Value in {ScaleMin=1,ScaleMax=1,RotationMin=0,RotationMax=0,TiltMin=0,TiltMax=0,FoliageHueMin=0,FoliageHueMax=0} do T:SetAttribute(Key,Value) end
 local Wood=New("MeshPart"); Wood.Size=R.Vector3.new(2,6,2); Wood.CFrame=R.CFrame.new(50,53,70)
 function T:FindFirstChild(N) return if N=="Wood" and not string.find(self.Name,"_Inner") then Wood else nil end
 function T:GetPivot() return R.CFrame.new(50,50,70) end
 function T:GetScale() return 1 end
 function T:Clone()
  local M=New("Model"); M.Name=self.Name
  local P=New("MeshPart"); P.Name="Wood"; P.Size=Wood.Size; P.Color=R.Color3.fromRGB(90,60,30)
  local Leaf=New("UnionOperation"); Leaf.Name="Foliage"; Leaf.Size=Wood.Size; Leaf.Color=R.Color3.fromRGB(30,90,45)
  function M:GetDescendants() return if string.find(self.Name,"_Inner") then {Leaf} else {P,Leaf} end
  function M:PivotTo(Frame) self.Frame=Frame end
  function M:ScaleTo(Value) self.AppliedScale=Value; P.Size=Wood.Size*Value; Leaf.Size=Wood.Size*Value end
  return M
 end
 Templates[Name]=T
end
local AssetsAvailable=false
local PineFolder={FindFirstChild=function(_,N) return Templates[N] end}
local TreeFolder={FindFirstChild=function(_,N) return if N=="Pine" or N=="Temperate" then PineFolder else nil end}
local Models={FindFirstChild=function(_,N) return if N=="Trees" then TreeFolder else nil end}
local Assets={FindFirstChild=function(_,N) return if N=="Catalog" then Catalog elseif N=="Models" then Models else nil end}
local Shared={FoliageGrounding=Grounding,FoliagePlacement=Placement,FoliageTransport=Transport}
function Shared:WaitForChild(Name) return assert(self[Name]) end
local RS={WaitForChild=function() return Shared end,FindFirstChild=function() return if AssetsAvailable then Assets else nil end}
local Root={Position=R.Vector3.zero}
local Source=New("StringValue"); Source.Name="Tile_0_0"
Source.Value=serde.encode("json",{{"Pine",0,0,0,2.5,0.5},{"Cactus",10,0,0,1.5,1.2}})
local Triangles={{-100,-20,-100,100,20,-100,100,20,100,0},{-100,-20,-100,100,20,100,-100,-20,100,0}}
local GroundSource=New("Folder"); GroundSource.Name=Source.Name
local GroundPayload=serde.encode("json",{Triangles,Triangles}) .. string.rep(" ",247215)
local GroundParts={}
for Index,Value in Transport.Split(GroundPayload) do
 local Part=New("StringValue"); Part.Value=Value; GroundParts["Part_" .. Index]=Part
end
GroundSource:SetAttribute("TransportVersion",1)
GroundSource:SetAttribute("Parts",#Transport.Split(GroundPayload))
GroundSource:SetAttribute("Characters",#GroundPayload)
local PartsAvailable=false
function GroundSource:FindFirstChild(Name) return if PartsAvailable or Name~="Part_1" then GroundParts[Name] else nil end
local GroundAvailable=false
local GroundFolder={FindFirstChild=function() return if GroundAvailable then GroundSource else nil end}
GroundSource.Parent=GroundFolder
local Data={Attributes={Rules="foliage-v1",GroundSchema=1,FootprintStuds=8,StudsPerMeter=1,WorldOffsetX=0,WorldOffsetY=0,WorldOffsetZ=0,ElevationOriginMeters=0,ElevationExaggeration=1}}
function Data:GetAttribute(K) return self.Attributes[K] end
function Data:GetChildren() return {Source} end
function Data:FindFirstChild() return GroundFolder end
local Generation={Attributes={Generation=1,FoliageReady=true}}
function Generation:GetAttribute(K) return self.Attributes[K] end
function Generation:FindFirstChild() return Data end
local Children={Generation}
local World={GetChildren=function() return Children end}
local Workspace={FindFirstChild=function() return World end}
local Services={Players={LocalPlayer={Character={FindFirstChild=function() return Root end}}},ReplicatedStorage=RS,HttpService={JSONDecode=function(_,V) return serde.decode("json",V) end}}
Services.Players.LocalPlayer.Attributes={}
function Services.Players.LocalPlayer:GetAttribute(Name) return self.Attributes[Name] end
function Services.Players.LocalPlayer:SetAttribute(Name,Value) self.Attributes[Name]=Value end
local ForestMock={Options={},GroundCalls=0}
local Visibility=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageVisibility.luau"),{environment={Vector3=R.Vector3}})()
local Pool=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliagePool.luau"))()
local Selection=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageSelection.luau"))()
local ClockValue,ClockAdvance=0,0
local OnWait
function ForestMock.New() return {Reset=function()end,Collect=function()return ForestMock.Options,#ForestMock.Options,0,if #ForestMock.Options>0 then 1 else 0 end}end
function ForestMock.Ground(Terrain) ForestMock.GroundCalls+=1;return Terrain.Triangles end
local Controller=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageController.luau"),{environment={
 game={GetService=function(_,N) return Services[N] end},require=function(V) return V end,workspace=Workspace,Instance={new=New},Vector3=R.Vector3,CFrame=R.CFrame,Enum=R.Enum,
 script={Parent={WaitForChild=function(_,Name)
  if Name=="FoliageVariation" then return Variation end
  if Name=="FoliageVisibility" then return Visibility end
  if Name=="FoliagePool" then return Pool end
  if Name=="FoliageSelection" then return Selection end
  if Name=="FoliageStress" then return {New=function()
   return {Enabled=false,Request=function(S,Enabled) S.Enabled=Enabled end,Pause=function(S,Paused)S.Paused=Paused end,
    Update=function(S)S.Updates=(S.Updates or 0)+1 end,Destroy=function()end}
  end} end
  if Name=="CanopyStream" then return {MaxCells=32,TreesPerCell=128,Eligible=function()return false end,New=function() return {Publish=function()end,Reconcile=function()end,Step=function()end,Hold=function()return false end,EvictOldest=function()return false end,Released=function()end,Reset=function()end,Request=function()end,Destroy=function()end} end} end
  if Name=="CanopyTrial" then return {New=function()return {IsPaused=function()return false end,Sync=function()end,Destroy=function()end,Request=function()end,RequestIsolation=function()end,Reset=function()end,Released=function()end,HideNew=function()return false end}end} end
  assert(Name=="ForestStreamer")
  return ForestMock
 end}},
 os={clock=function()ClockValue+=ClockAdvance;return ClockValue end},task={spawn=function() end,wait=function() if OnWait then OnWait() end end}}})()
local Self=Controller.New()
AssetsAvailable=true
local Temperate=assert(Self:Template({"GenericTree",0,1000,0,0,1,"Grass",0x328746}))
assert(string.sub(Temperate.Name,1,10)=="Temperate_")
local _,_,_,TemperateParameters=Self:Template({"Temperate",0,1000,0,0,1,"Grass",0x328746})
assert(TemperateParameters.GroundColor==nil,"Temperate foliage retains authored base colors by default")
AssetsAvailable=false
Generation.Attributes.FoliageReady=false
Self:Update(); assert(Self.Folder:GetAttribute("LastIssue")=="Waiting for server foliage readiness")
Generation.Attributes.FoliageReady=true
Data.Attributes.StudsPerMeter=nil
Self:Update(); assert(Self.Folder:GetAttribute("LastIssue")=="Waiting for foliage settings: StudsPerMeter")
Data.Attributes.StudsPerMeter=1
local SavedCandidates=Source.Value; Source.Value=""
Self:Update(); assert(Self.Folder:GetAttribute("LastIssue")=="Waiting for candidate data" and Self.Sources[Source]==nil)
Source.Value=SavedCandidates
Self:Update(); assert(Self.Folder:GetAttribute("MissingAssets")==2 and Self.Folder:GetAttribute("Visible")==0)
AssetsAvailable=true
Self:Update(); assert(Self.Folder:GetAttribute("PendingGround")==1 and Self.Folder:GetAttribute("Visible")==0)
GroundAvailable=true
Self:Update(); assert(Self.Folder:GetAttribute("PendingGround")==1 and Self.GroundSources[GroundSource]==nil)
PartsAvailable=true
Self:Update()
local Model=assert(Self.Visible["Tile_0_0:1"])
assert(not Self.Visible["Tile_0_0:2"] and Self.Folder:GetAttribute("MissingAssets")==1)
assert(math.abs(Model.Frame.Position.Y+0.21)<0.00001)
assert(Model.Frame.UpVector==R.Vector3.yAxis and Model.Frame.LookVector==R.CFrame.identity.LookVector)
assert(Model.AppliedScale==1 and Model:GetAttribute("FoliageHueDegrees")==0)
local Name=Model.Name
for _,Part in Model:GetDescendants() do assert(Part.Size==R.Vector3.new(2,6,2) and Part.Anchored and not Part.CanCollide and not Part.CanTouch and not Part.CanQuery) end
Root.Position=R.Vector3.new(10000,0,0)
Self:Update(); assert(next(Self.Visible)==nil and Model.Parent==nil and not Model.Destroyed)
Root.Position=R.Vector3.zero
Self:Update(); assert(Self.Visible["Tile_0_0:1"].Name==Name)
for _,Template in Templates do
 for _,Key in {"ScaleMin","ScaleMax","RotationMin","RotationMax","TiltMin","TiltMax","FoliageHueMin","FoliageHueMax"} do Template:SetAttribute(Key,nil) end
end
Root.Position=R.Vector3.new(10000,0,0); Self:Update()
Root.Position=R.Vector3.zero; Self:Update()
local Varied=assert(Self.Visible["Tile_0_0:1"])
local VariedFrame,VariedScale,Hue=Varied.Frame,Varied.AppliedScale,Varied:GetAttribute("FoliageHueDegrees")
assert(VariedScale>=0.75 and VariedScale<=1.25 and math.abs(Hue)<=5)
local LeafPart=Varied:GetDescendants()[1]
assert(#Varied:GetDescendants()==1 and LeafPart.UsePartColor and LeafPart.Material==R.Enum.Material.Grass)
Root.Position=R.Vector3.new(10000,0,0); Self:Update()
Root.Position=R.Vector3.zero; Self:Update()
local Returned=assert(Self.Visible["Tile_0_0:1"])
assert(Returned.Frame==VariedFrame and Returned.AppliedScale==VariedScale and Returned:GetAttribute("FoliageHueDegrees")==Hue)
-- Inner crowns retain their authored Outer support/variation metadata without
-- placing bark models, even at zero distance or across former thresholds.
Source.Value=serde.encode("json",{{"Pine",0,0,0,0,1,"Grass",0xEEEEEE,1,"forest-test",30}})
Self.Sources={};Root.Position=R.Vector3.zero;Self:Update()
local Inner=assert(Self.Visible["forest-test"])
assert(Inner:GetAttribute("FoliageColorSource")=="Original")
assert(string.find(Inner.Name,"_Inner") and #Inner:GetDescendants()==1)
local InnerFrame,InnerScale=Inner.Frame,Inner.AppliedScale
for _,Distance in {60,9,7,11,13,0} do
 Root.Position=R.Vector3.new(Distance,0,0);Self:Update()
 assert(Self.Visible["forest-test"]==Inner and Inner.Frame==InnerFrame and Inner.AppliedScale==InnerScale)
 assert(Self.Folder:GetAttribute("ReplacedThisUpdate")==0 and Self.Folder:GetAttribute("OuterVisible")==0)
end
Source.Value=serde.encode("json",{
 {"Pine",0,0,0,0,1,"Grass",0xEEEEEE,1,"forest-test",30},
 {"Pine",0,0,0,0,1,"Grass",0xEEEEEE,1,"zz-duplicate-position",30},
 {"Pine",10,0,0,0,1,"Grass",0xEEEEEE,1,"forest-test",30}})
Self.Sources={};Self:Update()
assert(Self.Folder:GetAttribute("Visible")==1 and Self.Folder:GetAttribute("DuplicateCandidates")==2)
assert(Self.Folder:GetAttribute("CreatedThisUpdate")==0 and Self.Folder:GetAttribute("ReplacedThisUpdate")==0)
Source.Value=serde.encode("json",{{"Pine",0,0,0,0,1,"Grass",0xEEEEEE,1,"edge-test",2}})
Self.Sources={}; Root.Position=R.Vector3.new(60,0,0); Self:Update()
assert(Self.Visible["edge-test"]:GetAttribute("CanopyRole")=="Inner" and #Self.Visible["edge-test"]:GetDescendants()==1)
-- Explicit ground-color opt-in survives removal/recreation.
for _,Template in Templates do Template:SetAttribute("InheritGroundColor",true) end
for _,Template in Templates do Template:SetAttribute("FoliageHueMin",0); Template:SetAttribute("FoliageHueMax",0) end
Source.Value=serde.encode("json",{{"Pine",0,0,0,2.5,0.5,"Snow",0xEEEEEE}})
Self.Sources={}
Root.Position=R.Vector3.new(10000,0,0); Self:Update()
Root.Position=R.Vector3.zero; Self:Update()
local Snow=assert(Self.Visible["Tile_0_0:1"])
local SnowLeaf=Snow:GetDescendants()[1]
assert(SnowLeaf.Color==R.Color3.fromRGB(238,238,238) and SnowLeaf.UsePartColor)
assert(SnowLeaf.Material==R.Enum.Material.Grass and Snow:GetAttribute("FoliageColorSource")=="Snow")
Root.Position=R.Vector3.new(10000,0,0); Self:Update()
Root.Position=R.Vector3.zero; Self:Update()
assert(Self.Visible["Tile_0_0:1"]:GetDescendants()[1].Color==SnowLeaf.Color)
-- Shared ground schema and chunked candidates support live density changes.
local CandidateList={
 {"Pine",0,0,0,0,1,"Grass",0x328746,1,"base"},
 {"Pine",10,2,0,0,1,"Grass",0x328746,2,"extra-2"},
 {"Pine",20,4,0,0,1,"Grass",0x328746,4,"extra-4"},
 {"Pine",30,6,0,0,1,"Grass",0x328746,8,"extra-8"}}
Source=New("Folder"); Source.Name="Tile_0_0"
local CandidateParts=Transport.Split(serde.encode("json",CandidateList))
Source:SetAttribute("TransportVersion",1); Source:SetAttribute("Parts",#CandidateParts)
Source:SetAttribute("Characters",#table.concat(CandidateParts))
function Source:FindFirstChild(Name)
 local Index=tonumber(string.match(Name,"Part_(%d+)"))
 return if Index and CandidateParts[Index] then {Value=CandidateParts[Index],IsA=function(_,Class) return Class=="StringValue" end} else nil
end
local PackedGround=serde.encode("json",Transport.PackGround({Triangles,Triangles,Triangles,Triangles}))
GroundParts={}
local Parts=Transport.Split(PackedGround)
for Index,Value in Parts do local Part=New("StringValue"); Part.Value=Value; GroundParts["Part_"..Index]=Part end
GroundSource:SetAttribute("Parts",#Parts); GroundSource:SetAttribute("Characters",#PackedGround)
Data.Attributes.GroundSchema=2
Self.GroundSources={}; Self.Sources={}; Self.Active=nil
Self:SetDensity(1); Self:Update()
local Base=assert(Self.Visible.base)
assert(not Self.Visible["extra-2"] and Self.Folder:GetAttribute("MaxVisible")==600)
Self:SetDensity(2); Self:Update()
local Extra=assert(Self.Visible["extra-2"])
assert(Self.Visible.base==Base and not Base.Destroyed and not Self.Visible["extra-4"])
Self:SetDensity(4); Self:Update()
assert(Self.Visible.base==Base and Self.Visible["extra-2"]==Extra and Self.Visible["extra-4"])
local FourthFrame=Self.Visible["extra-4"].Frame
local Fourth=Self.Visible["extra-4"]
assert(not Self.Visible["extra-8"])
Self:SetDensity(8); Self:Update()
local Ultra=assert(Self.Visible["extra-8"])
assert(Self.Folder:GetAttribute("MaxVisible")==120000 and Self.Visible.base==Base and Self.Visible["extra-2"]==Extra and Self.Visible["extra-4"]==Fourth)
Self:SetDensity(4); Self:Update()
assert(Ultra.Parent==nil and not Self.Visible["extra-8"] and Self.Visible["extra-4"]==Fourth)
Self:SetDensity(8); Self:Update()
assert(Self.Visible["extra-8"].Frame==Ultra.Frame)
Self:SetDensity(1); Self:Update()
assert(Self.Visible.base==Base and Extra.Parent==nil and not Self.Visible["extra-4"])
Self:SetDensity(4); Self:Update()
assert(Self.Visible["extra-4"].Frame==FourthFrame)
Self:SetDensity(8)
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",1)
Self:Update(); assert(Self.Visible.base==Base and not Self.Visible["extra-2"] and Self.Folder:GetAttribute("Visible")==1)
Self:SetDensity(99); Self:Update(); assert(Self.Folder:GetAttribute("Density")==1)
-- A large radius must not let distant baseline points starve the Ultra tier.
local Many,ManyGround={},{ }
for Index=1,10001 do
 local X=20+Index*0.0015
 table.insert(Many,{"Pine",X,X*0.2,0,0,1,"Grass",0x328746,1,"baseline:"..Index})
 table.insert(ManyGround,Triangles)
end
table.insert(Many,{"Pine",0,0,0,0,1,"Grass",0x328746,8,"nearby-ultra"})
table.insert(ManyGround,Triangles)
CandidateParts=Transport.Split(serde.encode("json",Many))
Source:SetAttribute("Parts",#CandidateParts); Source:SetAttribute("Characters",#table.concat(CandidateParts))
PackedGround=serde.encode("json",Transport.PackGround(ManyGround))
Parts=Transport.Split(PackedGround); GroundParts={}
for Index,Value in Parts do local Part=New("StringValue"); Part.Value=Value; GroundParts["Part_"..Index]=Part end
GroundSource:SetAttribute("Parts",#Parts); GroundSource:SetAttribute("Characters",#PackedGround)
Self.Sources={}; Self.GroundSources={}; Self.Active=nil
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",nil)
Self:SetDensity(4); Self:Update()
assert(Self.Folder:GetAttribute("Visible")==10000)
local Prior=table.clone(Self.Visible)
Self:SetDensity(8); Self:Update()
assert(Self.Visible["nearby-ultra"] and Self.Folder:GetAttribute("Visible")==10002)
for Key,Model in Prior do assert(Self.Visible[Key]==Model and not Model.Destroyed) end
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",100000)
Self:Update();assert(Self.Folder:GetAttribute("MaxVisible")==100000)
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",250000)
Self:Update();assert(Self.Folder:GetAttribute("MaxVisible")==200000)
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",math.huge)
Self:Update();assert(Self.Folder:GetAttribute("MaxVisible")==120000)
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",nil)
Self:SetDensity(4); Self:Update()
assert(not Self.Visible["nearby-ultra"] and Self.Folder:GetAttribute("Visible")==10000)
Self:SetDensity(8)
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",1)
Self.Sources[Source]=table.clone(Many);table.remove(Self.Sources[Source],#Many)
ForestMock.Options={{Key="regional-test",Candidate={"Pine",50,10,0,0,1,"Grass",0x328746,8,"regional-test",9},
 Tier=8,Position=R.Vector3.new(10,2,0),Distance=math.sqrt(104),CanopyTerrain={Triangles=Triangles}}}
Self:Update()
local Regional=assert(Self.Visible["regional-test"])
assert(Regional:GetAttribute("CanopyRole")=="Inner" and Self.Folder:GetAttribute("ForestTiles")==1 and ForestMock.GroundCalls==1)
assert(Self.Folder:GetAttribute("NearestPineStuds")==10 and Self.Folder:GetAttribute("NearestForestStuds")==10)
Self:Update();assert(Self.Visible["regional-test"]==Regional and ForestMock.GroundCalls==1)
assert(Self.Folder:GetAttribute("CreatedThisUpdate")==0 and Self.Folder:GetAttribute("ReplacedThisUpdate")==0)
ForestMock.Options={}
Children={}
Self:Update(); assert(next(Self.Visible)==nil and next(Self.Sources)==nil)
-- Real frame deadlines leave a queue, rather than draining 10,000 clones in
-- one update. Later build steps resume it within the same allocation cap.
Children={Generation}
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",nil)
ClockAdvance=0.0004
Self:Update()
assert(Self.Folder:GetAttribute("Visible")>0 and Self.Folder:GetAttribute("Visible")<10002)
local Steps=0
local Interleaved=0
OnWait=function()
 if Self.Selecting and Self.Pending then
  local Before=Self.Pending.Index
  Self:Step()
  if Self.Pending.Index>Before then Interleaved+=1 end
 end
end
Self:Update()
OnWait=nil
assert(Interleaved>0,"builder must keep draining the committed queue during selector frame waits")
while Self.Pending.Index<=#Self.Pending.Queue do
 local Before=Self.Pool.Created
 Self:Step();Steps+=1
 assert(Self.Pool.Created-Before<=8 and Self.Pool.Total<=Self.Budget)
 assert(Steps<2000)
end
assert(Self.Folder:GetAttribute("Visible")==10002)
local Committed,Created,BeforeClock=Self.Pending,Self.Pool.Created,ClockValue
Self.Trial.IsPaused=function()return true end
Self:Update();Self:Step()
assert(Self.Pending==Committed and Self.Pool.Created==Created and ClockValue==BeforeClock,"isolated measurements must skip selection and creation")
Self.Trial.IsPaused=function()return false end
local Visit={}
for I=1,10002 do
 local X=45+I*0.0015
 Visit[I]={"Pine",X,X*0.2,0,0,1,"Grass",0x328746,1,"visit:"..I}
end
Self.Sources[Source]=Visit
Self:Update()
local Arrived=false
for Key in Self.Visible do if string.find(Key,"visit:",1,true) then Arrived=true;break end end
assert(Arrived and Self.Pending.ReleaseIndex<=#Self.Pending.Releases,"new-zone creation must start before the large old-region cleanup finishes")
while Self.Pending.ReleaseIndex<=#Self.Pending.Releases or Self.Pending.Index<=#Self.Pending.Queue do Self:Step() end
assert(Self.Folder:GetAttribute("Visible")==10002 and Self.Folder:GetAttribute("ReusedThisUpdate")>9000,"large transfers must preserve the pool until replacements acquire it")
local BeforeReduction=Self.Pool.Created
Self:SetDensity(1)
Self:Update()
while Self.Pending.ReleaseIndex<=#Self.Pending.Releases or Self.Pool.Total>Self.Budget do
 Self:Step();assert(Self.Pool.Created==BeforeReduction,"budget reduction must drain old allocation before growing")
end
assert(Self.Pool.Total<=600 and Self.Folder:GetAttribute("Visible")==600)
ClockAdvance=0
Self:SetDensity(8)
-- Turn between matching variants: one model is reassigned, not cloned again.
local FrontCandidate={"Pine",0,0,-300,0,1,"Grass",0x328746,8,"camera-front"}
local FrontTemplate=assert(Self:Template(FrontCandidate))
local BackCandidate
for Z=300,400 do
 local C={"Pine",0,0,Z,0,1,"Grass",0x328746,8,"camera-back"}
 if Self:Template(C)==FrontTemplate then BackCandidate=C;break end
end
assert(BackCandidate)
local Flat={{-1000,0,-1000,1000,0,-1000,1000,0,1000,0},{-1000,0,-1000,1000,0,1000,-1000,0,1000,0}}
CandidateParts=Transport.Split(serde.encode("json",{FrontCandidate,BackCandidate}))
Source:SetAttribute("Parts",#CandidateParts);Source:SetAttribute("Characters",#table.concat(CandidateParts))
Parts=Transport.Split(serde.encode("json",Transport.PackGround({Flat,Flat})));GroundParts={}
for Index,Value in Parts do local Part=New("StringValue");Part.Value=Value;GroundParts["Part_"..Index]=Part end
GroundSource:SetAttribute("Parts",#Parts);GroundSource:SetAttribute("Characters",#table.concat(Parts))
Self.Sources={};Self.GroundSources={};Self.Active=nil
Workspace.CurrentCamera={CFrame=R.CFrame.new(),FieldOfView=70,ViewportSize=R.Vector2.new(1920,1080)}
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",1)
Self:Update()
local FrontModel=assert(Self.Visible["camera-front"])
local FrontFrame=FrontModel.Frame
assert(not Self.Visible["camera-back"] and Self.Pool.Total==1)
ClockValue+=0.5
Workspace.CurrentCamera.CFrame=R.CFrame.Angles(0,math.pi,0)
Self:Update()
assert(Self.Visible["camera-back"]==FrontModel and not Self.Visible["camera-front"])
assert(Self.Folder:GetAttribute("CreatedThisUpdate")==0 and Self.Folder:GetAttribute("ReusedThisUpdate")==1 and Self.Pool.Total==1)
ClockValue+=2
Workspace.CurrentCamera.CFrame=R.CFrame.new()
Self:Update();assert(Self.Visible["camera-front"]==FrontModel and FrontModel.Frame==FrontFrame)
assert(Self.Folder:GetAttribute("SelectionCacheHits")==1,"warm camera return must hand off a validated cached plan before a full selection scan")
local CacheSettings=Self.Pending.Settings
Workspace.CurrentCamera.CFrame=R.CFrame.Angles(0,math.pi,0)
local SavedBudget=Self.Budget;Self.Budget+=1
assert(not Self:ReusePlan(Data,Root,CacheSettings),"cached plans must not bypass a changed budget")
Self.Budget=SavedBudget
local ChangedSettings=table.clone(CacheSettings);ChangedSettings.FootprintStuds+=1
assert(not Self:ReusePlan(Data,Root,ChangedSettings),"cached plans must validate grounding settings")
Workspace.CurrentCamera.CFrame=R.CFrame.new()
-- The valley fits in Ultra, but connected visible plains cannot increase the
-- allocation ceiling. Test selection at the real requested scale without
-- allocating 120,000 mock models just to check the camera/budget policy.
local Landscape={}
for I=1,110000 do table.insert(Landscape,{"Pine",I*0.001,0,-300,0,1,"Grass",0x328746,8,"valley:"..I})end
for I=1,30000 do table.insert(Landscape,{"Pine",I*0.001,0,-800,0,1,"Grass",0x328746,8,"plains:"..I})end
Self.Sources[Source]=Landscape
local References={}
local SharedReference={1,2}
for I=1,#Landscape do References[I]=SharedReference end
Self.GroundSources[GroundSource]={Schema=2,Triangles=Flat,References=References}
Services.Players.LocalPlayer:SetAttribute("FoliageMaxVisible",nil)
ClockAdvance=0.0005
Self:Update()
local Valley,Plains=0,0
for Key in Self.Pending.Desired do if string.find(Key,"valley:",1,true) then Valley+=1 elseif string.find(Key,"plains:",1,true) then Plains+=1 end end
assert(Self.Budget==120000 and Valley==110000 and Plains==10000 and Self.Pool.Total<=120000)
local BeforeTurn=Self.Pool.Created
Workspace.CurrentCamera.CFrame=R.CFrame.Angles(0,math.pi,0)
Self:Step();assert(Self.Pool.Created>BeforeTurn and Self.Pool.Total<=Self.Budget,"camera turns must not starve creation while the new selection is being prepared")
ClockAdvance=0
Self:SetFoliageStress(true)
assert(Self.Stress.Enabled and Self.Pool.Total==0 and next(Self.Visible)==nil and not Self.Pending)
Self:Update();Self:Step();assert(Self.Stress.Updates==1 and Self.Pool.Total==0)
Self:PauseFoliageStress(true);assert(Self.Stress.Paused)
Self:SetFoliageStress(false);assert(not Self.Stress.Enabled)
Self:Update();assert(Self.Pending,"normal selection must resume after stress is disabled")
Self.Stress.Worker={}
local Created=Self.Pool.Created;Self:Step();assert(Self.Pool.Created==Created,"normal uploads must wait for a cancelled stress worker")
Self.Stress.Worker=nil
Self:Destroy(); assert(Self.Folder.Destroyed)
assert(Self.Pool.Total==0 and next(Self.Pool.Records)==nil)
print("PASS camera/pool integration: warm turn reassignment, unchanged return transforms, frame deadlines, bounded allocation, 110,000-tree valley plus 30,000 visible plains capped at 120,000")
print("PASS pine client: stable variants/transforms/colors on reload, fixed overrides, authored pivots, grounding, decorative parts and cleanup")
