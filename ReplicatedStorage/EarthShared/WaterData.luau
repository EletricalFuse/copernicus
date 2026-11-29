--!strict

local WaterData = {}

local function Finite(Value)
	return type(Value) == "number" and Value == Value and math.abs(Value) < math.huge
end

local function Array(Value, Maximum)
	assert(type(Value) == "table" and #Value <= Maximum, "Invalid lake array budget")
	local Count = 0
	for Index in Value do
		assert(type(Index) == "number" and Index % 1 == 0 and Index >= 1 and Index <= #Value, "Sparse lake array")
		Count += 1
	end
	assert(Count == #Value, "Incomplete lake array")
end

function WaterData.Validate(Manifest, Mode)
	local BudgetScale = math.max(1, math.floor((Manifest.RadiusMeters or 2000) / 2000))
	local Water = Manifest.Water
	if Mode == "None" then
		assert(Water == nil, "Unexpected water in elevation-only snapshot")
		return
	end
	assert(type(Water) == "table" and Water.Version == 1 and Water.Mode == "Lakes"
		and Water.Provider == "OpenStreetMap" and Water.VerticalDatum == Manifest.VerticalDatum, "Invalid lake layer identity")
	local SampleBudget = ((Manifest.MaxX - Manifest.MinX) / Manifest.Spacing + 3) ^ 2
	for _, Field in {"Source", "RetrievedUtc", "Attribution", "HeightMethod"} do
		assert(type(Water[Field]) == "string" and #Water[Field] > 0 and #Water[Field] <= 1024, "Missing lake provenance")
	end
	for _, Field in {"SourceSha256", "GeometrySha256"} do
		assert(type(Water[Field]) == "string" and #Water[Field] == 64 and string.match(Water[Field], "^[a-f0-9]+$"),
			"Invalid lake source hash")
	end
	Array(Water.Bodies, 32 * BudgetScale)
	Array(Water.Skipped, 64 * BudgetScale)
	local Seen, Count = {}, 0
	for _, Body in Water.Bodies do
		assert(type(Body.Id) == "string" and #Body.Id < 100
			and (string.match(Body.Id, "^way/%d+$") or string.match(Body.Id, "^relation/%d+$")) and not Seen[Body.Id], "Invalid lake ID")
		Seen[Body.Id] = true
		assert(Finite(Body.Height) and Body.Height >= Manifest.MinElevation and Body.Height <= Manifest.MaxElevation, "Invalid lake height")
		assert(Finite(Body.SampleCount) and Body.SampleCount % 1 == 0 and Body.SampleCount >= 0 and Body.SampleCount <= SampleBudget
			and Finite(Body.HeightSpreadMeters) and Body.HeightSpreadMeters >= 0 and Body.HeightSpreadMeters < 9500, "Invalid lake height provenance")
		Array(Body.Triangles, 512 * BudgetScale)
		assert(#Body.Triangles > 0, "Empty lake body")
		Count += #Body.Triangles
		assert(Count <= 512 * BudgetScale, "Too many lake triangles")
		for _, Face in Body.Triangles do
			Array(Face, 6)
			assert(#Face == 6, "Malformed lake triangle")
			for Index, Value in Face do
				local Minimum = if Index % 2 == 1 then Manifest.MinX else Manifest.MinZ
				local Maximum = if Index % 2 == 1 then Manifest.MaxX else Manifest.MaxZ
				assert(Finite(Value) and Value >= Minimum and Value <= Maximum
					and math.abs(Value * 100 - math.round(Value * 100)) < 0.0001, "Invalid lake coordinate")
			end
			assert((Face[3] - Face[1]) * (Face[6] - Face[2]) - (Face[4] - Face[2]) * (Face[5] - Face[1]) > 0.0001,
				"Invalid lake triangle winding")
		end
	end
	for _, Entry in Water.Skipped do
		assert(type(Entry.Id) == "string" and #Entry.Id < 100 and type(Entry.Reason) == "string" and #Entry.Reason < 200,
			"Invalid lake omission diagnostics")
	end
end

function WaterData.ForTile(Water, Tile, Padding)
	if not Water then return nil end
	Padding = Padding or 0
	local Faces = {}
	for BodyIndex, Body in Water.Bodies do
		for _, Face in Body.Triangles do
			local MinX, MaxX = math.min(Face[1], Face[3], Face[5]), math.max(Face[1], Face[3], Face[5])
			local MinZ, MaxZ = math.min(Face[2], Face[4], Face[6]), math.max(Face[2], Face[4], Face[6])
			if MaxX >= Tile.MinX - Padding and MinX <= Tile.MinX + Tile.Size + Padding
				and MaxZ >= Tile.MinZ - Padding and MinZ <= Tile.MinZ + Tile.Size + Padding then
				table.insert(Faces, {
					BodyIndex = BodyIndex,
					Height    = Body.Height,
					Points    = {{X = Face[1] - Tile.MinX, Z = Face[2] - Tile.MinZ},
						{X = Face[3] - Tile.MinX, Z = Face[4] - Tile.MinZ}, {X = Face[5] - Tile.MinX, Z = Face[6] - Tile.MinZ}},
					MinX      = MinX - Tile.MinX,
					MaxX      = MaxX - Tile.MinX,
					MinZ      = MinZ - Tile.MinZ,
					MaxZ      = MaxZ - Tile.MinZ,
				})
			end
		end
	end
	return Faces
end

return table.freeze(WaterData)
