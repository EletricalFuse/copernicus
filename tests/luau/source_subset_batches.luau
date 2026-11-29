local fs, luau, serde, process = require("@lune/fs"), require("@lune/luau"), require("@lune/serde"), require("@lune/process")
local Modules, Load = {}, nil
Load = function(Name)
	if not Modules[Name] then Modules[Name] = luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {
		environment = {script = {Parent = setmetatable({}, {__index = function(_, Key) return Key end})}, require = Load},
	})() end
	return Modules[Name]
end
local Batch = luau.load(fs.readFile("ServerScriptService/EarthServer/HttpTileBatch.luau"))()
local Root = assert(process.args[1], "Pass the real cached-source pack directory")
local Manifest = serde.decode("json", fs.readFile(Root .. "/manifest.json"))
local Packs = {}
for _, File in fs.readDir(Root) do
	if string.match(File, "^pack.*%.json$") then
		local Document = serde.decode("json", fs.readFile(Root .. "/" .. File))
		Packs[string.format("/packs/2/%d/%d.json", Document.Column, Document.Row)] = Document
	end
end
local Settings, TileMath = Load("TestPresets").GetStartup(), Load("TileMath")
local Full = process.args[2] == "--full"
Settings = table.clone(Settings); Settings.RegionRadiusMeters = if Full then 20000 else 10000
local Tiles = TileMath.Plan(Settings)
local SourceSettings = table.clone(Settings); SourceSettings.RegionRadiusMeters = Settings.SourceRegionRadiusMeters
local SourceTiles = TileMath.Plan(SourceSettings)
local Source = Batch.New(Tiles, Settings.MaxChunks, SourceTiles)
local Fetches, Validated = {}, 0
local function Fetch(Path) Fetches[Path] = (Fetches[Path] or 0) + 1; return assert(Packs[Path]) end
local function Validate(Tile, Grid)
	assert(Grid.Id == Manifest.Id and Grid.Spacing == Manifest.Spacing)
	assert(Grid.MinX == Tile.MinX - Grid.Spacing and Grid.MinZ == Tile.MinZ - Grid.Spacing)
	assert(#Grid.Heights == Grid.Width * Grid.Height)
	Validated += 1
end
for _, Tile in Tiles do assert(Source:Get(Tile, Manifest.Id, Fetch, Validate, function() end)) end
local Count = 0; for _, Value in Fetches do assert(Value == 1); Count += 1 end
for _, Pack in Source.Packs do assert(next(Pack.Grids) == nil, "Unrequested grids must not remain cached") end
assert(#SourceTiles == 384)
assert(if Full then #Tiles == 384 and Count == 112 and Validated == 384 else #Tiles == 112 and Count == 32 and Validated == 128)
local Bad = Batch.New(Tiles, Settings.MaxChunks, SourceTiles)
local Tile = Tiles[#Tiles]
assert(not pcall(Bad.Get, Bad, Tile, Manifest.Id, function(Path)
	local Document = table.clone(Packs[Path]); Document.Tiles = table.clone(Document.Tiles)
	Document.Tiles[2] = Document.Tiles[1]
	return Document
end, Validate, function() end), "Duplicate source members must still be rejected")
if Full then print("PASS full 20km source: 384 tiles, 112 single-fetch packs, all grids validated, duplicate members rejected"); return end
print("PASS real 20km source packs: 112 requested tiles, 128 validated members, 32 single-fetch packs, extras discarded and duplicates rejected")
