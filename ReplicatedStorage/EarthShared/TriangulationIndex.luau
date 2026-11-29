--!strict

local Types = require(script.Parent.Types)
local Geometry = require(script.Parent.PlanarGeometry)

local TriangulationIndex = {}
TriangulationIndex.__index = TriangulationIndex

function TriangulationIndex.New(Points: {Types.Point2}, Triangles: {{number}}, Checkpoint: Types.Checkpoint)
	local Self = setmetatable({
		Points = Points,
		Faces  = {} :: {[number]: {number}},
		Edges  = {} :: {[number]: number},
		Base   = #Points,
		LastId = 0,
		Count  = 0,
		Hint   = 0,
	}, TriangulationIndex)
	for FaceIndex, Triangle in Triangles do
		Self:Add(Triangle)
		if FaceIndex % 32 == 0 then Checkpoint() end
	end
	return Self
end

function TriangulationIndex:Add(Triangle: {number})
	self.LastId += 1
	self.Count += 1
	self.Faces[self.LastId] = Triangle
	self.Hint = self.LastId
	for Corner = 1, 3 do
		local Key = Triangle[Corner] * self.Base + Triangle[Corner % 3 + 1]
		assert(not self.Edges[Key], "Duplicate directed triangulation edge")
		self.Edges[Key] = self.LastId
	end
end

function TriangulationIndex:Remove(FaceId: number)
	local Triangle = assert(self.Faces[FaceId], "Missing triangulation face")
	for Corner = 1, 3 do
		local Key = Triangle[Corner] * self.Base + Triangle[Corner % 3 + 1]
		assert(self.Edges[Key] == FaceId, "Triangulation edge ownership mismatch")
		self.Edges[Key] = nil
	end
	self.Faces[FaceId] = nil
	self.Count -= 1
end

function TriangulationIndex:Locate(Point: Types.Point2, Checkpoint: Types.Checkpoint): number
	local FaceId = self.Hint
	for Step = 1, self.Count do
		local Triangle = assert(self.Faces[FaceId], "Missing point-location face")
		local NextFace
		for Corner = 1, 3 do
			local First, Second = Triangle[Corner], Triangle[Corner % 3 + 1]
			if Geometry.Orient(self.Points[First], self.Points[Second], Point) < 0 then
				NextFace = assert(self.Edges[Second * self.Base + First], "Point location crossed the chunk boundary")
				break
			end
		end
		if not NextFace then return FaceId end
		FaceId = NextFace
		if Step % 32 == 0 then Checkpoint() end
	end
	error("Triangulation point-location walk exceeded its face budget")
end

function TriangulationIndex:Cavity(Point: Types.Point2, Checkpoint: Types.Checkpoint): {number}
	local Start = self:Locate(Point, Checkpoint)
	local Pending, Visited, Removed = {Start}, {[Start] = true}, {}
	local Cursor = 1
	while Cursor <= #Pending do
		local FaceId = Pending[Cursor]
		local Triangle = self.Faces[FaceId]
		if Geometry.InCircle(self.Points[Triangle[1]], self.Points[Triangle[2]], self.Points[Triangle[3]], Point) > 0 then
			table.insert(Removed, FaceId)
			for Corner = 1, 3 do
				local Neighbor = self.Edges[Triangle[Corner % 3 + 1] * self.Base + Triangle[Corner]]
				if Neighbor and not Visited[Neighbor] then
					Visited[Neighbor] = true
					table.insert(Pending, Neighbor)
				end
			end
		end
		if Cursor % 32 == 0 then Checkpoint() end
		Cursor += 1
	end
	assert(#Removed > 0, "No triangulation cavity found for an interior point")
	table.sort(Removed)
	return Removed
end

function TriangulationIndex:OrderedFaces(Checkpoint: Types.Checkpoint): {{number}}
	local Triangles = table.create(self.Count)
	for FaceId = 1, self.LastId do
		local Triangle = self.Faces[FaceId]
		if Triangle then table.insert(Triangles, Triangle) end
		if FaceId % 64 == 0 then Checkpoint() end
	end
	assert(#Triangles == self.Count, "Triangulation face count mismatch")
	return Triangles
end

return TriangulationIndex
