local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local Batch=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/CanopyBatch.luau"),{environment={Vector3=R.Vector3,CFrame=R.CFrame}})()
local Data=luau.load(fs.readFile("ReplicatedStorage/Foliage/CanopyGeometry.luau"))()
local Items={}
for I=1,2000 do
 local Source=Data.Variants["Pine_"..(I%5+1).."_Inner"]
 local Frame=R.CFrame.new(table.unpack(Source.ExportCFrame))
 local Pivot=R.CFrame.new(Frame.Position.X,0,Frame.Position.Z)
 local Part={CFrame=Frame,Size=R.Vector3.new(table.unpack(Source.ExportSize))}
 local Template={GetPivot=function()return Pivot end}
 local Geometry=Batch.Geometry(Source,Template,Part)
 for Index,P in Geometry.Positions do
  local Original=R.Vector3.new(table.unpack(Source.Positions[Index]))
  assert((Pivot:PointToWorldSpace(P)-Original).Magnitude<0.00002,"export-to-pivot transform changed authored geometry")
 end
 Items[I]={Geometry=Geometry,Scale=0.75+(I%51)/100,Frame=R.CFrame.new(I%40,20,math.floor(I/40))*R.CFrame.Angles(0,I,0),
  Color=R.Color3.new(0.2,0.3,0.2),Material="Grass",MaterialVariant=""}
end
local Checks=0
local Groups=Batch.Pack(Items,function()Checks+=1 end)
local Count,Triangles,Vertices=0,0,0
for Index,Group in Groups do
 assert(Group.VertexCount<=59700 and Group.TriangleCount<=19900)
 Count+=#Group.Items;Triangles+=Group.TriangleCount;Vertices+=Group.VertexCount
 if Index<#Groups then
  local Next=Groups[Index+1].Items[1].Geometry
  assert(Group.VertexCount+#Next.Positions>59700 or Group.TriangleCount+#Next.Triangles>19900,"batch ended without filling either limit")
 end
 for _,Item in Group.Items do for _,P in Item.Geometry.Positions do
  local World=Item.Frame:PointToWorldSpace(P*Item.Scale)
  assert(World.X>=Group.Min.X and World.X<=Group.Max.X and World.Y>=Group.Min.Y and World.Y<=Group.Max.Y and World.Z>=Group.Min.Z and World.Z<=Group.Max.Z)
 end end
end
assert(Count==2000 and Checks>2000)
local Split=Batch.Probe(Groups[1],0,function()end)
assert(#Split>1,"dense snapshot must split under provisional render budgets")
local Index,SplitTriangles,SplitVertices=1,0,0
for _,Group in Split do
 assert(Group.TriangleCount<=12000 and Group.VertexCount<=30000)
 SplitTriangles+=Group.TriangleCount;SplitVertices+=Group.VertexCount
 for _,Item in Group.Items do
  assert(Item==Groups[1].Items[Index],"splitting must preserve every crown and its transform in order")
  Index+=1
 end
end
assert(Index-1==#Groups[1].Items and SplitTriangles==Groups[1].TriangleCount and SplitVertices==Groups[1].VertexCount)
local Prefix=Batch.Probe(Groups[1],8,function()end)
assert(#Prefix==1 and #Prefix[1].Items==8 and Prefix[1].Items[8]==Groups[1].Items[8])
local Heavy={Geometry={Positions=table.create(40000,R.Vector3.zero),Triangles={{1,2,3}}},Scale=1,Frame=R.CFrame.new(),Material="Grass",MaterialVariant=""}
assert(#Batch.Pack({Heavy,Heavy},function()end)==2,"vertex ceiling must independently split meshes")
Heavy.Geometry.Positions=table.create(60000,R.Vector3.zero)
assert(not pcall(Batch.Pack,{Heavy},function()end))
assert(not pcall(Batch.Pack,Items,function()error("cancelled")end))
print(string.format("PASS authored canopy transforms/bounds, full packing, independent limits and cancellation: 2,000 trees -> %d batches; %d triangles/%d vertices",#Groups,Triangles,Vertices))
