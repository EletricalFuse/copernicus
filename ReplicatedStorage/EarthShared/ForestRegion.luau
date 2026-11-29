--!strict
local Region = {Version = 2}
local Layer, Tiles
local Surfaces={"Grass","Rock","Snow","Water","Sand"}
local SurfaceIds={Grass=1,Rock=2,Snow=3,Water=4,Sand=5}

function Region.Preload()
 if Layer then return end
 Layer=require(script.Parent.ForestRegionData)
 Tiles={}
 for _,Tile in Layer.Tiles do
  local Rows={}
  for _,Line in Tile.Rows do Rows[Line[1]]=Line end
  Tiles[Tile.Name]={Data=Tile,Rows=Rows}
 end
end

function Region.Data()
 Region.Preload();return Layer
end

function Region.Matches(Settings)
 Region.Preload()
 return Settings.FoliageForestRegion==true and Settings.Latitude==Layer.Latitude
  and Settings.Longitude==Layer.Longitude and Settings.TerrainSeed==Layer.Seed
  and Settings.ChunkSizeMeters==1920 and Settings.AppearanceMode=="Dual"
end

function Region.Tile(Name)
 Region.Preload();return Tiles[Name]
end

function Region.Mask(X,Z)
 Region.Preload()
 local Name="Tile_"..math.floor(X/1920).."_"..math.floor(Z/1920)
 local Tile=Tiles[Name]
 if not Tile then return 0 end
 local Row=math.floor((Z-Tile.Data.MinZ)/8)
 local Column=math.floor((X-Tile.Data.MinX)/8)
 local Line=Tile.Rows[Row]
 if Line then for Index=2,#Line,3 do
  if Column>=Line[Index] and Column<=Line[Index+1] then return Line[Index+2] end
 end end
 return 0
end

function Region.BuildTerrain(Mesh,Settings,Biome,Checkpoint)
 if not Region.Matches(Settings) then return nil end
 local Mask=Region.Tile("Tile_"..Mesh.Tile.Column.."_"..Mesh.Tile.Row)
 if not Mask then return nil end
 local Margin=(Settings.FoliageFootprintStuds or 8)/Settings.StudsPerMeter
 local function TouchesForest(Source,Face)
  local MinX,MinZ,MaxX,MaxZ=math.huge,math.huge,-math.huge,-math.huge
  for Corner=1,3 do
   local P=Source.Positions[Source.Indices[(Face-1)*3+Corner]]
   MinX,MinZ=math.min(MinX,P.X),math.min(MinZ,P.Z)
   MaxX,MaxZ=math.max(MaxX,P.X),math.max(MaxZ,P.Z)
  end
  local First,Last=math.max(0,math.floor((MinX-Margin)/8)),math.min(239,math.floor((MaxX+Margin)/8))
  for Row=math.max(0,math.floor((MinZ-Margin)/8)),math.min(239,math.floor((MaxZ+Margin)/8)) do
   local Line=Mask.Rows[Row]
   if Line then for I=2,#Line,3 do if Last>=Line[I] and First<=Line[I+1] then return true end end end
  end
  return false
 end
 local Terrain={Version=Region.Version,RegionId=Layer.Id,MinX=Mesh.Tile.MinX,MinZ=Mesh.Tile.MinZ,Size=Mesh.Tile.Size,
  Species=Biome.Tree,MaxTreeElevation=Biome.MaxTreeElevation,Vertices={},Faces={}}
 local Coordinates={}
 local function Add(Source,Streams)
  local VertexIds={}
  for Face=1,Source.SurfaceTriangleCount do
   if Face%128==0 then Checkpoint() end
   if not TouchesForest(Source,Face) then continue end
   local T={}
   for Corner=1,3 do
    local SourceId=Source.Indices[(Face-1)*3+Corner]
    local Id=VertexIds[SourceId]
    if not Id then
     local P=Source.Positions[SourceId]
     local X,Z=P.X+Mesh.Tile.MinX,P.Z+Mesh.Tile.MinZ
     local Ys=Coordinates[X] or {};Coordinates[X]=Ys
     local Zs=Ys[P.Y] or {};Ys[P.Y]=Zs
     Id=Zs[Z]
     if not Id then
      Id=#Terrain.Vertices+1;Zs[Z]=Id
      table.insert(Terrain.Vertices,{X,P.Y,Z})
     end
     VertexIds[SourceId]=Id
    end
    T[Corner]=Id
   end
   T[4]=if Streams or Source.FaceSurfaces[Face]=="Water" then 1 else 0
   T[5]=if Streams then 80 else (Source.FaceLandCover[Face] or 0)
   T[6]=if Streams then SurfaceIds.Water else assert(SurfaceIds[Source.FaceSurfaces[Face]],"Unknown forest terrain surface")
   T[7]=if Streams then -1 else (if Source.FaceRgb then Source.FaceRgb[Face] else -1)
   table.insert(Terrain.Faces,T)
  end
 end
 Add(Mesh,false)
 if Mesh.StreamMesh then Add(Mesh.StreamMesh,true) end
 return Terrain
end

-- Local index over the final terrain/water faces, shared by generated trees.
function Region.IndexTerrain(Terrain,Checkpoint)
 if not Terrain.Triangles then
  Terrain.Triangles={}
  for Index,Face in Terrain.Faces do
   local T={}
   for Corner=1,3 do
    local P=Terrain.Vertices[Face[Corner]]
    table.insert(T,P[1]);table.insert(T,P[2]);table.insert(T,P[3])
   end
   T[10],T[11],T[12],T[13]=Face[4],Face[5],Surfaces[Face[6]],Face[7]
   table.insert(Terrain.Triangles,T)
   if Index%128==0 then Checkpoint() end
  end
  Terrain.Vertices=nil;Terrain.Faces=nil
 end
 local Buckets={}
 for Index,T in Terrain.Triangles do
  for Row=math.floor(math.min(T[3],T[6],T[9])/120),math.floor(math.max(T[3],T[6],T[9])/120) do
   for Column=math.floor(math.min(T[1],T[4],T[7])/120),math.floor(math.max(T[1],T[4],T[7])/120) do
    local Key=Column..":"..Row
    Buckets[Key]=Buckets[Key] or {};table.insert(Buckets[Key],T)
   end
  end
  if Index%128==0 then Checkpoint() end
 end
 Terrain.Buckets=Buckets
end

function Region.GroundAt(Terrain,X,Z,Radius)
 local Result,Seen={},{}
 for Row=math.floor((Z-Radius)/120),math.floor((Z+Radius)/120) do
  for Column=math.floor((X-Radius)/120),math.floor((X+Radius)/120) do
   for _,T in Terrain.Buckets[Column..":"..Row] or {} do
    if not Seen[T] then Seen[T]=true;table.insert(Result,T) end
   end
  end
 end
 return Result
end

function Region.Generate(Tile,Terrain,Settings,Density,Placement,Grounding,Checkpoint)
 local Result={}
 for _,Line in Tile.Data.Rows do
  local Row=Terrain.MinZ/8+Line[1]
  for Index=2,#Line,3 do
   for LocalColumn=Line[Index],Line[Index+1] do
    local Column=Terrain.MinX/8+LocalColumn
    local Tier=if Column%4==0 and Row%2==0 then 1 elseif Column%2==0 and Row%2==0 then 2
     elseif (Column+Row)%2==0 then 4 else 8
    if Tier>Density then continue end
    local X=(Column+0.4+0.2*Placement.Random(Column,Row,Layer.Seed,31))*8
    local Z=(Row+0.4+0.2*Placement.Random(Column,Row,Layer.Seed,32))*8
    local Faces=Terrain.Buckets[math.floor(X/120)..":"..math.floor(Z/120)] or {}
    local Y,Water=Grounding.Height(Faces,X,Z)
    if Y~=nil and not Water and Y<=Terrain.MaxTreeElevation then
     for _,T in Faces do
      -- Match the supporting face, retaining first-face tie behavior.
      local FaceY,FaceWater=Grounding.Height({T},X,Z)
      if FaceY==nil then continue end
      local NX=(T[5]-T[2])*(T[9]-T[3])-(T[6]-T[3])*(T[8]-T[2])
      local NY=(T[6]-T[3])*(T[7]-T[1])-(T[4]-T[1])*(T[9]-T[3])
      local NZ=(T[4]-T[1])*(T[8]-T[2])-(T[5]-T[2])*(T[7]-T[1])
      local Slope=math.sqrt(NX*NX+NZ*NZ)*Settings.ElevationExaggeration/math.max(math.abs(NY),0.00001)
      if not FaceWater and (T[11]==10 or T[11]==30) and T[12]=="Grass" and Slope<=0.65 then
       table.insert(Result,{Terrain.Species,X,Y,Z,0,1,T[12],T[13],Tier,
        "forest-region:"..Layer.Id..":"..Column..":"..Row,if Line[Index+2]==3 then 9 else 0})
      end
      break
     end
    end
    Checkpoint()
   end
  end
  Checkpoint()
 end
 return Result
end

return Region
