--!strict
local Batch={MaxTriangles=19900,MaxVertices=59700,ProbeMaxTriangles=12000,ProbeMaxVertices=30000}

-- Export vertices are world coordinates. Map through the export part frame,
-- then through the current authored part frame relative to the model pivot.
function Batch.Geometry(Data,Template,Part)
 local Export=CFrame.new(table.unpack(Data.ExportCFrame))
 local Size=Vector3.new(table.unpack(Data.ExportSize))
 local Ratio=Part.Size/Size
 local Local=Template:GetPivot():ToObjectSpace(Part.CFrame)
 local Geometry={Positions={},Normals={},UVs=Data.UVs,Triangles=Data.Triangles}
 for _,P in Data.Positions do
  table.insert(Geometry.Positions,Local:PointToWorldSpace(Export:PointToObjectSpace(Vector3.new(table.unpack(P)))*Ratio))
 end
 for _,N in Data.Normals do
  table.insert(Geometry.Normals,Local:VectorToWorldSpace(Export:VectorToObjectSpace(Vector3.new(table.unpack(N)))/Ratio).Unit)
 end
 return Geometry
end

function Batch.Pack(Items,Checkpoint,Limits)
 local TriangleLimit=if Limits then math.min(Limits.Triangles,Batch.MaxTriangles) else Batch.MaxTriangles
 local VertexLimit=if Limits then math.min(Limits.Vertices,Batch.MaxVertices) else Batch.MaxVertices
 assert(TriangleLimit>=1 and VertexLimit>=3,"Invalid batch geometry limits")
 local Output,Current={},nil
 for _,Item in Items do
  local Vertices,Triangles=#Item.Geometry.Positions,#Item.Geometry.Triangles
  assert(Vertices<=VertexLimit and Triangles<=TriangleLimit,"Crown exceeds batch geometry limit")
  if not Current or Current.VertexCount+Vertices>VertexLimit or Current.TriangleCount+Triangles>TriangleLimit
   or Current.Material~=Item.Material or Current.MaterialVariant~=Item.MaterialVariant
   or Current.CastShadow~=Item.CastShadow or Current.Reflectance~=Item.Reflectance then
   Current={Items={},VertexCount=0,TriangleCount=0,Material=Item.Material,MaterialVariant=Item.MaterialVariant,CastShadow=Item.CastShadow,Reflectance=Item.Reflectance,
    Min=Vector3.new(math.huge,math.huge,math.huge),Max=Vector3.new(-math.huge,-math.huge,-math.huge)}
   table.insert(Output,Current)
  end
  table.insert(Current.Items,Item);Current.VertexCount+=Vertices;Current.TriangleCount+=Triangles
  for Index,P in Item.Geometry.Positions do
   local World=Item.Frame:PointToWorldSpace(P*Item.Scale)
   Current.Min=Vector3.new(math.min(Current.Min.X,World.X),math.min(Current.Min.Y,World.Y),math.min(Current.Min.Z,World.Z))
   Current.Max=Vector3.new(math.max(Current.Max.X,World.X),math.max(Current.Max.Y,World.Y),math.max(Current.Max.Z,World.Z))
   if Index%128==0 then Checkpoint() end
  end
  Checkpoint()
 end
 for _,Part in Output do Part.Center=(Part.Min+Part.Max)*0.5 end
 return Output
end
-- Diagnostic prefixes always come from the same frozen dense batch.
-- Zero means the full geometry-limited batch, not a production tree quota.
function Batch.Probe(Dense,Limit,Checkpoint)
 local Items={}
 local Count=if not Limit or Limit==0 then #Dense.Items else math.min(Limit,#Dense.Items)
 for Index=1,Count do table.insert(Items,Dense.Items[Index]) end
 -- Provisional ceilings below the last visually clean prefix. Preserve all
 -- selected crowns; split the full snapshot rather than truncating density.
 return Batch.Pack(Items,Checkpoint,{Triangles=Batch.ProbeMaxTriangles,Vertices=Batch.ProbeMaxVertices})
end
return table.freeze(Batch)
