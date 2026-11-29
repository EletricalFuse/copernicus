--!strict

local Geometry = require(script.Parent.PlanarGeometry)

local WaterTopology = {}
local Epsilon = 0.000003

function WaterTopology.Conform(Points, Indices, Heights, Colors, Size, Checkpoint)
	local Unique, UniqueHeights, Remap, Nearby = {}, {}, {}, {}
	for Index, Position in Points do
		local Column, Row = math.floor(Position.X / Epsilon), math.floor(Position.Z / Epsilon)
		local Found
		for Vertical = Row - 1, Row + 1 do
			for Horizontal = Column - 1, Column + 1 do
				for _, Candidate in Nearby[Horizontal .. ":" .. Vertical] or {} do
					local Other = Unique[Candidate]
					if (Other.X - Position.X) ^ 2 + (Other.Z - Position.Z) ^ 2 <= Epsilon ^ 2 then Found = Candidate; break end
				end
			end
		end
		if not Found then
			table.insert(Unique, Position)
			table.insert(UniqueHeights, Heights[Index])
			Found = #Unique
			local Key = Column .. ":" .. Row
			Nearby[Key] = Nearby[Key] or {}
			table.insert(Nearby[Key], Found)
		end
		Remap[Index] = Found
		if Index % 32 == 0 then Checkpoint() end
	end
	local Welded, WeldedColors = {}, {}
	for Offset = 1, #Indices, 3 do
		local First, Second, Third = Remap[Indices[Offset]], Remap[Indices[Offset + 1]], Remap[Indices[Offset + 2]]
		local Area = Geometry.Orient(Unique[First], Unique[Second], Unique[Third])
		if First ~= Second and Second ~= Third and Third ~= First and Area < 0 then
			table.insert(Welded, First)
			table.insert(Welded, Second)
			table.insert(Welded, Third)
			table.insert(WeldedColors, Colors[(Offset + 2) / 3])
		else
			assert(math.abs(Area) < 0.001, "Lake vertex welding reversed a face")
		end
		if Offset % 96 == 1 then Checkpoint() end
	end
	Points, Heights, Indices, Colors = Unique, UniqueHeights, Welded, WeldedColors
	local CellSize = Size / 16
	local Cells = {}
	for Index, Position in Points do
		local Column, Row = math.floor(Position.X / CellSize), math.floor(Position.Z / CellSize)
		local Key = Column .. ":" .. Row
		Cells[Key] = Cells[Key] or {}
		table.insert(Cells[Key], Index)
	end
	local Result, FaceColors = {}, {}
	local WaterCount, Operations = 0, 0
	local function Emit(First, Second, Third, Color)
		assert(Geometry.Orient(Points[First], Points[Second], Points[Third]) < 0, "Invalid refined face winding")
		table.insert(Result, First)
		table.insert(Result, Second)
		table.insert(Result, Third)
		table.insert(FaceColors, Color)
		if Color == 4 then WaterCount += 1 end
		assert(#FaceColors <= 16000 and #Points <= 12000, "Conforming lake mesh exceeds its budget")
	end
	for Offset = 1, #Indices, 3 do
		local Polygon = {}
		for Corner = 0, 2 do
			local FirstIndex, SecondIndex = Indices[Offset + Corner], Indices[Offset + (Corner + 1) % 3]
			local First, Second = Points[FirstIndex], Points[SecondIndex]
			local DeltaX, DeltaZ = Second.X - First.X, Second.Z - First.Z
			local LengthSquared = DeltaX ^ 2 + DeltaZ ^ 2
			local Length = math.sqrt(LengthSquared)
			local Along = {}
			for Row = math.floor((math.min(First.Z, Second.Z) - Epsilon) / CellSize), math.floor((math.max(First.Z, Second.Z) + Epsilon) / CellSize) do
				for Column = math.floor((math.min(First.X, Second.X) - Epsilon) / CellSize), math.floor((math.max(First.X, Second.X) + Epsilon) / CellSize) do
					for _, Index in Cells[Column .. ":" .. Row] or {} do
						if Index ~= FirstIndex and Index ~= SecondIndex then
							local Position = Points[Index]
							local Fraction = ((Position.X - First.X) * DeltaX + (Position.Z - First.Z) * DeltaZ) / LengthSquared
							if Fraction > Epsilon / Length and Fraction < 1 - Epsilon / Length
								and math.abs(Geometry.Orient(First, Second, Position)) / Length <= Epsilon then
								table.insert(Along, {Index = Index, Fraction = Fraction})
							end
						end
						Operations += 1
						assert(Operations <= 8000000, "Lake conformity exceeds its operation budget")
						if Operations % 128 == 0 then Checkpoint() end
					end
				end
			end
			table.sort(Along, function(FirstEntry, SecondEntry) return FirstEntry.Fraction < SecondEntry.Fraction end)
			table.insert(Polygon, FirstIndex)
			for _, Entry in Along do table.insert(Polygon, Entry.Index) end
		end
		local Color = Colors[(Offset + 2) / 3]
		if #Polygon == 3 then
			Emit(Polygon[1], Polygon[2], Polygon[3], Color)
		else
			local First, Second, Third = Indices[Offset], Indices[Offset + 1], Indices[Offset + 2]
			table.insert(Points, {
				X = (Points[First].X + Points[Second].X + Points[Third].X) / 3,
				Z = (Points[First].Z + Points[Second].Z + Points[Third].Z) / 3,
			})
			table.insert(Heights, (Heights[First] + Heights[Second] + Heights[Third]) / 3)
			local Center = #Points
			for Index, Vertex in Polygon do Emit(Center, Vertex, Polygon[Index % #Polygon + 1], Color) end
		end
		Checkpoint()
	end
	return Points, Result, Heights, FaceColors, WaterCount
end

return table.freeze(WaterTopology)
