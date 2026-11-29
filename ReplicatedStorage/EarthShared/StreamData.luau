--!strict
local Appearance = require(script.Parent.SurfaceAppearance)
local WaterColors = require(script.Parent.WaterColorLookup)
local Rules = require(script.Parent.AppearanceRules)
local Streams = {}

function Streams.Validate(Layer, Settings)
	assert(Layer.Version == 2 and Layer.Generator == "stream-ribbon-v2", "Unknown stream layer")
	assert(Layer.Id == Settings.StreamLayerId, "Stream source identity differs from the configured cache identity")
	local Radius = Settings.RegionRadiusMeters
	assert((Radius == 2000 or Radius == 5000 or Radius == 10000 or Radius == 20000) and Settings.Latitude == 46.498 and Settings.Longitude == 7.727
		and Settings.Latitude == Layer.Latitude and Settings.Longitude == Layer.Longitude
		and Layer.RadiusMeters == Radius, "Stream prototype requires a matching staged Alps layer")
	local NodeBudget = if Radius == 2000 then 4096 elseif Radius == 5000 then 8192 elseif Radius == 10000 then 16384 else 65536
	local EdgeBudget = if Radius == 2000 then 2048 elseif Radius == 5000 then 8192 elseif Radius == 10000 then 16384 else 65536
	assert(#Layer.Nodes <= NodeBudget and #Layer.Edges + #Layer.Connections <= EdgeBudget, "Stream source exceeds prototype budgets")
	assert(type(Layer.VisibleNodeCount) == "number" and Layer.VisibleNodeCount % 1 == 0
		and Layer.VisibleNodeCount >= 0 and Layer.VisibleNodeCount <= #Layer.Nodes, "Invalid visible stream node count")
	for _, Node in Layer.Nodes do
		assert(type(Node[1]) == "string" and type(Node[2]) == "number" and type(Node[3]) == "number"
			and math.abs(Node[2]) <= Radius + 0.001 and math.abs(Node[3]) <= Radius + 0.001, "Invalid stream node")
	end
	for _, Edge in Layer.Edges do
		assert(Layer.Nodes[Edge[1]] and Layer.Nodes[Edge[2]] and Edge[1] ~= Edge[2]
			and Edge[3] >= 2 and Edge[3] <= 100, "Invalid stream edge")
	end
	for _, Connection in Layer.Connections do
		assert(Layer.Nodes[Connection[1]] and Layer.Nodes[Connection[2]] and Connection[1] ~= Connection[2]
			and type(Connection[3]) == "number" and Connection[3] > 0 and Connection[3] < math.huge,
			"Invalid underground stream connection")
	end
end

function Streams.ForTile(Layer, Tile, NodeColors, Candidates)
	local Result = {}
	for _, Edge in Candidates or Layer.Edges do
		local A, B = Layer.Nodes[Edge[1]], Layer.Nodes[Edge[2]]
		local Radius = Edge[3] * (if Edge[5] then 1.5 else 1) / 2
		if math.max(A[2], B[2]) + Radius >= Tile.MinX and math.min(A[2], B[2]) - Radius <= Tile.MinX + Tile.Size
			and math.max(A[3], B[3]) + Radius >= Tile.MinZ and math.min(A[3], B[3]) - Radius <= Tile.MinZ + Tile.Size then
			local Steps = if Edge[5] then math.max(1, math.ceil(math.sqrt((B[2] - A[2]) ^ 2 + (B[3] - A[3]) ^ 2) / 40)) else 1
			local ColorA = if NodeColors then NodeColors[Edge[1]] else -1
			local ColorB = if NodeColors then NodeColors[Edge[2]] else -1
			local function Point(T)
				local X, Z = A[2] + (B[2] - A[2]) * T, A[3] + (B[3] - A[3]) * T
				-- World coordinates keep widths identical across tiles and shared OSM nodes.
				local Factor = if Edge[5] then 1.25 + 0.25 * math.clamp(math.noise(X / 100, Z / 100, 17) * 2, -1, 1) else 1
				local Color = -1
				if ColorA ~= -1 and ColorB ~= -1 then
					Color = Rules.Pack(math.floor(ColorA / 65536) * (1 - T) + math.floor(ColorB / 65536) * T,
						math.floor(ColorA / 256) % 256 * (1 - T) + math.floor(ColorB / 256) % 256 * T,
						ColorA % 256 * (1 - T) + ColorB % 256 * T)
				end
				return X, Z, Edge[3] * Factor, Color
			end
			for Step = 1, Steps do
				local AX, AZ, WA, CA = Point((Step - 1) / Steps)
				local BX, BZ, WB, CB = Point(Step / Steps)
				table.insert(Result, {AX, AZ, BX, BZ, math.max(WA, WB), CA, CB, WA, WB})
			end
		end
	end
	return Result
end

-- Exact equivalent of #ForTile > 0 for a validated, uniform tile plan.
-- Visit the visible edges once; do not construct jittered/interpolated ribbons.
-- Optionally retain the matching edge references in original source order.
-- Empty lists distinguish tiles without streams from an uncached full scan.
function Streams.PresenceForTiles(Layer, Tiles, Checkpoint, RetainCandidates)
	local Presence, Columns = {}, {}
	local Candidates = if RetainCandidates then {} else nil
	if #Tiles == 0 then return Presence, Candidates end
	local Size = Tiles[1].Size
	local MinColumn, MaxColumn, MinRow, MaxRow = math.huge, -math.huge, math.huge, -math.huge
	for _, Tile in Tiles do
		assert(Tile.Size == Size and Size > 0 and Tile.MinX % Size == 0 and Tile.MinZ % Size == 0,
			"Stream presence requires aligned uniform tiles")
		local Column, Row = Tile.MinX / Size, Tile.MinZ / Size
		Columns[Column] = Columns[Column] or {}
		assert(not Columns[Column][Row], "Duplicate stream presence tile")
		Columns[Column][Row] = Tile
		if Candidates then Candidates[Tile] = {} end
		MinColumn, MaxColumn = math.min(MinColumn, Column), math.max(MaxColumn, Column)
		MinRow, MaxRow = math.min(MinRow, Row), math.max(MaxRow, Row)
	end
	Checkpoint()
	for Index, Edge in Layer.Edges do
		local A, B = Layer.Nodes[Edge[1]], Layer.Nodes[Edge[2]]
		local Radius = Edge[3] * (if Edge[5] then 1.5 else 1) / 2
		local MinX, MaxX = math.min(A[2], B[2]) - Radius, math.max(A[2], B[2]) + Radius
		local MinZ, MaxZ = math.min(A[3], B[3]) - Radius, math.max(A[3], B[3]) + Radius
		-- Extra cells conservatively cover exact borders and rounding. The final
		-- inclusive predicate is identical to ForTile's candidate selection.
		for Column = math.max(MinColumn, math.floor(MinX / Size) - 1), math.min(MaxColumn, math.floor(MaxX / Size) + 1) do
			local Rows = Columns[Column]
			if Rows then
				for Row = math.max(MinRow, math.floor(MinZ / Size) - 1), math.min(MaxRow, math.floor(MaxZ / Size) + 1) do
					local Tile = Rows[Row]
					if Tile and (Candidates or not Presence[Tile]) and MaxX >= Tile.MinX and MinX <= Tile.MinX + Size
						and MaxZ >= Tile.MinZ and MinZ <= Tile.MinZ + Size then
						Presence[Tile] = true
						if Candidates then table.insert(Candidates[Tile], Edge) end
					end
				end
			end
		end
		if Index % 128 == 0 then Checkpoint() end
	end
	Checkpoint()
	return Presence, Candidates
end

function Streams.Collect(Layer, Seeds, Grid, Checkpoint, Confidence)
	for Index, Node in Layer.Nodes do
		if Index > (Layer.VisibleNodeCount or #Layer.Nodes) then break end
		local X, Z = Node[2], Node[3]
		if X >= Grid.MinX and X <= Grid.MinX + (Grid.Width - 1) * Grid.Spacing
			and Z >= Grid.MinZ and Z <= Grid.MinZ + (Grid.Height - 1) * Grid.Spacing then
			local Class, Color, Coverage = Appearance.Sample(Grid, X, Z, true)
			if Color ~= -1 then
				Seeds[Index] = Color
				if Confidence then Confidence[Index] = (Coverage or 1) * (if Class == 80 then 1 else 0.5) end
			end
		end
		if Index % 64 == 0 then Checkpoint() end
	end
end

-- Multi-source shortest paths carry fallback colors along connected OSM nodes.
function Streams.Colors(Layer, Seeds, LakeFaces, LakeColors, Checkpoint)
	local Adjacent, Distances, Owners, Result, Visited = {}, {}, {}, {}, {}
	local Heap = {}
	local function Less(A, B)
		return A[2] < B[2] or (A[2] == B[2] and (A[3] < B[3] or (A[3] == B[3] and A[1] < B[1])))
	end
	local function Push(Item)
		local Index = #Heap + 1
		while Index > 1 do
			local Parent = math.floor(Index / 2)
			if not Less(Item, Heap[Parent]) then break end
			Heap[Index], Index = Heap[Parent], Parent
		end
		Heap[Index] = Item
	end
	local function Pop()
		local First, Last = Heap[1], table.remove(Heap)
		if #Heap > 0 then
			local Index = 1
			while Index * 2 <= #Heap do
				local Child = Index * 2
				if Child < #Heap and Less(Heap[Child + 1], Heap[Child]) then Child += 1 end
				if not Less(Heap[Child], Last) then break end
				Heap[Index], Index = Heap[Child], Child
			end
			Heap[Index] = Last
		end
		return First
	end
	for Index, Node in Layer.Nodes do
		Adjacent[Index] = {}
		local Body = if Index <= (Layer.VisibleNodeCount or #Layer.Nodes) then WaterColors.BodyAt(LakeFaces, Node[2], Node[3]) else nil
		local LakeColor = WaterColors.Sample(LakeColors, Body, Node[2], Node[3])
		local Color = Seeds[Index] or (if LakeColor ~= -1 then LakeColor else nil)
		if Color then
			Distances[Index], Owners[Index], Result[Index] = 0, Index, Color
			Push({Index, 0, Index})
		end
		if Index % 64 == 0 then Checkpoint() end
	end
	for _, Edge in Layer.Edges do
		local A, B = Layer.Nodes[Edge[1]], Layer.Nodes[Edge[2]]
		local Length = math.sqrt((A[2] - B[2]) ^ 2 + (A[3] - B[3]) ^ 2)
		table.insert(Adjacent[Edge[1]], {Edge[2], Length})
		table.insert(Adjacent[Edge[2]], {Edge[1], Length})
	end
	-- Mapped tunnels and culverts connect colors but never become surface ribbons.
	for _, Connection in Layer.Connections or {} do
		table.insert(Adjacent[Connection[1]], {Connection[2], Connection[3]})
		table.insert(Adjacent[Connection[2]], {Connection[1], Connection[3]})
	end
	while #Heap > 0 do
		local Item = Pop()
		local Best, Distance = Item[1], Item[2]
		if Visited[Best] or Distance ~= Distances[Best] or Item[3] ~= Owners[Best] then continue end
		Visited[Best] = true
		for _, Neighbor in Adjacent[Best] do
			local Index, NewDistance = Neighbor[1], Distance + Neighbor[2]
			if not Visited[Index] and (Distances[Index] == nil or NewDistance < Distances[Index]
				or (NewDistance == Distances[Index] and Owners[Best] < Owners[Index])) then
				Distances[Index], Owners[Index], Result[Index] = NewDistance, Owners[Best], Result[Best]
				Push({Index, NewDistance, Owners[Best]})
			end
		end
		Checkpoint()
	end
	for Index = 1, #Layer.Nodes do Result[Index] = Result[Index] or Rules.PaletteColor("Water") end
	return Result
end

function Streams.Near(Segments, X, Z, Margin)
	for _, S in Segments or {} do
		local DX, DZ = S[3] - S[1], S[4] - S[2]
		local Fraction = math.clamp(((X - S[1]) * DX + (Z - S[2]) * DZ) / (DX * DX + DZ * DZ), 0, 1)
		local Width = (S[8] or S[5]) * (1 - Fraction) + (S[9] or S[5]) * Fraction
		if (X - S[1] - DX * Fraction) ^ 2 + (Z - S[2] - DZ * Fraction) ^ 2 <= (Width / 2 + Margin) ^ 2 then return true end
	end
	return false
end

-- Conservative world-coordinate buckets; the final test retains tapered widths.
function Streams.NearIndex(Segments, Margin, Checkpoint)
 local Cell, Buckets = 120, {}
 for Index, S in Segments or {} do
  local Radius = math.max(S[5], S[8] or S[5], S[9] or S[5]) / 2 + Margin
  for Row = math.floor((math.min(S[2], S[4]) - Radius) / Cell), math.floor((math.max(S[2], S[4]) + Radius) / Cell) do
   for Column = math.floor((math.min(S[1], S[3]) - Radius) / Cell), math.floor((math.max(S[1], S[3]) + Radius) / Cell) do
    local Key = Column .. ":" .. Row
    Buckets[Key] = Buckets[Key] or {}; table.insert(Buckets[Key], S)
   end
  end
  if Index % 64 == 0 then Checkpoint() end
 end
 return function(X, Z)
  return Streams.Near(Buckets[math.floor(X / Cell) .. ":" .. math.floor(Z / Cell)], X, Z, Margin)
 end
end

return table.freeze(Streams)
