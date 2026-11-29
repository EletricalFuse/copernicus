--!strict

local Geometry = require(script.Parent.PlanarGeometry)
local HeightSampler = require(script.Parent.HeightSampler)
local WaterTopology = require(script.Parent.WaterTopology)
local ShorelineBlend = require(script.Parent.ShorelineBlend)

local WaterMesher = {}
local Epsilon = 0.000002

local function Point(Horizontal, Vertical)
	return {X = math.round(Horizontal * 1000000) / 1000000, Z = math.round(Vertical * 1000000) / 1000000}
end

local function Along(Position, Size)
	if Position.Z == 0 then return Position.X end
	if Position.X == Size then return Size + Position.Z end
	if Position.Z == Size then return Size * 3 - Position.X end
	if Position.X == 0 then return Size * 4 - Position.Z end
	return nil
end

local function BoundaryHeight(Anchors, DistanceAlong)
	for Index = 1, #Anchors - 1 do
		local First, Second = Anchors[Index], Anchors[Index + 1]
		if DistanceAlong >= First.Along and DistanceAlong <= Second.Along and Second.Along > First.Along then
			local Fraction = (DistanceAlong - First.Along) / (Second.Along - First.Along)
			return First.Height + (Second.Height - First.Height) * Fraction
		end
	end
	error("Shoreline vertex is outside the canonical chunk boundary")
end

local function Area(Polygon)
	local Result = 0
	for Index = 2, #Polygon - 1 do
		Result += Geometry.Orient(Polygon[1], Polygon[Index], Polygon[Index + 1])
	end
	return Result
end

local function Distance(First, Second, Position)
	return Geometry.Orient(First, Second, Position) / math.sqrt((Second.X - First.X) ^ 2 + (Second.Z - First.Z) ^ 2)
end

local function Split(Polygon, First, Second)
	local Inside, Outside = {}, {}
	local Previous = Polygon[#Polygon]
	local PreviousDistance = Distance(First, Second, Previous)
	if math.abs(PreviousDistance) <= Epsilon then PreviousDistance = 0 end
	for _, Current in Polygon do
		local CurrentDistance = Distance(First, Second, Current)
		if math.abs(CurrentDistance) <= Epsilon then CurrentDistance = 0 end
		if PreviousDistance * CurrentDistance < 0 then
			local Fraction = PreviousDistance / (PreviousDistance - CurrentDistance)
			local Crossing = {
				X = Previous.X + (Current.X - Previous.X) * Fraction,
				Z = Previous.Z + (Current.Z - Previous.Z) * Fraction,
			}
			table.insert(Inside, Crossing)
			table.insert(Outside, Crossing)
		end
		if CurrentDistance >= 0 then table.insert(Inside, Current) end
		if CurrentDistance <= 0 then table.insert(Outside, Current) end
		Previous, PreviousDistance = Current, CurrentDistance
	end
	return Inside, Outside
end

local function Partition(Polygon, Water)
	local MinimumX, MaximumX, MinimumZ, MaximumZ = math.huge, -math.huge, math.huge, -math.huge
	for _, Position in Polygon do
		MinimumX, MaximumX = math.min(MinimumX, Position.X), math.max(MaximumX, Position.X)
		MinimumZ, MaximumZ = math.min(MinimumZ, Position.Z), math.max(MaximumZ, Position.Z)
	end
	if MaximumX < Water.MinX or MinimumX > Water.MaxX or MaximumZ < Water.MinZ or MinimumZ > Water.MaxZ then
		return {Polygon}, nil
	end
	local Candidate, Remainder = Polygon, {}
	for Index = 1, 3 do
		local Inside, Outside = Split(Candidate, Water.Points[Index], Water.Points[Index % 3 + 1])
		if #Outside >= 3 and Area(Outside) > 0.00001 then table.insert(Remainder, Outside) end
		if #Inside < 3 or Area(Inside) <= 0.00001 then return {Polygon}, nil end
		Candidate = Inside
	end
	return Remainder, Candidate
end

local function Level(Position, Faces)
	for _, Face in Faces do
		if Position.X >= Face.MinX - Epsilon and Position.X <= Face.MaxX + Epsilon
			and Position.Z >= Face.MinZ - Epsilon and Position.Z <= Face.MaxZ + Epsilon then
			local Inside = true
			for Index = 1, 3 do
				if Distance(Face.Points[Index], Face.Points[Index % 3 + 1], Position) < -Epsilon then Inside = false; break end
			end
			if Inside then return Face.Height end
		end
	end
	return nil
end

function WaterMesher.Refine(Data, Settings, Points, Indices, Perimeter, Checkpoint)
	local Faces = Data.Water
	if not Faces or #Faces == 0 then return Points, Indices, Perimeter, nil end
	local Size = Data.Tile.Size
	local Blend = if Settings.ShorelineBlendMeters > 0 then ShorelineBlend.New(Faces, Settings.ShorelineBlendMeters, Checkpoint) else nil
	local Heights = {}
	for Index, Position in Points do
		Heights[Index] = HeightSampler.Sample(Data.Grid, Data.Tile.MinX + Position.X, Data.Tile.MinZ + Position.Z)
		if Index % 32 == 0 then Checkpoint() end
	end
	local OriginalAnchors = {}
	for _, Index in Perimeter do
		table.insert(OriginalAnchors, {Along = Along(Points[Index], Size), Height = Heights[Index]})
	end
	table.sort(OriginalAnchors, function(First, Second) return First.Along < Second.Along end)
	table.insert(OriginalAnchors, {Along = Size * 4, Height = OriginalAnchors[1].Height})
	local Output, OutputIndices, OutputHeights, FaceColors, Seen = {}, {}, {}, {}, {}
	local Operations, WaterTriangles = 0, 0
	for Offset = 1, #Indices, 3 do
		local First, Second, Third = Indices[Offset], Indices[Offset + 2], Indices[Offset + 1]
		local Triangle = {Points[First], Points[Second], Points[Third]}
		local TriangleArea = Area(Triangle)
		local function Vertex(Position)
			Position = Point(Position.X, Position.Z)
			local Key = string.format("%.6f:%.6f", Position.X, Position.Z)
			if Seen[Key] then return Seen[Key] end
			local Height = (Geometry.Orient(Triangle[2], Triangle[3], Position) * Heights[First]
				+ Geometry.Orient(Triangle[3], Triangle[1], Position) * Heights[Second]
				+ Geometry.Orient(Triangle[1], Triangle[2], Position) * Heights[Third]) / TriangleArea
			if not Blend then Height = Level(Position, Faces) or Height end
			table.insert(Output, Position)
			table.insert(OutputHeights, math.round(Height * 1000000) / 1000000)
			Seen[Key] = #Output
			assert(#Output <= 12000, "Lake refinement exceeds the vertex budget")
			return #Output
		end
		local function Emit(Polygon, Water)
			for Index = 2, #Polygon - 1 do
				if Geometry.Orient(Polygon[1], Polygon[Index], Polygon[Index + 1]) > 0.00001 then
					table.insert(OutputIndices, Vertex(Polygon[1]))
					table.insert(OutputIndices, Vertex(Polygon[Index + 1]))
					table.insert(OutputIndices, Vertex(Polygon[Index]))
					table.insert(FaceColors, if Water then 4 else 0)
					if Water then WaterTriangles += 1 end
					assert(#FaceColors <= 8192, "Lake refinement exceeds the surface triangle budget")
				end
			end
		end
		local Land = {Triangle}
		for _, Face in Faces do
			local Remaining = {}
			for _, Polygon in Land do
				local Outside, Inside = Partition(Polygon, Face)
				for _, Piece in Outside do table.insert(Remaining, Piece) end
				if Inside then Emit(Inside, true) end
				Operations += 1
				assert(Operations <= 1000000 and #Remaining <= 8192, "Lake clipping exceeds the operation budget")
				if Operations % 32 == 0 then Checkpoint() end
			end
			Land = Remaining
			if #Land == 0 then break end
		end
		for _, Polygon in Land do Emit(Polygon, false) end
		Checkpoint()
	end
	local Boundary = {}
	local Anchors = {}
	for _, Index in Perimeter do
		local Position = Points[Index]
		local Height = Level(Position, Faces) or (if Blend then Blend(Position, Heights[Index]) else Heights[Index])
		table.insert(Anchors, {Along = Along(Position, Size), Height = Height})
	end
	for _, Face in Faces do
		for Index = 1, 3 do
			local First, Second = Face.Points[Index], Face.Points[Index % 3 + 1]
			for _, Axis in {"X", "Z"} do
				local Other = if Axis == "X" then "Z" else "X"
				for _, Edge in {0, Size} do
					if First[Axis] ~= Second[Axis] then
						local Fraction = (Edge - First[Axis]) / (Second[Axis] - First[Axis])
						local Across = First[Other] + Fraction * (Second[Other] - First[Other])
						if Fraction >= 0 and Fraction <= 1 and Across >= 0 and Across <= Size then
							local Position = if Axis == "X" then Point(Edge, Across) else Point(Across, Edge)
							local Key = string.format("%.6f:%.6f", Position.X, Position.Z)
							if not Seen[Key] then
								table.insert(Output, Position)
								table.insert(OutputHeights, if Blend then BoundaryHeight(OriginalAnchors, Along(Position, Size)) else Face.Height)
								Seen[Key] = #Output
							end
							table.insert(Anchors, {Along = Along(Position, Size), Height = Face.Height})
						end
					end
				end
			end
		end
		Checkpoint()
	end
	table.sort(Anchors, function(First, Second) return First.Along < Second.Along end)
	table.insert(Anchors, {Along = Size * 4, Height = Anchors[1].Height})
	local function SetBoundaryHeights()
		for Index, Position in Output do
			local DistanceAlong = Along(Position, Size)
			if DistanceAlong then
				OutputHeights[Index] = BoundaryHeight(Anchors, DistanceAlong)
			end
			if Index % 32 == 0 then Checkpoint() end
		end
	end
	if not Blend then SetBoundaryHeights() end
	Output, OutputIndices, OutputHeights, FaceColors, WaterTriangles = WaterTopology.Conform(Output, OutputIndices, OutputHeights, FaceColors, Size, Checkpoint)
	if Blend then
		for Index, Position in Output do
			OutputHeights[Index] = Level(Position, Faces) or Blend(Position, OutputHeights[Index])
			if Index % 32 == 0 then Checkpoint() end
		end
		SetBoundaryHeights()
	end
	for Index, Position in Output do
		local DistanceAlong = Along(Position, Size)
		if DistanceAlong then table.insert(Boundary, {Index = Index, Along = DistanceAlong}) end
	end
	table.sort(Boundary, function(First, Second) return First.Along < Second.Along end)
	local OutputPerimeter = {}
	for _, Entry in Boundary do table.insert(OutputPerimeter, Entry.Index) end
	assert(#OutputPerimeter >= #Perimeter, "Lake refinement lost the chunk perimeter")
	local FaceSurfaces = {}
	for Index, Label in FaceColors do
		FaceSurfaces[Index] = if Label == 4 then "Water" else "Land"
		if Index % 32 == 0 then Checkpoint() end
	end
	return Output, OutputIndices, OutputPerimeter, {
		Heights        = OutputHeights,
		FaceColors     = FaceColors,
		FaceSurfaces   = FaceSurfaces,
		WaterTriangles = WaterTriangles,
	}
end

return table.freeze(WaterMesher)
