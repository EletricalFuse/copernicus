--!strict
local Assets=game:GetService("AssetService")
local Builder={}
local function ValidateBake(ContentValue,Count,Min,Max,MaxEdge,Checkpoint)
 local Readback
 local Success,Message=pcall(function()
  Readback=Assets:CreateEditableMeshAsync(ContentValue)
  assert(Readback,"Cannot allocate baked geometry readback")
  local Faces=Readback:GetFaces()
  assert(#Faces==Count,"Baked triangle count changed")
  local Tolerance=0.01
  for Index,Face in Faces do
   local Ids=Readback:GetFaceVertices(Face)
   local A,B,C=Readback:GetPosition(Ids[1]),Readback:GetPosition(Ids[2]),Readback:GetPosition(Ids[3])
   for _,P in {A,B,C} do
    assert(P.X==P.X and P.Y==P.Y and P.Z==P.Z
     and P.X>=Min.X-Tolerance and P.X<=Max.X+Tolerance
     and P.Y>=Min.Y-Tolerance and P.Y<=Max.Y+Tolerance
     and P.Z>=Min.Z-Tolerance and P.Z<=Max.Z+Tolerance,"Baked vertex escaped source bounds")
   end
   assert(math.max((A-B).Magnitude,(A-C).Magnitude,(B-C).Magnitude)<=MaxEdge+Tolerance,"Baked triangle spans separate crowns")
   if Index%64==0 then Checkpoint() end
  end
 end)
 if Readback then Readback:Destroy() end
 return Success,Message
end
function Builder.Build(Batch,Checkpoint,LiveOnly)
 local Editable,Part
 local Started=os.clock()
 local Static=false
 local BakeIssue
 local Success,Message=pcall(function()
  Editable=Assets:CreateEditableMesh()
  assert(Editable,"Client editable mesh memory budget exhausted")
  local Mesh=Editable
  local FaceCount,MaxEdge=0,0
  for _,Item in Batch.Items do
   local Geometry=Item.Geometry
   local Vertices,Positions,Normals,UVs={},{},{},{}
   for Index,P in Geometry.Positions do
    Positions[Index]=Item.Frame:PointToWorldSpace(P*Item.Scale)-Batch.Center
    local V=Positions[Index]
    assert(V.X==V.X and V.Y==V.Y and V.Z==V.Z and math.abs(V.X)<math.huge and math.abs(V.Y)<math.huge and math.abs(V.Z)<math.huge,"Non-finite crown transform")
    Vertices[Index]=Mesh:AddVertex(Positions[Index])
    if Index%128==0 then Checkpoint() end
   end
   for Index,N in Geometry.Normals do
    Normals[Index]=Mesh:AddNormal(Item.Frame:VectorToWorldSpace(N))
    if Index%128==0 then Checkpoint() end
   end
   for Index,UV in Geometry.UVs do UVs[Index]=Mesh:AddUV(Vector2.new(UV[1],UV[2]));if Index%128==0 then Checkpoint() end end
   local Color=Mesh:AddColor(Item.Color,1)
   for Index,F in Geometry.Triangles do
    local A,B,C=Positions[F[1]],Positions[F[2]],Positions[F[3]]
    assert(A and B and C,"Crown contains an invalid triangle index")
    FaceCount+=1;MaxEdge=math.max(MaxEdge,(A-B).Magnitude,(A-C).Magnitude,(B-C).Magnitude)
    local Face=Mesh:AddTriangle(Vertices[F[1]],Vertices[F[2]],Vertices[F[3]])
    if F[4]>0 and F[5]>0 and F[6]>0 then Mesh:SetFaceNormals(Face,{Normals[F[4]],Normals[F[5]],Normals[F[6]]}) end
    if F[7]>0 and F[8]>0 and F[9]>0 then Mesh:SetFaceUVs(Face,{UVs[F[7]],UVs[F[8]],UVs[F[9]]}) end
    Mesh:SetFaceColors(Face,{Color,Color,Color})
    if Index%64==0 then Checkpoint() end
   end
   Checkpoint()
  end
  -- AddTriangle creates default attributes which our authored attributes
  -- replace. Remove only unused records before cooking the dense batch.
  Mesh:RemoveUnused()
  Checkpoint()
  local MeshContent=Content.fromObject(Mesh)
  -- Baking releases editable memory. If this API is unavailable on a client,
  -- retain the live mesh for this fixed-patch trial and report it explicitly.
  if LiveOnly then
   -- Fixed-size copies reduce resident editable memory while preserving the
   -- uploaded geometry. This branch never invokes static baking.
   local Fixed=Assets:CreateEditableMeshAsync(MeshContent,{FixedSize=true})
   -- Copying temporarily needs both meshes to fit. The single-batch probe
   -- can retain its original upload if that additional allocation fails.
   if Fixed then Editable:Destroy();Editable=Fixed;MeshContent=Content.fromObject(Fixed) end
  else
   local Baked,Result,Value=pcall(function()return Assets:CreateDataModelContentAsync(MeshContent)end)
   if Baked and Result==Enum.CreateContentResult.Success then
    local Valid,Issue=ValidateBake(Value,FaceCount,Batch.Min-Batch.Center,Batch.Max-Batch.Center,MaxEdge,Checkpoint)
    if Valid then MeshContent=Value;Static=true else BakeIssue=tostring(Issue) end
   end
  end
  Checkpoint()
  Part=Assets:CreateMeshPartAsync(MeshContent,{CollisionFidelity=Enum.CollisionFidelity.Box,RenderFidelity=Enum.RenderFidelity.Precise})
  Checkpoint()
  Part.Name="CanopyBatch"
  local Size=Batch.Max-Batch.Min
  Part.Size=Vector3.new(math.max(Size.X,0.001),math.max(Size.Y,0.001),math.max(Size.Z,0.001))
  Part.CFrame=CFrame.new(Batch.Center);Part.Color=Color3.new(1,1,1)
  Part.Material=Batch.Material;Part.MaterialVariant=Batch.MaterialVariant
  Part.CastShadow=Batch.CastShadow~=false;Part.Reflectance=Batch.Reflectance or 0
  Part.Anchored=true;Part.CanCollide=false;Part.CanTouch=false;Part.CanQuery=false
  Part:SetAttribute("TreeCount",#Batch.Items);Part:SetAttribute("TriangleCount",Batch.TriangleCount);Part:SetAttribute("VertexCount",Batch.VertexCount)
  if BakeIssue then Part:SetAttribute("BakeValidationIssue",BakeIssue) end
 end)
 if not Success then
  if Part then Part:Destroy() end
  if Editable then Editable:Destroy() end
  error(Message)
 end
 if Static then Editable:Destroy();Editable=nil end
 return {Part=Part,Editable=Editable,Static=Static,BakeIssue=BakeIssue,Milliseconds=(os.clock()-Started)*1000}
end
return table.freeze(Builder)
