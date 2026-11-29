--!strict
local Forest = {SpacingMeters = 8, EdgeBandMeters = 8, MaxPerTile = 20000}

local function Ring(Ring, X, Z)
 local Inside, Distance = false, math.huge
 local A = Ring[#Ring]
 for _, B in Ring do
  if (A[2]>Z)~=(B[2]>Z) and X<(B[1]-A[1])*(Z-A[2])/(B[2]-A[2])+A[1] then Inside=not Inside end
  local DX,DZ=B[1]-A[1],B[2]-A[2]
  local Length=DX*DX+DZ*DZ
  local T=if Length>0 then math.clamp(((X-A[1])*DX+(Z-A[2])*DZ)/Length,0,1) else 0
  Distance=math.min(Distance,(X-A[1]-T*DX)^2+(Z-A[2]-T*DZ)^2)
  A=B
 end
 return Inside,Distance
end

function Forest.Bounds(Layer)
 local MinX,MinZ,MaxX,MaxZ=math.huge,math.huge,-math.huge,-math.huge
 for _,P in Layer.Outer do MinX=math.min(MinX,P[1]);MinZ=math.min(MinZ,P[2]);MaxX=math.max(MaxX,P[1]);MaxZ=math.max(MaxZ,P[2]) end
 return MinX,MinZ,MaxX,MaxZ
end

-- Distance to the actual woodland edge, including clearing boundaries.
function Forest.Distance(Layer,X,Z)
 if Layer.Bounds and (X<Layer.Bounds[1] or Z<Layer.Bounds[2] or X>Layer.Bounds[3] or Z>Layer.Bounds[4]) then return nil end
 local Inside,Distance=Ring(Layer.Outer,X,Z)
 if not Inside then return nil end
 for _,Hole in Layer.Holes do
  local InHole,HoleDistance=Ring(Hole,X,Z)
  if InHole then return nil end
  Distance=math.min(Distance,HoleDistance)
 end
 return math.sqrt(Distance)
end

function Forest.Points(Layer,Tile,Seed,Random,Checkpoint)
 local Result,Cell={},Forest.SpacingMeters
 local MinX,MinZ,MaxX,MaxZ=Forest.Bounds(Layer)
 if MaxX<Tile.MinX or MaxZ<Tile.MinZ or MinX>Tile.MinX+Tile.Size or MinZ>Tile.MinZ+Tile.Size then return Result end
 for Row=math.floor(math.max(MinZ,Tile.MinZ)/Cell),math.ceil(math.min(MaxZ,Tile.MinZ+Tile.Size)/Cell)-1 do
  for Column=math.floor(math.max(MinX,Tile.MinX)/Cell),math.ceil(math.min(MaxX,Tile.MinX+Tile.Size)/Cell)-1 do
   -- Bounded +/-10% jitter guarantees at least 0.8*Cell separation across
   -- adjacent cells, without relying on neighboring tiles being loaded.
   local X=(Column+0.4+0.2*Random(Column,Row,Seed,31))*Cell
   local Z=(Row+0.4+0.2*Random(Column,Row,Seed,32))*Cell
   if X<Tile.MinX or X>=Tile.MinX+Tile.Size or Z<Tile.MinZ or Z>=Tile.MinZ+Tile.Size then continue end
   local Distance=Forest.Distance(Layer,X,Z)
   if Distance==nil then continue end
   local Tier=if Column%4==0 and Row%2==0 then 1 elseif Column%2==0 and Row%2==0 then 2
    elseif (Column+Row)%2==0 then 4 else 8
   table.insert(Result,{X=X,Z=Z,Column=Column,Row=Row,Slot=Tier,Tier=Tier,EdgeDistance=Distance,
    Key="forest:"..Layer.Id..":"..Column..":"..Row})
  end
  Checkpoint()
 end
 table.sort(Result,function(A,B) return if A.Tier~=B.Tier then A.Tier<B.Tier else A.Key<B.Key end)
 return Result
end

return table.freeze(Forest)
