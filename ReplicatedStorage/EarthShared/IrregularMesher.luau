--!strict

local Types = require(script.Parent.Types)
local PointSampler = require(script.Parent.PointSampler)
local Geometry = require(script.Parent.PlanarGeometry)
local Triangulator = require(script.Parent.ConstrainedTriangulator)
local MeshAssembly = require(script.Parent.MeshAssembly)

local IrregularMesher = {}

function IrregularMesher.Build(
	Data: Types.TileData,
	Settings: Types.Settings,
	Checkpoint: Types.Checkpoint,
	Profile: Types.ComputeProfile?
): Types.MeshData
	if Profile then Profile:SetPhase("Points") end
	local Points, Perimeter = PointSampler.Generate(Data, Settings, Checkpoint)
	local Segments = Data.Tile.Size / Settings.SampleSpacingMeters
	if Profile then Profile:SetPhase("Triangulation") end
	local Indices = Triangulator.Build(Points, Segments, Checkpoint)
	if Profile then Profile:SetPhase("Assembly") end
	local UnitMeters = Settings.SampleSpacingMeters / Geometry.UnitsPerSample
	for Index, Point in Points do
		Points[Index] = {X = Point.X * UnitMeters, Z = Point.Z * UnitMeters}
	end
	return MeshAssembly.Build(Data, Settings, Points, Indices, Perimeter, Checkpoint, Profile)
end

return table.freeze(IrregularMesher)
