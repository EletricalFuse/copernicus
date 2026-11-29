--!strict

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")
local cache = {}
local passed, failed = 0, 0

local function node(path: string)
    return setmetatable({ Path = path }, {
        __index = function(_, name)
            if name == "WaitForChild" then return function(_, child) return node(path .. "/" .. child) end end
            if name == "Parent" then return node(string.match(path, "^(.*)/[^/]+$") or "") end
            return node(path .. "/" .. name)
        end,
    })
end

local loadModule
loadModule = function(reference)
    local path = if type(reference) == "string" then reference else reference.Path .. ".luau"
    if cache[path] ~= nil then return cache[path] end
    local source = fs.readFile(path)
    local value = luau.load(source, {
        debugName = path,
        environment = {
            script = node(string.gsub(path, "%.luau$", "")),
            require = loadModule,
            game = { GetService = function(_, service) return node(service) end },
            task = task,
        },
    })()
    cache[path] = value
    return value
end

local function test(name: string, callback)
    local success, failure = pcall(callback)
    if success then passed += 1; print("PASS " .. name)
    else failed += 1; warn("FAIL " .. name .. ": " .. tostring(failure)) end
end

local function near(actual: number, expected: number, tolerance: number?)
    assert(math.abs(actual - expected) <= (tolerance or 1e-8), string.format("%g differs from %g", actual, expected))
end

local function rejects(callback)
    assert(not pcall(callback), "Expected rejection")
end

local Config = loadModule("ReplicatedStorage/EarthShared/Config.luau")
local Geo = loadModule("ReplicatedStorage/EarthShared/Geo.luau")
local TileMath = loadModule("ReplicatedStorage/EarthShared/TileMath.luau")
local Sampler = loadModule("ReplicatedStorage/EarthShared/HeightSampler.luau")
local Mesher = loadModule("ReplicatedStorage/EarthShared/GridMesher.luau")
local Provider = loadModule("ServerScriptService/EarthServer/TileProvider.luau")
local MeshCache = loadModule("ServerScriptService/EarthServer/MeshCache.luau")
local Budget = loadModule("ServerScriptService/EarthServer/Budget.luau")
local Scheduler = loadModule("ServerScriptService/EarthServer/ChunkScheduler.luau")
local grid = loadModule("ServerStorage/EarthData/Rainier.luau")
local settings = Config.Resolve()
local tiles = TileMath.Plan(settings)
local provider = Provider.New(grid)
local function checkpoint() end
local meshes = {}
for _, tile in tiles do meshes[tile.Id] = Mesher.Build(provider:GetTile(tile), settings, checkpoint) end

test("all prototype Luau files compile", function()
    local count = 0
    local function walk(path)
        for _, entry in fs.readDir(path) do
            local child = path .. "/" .. entry
            if fs.isDir(child) then walk(child)
            elseif string.match(entry, "%.luau$") then
                luau.compile(fs.readFile(child))
                count += 1
            end
        end
    end
    for _, path in { "ReplicatedStorage/EarthShared", "ServerScriptService", "ServerStorage/EarthData", "StarterPlayer" } do walk(path) end
    print("Compiled " .. count .. " Luau files")
end)

test("bundled fixture contains real finite elevation and a frozen array", function()
    assert(#grid.Heights == 65 * 65 and table.isfrozen(grid.Heights))
    assert(grid.MinElevation > 3500 and grid.MaxElevation > 4300 and grid.MaxElevation < 4500)
    assert(string.find(grid.Attribution, "USGS", 1, true))
end)

test("configuration resolves into an immutable snapshot", function()
    assert(table.isfrozen(settings))
    assert(Config.Resolve({ StudsPerMeter = 0.5 }).StudsPerMeter == 0.5)
    assert(Config.Defaults.StudsPerMeter == 1)
end)

test("invalid scales and settings fail early", function()
    for _, value in { 0, -1, math.huge, 0 / 0 } do rejects(function() Config.Resolve({ StudsPerMeter = value }) end) end
    rejects(function() Config.Resolve({ Typo = true }) end)
    rejects(function() Config.Resolve({ SampleSpacingMeters = "30" }) end)
    rejects(function() Config.Resolve({ SampleSpacingMeters = 31 }) end)
    rejects(function() Config.Resolve({ SampleSpacingMeters = 1 }) end)
    rejects(function() Config.Resolve({ WorkerCount = 0 }) end)
    rejects(function() Config.Resolve({ Executor = "Unknown" }) end)
end)

test("geographic conversion has a round trip and correct axes", function()
    local latitude, longitude = Geo.ToGeographic(650, -800, grid.Latitude, grid.Longitude)
    assert(latitude > grid.Latitude and longitude > grid.Longitude)
    local east, south = Geo.ToLocal(latitude, longitude, grid.Latitude, grid.Longitude)
    near(east, 650, 1e-6); near(south, -800, 1e-6)
end)

test("world conversion scales elevation and horizontal coordinates consistently", function()
    local configured = Config.Resolve({ StudsPerMeter = 0.5, ElevationExaggeration = 2 })
    local point = Geo.ToStuds({ X = 100, Y = 3700, Z = -80 }, configured)
    near(point.X, 50); near(point.Y, 164); near(point.Z, -40)
end)

test("default region uses four stable geographic chunks", function()
    assert(#tiles == 4)
    provider:Validate(tiles, settings)
    assert(tiles[1].MinX == -960 and tiles[1].MinZ == -960)
    local changed = TileMath.Plan(Config.Resolve({ SampleSpacingMeters = 60, StudsPerMeter = 0.5 }))
    for index, tile in tiles do assert(tile.Id == changed[index].Id) end
end)

test("oversized regions fail before creating instances", function()
    rejects(function() TileMath.Plan(Config.Resolve({ RegionRadiusMeters = 100000 })) end)
    local expanded = Config.Resolve({ RegionRadiusMeters = 1920 })
    rejects(function() provider:Validate(TileMath.Plan(expanded), expanded) end)
end)

test("resolution obeys source spacing and supported power-of-two levels", function()
    for _, spacing in { 30, 60, 120, 240, 480, 960 } do
        local configured = Config.Resolve({ SampleSpacingMeters = spacing })
        provider:Validate(tiles, configured)
    end
    rejects(function() provider:Validate(tiles, Config.Resolve({ SampleSpacingMeters = 15 })) end)
end)

test("bilinear sampling is exact at samples and edges", function()
    near(Sampler.Sample(grid, grid.MinX, grid.MinZ), grid.Heights[1])
    near(Sampler.Sample(grid, 960, 960), grid.Heights[#grid.Heights])
    near(Sampler.Sample(grid, -945, -945), (grid.Heights[1] + grid.Heights[2] + grid.Heights[66] + grid.Heights[67]) / 4)
    rejects(function() Sampler.Sample(grid, 961, 0) end)
end)

test("default topology respects triangle budgets", function()
    for _, mesh in meshes do
        assert(mesh.SurfaceVertexCount == 1089)
        assert(mesh.SurfaceTriangleCount == 2048)
        assert(#mesh.Indices / 3 == 2306)
        assert(#mesh.Positions <= 60000 and #mesh.Indices / 3 <= 20000)
        for _, index in mesh.Indices do assert(index >= 1 and index <= #mesh.Positions) end
    end
end)

test("surface triangles face upward and have no degenerate area", function()
    for _, mesh in meshes do
        for offset = 1, mesh.SurfaceTriangleCount * 3, 3 do
            local first = mesh.Positions[mesh.Indices[offset]]
            local second = mesh.Positions[mesh.Indices[offset + 1]]
            local third = mesh.Positions[mesh.Indices[offset + 2]]
            local normalY = (second.Z - first.Z) * (third.X - first.X) - (second.X - first.X) * (third.Z - first.Z)
            assert(normalY > 0)
        end
    end
end)

test("adjacent borders share exact elevations and normals", function()
    local left, right = meshes["-1:-1@960"], meshes["0:-1@960"]
    local bottom = meshes["-1:0@960"]
    for step = 0, 32 do
        local leftIndex, rightIndex = step * 33 + 33, step * 33 + 1
        near(left.Positions[leftIndex].Y, right.Positions[rightIndex].Y, 0)
        for _, axis in { "X", "Y", "Z" } do near(left.Normals[leftIndex][axis], right.Normals[rightIndex][axis], 0) end
        near(left.Positions[32 * 33 + step + 1].Y, bottom.Positions[step + 1].Y, 0)
    end
end)

test("coarser resolution changes detail without moving chunk boundaries", function()
    local coarse = Mesher.Build(provider:GetTile(tiles[1]), Config.Resolve({ SampleSpacingMeters = 60 }), checkpoint)
    assert(coarse.SurfaceVertexCount == 289 and coarse.SurfaceTriangleCount == 512)
    assert(coarse.Tile.Id == tiles[1].Id)
    near(coarse.Positions[17].X, 960)
    near(coarse.Positions[289].Z, 960)
end)

test("geometry stays in meters independent of scale", function()
    local original = meshes[tiles[1].Id]
    local changed = Mesher.Build(provider:GetTile(tiles[1]), Config.Resolve({ StudsPerMeter = 0.5 }), checkpoint)
    for index, point in original.Positions do
        near(point.X, changed.Positions[index].X, 0)
        near(point.Y, changed.Positions[index].Y, 0)
        near(point.Z, changed.Positions[index].Z, 0)
    end
end)

test("cancellation interrupts numerical generation", function()
    local checks = 0
    rejects(function()
        Mesher.Build(provider:GetTile(tiles[1]), settings, function()
            checks += 1
            if checks == 4 then error("cancelled") end
        end)
    end)
    assert(checks == 4)
end)

test("cache keys exclude scale but include resolution", function()
    local original = TileMath.CacheKey(grid.Id, tiles[1], settings)
    assert(original == TileMath.CacheKey(grid.Id, tiles[1], Config.Resolve({ StudsPerMeter = 0.5 })))
    assert(original ~= TileMath.CacheKey(grid.Id, tiles[1], Config.Resolve({ SampleSpacingMeters = 60 })))
end)

test("geometry cache evicts least recently used entries", function()
    local storage = MeshCache.New(2)
    storage:Set("first", 1); storage:Set("second", 2)
    assert(storage:Get("first") == 1)
    storage:Set("third", 3)
    assert(storage:Get("second") == nil and storage.Count == 2)
    storage:Destroy()
    assert(storage.Count == 0 and storage:Get("first") == nil)
end)

test("frame budget checks cancellation after yielding", function()
    local active = true
    local step = Budget.New(1, function() return active end)
    task.defer(function() active = false end)
    rejects(function() step(true) end)
end)

test("scheduler limits numerical concurrency and serializes building", function()
    local computing, maximumComputing, building, maximumBuilding, ready = 0, 0, 0, 0, 0
    local fakeExecutor = {
        Concurrency = 2,
        Compute = function(_, data)
            computing += 1; maximumComputing = math.max(maximumComputing, computing)
            task.wait(0.002)
            computing -= 1
            return meshes[data.Tile.Id], 1
        end,
    }
    local fakeBuilder = { Build = function()
        building += 1; maximumBuilding = math.max(maximumBuilding, building)
        task.wait(0.002)
        building -= 1
        return { Destroy = function() end }
    end }
    Scheduler.Run(tiles, provider, fakeExecutor, fakeBuilder, settings, {}, function() return true end,
        function(phase) if phase == "ChunkReady" then ready += 1 end end)
    assert(maximumComputing == 2 and maximumBuilding == 1 and ready == 4)
end)

test("scheduler reports build failures rather than marking success", function()
    local fakeExecutor = { Concurrency = 1, Compute = function(_, data) return meshes[data.Tile.Id], 0 end }
    local fakeBuilder = { Build = function() error("simulated bake failure") end }
    rejects(function()
        Scheduler.Run(tiles, provider, fakeExecutor, fakeBuilder, settings, {}, function() return true end, function() end)
    end)
end)

print(string.format("Terrain tests: %d passed, %d failed", passed, failed))
assert(failed == 0, "Terrain test failures")
