local fs = require("@lune/fs")
local luau = require("@lune/luau")
local function Load(Name)
	return luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"))()
end
local P, B = Load("FoliagePlacement"), Load("BiomeRules")
local Alps = B.Resolve(46.498, 7.727)
assert(Alps.Tree == "Pine" and B.Resolve(33, -112).Cactus)
assert(not B.Resolve(25, 15).Cactus)
assert(P.Species(10, "Grass", 1500, 0.1, Alps, 0.1) == "Pine")
assert(P.Species(10, "Grass", 2200, 0.1, Alps, 0.1) == nil)
assert(P.Species(70, "Snow", 2100, 0.1, Alps, 0.1) == "Pine")
assert(P.Species(70, "Snow", 2100.01, 0.1, Alps, 0.1) == nil)
assert(P.Species(70, "Snow", 1500, 0.1, Alps, 0.15) == nil)
assert(P.Species(10, "Snow", 1500, 0.1, Alps, 0.5) == "Pine")
assert(P.Species(70, "Snow", 1500, 1, Alps, 0) == nil)
assert(P.Species(70, "Snow", 1500, 0.1, B.Resolve(25, 15), 0) == nil)
assert(P.Species(60, "Snow", 1500, 0.1, Alps, 0) == nil)
assert(P.Species(10, "Water", 1500, 0.1, Alps, 0.1) == nil)
assert(P.Species(10, "Grass", 1500, 1, Alps, 0.1) == nil)
assert(P.Species(60, "Sand", 500, 0, B.Resolve(33, -112), 0) == nil)
assert(P.Species(20, "Grass", 500, 0, B.Resolve(33, -112), 0) == "Cactus")
local Settings = {TerrainSeed = 17, ElevationExaggeration = 1}
local function Mesh(X, Z)
	return {Tile = {MinX = X, MinZ = Z, Size = 160}, SurfaceTriangleCount = 2,
		Positions = {{X=0,Y=1000,Z=0},{X=160,Y=1016,Z=0},{X=160,Y=1016,Z=160},{X=0,Y=1000,Z=160}},
		Indices = {1,2,3,1,3,4}, FaceLandCover = {10,10}, FaceSurfaces = {"Grass","Grass"}}
end
local First = P.Plan(Mesh(-160, 160), Settings, Alps, function() end)
local Second = P.Plan(Mesh(-160, 160), Settings, Alps, function() end)
assert(#First > 0 and #First == #Second)
for Index, Item in First do
	assert(Item[2] >= -160 and Item[2] < 0 and Item[4] >= 160 and Item[4] < 320)
	assert(math.abs(Item[3] - (1000 + (Item[2] + 160) * 0.1)) < 0.00001)
	for Field, Value in Item do assert(Value == Second[Index][Field]) end
end
local Adjacent = P.Plan(Mesh(0, 160), Settings, Alps, function() end)
for _, Item in Adjacent do assert(Item[2] >= 0 and Item[2] < 160) end
local Colored = Mesh(-160, 160)
Colored.FaceRgb = {0x328746, 0x328746}
local Candidates = P.Plan(Colored, Settings, Alps, function() end)
for Index, Item in Candidates do
	for Field = 1, 6 do assert(Item[Field] == First[Index][Field]) end
	assert(Item[7] == "Grass" and Item[8] == 0x328746)
end
local Catalog = luau.load(fs.readFile("ReplicatedStorage/Foliage/Catalog.luau"))()
assert(Catalog.Species.GenericTree == Catalog.Species.Temperate and #Catalog.Species.Temperate.Variants == 5)
assert(not Catalog.Species.Pine.InheritGroundColor and not Catalog.Species.Temperate.InheritGroundColor)
assert(#Catalog.Species.Pine.Variants==5 and #Catalog.Species.Pine.InnerVariants==5 and Catalog.Species.Pine.GroundAtPivot)
print("PASS foliage: deterministic cells, final-face heights, biome and water/slope exclusions")
