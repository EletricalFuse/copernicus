local fs,luau,serde=require("@lune/fs"),require("@lune/luau"),require("@lune/serde")
local function Load(Name) return luau.load(fs.readFile("ReplicatedStorage/EarthShared/"..Name..".luau"))() end
local P,T,G,B=Load("FoliagePlacement"),Load("FoliageTransport"),Load("FoliageGrounding"),Load("BiomeRules")
local Previous=luau.load(fs.readFile("tests/luau/fixtures/FoliagePlacementDensity4x.luau"))()
local Settings={TerrainSeed=1,ElevationExaggeration=1,StudsPerMeter=0.2,FoliageFootprintStuds=8}
local Biome=B.Resolve(46.498,7.727)
local function Mesh(X,Z,Size,Spacing)
 local M={Tile={MinX=X,MinZ=Z,Size=Size},Positions={},Indices={},FaceLandCover={},FaceSurfaces={},FaceRgb={},SurfaceTriangleCount=0}
 local N=Size/Spacing
 for Row=0,N do for Column=0,N do table.insert(M.Positions,{X=Column*Spacing,Y=1500+(X+Column*Spacing)*0.01,Z=Row*Spacing}) end end
 for Row=0,N-1 do for Column=0,N-1 do
  local A=Row*(N+1)+Column+1
  for _,Triple in {{A,A+1,A+N+2},{A,A+N+2,A+N+1}} do
   for _,I in Triple do table.insert(M.Indices,I) end
   M.SurfaceTriangleCount+=1
   table.insert(M.FaceLandCover,10); table.insert(M.FaceSurfaces,"Grass"); table.insert(M.FaceRgb,0x328746)
  end
 end end
 return M
end
local function Equal(A,B)
 assert(#A==#B)
 for Index,Item in A do for Field,Value in Item do
  assert(if type(Value)=="number" then math.abs(Value-B[Index][Field])<1e-8 else Value==B[Index][Field])
 end end
end
local All,Ids,Counts,Bins={}, {},{[1]=0,[2]=0,[4]=0,[8]=0},{}
local NoWait=function() end
local Clear=0
for Z=-3840,3840,120 do for X=-3840,3840,120 do if P.ForestWeight(X,Z,1)==0 then Clear+=1 end end end
assert(Clear>50,"Forest noise needs persistent open areas")
local PayloadBytes,RawBytes,TotalMs=0,0,0
for _,Origin in {{-1920,-1920},{0,-1920},{-1920,0},{0,0}} do
 local M=Mesh(Origin[1],Origin[2],1920,60)
 local Start=os.clock()
 local Candidates,Ground=P.Plan(M,Settings,Biome,NoWait)
 TotalMs+=(os.clock()-Start)*1000
 assert(#Candidates<=P.MaxPerTile and #Ground==#Candidates)
 Equal(Candidates,P.Plan(M,Settings,Biome,NoWait))
 local Lower={}
 for _,Item in Candidates do if P.Tier(Item)<=4 then table.insert(Lower,Item) end end
 Equal(Lower,Previous.Plan(M,Settings,Biome,NoWait))
 local Packed=T.PackGround(Ground)
 PayloadBytes+=#serde.encode("json",Candidates)+#serde.encode("json",Packed)
 RawBytes+=#serde.encode("json",Ground)
 for Index,Item in Candidates do
  assert(not Ids[Item[10]]); Ids[Item[10]]=Item
  assert(P.ForestWeight(Item[2],Item[4],1)>0)
  assert(math.abs(G.Height(T.GroundFor(Packed,Index),Item[2],Item[4])-Item[3])<1e-8)
  for _,Density in {1,2,4,8} do if P.Tier(Item)<=Density then Counts[Density]+=1 end end
  local C,R=math.floor(Item[2]/25),math.floor(Item[4]/25)
  for Row=R-1,R+1 do for Column=C-1,C+1 do for _,Other in Bins[Column..":"..Row] or {} do
   local Spacing=if P.Tier(Item)==8 or P.Tier(Other)==8 then P.DenseSpacingMeters else P.MinSpacingMeters
   assert((Item[2]-Other[2])^2+(Item[4]-Other[4])^2>=Spacing^2-1e-8,"Spacing failed, including tile seam")
  end end end
  local Key=C..":"..R; Bins[Key]=Bins[Key] or {}; table.insert(Bins[Key],Item)
 end
 -- Splitting the same world area into smaller tiles cannot reshuffle positions.
 local Split={}
 for Row=0,1 do for Column=0,1 do
  for _,Item in P.Plan(Mesh(Origin[1]+Column*960,Origin[2]+Row*960,960,60),Settings,Biome,NoWait) do Split[Item[10]]=Item end
 end end
 local SplitCount=0
 for Id,Item in Split do SplitCount+=1; assert(Ids[Id]); Equal({Item},{Ids[Id]}) end
 assert(SplitCount==#Candidates)
end
assert(Counts[1]==426 and Counts[2]==725 and Counts[4]==1124,"Existing lower tiers changed")
assert(Counts[8]>Counts[4]*1.5,"8x should meaningfully increase the available population")
assert(PayloadBytes<RawBytes,"Sharing grounding triangles must outweigh extra metadata")
assert(P.Density(nil)==1 and P.Density(99)==1 and P.Tier({"Pine",0,0,0})==1)
assert(P.Density(8)==8 and P.Tier({"Pine",0,0,0,0,1,"Grass",0,8})==8)
local Changed=0
for Z=-1920,1920,240 do for X=-1920,1920,240 do
 if P.ForestWeight(X,Z,1)~=P.ForestWeight(X,Z,2) then Changed+=1 end
end end
assert(Changed>50,"Forest patches must depend on the terrain seed")
assert(not pcall(P.Plan,Mesh(0,0,1920,60),Settings,Biome,function() error("cancelled") end))
print(string.format("PASS density: 1x/2x/4x/8x %d/%d/%d/%d over four forest tiles; %d clearing samples; lower tiers preserved, seams, stable IDs, tile subdivision, grounding, cancellation",Counts[1],Counts[2],Counts[4],Counts[8],Clear))
print(string.format("Plan %.2fms/tile; candidates + compact ground %.1fKiB/tile versus repeated ground %.1fKiB/tile (local synthetic, no budget waits)",TotalMs/4,PayloadBytes/4/1024,RawBytes/4/1024))
