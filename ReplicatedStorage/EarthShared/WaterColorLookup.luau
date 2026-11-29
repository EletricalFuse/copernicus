--!strict

local Rules = require(script.Parent.AppearanceRules)
local Lookup = {}

function Lookup.Contains(Face, X, Z)
	local P = Face.Points
	for Index = 1, 3 do
		local A, B = P[Index], P[Index % 3 + 1]
		local Length = math.sqrt((B.X - A.X) ^ 2 + (B.Z - A.Z) ^ 2)
		if (B.X - A.X) * (Z - A.Z) - (B.Z - A.Z) * (X - A.X) < -0.00001 * Length then return false end
	end
	return true
end

function Lookup.BodyAt(Faces, X, Z)
	for _, Face in Faces or {} do
		if X >= Face.MinX - 0.00001 and X <= Face.MaxX + 0.00001
			and Z >= Face.MinZ - 0.00001 and Z <= Face.MaxZ + 0.00001
			and Lookup.Contains(Face, X, Z) then return Face.BodyIndex end
	end
	return nil
end

function Lookup.AddGrid(Seeds, Tile, Grid, Faces, Checkpoint, WaterSample)
	local Appearance = Grid.Appearance
	local Operations = 0
	for _, Face in Faces do
		local Body = Seeds[Face.BodyIndex]
		if not Body then Body = {}; Seeds[Face.BodyIndex] = Body end
		-- Source-face centers also capture imagery hits on subpixel or narrow geometry.
		if WaterSample then
			local P = Face.Points
			local X = math.round((Tile.MinX + (P[1].X + P[2].X + P[3].X) / 3) * 1000000) / 1000000
			local Z = math.round((Tile.MinZ + (P[1].Z + P[2].Z + P[3].Z) / 3) * 1000000) / 1000000
			if X >= Grid.MinX and Z >= Grid.MinZ and X <= Grid.MinX + (Grid.Width - 1) * Grid.Spacing
				and Z <= Grid.MinZ + (Grid.Height - 1) * Grid.Spacing then
				local _, Color = WaterSample(Grid, X, Z, true)
				if Color ~= -1 then Body[string.format("%.6f:%.6f", X, Z)] = {X = X, Z = Z, Color = Color} end
			end
		end
		local Left = math.max(0, math.ceil((Tile.MinX + Face.MinX - Grid.MinX) / Grid.Spacing))
		local Right = math.min(Grid.Width - 1, math.floor((Tile.MinX + Face.MaxX - Grid.MinX) / Grid.Spacing))
		local Top = math.max(0, math.ceil((Tile.MinZ + Face.MinZ - Grid.MinZ) / Grid.Spacing))
		local Bottom = math.min(Grid.Height - 1, math.floor((Tile.MinZ + Face.MaxZ - Grid.MinZ) / Grid.Spacing))
		for Row = Top, Bottom do
			for Column = Left, Right do
				local Index = Row * Grid.Width + Column + 1
				if Appearance.Classes[Index] == 80 and Appearance.Rgb[Index] ~= -1 then
					local X, Z = Grid.MinX + Column * Grid.Spacing, Grid.MinZ + Row * Grid.Spacing
					if Lookup.Contains(Face, X - Tile.MinX, Z - Tile.MinZ) then
						local Key = string.format("%.6f:%.6f", X, Z)
						local Previous = Body[Key]
						assert(not Previous or Previous.Color == Appearance.Rgb[Index], "Inconsistent lake imagery halo")
						Body[Key] = Previous or {X = X, Z = Z, Color = Appearance.Rgb[Index]}
					end
				end
				Operations += 1
				if Operations % 128 == 0 then Checkpoint() end
			end
		end
		Checkpoint()
	end
end

local function Before(A, B)
	return A.X < B.X or (A.X == B.X and A.Z < B.Z)
end

local function Tree(Points, Depth, Checkpoint)
	if #Points == 0 then return nil end
	local Axis = if Depth % 2 == 0 then "X" else "Z"
	table.sort(Points, function(A, B) return A[Axis] < B[Axis] or (A[Axis] == B[Axis] and Before(A, B)) end)
	Checkpoint()
	local Middle = math.ceil(#Points / 2)
	local Left, Right = {}, {}
	for Index, Point in Points do
		if Index < Middle then table.insert(Left, Point) elseif Index > Middle then table.insert(Right, Point) end
	end
	return {Point = Points[Middle], Axis = Axis,
		Left = Tree(Left, Depth + 1, Checkpoint), Right = Tree(Right, Depth + 1, Checkpoint)}
end

function Lookup.Build(Seeds, Checkpoint)
	local Trees = {}
	for BodyIndex, Body in Seeds do
		local Points = {}
		for _, Point in Body do table.insert(Points, Point) end
		Trees[BodyIndex] = Tree(Points, 0, Checkpoint)
	end
	return Trees
end

function Lookup.Sample(Trees, BodyIndex, X, Z)
	local Root = Trees and (Trees[BodyIndex] or Trees[tostring(BodyIndex)])
	if not Root then return -1 end
	local Nearest = {}
	local function Visit(Node)
		if not Node then return end
		local Point = Node.Point
		local Distance = (Point.X - X) ^ 2 + (Point.Z - Z) ^ 2
		table.insert(Nearest, {Point = Point, Distance = Distance})
		table.sort(Nearest, function(A, B)
			return A.Distance < B.Distance or (A.Distance == B.Distance and Before(A.Point, B.Point))
		end)
		if #Nearest > 3 then table.remove(Nearest) end
		local Delta = (if Node.Axis == "X" then X else Z) - Point[Node.Axis]
		Visit(if Delta <= 0 then Node.Left else Node.Right)
		if #Nearest < 3 or Delta * Delta <= Nearest[#Nearest].Distance then
			Visit(if Delta <= 0 then Node.Right else Node.Left)
		end
	end
	Visit(Root)
	if Nearest[1].Distance == 0 then return Nearest[1].Point.Color end
	local Red, Green, Blue, Total = 0, 0, 0, 0
	for _, Entry in Nearest do
		local Weight, Color = 1 / Entry.Distance, Entry.Point.Color
		Total += Weight
		Red += math.floor(Color / 65536) * Weight
		Green += math.floor(Color / 256) % 256 * Weight
		Blue += Color % 256 * Weight
	end
	return Rules.Pack(Red / Total, Green / Total, Blue / Total)
end

return table.freeze(Lookup)
