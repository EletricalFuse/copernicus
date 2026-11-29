--!strict

local Types = require(script.Parent.Types)
local HeightSampler = require(script.Parent.HeightSampler)
local SurfaceRules = require(script.Parent.SurfaceRules)
local WaterMesher = require(script.Parent.WaterMesher)
local SurfaceAppearance = require(script.Parent.SurfaceAppearance)
local StreamRibbons = require(script.Parent.StreamRibbons)

local MeshAssembly = {}

function MeshAssembly.Build(
	Data: Types.TileData,
	Settings: Types.Settings,
	Points: {Types.Point2},
	Indices: {number},
	Perimeter: {number},
	Checkpoint: Types.Checkpoint,
	Profile: Types.ComputeProfile?
): Types.MeshData
	local Surface
	if Data.Water and #Data.Water > 0 then
		if Profile then Profile:SetPhase("Water") end
		Points, Indices, Perimeter, Surface = WaterMesher.Refine(Data, Settings, Points, Indices, Perimeter, Checkpoint)
	end
	if Profile then Profile:SetPhase("Assembly") end
	local Tile, Grid = Data.Tile, Data.Grid
	local Mesh: Types.MeshData = {
		Tile                 = Tile,
		Positions            = {},
		Normals              = {},
		Colors               = {},
		Indices              = table.clone(Indices),
		SurfaceVertexCount   = #Points,
		SurfaceTriangleCount = #Indices / 3,
		MinHeight            = math.huge,
		MaxHeight            = -math.huge,
		FaceColors           = if Surface then Surface.FaceColors else nil,
		FaceSurfaces         = {},
		WaterTriangleCount   = if Surface then Surface.WaterTriangles else 0,
	}
	local FaceSurfaces = Mesh.FaceSurfaces :: {string}

	local function Vertex(Point: Types.Point, Normal: Types.Point, Color: number): number
		table.insert(Mesh.Positions, Point)
		table.insert(Mesh.Normals, Normal)
		table.insert(Mesh.Colors, Color)
		return #Mesh.Positions
	end

	local function Triangle(First: number, Second: number, Third: number)
		table.insert(Mesh.Indices, First)
		table.insert(Mesh.Indices, Second)
		table.insert(Mesh.Indices, Third)
		table.insert(FaceSurfaces, "Rock")
	end

	if Profile then Profile:SetPhase("Sampling") end
	for Index, Point in Points do
		local East, South = Tile.MinX + Point.X, Tile.MinZ + Point.Z
		local Height = if Surface then Surface.Heights[Index] else HeightSampler.Sample(Grid, East, South)
		local Normal = HeightSampler.Normal(Grid, East, South)
		Vertex({X = Point.X, Y = Height, Z = Point.Z}, Normal, SurfaceRules.Classify(Height, Normal.Y))
		Mesh.MaxHeight = math.max(Mesh.MaxHeight, Height)
		Mesh.MinHeight = math.min(Mesh.MinHeight, Height)
		if Index % 32 == 0 then
			Checkpoint()
		end
	end

	if Profile then Profile:SetPhase("Assembly") end
	for Offset = 1, #Indices, 3 do
		local Face = (Offset + 2) / 3
		local First, Second, Third = Indices[Offset], Indices[Offset + 1], Indices[Offset + 2]
		FaceSurfaces[Face] = if Surface and Surface.FaceSurfaces[Face] == "Water" then "Water"
			else SurfaceRules.ClassifySurface(
				(Mesh.Positions[First].Y + Mesh.Positions[Second].Y + Mesh.Positions[Third].Y) / 3,
				(Mesh.Normals[First].Y + Mesh.Normals[Second].Y + Mesh.Normals[Third].Y) / 3
			)
		if Face % 32 == 0 then Checkpoint() end
	end
	Mesh.MinHeight -= Settings.CollisionDepthMeters

	for EdgeIndex, TopIndex in Perimeter do
		local NextIndex = Perimeter[EdgeIndex % #Perimeter + 1]
		local First, Second = Mesh.Positions[TopIndex], Mesh.Positions[NextIndex]
		local DeltaX, DeltaZ = Second.X - First.X, Second.Z - First.Z
		local Length = math.sqrt(DeltaX * DeltaX + DeltaZ * DeltaZ)

		local Normal = {
			X = DeltaZ / Length,
			Y = 0,
			Z = -DeltaX / Length,
		}

		local TopFirst = Vertex(First, Normal, 2)
		local TopSecond = Vertex(Second, Normal, 2)

		local BottomFirst = Vertex({
			X = First.X,
			Y = Mesh.MinHeight,
			Z = First.Z,
		}, Normal, 2)

		local BottomSecond = Vertex({
			X = Second.X,
			Y = Mesh.MinHeight,
			Z = Second.Z,
		}, Normal, 2)

		Triangle(TopFirst, TopSecond, BottomFirst)
		Triangle(TopSecond, BottomSecond, BottomFirst)

		Checkpoint()
	end

	local Normal = {
		X = 0,
		Y = -1,
		Z = 0,
	}

	local BottomLeft = Vertex({
		X = 0,
		Y = Mesh.MinHeight,
		Z = 0,
	}, Normal, 2)

	local BottomRight = Vertex({
		X = Tile.Size,
		Y = Mesh.MinHeight,
		Z = 0,
	}, Normal, 2)

	local FarLeft = Vertex({
		X = 0,
		Y = Mesh.MinHeight,
		Z = Tile.Size,
	}, Normal, 2)

	local FarRight = Vertex({
		X = Tile.Size,
		Y = Mesh.MinHeight,
		Z = Tile.Size,
	}, Normal, 2)

	Triangle(BottomLeft, BottomRight, FarLeft)
	Triangle(BottomRight, FarRight, FarLeft)
	assert(#Mesh.Indices / 3 <= 20000 and #Mesh.Positions <= 60000, "Refined mesh exceeds engine limits")
	if Settings.AppearanceMode == "Dual" then
		if Profile then Profile:SetPhase("Appearance") end
		SurfaceAppearance.Apply(Mesh, Grid, Checkpoint, Data.Water, Data.WaterColors)
	end
	if Data.Streams and #Data.Streams > 0 then
		local Started = os.clock()
		Mesh.Streams = Data.Streams
		Mesh.StreamMesh = StreamRibbons.Build(Mesh, Grid, Data.Streams, Checkpoint,
			if Settings.RegionRadiusMeters == 20000 then 65536 elseif Settings.RegionRadiusMeters == 10000 then 8192 else 4096)
		Mesh.StreamComputeMilliseconds = (os.clock() - Started) * 1000
	end

	return Mesh
end

return table.freeze(MeshAssembly)
