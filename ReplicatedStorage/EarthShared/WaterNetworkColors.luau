--!strict
local Lookup = require(script.Parent.WaterColorLookup)
local Rules = require(script.Parent.AppearanceRules)
local Network = {}
local Neutral = 0x39788C

-- Bounds only select candidates; the original exact tests determine contacts.
-- Keep input ordinals so overlapping lakes and equal intervals retain their ties.
local function BuildFaceIndex(Faces, Checkpoint)
	local function Build(Ids)
		if #Ids == 0 then return nil end
		local Node = {MinX = math.huge, MaxX = -math.huge, MinZ = math.huge, MaxZ = -math.huge}
		for Offset, Id in Ids do
			local Face = Faces[Id]
			Node.MinX, Node.MaxX = math.min(Node.MinX, Face.MinX), math.max(Node.MaxX, Face.MaxX)
			Node.MinZ, Node.MaxZ = math.min(Node.MinZ, Face.MinZ), math.max(Node.MaxZ, Face.MaxZ)
			if Offset % 128 == 0 then Checkpoint() end
		end
		if #Ids <= 8 then Node.Ids = Ids; return Node end
		local XAxis = Node.MaxX - Node.MinX >= Node.MaxZ - Node.MinZ
		table.sort(Ids, function(A, B)
			local P, Q = Faces[A], Faces[B]
			local PC = if XAxis then P.MinX + P.MaxX else P.MinZ + P.MaxZ
			local QC = if XAxis then Q.MinX + Q.MaxX else Q.MinZ + Q.MaxZ
			return PC < QC or (PC == QC and A < B)
		end)
		Checkpoint()
		local Middle = math.floor(#Ids / 2)
		Node.Left = Build(table.move(Ids, 1, Middle, 1, {}))
		Node.Right = Build(table.move(Ids, Middle + 1, #Ids, 1, {}))
		return Node
	end
	local Ids = table.create(#Faces)
	for Id = 1, #Faces do Ids[Id] = Id end
	return {Root = Build(Ids), Faces = Faces}
end

local function QueryFaces(Index, MinX, MaxX, MinZ, MaxZ)
	local Ids = {}
	local function Overlaps(Node)
		return Node.MaxX >= MinX and Node.MinX <= MaxX and Node.MaxZ >= MinZ and Node.MinZ <= MaxZ
	end
	local function Visit(Node)
		if not Node or not Overlaps(Node) then return end
		if Node.Ids then
			for _, Id in Node.Ids do if Overlaps(Index.Faces[Id]) then table.insert(Ids, Id) end end
		else Visit(Node.Left); Visit(Node.Right) end
	end
	Visit(Index.Root)
	table.sort(Ids)
	local Faces = table.create(#Ids)
	for Offset, Id in Ids do Faces[Offset] = Index.Faces[Id] end
	return Faces
end

local function Channels(Color)
	return math.floor(Color / 65536), math.floor(Color / 256) % 256, Color % 256
end

-- Clip the source centerline against a lake triangle. Width/proximity alone
-- does not establish a connection; hidden tunnel edges are never tested here.
local function Contact(Face, A, B)
	if math.max(A[2], B[2]) < Face.MinX or math.min(A[2], B[2]) > Face.MaxX
		or math.max(A[3], B[3]) < Face.MinZ or math.min(A[3], B[3]) > Face.MaxZ then return nil end
	local Lo, Hi = 0, 1
	for Index, P in Face.Points do
		local Q = Face.Points[Index % 3 + 1]
		local DX, DZ = Q.X - P.X, Q.Z - P.Z
		local Before = DX * (A[3] - P.Z) - DZ * (A[2] - P.X)
		local Change = DX * (B[3] - A[3]) - DZ * (B[2] - A[2])
		if math.abs(Change) < 1e-12 then
			if Before < 0 then return nil end
		elseif Change > 0 then Lo = math.max(Lo, -Before / Change)
		else Hi = math.min(Hi, -Before / Change) end
		if Lo > Hi then return nil end
	end
	return if Hi - Lo > 1e-8 then {Lo, Hi} else nil
end

function Network.Build(Layer, Seeds, Confidence, Faces, LakeColors, Checkpoint)
	Checkpoint()
	local FaceIndex = BuildFaceIndex(Faces or {}, Checkpoint)
	local TrustedLakeColors = {}
	for Body, Tree in LakeColors do
		if not Tree.InheritedFromNetwork then TrustedLakeColors[Body] = Tree end
	end
	local Nodes, Adjacent, Sources, Contacts = table.clone(Layer.Nodes), {}, {}, {}
	local function AddNode(Node)
		assert(#Nodes < (if Layer.RadiusMeters == 20000 then 131072 elseif Layer.RadiusMeters == 10000 then 32768 else 16384), "Water color contact graph exceeds prototype budget")
		table.insert(Nodes, Node)
		return #Nodes
	end
	local function Join(A, B, Length)
		Adjacent[A] = Adjacent[A] or {}; Adjacent[B] = Adjacent[B] or {}
		table.insert(Adjacent[A], {B, Length}); table.insert(Adjacent[B], {A, Length})
	end
	for Index = 1, Layer.VisibleNodeCount or #Layer.Nodes do
		local Node = Nodes[Index]
		if Seeds[Index] then Sources[Index] = {Color = Seeds[Index], Confidence = Confidence[Index] or 1} end
		-- Slightly wider than BodyAt's tolerance avoids excluding rounded boundaries.
		local Body = Lookup.BodyAt(QueryFaces(FaceIndex, Node[2] - 0.00002, Node[2] + 0.00002,
			Node[3] - 0.00002, Node[3] + 0.00002), Node[2], Node[3])
		local Color = Lookup.Sample(TrustedLakeColors, Body, Node[2], Node[3])
		if Color ~= -1 and not Sources[Index] then Sources[Index] = {Color = Color, Confidence = 0.85} end
		if Index % 64 == 0 then Checkpoint() end
	end
	for EdgeIndex, Edge in Layer.Edges do
		local A, B = Nodes[Edge[1]], Nodes[Edge[2]]
		local Length = math.sqrt((B[2] - A[2]) ^ 2 + (B[3] - A[3]) ^ 2)
		local Bodies, Stops = {}, {{Index = Edge[1], T = 0}, {Index = Edge[2], T = 1}}
		for _, Face in QueryFaces(FaceIndex, math.min(A[2], B[2]), math.max(A[2], B[2]),
			math.min(A[3], B[3]), math.max(A[3], B[3])) do
			local Interval = Contact(Face, A, B)
			if Interval then
				local Previous = Bodies[Face.BodyIndex]
				if not Previous or Interval[2] - Interval[1] > Previous[2] - Previous[1] then Bodies[Face.BodyIndex] = Interval end
			end
		end
		local BodyIds = {}; for Body in Bodies do table.insert(BodyIds, Body) end; table.sort(BodyIds)
		for _, Body in BodyIds do
			local Interval = Bodies[Body]
			local T = (Interval[1] + Interval[2]) / 2
			local X, Z = A[2] + (B[2] - A[2]) * T, A[3] + (B[3] - A[3]) * T
			local Index = AddNode({"contact", X, Z})
			table.insert(Stops, {Index = Index, T = T})
			Contacts[Body] = Contacts[Body] or {}; table.insert(Contacts[Body], Index)
			local Color = Lookup.Sample(TrustedLakeColors, Body, X, Z)
			if Color ~= -1 then Sources[Index] = {Color = Color, Confidence = 0.85} end
		end
		table.sort(Stops, function(P, Q) return P.T < Q.T or (P.T == Q.T and P.Index < Q.Index) end)
		for Index = 2, #Stops do Join(Stops[Index - 1].Index, Stops[Index].Index, (Stops[Index].T - Stops[Index - 1].T) * Length) end
		if EdgeIndex % 32 == 0 then Checkpoint() end
	end
	for _, Link in Layer.Connections or {} do Join(Link[1], Link[2], Link[3]) end
	-- Verified contacts in the same mapped lake form one connected water body.
	-- The straight distance across that body approximates the water path length.
	for _, Entries in Contacts do
		local First = Entries[1]
		for Index = 2, #Entries do
			local A, B = Nodes[First], Nodes[Entries[Index]]
			Join(First, Entries[Index], math.sqrt((B[2] - A[2]) ^ 2 + (B[3] - A[3]) ^ 2))
		end
	end

	-- Keep the three nearest genuine sources by along-network distance.
	local Heap, Nearest = {}, {}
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
	for Index in Sources do Push({Index, 0, Index}) end
	local Operations = 0
	while #Heap > 0 do
		local Item = Pop()
		local Index, Distance, Source = Item[1], Item[2], Item[3]
		local Entries = Nearest[Index] or {}; Nearest[Index] = Entries
		local Duplicate = false; for _, Entry in Entries do if Entry[3] == Source then Duplicate = true end end
		if #Entries < 3 and not Duplicate then
			table.insert(Entries, Item)
			for _, Neighbor in Adjacent[Index] or {} do Push({Neighbor[1], Distance + Neighbor[2], Source}) end
		end
		Operations += 1; if Operations % 128 == 0 then Checkpoint() end
	end
	local Colors, Reliability = {}, {}
	local NR, NG, NB = Channels(Neutral)
	for Index = 1, #Nodes do
		local Red, Green, Blue, Total, Quality, Distance = 0, 0, 0, 0, 0, 0
		for _, Entry in Nearest[Index] or {} do
			local Source = Sources[Entry[3]]
			local Weight = Source.Confidence / (1 + Entry[2] / 250) ^ 2
			local R, G, B = Channels(Source.Color)
			Red += R * Weight; Green += G * Weight; Blue += B * Weight; Total += Weight
			Quality += Source.Confidence * Weight; Distance += Entry[2] * Weight
		end
		local Strength = if Total > 0 then math.min(0.9, Quality / Total / (1 + Distance / Total / 2500)) else 0
		Reliability[Index] = Strength
		Colors[Index] = if Total > 0 then Rules.Pack(NR * (1 - Strength) + Red / Total * Strength,
			NG * (1 - Strength) + Green / Total * Strength, NB * (1 - Strength) + Blue / Total * Strength) else Rules.PaletteColor("Water")
		if Index % 128 == 0 then Checkpoint() end
	end
	-- Missing lakes inherit once. These values never re-enter Sources or Dijkstra.
	local Result = table.clone(LakeColors)
	local Filled, InheritedBodies = 0, {}
	for Body, Entries in Contacts do
		if LakeColors[Body] then continue end
		local Red, Green, Blue, Total = 0, 0, 0, 0
		for _, Index in Entries do
			local Weight = Reliability[Index]
			if Weight < 0.2 then continue end
			local R, G, B = Channels(Colors[Index])
			Red += R * Weight; Green += G * Weight; Blue += B * Weight; Total += Weight
		end
		if Total > 0 then
			local Color = Rules.Pack(Red / Total, Green / Total, Blue / Total)
			local Node = Nodes[Entries[1]]
			local Built = Lookup.Build({[Body] = {Inherited = {X = Node[2], Z = Node[3], Color = Color}}}, Checkpoint)
			Built[Body].InheritedFromNetwork = true
			Result[Body] = Built[Body]; Filled += 1
			table.insert(InheritedBodies, Body)
		end
		Checkpoint()
	end
	local SurfaceColors = {}; for Index = 1, #Layer.Nodes do SurfaceColors[Index] = Colors[Index] end
	table.sort(InheritedBodies)
	return SurfaceColors, Result, {InheritedLakes = Filled, InheritedBodies = InheritedBodies, Confidence = Reliability}
end

return table.freeze(Network)
