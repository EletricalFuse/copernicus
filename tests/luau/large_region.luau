local fs,luau=require("@lune/fs"),require("@lune/luau")
local Modules={}
local Parent=setmetatable({},{__index=function(_,Name) return Name end})
local Load
Load=function(Name)
	if not Modules[Name] then Modules[Name]=luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"),{environment={script={Parent=Parent},require=Load}})() end
	return Modules[Name]
end
local Config,Presets,TileMath=Load("Config"),Load("TestPresets"),Load("TileMath")
local Startup=Presets.GetStartup()
assert(Startup.RegionRadiusMeters==20000 and Startup.StreamMode=="Prototype")
assert(#TileMath.Plan(Startup)==384 and Startup.MaxTriangles==3000000)
assert(Startup.SourceRegionRadiusMeters==20000 and #Startup.WorldRevisionId==64)
local InvalidSource=table.clone(Startup); InvalidSource.SourceRegionRadiusMeters=5000
assert(not pcall(Config.Resolve,InvalidSource))
InvalidSource=table.clone(Startup); InvalidSource.WorldRevisionId=""
assert(not pcall(Config.Resolve,InvalidSource))
local Settings=Presets.GetMaterials("Grouped",60,"Dual",20000)
assert(Settings.RegionRadiusMeters==20000 and Settings.Latitude==46.498 and Settings.Longitude==7.727)
assert(Settings.FoliageEnabled and Settings.VersionedWorlds and Settings.AppearanceMode=="Dual" and Settings.WaterMode=="Lakes")
assert(Settings.SampleSpacingMeters==60 and Settings.RenderMode=="Grouped" and Settings.MaxTriangles==2000000)
local Tiles=TileMath.Plan(Settings)
assert(#Tiles==384)
local Packs={}
for _,Tile in Tiles do Packs[math.floor(Tile.Column/2) .. ":" .. math.floor(Tile.Row/2)]=true end
local Count=0; for _ in Packs do Count+=1 end
local Small=Presets.GetMaterials("Grouped",60,"Dual",2000)
assert(#TileMath.Plan(Small)==12 and Small.MaxTriangles==300000)
local Restricted=table.clone(Settings); Restricted.MaxTriangles=300000
assert(not pcall(TileMath.Plan,Config.Resolve(Restricted)))
assert(Config.Defaults.MaxTriangles==300000 and Config.Defaults.MaxResponseBytes==1048576)
assert(not pcall(Config.Resolve,{MaxTriangles=2000001}))
local WaterData=Load("WaterData")
local Body={Id="way/1",Height=1000,SampleCount=20000,HeightSpreadMeters=0,Triangles={{0,0,10,0,0,10}}}
local Manifest={RadiusMeters=20000,Spacing=60,MinX=-21120,MaxX=21120,MinZ=-21120,MaxZ=21120,MinElevation=900,MaxElevation=1100,VerticalDatum="Test",
 Water={Version=1,Mode="Lakes",Provider="OpenStreetMap",VerticalDatum="Test",Source="Test",RetrievedUtc="Test",Attribution="Test",HeightMethod="Test",SourceSha256=string.rep("a",64),GeometrySha256=string.rep("b",64),Bodies={Body},Skipped={}}}
WaterData.Validate(Manifest,"Lakes")
Body.SampleCount=500000
assert(not pcall(WaterData.Validate,Manifest,"Lakes"))
Body.SampleCount=20000
Manifest.RadiusMeters,Manifest.MinX,Manifest.MaxX,Manifest.MinZ,Manifest.MaxZ=2000,-3840,3840,-3840,3840
assert(not pcall(WaterData.Validate,Manifest,"Lakes"))
print(string.format("PASS full Alps 20 km preset: 384 chunks, %d packs, Dual/lakes/foliage/versioning retained at 60 m, explicit larger mesh budget, 2 km budget preserved",Count))
