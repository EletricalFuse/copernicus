--!strict

local Types = require(script.Parent.Types)
local Geometry = require(script.Parent.PlanarGeometry)
local TriangulationIndex = require(script.Parent.TriangulationIndex)

local ConstrainedTriangulator = {}

function ConstrainedTriangulator.Build(Points: {Types.Point2}, Segments: number, Checkpoint: Types.Checkpoint): {number}
	assert(Segments >= 1 and Segments <= Geometry.MaxSegments and Segments % 1 == 0, "Invalid triangulation density")
	local BoundaryCount = Segments * 4
	local Limit = Segments * Geometry.UnitsPerSample
	assert(#Points == (Segments + 1) ^ 2, "Unexpected irregular point count")
	local Seen = {}
	for Index, Point in Points do
		assert(Point.X >= 0 and Point.X <= Limit and Point.Z >= 0 and Point.Z <= Limit
			and Point.X % 1 == 0 and Point.Z % 1 == 0, "Triangulation requires bounded integer coordinates")
		local Key = Point.X * (Geometry.MaxCoordinate + 1) + Point.Z
		assert(not Seen[Key], "Duplicate triangulation point")
		Seen[Key] = true
		if Index <= BoundaryCount then
			local Side = math.floor((Index - 1) / Segments)
			local Along = ((Index - 1) % Segments) * Geometry.UnitsPerSample
			local ExpectedX = if Side == 0 then Along elseif Side == 1 then Limit elseif Side == 2 then Limit - Along else 0
			local ExpectedZ = if Side == 0 then 0 elseif Side == 1 then Along elseif Side == 2 then Limit else Limit - Along
			assert(Point.X == ExpectedX and Point.Z == ExpectedZ, "Boundary constraint order mismatch")
		else
			assert(Point.X > 0 and Point.X < Limit and Point.Z > 0 and Point.Z < Limit, "Expected an interior point")
		end
		if Index % 32 == 0 then Checkpoint() end
	end

	local function Face(First, Second, Third)
		local Area = Geometry.Orient(Points[First], Points[Second], Points[Third])
		assert(Area ~= 0, "Degenerate triangulation face")
		return if Area > 0 then {First, Second, Third} else {First, Third, Second}
	end

	local function EdgeKey(First, Second)
		return math.min(First, Second) * #Points + math.max(First, Second)
	end

	local Triangles = {}
	if Segments == 1 then
		Triangles = {Face(1, 2, 3), Face(1, 3, 4)}
	else
		for Index = 1, BoundaryCount do
			table.insert(Triangles, Face(Index, Index % BoundaryCount + 1, BoundaryCount + 1))
		end
	end

	local function FlipOne()
		local Edges = {}
		for FaceIndex, Triangle in Triangles do
			for Corner = 1, 3 do
				local First, Second, Opposite = Triangle[Corner], Triangle[Corner % 3 + 1], Triangle[(Corner + 1) % 3 + 1]
				local Key = EdgeKey(First, Second)
				local Neighbor = Edges[Key]
				if Neighbor then
					local Other = Neighbor.Opposite
					local FirstSide = Geometry.Orient(Points[Opposite], Points[Other], Points[First])
					local SecondSide = Geometry.Orient(Points[Opposite], Points[Other], Points[Second])
					if FirstSide * SecondSide < 0
						and Geometry.InCircle(Points[First], Points[Second], Points[Opposite], Points[Other]) > 0 then
						Triangles[FaceIndex] = Face(Opposite, Other, First)
						Triangles[Neighbor.FaceIndex] = Face(Other, Opposite, Second)
						return true
					end
				else
					Edges[Key] = {FaceIndex = FaceIndex, Opposite = Opposite}
				end
			end
			if FaceIndex % 32 == 0 then Checkpoint() end
		end
		return false
	end

	local Flips = 0
	while FlipOne() do
		Flips += 1
		assert(Flips <= BoundaryCount * BoundaryCount, "Triangulation legalization budget exceeded")
		Checkpoint()
	end

	local Topology = TriangulationIndex.New(Points, Triangles, Checkpoint)
	for PointIndex = BoundaryCount + 2, #Points do
		local Removed = Topology:Cavity(Points[PointIndex], Checkpoint)
		local Edges, OrderedEdges = {}, {}
		for RemovedIndex, FaceId in Removed do
			local Triangle = Topology.Faces[FaceId]
			for Corner = 1, 3 do
				local First, Second = Triangle[Corner], Triangle[Corner % 3 + 1]
				local Key = EdgeKey(First, Second)
				local Edge = Edges[Key]
				if Edge then
					Edge.Count += 1
				else
					Edge = {First = First, Second = Second, Count = 1}
					Edges[Key] = Edge
					table.insert(OrderedEdges, Edge)
				end
			end
			Topology:Remove(FaceId)
			if RemovedIndex % 32 == 0 then Checkpoint() end
		end
		for EdgeIndex, Edge in OrderedEdges do
			assert(Edge.Count <= 2, "Non-manifold triangulation cavity")
			if Edge.Count == 1 then
				assert(Geometry.Orient(Points[Edge.First], Points[Edge.Second], Points[PointIndex]) > 0,
					"Invalid triangulation cavity boundary")
				Topology:Add(Face(Edge.First, Edge.Second, PointIndex))
			end
			if EdgeIndex % 32 == 0 then Checkpoint() end
		end
		Checkpoint()
	end
	Triangles = Topology:OrderedFaces(Checkpoint)

	assert(#Triangles == 2 * #Points - BoundaryCount - 2, "Triangulation does not meet the topology budget")
	local Area, Indices = 0, {}
	local EdgeCounts, Used = {}, {}
	for FaceIndex, Triangle in Triangles do
		Area += Geometry.Orient(Points[Triangle[1]], Points[Triangle[2]], Points[Triangle[3]])
		for Corner = 1, 3 do
			local Index = Triangle[Corner]
			local Key = EdgeKey(Index, Triangle[Corner % 3 + 1])
			EdgeCounts[Key] = (EdgeCounts[Key] or 0) + 1
			Used[Index] = true
		end
		table.insert(Indices, Triangle[1])
		table.insert(Indices, Triangle[3])
		table.insert(Indices, Triangle[2])
		if FaceIndex % 32 == 0 then Checkpoint() end
	end
	assert(Area == 2 * Limit * Limit, "Triangulation does not cover the chunk footprint")
	for Index = 1, BoundaryCount do
		local Key = EdgeKey(Index, Index % BoundaryCount + 1)
		assert(EdgeCounts[Key] == 1, "Missing chunk boundary constraint")
		EdgeCounts[Key] = nil
	end
	for _, Count in EdgeCounts do assert(Count == 2, "Non-manifold interior edge") end
	for Index = 1, #Points do assert(Used[Index], "Unused triangulation point") end
	Checkpoint()
	return Indices
end

return table.freeze(ConstrainedTriangulator)
