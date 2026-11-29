local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local Allocations,Parts={},{}
local Bake,FailPart,FailAllocation=true,false,false
local Corrupt,Bridge,FailReadback=false,false,false
local BakeCalls=0
local function NewMesh()
 if FailAllocation then return nil end
 local M={Vertices={},Normals={},UVs={},Faces={},Colors={}}
 for Name,List in {AddVertex="Vertices",AddNormal="Normals",AddUV="UVs",AddColor="Colors"} do
  M[Name]=function(Self,V)table.insert(Self[List],V);return #Self[List]end
 end
 function M:AddTriangle(A,B,C)table.insert(self.Faces,{A,B,C});return #self.Faces end
 function M:SetFaceNormals(Id,V)self.Faces[Id].Normals=V end
 function M:SetFaceUVs(Id,V)self.Faces[Id].UVs=V end
 function M:SetFaceColors(Id,V)self.Faces[Id].Colors=V end
 function M:Destroy()self.Destroyed=true end
 function M:RemoveUnused()self.Cleaned=true end
 function M:GetFaces()local Ids={};for I=1,#self.Faces do table.insert(Ids,I) end;return Ids end
 function M:GetFaceVertices(Id)return self.Faces[Id] end
 function M:GetPosition(Id)return self.Vertices[Id] end
 table.insert(Allocations,M);return M
end
local Assets={CreateEditableMesh=NewMesh}
function Assets:CreateDataModelContentAsync(Content) BakeCalls+=1;if not Bake then error("bake unavailable")end return "Success",Content end
function Assets:CreateEditableMeshAsync(Content)
 if FailReadback then return nil end
 local Copy=NewMesh();Copy.Vertices=table.clone(Content.Vertices);Copy.Faces=table.clone(Content.Faces)
 Copy.Normals=table.clone(Content.Normals);Copy.UVs=table.clone(Content.UVs);Copy.Colors=table.clone(Content.Colors)
 if Corrupt then Copy.Vertices[1]=R.Vector3.new(1000,1000,1000) end
 if Bridge then Copy.Faces[1]={1,5,3} end
 return Copy
end
function Assets:CreateMeshPartAsync(Content,Options)
 if FailPart then error("part failed")end
 assert(Options.RenderFidelity=="Precise")
 local Part=setmetatable({Content=Content,Attributes={}}, {__newindex=function(Self,K,V)
  assert(K~="RenderFidelity","RenderFidelity must be specified in the creation options, not assigned by the client")
  rawset(Self,K,V)
 end})
 function Part:SetAttribute(K,V)self.Attributes[K]=V end
 function Part:Destroy()self.Destroyed=true end
 table.insert(Parts,Part);return Part
end
local Builder=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/CanopyMeshBuilder.luau"),{environment={
 game={GetService=function()return Assets end},Vector3=R.Vector3,Vector2=R.Vector2,CFrame=R.CFrame,Color3=R.Color3,
 Content={fromObject=function(V)return V end},Enum={CreateContentResult={Success="Success"},CollisionFidelity={Box="Box"},RenderFidelity={Precise="Precise"}}}})()
local Geometry={Positions={R.Vector3.new(0,0,0),R.Vector3.new(1,0,0),R.Vector3.new(0,2,0)},Normals={R.Vector3.zAxis},UVs={{0,0},{1,0},{0,1}},Triangles={{1,2,3,1,1,1,1,2,3}}}
local Group={Items={{Geometry=Geometry,Frame=R.CFrame.new(10,0,-20),Scale=2,Color=R.Color3.new(0.2,0.3,0.4)}},
 Center=R.Vector3.new(11,2,-20),Min=R.Vector3.new(10,0,-20),Max=R.Vector3.new(12,4,-20),Material="Grass",MaterialVariant="",CastShadow=false,Reflectance=0}
local Result=Builder.Build(Group,function()end)
assert(Result.Static and Result.Editable==nil and Allocations[1].Destroyed)
assert(Allocations[1].Cleaned and Allocations[2].Destroyed)
assert(Result.Part.CFrame.Position==Group.Center and Result.Part.Size==R.Vector3.new(2,4,0.001))
assert(not Result.Part.CastShadow and not Result.Part.CanCollide and not Result.Part.CanQuery)
assert(Allocations[1].Vertices[1]==R.Vector3.new(-1,-2,0) and Allocations[1].Faces[1].Colors[1]==1 and Allocations[1].Colors[1]==Group.Items[1].Color)
Corrupt=true;local Rejected=Builder.Build(Group,function()end)
assert(not Rejected.Static and Rejected.Editable and not Rejected.Editable.Destroyed and Rejected.BakeIssue,"corrupted baked vertices must fall back to original live geometry")
assert(Rejected.Editable.Vertices[1]==R.Vector3.new(-1,-2,0) and Allocations[#Allocations].Destroyed)
Corrupt=false;FailReadback=true;local Unchecked=Builder.Build(Group,function()end)
assert(not Unchecked.Static and Unchecked.BakeIssue,"unverifiable baked geometry cannot replace the input")
FailReadback=false
local Multi={Items={Group.Items[1],{Geometry=Geometry,Frame=R.CFrame.new(110,0,-20),Scale=2,Color=Group.Items[1].Color}},
 Center=R.Vector3.new(61,2,-20),Min=R.Vector3.new(10,0,-20),Max=R.Vector3.new(112,4,-20),Material="Grass",MaterialVariant=""}
Bridge=true;local Connected=Builder.Build(Multi,function()end)
assert(not Connected.Static and string.find(Connected.BakeIssue,"spans separate crowns",1,true),"cross-tree faces inside the batch bounds must be rejected")
Bridge=false
local BeforeBake=BakeCalls
local Direct=Builder.Build(Multi,function()end,true)
assert(BakeCalls==BeforeBake and not Direct.Static and Direct.Editable and Direct.Part.Content==Direct.Editable,"direct live comparison must bypass the bake API entirely")
assert(Allocations[#Allocations-1].Destroyed and not Direct.Editable.Destroyed,"dynamic upload must be replaced by the resident fixed-size copy")
assert(Direct.Editable.Vertices[1]==R.Vector3.new(-51,-2,0) and Direct.Editable.Vertices[4]==R.Vector3.new(49,-2,0),"live mode must retain frozen transforms across crowns")
FailReadback=true;local Resident=Builder.Build(Multi,function()end,true)
assert(Resident.Editable==Allocations[#Allocations] and not Resident.Editable.Destroyed and not Resident.Static,"if the copy cannot fit, the one-batch live probe must retain its original upload")
FailReadback=false
Bake=false;local Live=Builder.Build(Group,function()end)
assert(not Live.Static and Live.Editable and not Live.Editable.Destroyed)
FailPart=true;assert(not pcall(Builder.Build,Group,function()end));assert(Allocations[#Allocations].Destroyed)
FailPart=false;assert(not pcall(Builder.Build,Group,function()error("cancelled")end));assert(Allocations[#Allocations].Destroyed)
FailAllocation=true;assert(not pcall(Builder.Build,Group,function()end))
print("PASS mesh builder: transformed/centered vertices, normals/UV/color, shadow/decoration flags, static disposal, explicit live fallback, allocation/part failure and cancellation cleanup")
