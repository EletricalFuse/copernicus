local fs, luau, serde, process = require("@lune/fs"), require("@lune/luau"), require("@lune/serde"), require("@lune/process")
local Parallel, Modules, Load = false, {}, nil
local Parent = setmetatable({}, {__index=function(_, Name) return Name end})
Load = function(Name)
 assert(not Parallel, "require attempted during parallel execution")
 if not Modules[Name] then Modules[Name] = luau.load(fs.readFile("ReplicatedStorage/EarthShared/"..Name..".luau"),
  {environment={script={Parent=Parent},require=Load}})() end
 return Modules[Name]
end
local Placement, Streams, Transport = Load("FoliagePlacement"), Load("StreamData"), Load("FoliageTransport")
local OldSource = fs.readFile("ReplicatedStorage/EarthShared/FoliagePlacement.luau")
OldSource = string.gsub(OldSource, "local NearStream = if Streams then Streams.NearIndex%(Mesh.Streams, 2, Checkpoint%) else nil",
 "local NearStream = if Streams then function(X,Z) return Streams.Near(Mesh.Streams,X,Z,2) end else nil")
local Old = luau.load(OldSource, {environment={script={Parent=Parent},require=Load}})()
local FoliageTask = luau.load(fs.readFile("ServerScriptService/EarthServer/FoliageTask.luau"), {environment={
 script={Parent=Parent}, require=function(Value) return Value end,
 game={GetService=function(_, Name) if Name == "HttpService" then return {JSONEncode=function(_, Value) return serde.encode("json",Value) end} end; return {WaitForChild=function() return {FoliagePlacement=Placement,FoliageTransport=Transport,ForestRegion=Load("ForestRegion")} end} end},
}})()
FoliageTask.Preload()
local Segments = {{-120,-120,120,120,12,0,0,2,12}, {0,-300,0,300,8,0,0,8,8}, {-400,120,400,120,2,0,0,2,2}}
local Indexed = Streams.NearIndex(Segments, 2, function() end)
for X=-420,420,3 do for Z=-330,330,3 do assert(Indexed(X,Z)==Streams.Near(Segments,X,Z,2)) end end
for _, S in Segments do for _, X in {S[1],S[3],0,120,-120} do for _, Z in {S[2],S[4],120,-120} do
 assert(Indexed(X,Z)==Streams.Near(Segments,X,Z,2))
end end end
print("PASS indexed exclusion matches brute force on tapered widths, negative coordinates and bucket boundaries")
local Root = process.args[1]
if not Root then return end
local Manifest = serde.decode("json",fs.readFile(Root.."/manifest.json"))
local Settings = Load("TestPresets").GetStartup()
Settings=table.clone(Settings);Settings.FoliageForestRegion=false;Settings.FoliageForestPatch=true
local Tiles, Water, Mesher, Biome = Load("TileMath").Plan(Settings), Load("WaterData"), Load("TerrainMesher"), Load("BiomeRules").Resolve(46.498,7.727)
local function Layer(Name)
 return luau.load(fs.readFile("ServerStorage/EarthData/"..Name..".luau"), {environment={script={Parent=Parent},
 require=function(Chunk) return luau.load(fs.readFile("ServerStorage/EarthData/"..Chunk..".luau"))() end}})()
end
local Source = Layer("AlpsStreams20km")
local Before, After, Total = 0,0,0
for _, Pair in {{0,0},{-1,0},{1,1},{-4,-7},{4,-7},{-7,-4}} do
 local Tile
 for _, T in Tiles do if T.Column==Pair[1] and T.Row==Pair[2] then Tile=T end end
 assert(Tile)
 local Pack = serde.decode("json",fs.readFile(Root..string.format("/pack-%d-%d.json",math.floor(Pair[1]/2),math.floor(Pair[2]/2))))
 local Grid
 for _, Entry in Pack.Tiles do if Entry.Column==Pair[1] and Entry.Row==Pair[2] then Grid=Entry.Grid end end
 local Mesh = Mesher.Build({Tile=Tile,Grid=Grid,Water=Water.ForTile(Manifest.Water,Tile,Settings.ShorelineBlendMeters),
  Streams=Streams.ForTile(Source,Tile)},Settings,function() end)
 local Started=os.clock()
 local Candidates, Ground = Old.Plan(Mesh,Settings,Biome,function() end)
 local Expected={Candidates=Candidates,Ground=Transport.PackGround(Ground,function() end)}
 local ExpectedCandidates=serde.encode("json",Expected.Candidates)
 local ExpectedGround=serde.encode("json",Expected.Ground)
 Before+=(os.clock()-Started)*1000
 Parallel=true
 Started=os.clock()
 local Result=FoliageTask.Build(Mesh,Settings,Biome,function() end)
 After+=(os.clock()-Started)*1000
 Parallel=false
 assert(ExpectedCandidates==Result.CandidatePayload)
 assert(ExpectedGround==Result.GroundPayload)
 assert(Result.Count == #Candidates)
 local Counts = {["1"]=0,["2"]=0,["4"]=0,["8"]=0}
 for _, Candidate in Candidates do for Density in Counts do if Placement.Tier(Candidate)<=tonumber(Density) then Counts[Density]+=1 end end end
 for Density, Count in Counts do assert(Result.DensityCounts[Density]==Count) end
 Total+=#Candidates
end
assert(not pcall(FoliageTask.Build,{Streams=Segments},Settings,Biome,function() error("cancelled") end))
assert(FoliageTask.Build({}, {FoliageEnabled=false},Biome,function() error("disabled") end)==nil)
print(string.format("PASS six real 20km tiles: %d candidates and exact packed grounding; no require in worker; plan/pack/encode %.1f -> %.1fms (%.2fx), excluding waits",Total,Before,After,Before/After))
