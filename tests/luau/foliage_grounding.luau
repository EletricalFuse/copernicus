local fs,luau = require("@lune/fs"),require("@lune/luau")
local G = luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliageGrounding.luau"))()
local P = luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliagePlacement.luau"))()
local B = luau.load(fs.readFile("ReplicatedStorage/EarthShared/BiomeRules.luau"))()
local Candidate={"Pine",0,0,0,3.5,0.4}
local Bounds={MinX=-1,MaxX=1,MinY=0,MinZ=-1,MaxZ=1}
local Settings={StudsPerMeter=0.2,ElevationExaggeration=2,WorldOffsetY=50,ElevationOriginMeters=0,FootprintStuds=8}
local T={{-100,-20,-100,100,20,-100,100,20,100,0},{-100,-20,-100,100,20,100,-100,-20,100,0}}
assert(math.abs(G.Seat(Candidate,T,Bounds,Settings)-(50-0.4-0.05))<1e-6)
local Flat={{-10,0,-10,10,0,-10,10,0,10,0},{-10,0,-10,10,0,10,-10,0,10,0}}
local One={StudsPerMeter=1,ElevationExaggeration=1,WorldOffsetY=0,ElevationOriginMeters=0,FootprintStuds=8}
assert(G.Seat(Candidate,Flat,Bounds,One)==-0.05)
local Pit={}
local Corners={{-1,0,-1},{1,0,-1},{1,0,1},{-1,0,1}}
for Index,A in Corners do local C=Corners[Index%4+1]; table.insert(Pit,{A[1],A[2],A[3],C[1],C[2],C[3],-0.2,-2,-0.3,0}) end
assert(math.abs(G.Seat(Candidate,Pit,Bounds,One)+2.05)<1e-6,"Interior vertex minimum must not float between samples")
table.insert(Flat,{0.05,0,0.05,0.1,0,0.05,0.05,0,0.1,1})
assert(G.Seat(Candidate,Flat,Bounds,One)==nil,"Lake footprint crossing must be rejected even between samples")
assert(G.Seat(Candidate,{},Bounds,One)==nil)
assert(G.Seat(Candidate,T,{MinX=-9,MaxX=9,MinY=0,MinZ=-1,MaxZ=1},One)==nil)
local Mesh={Tile={MinX=0,MinZ=0,Size=240},Positions={{X=0,Y=1000,Z=0},{X=240,Y=1024,Z=0},{X=240,Y=1024,Z=240},{X=0,Y=1000,Z=240}},Indices={1,2,3,1,3,4},SurfaceTriangleCount=2,FaceLandCover={10,10},FaceSurfaces={"Grass","Grass"}}
local Options={TerrainSeed=17,ElevationExaggeration=1,StudsPerMeter=0.2,FoliageFootprintStuds=8}
local Candidates,Ground=P.Plan(Mesh,Options,B.Resolve(46.498,7.727),function() end)
assert(#Candidates>0 and #Ground==#Candidates)
for Index,Item in Candidates do assert(G.Height(Ground[Index],Item[2],Item[4])~=nil) end
print("PASS trunk seating: pivot offsets, scaling/exaggeration, slopes, interior minima, water crossings, missing terrain and replicated footprint geometry")
