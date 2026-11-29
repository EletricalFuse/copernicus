--!strict
local Transport = {PartCharacters = 60000}

-- Shared final triangles plus small per-candidate index lists, instead of
-- repeating full coordinates for every density layer.
function Transport.PackGround(Grounds, Checkpoint)
	local Triangles, References, Ids, Cached = {}, {}, {}, {}
	for Index, Ground in Grounds do
		local List = {}
		for _, Triangle in Ground do
			local Id = Cached[Triangle]
			if not Id then
				local Key = table.concat(Triangle, ",")
				Id = Ids[Key]
				if not Id then Id = #Triangles + 1; Triangles[Id] = Triangle; Ids[Key] = Id end
				Cached[Triangle] = Id
			end
			table.insert(List, Id)
		end
		References[Index] = List
		if Checkpoint and Index % 32 == 0 then Checkpoint() end
	end
	return {Schema = 2, Triangles = Triangles, References = References}
end

function Transport.GroundFor(Payload, Index)
	if Payload.Schema ~= 2 then return Payload[Index] end
	local References = Payload.References[Index]
	if not References then return nil end
	local Ground = {}
	for _, Id in References do
		local Triangle = Payload.Triangles[Id]
		if not Triangle then return nil end
		table.insert(Ground, Triangle)
	end
	return Ground
end

-- Numeric grounding JSON is ASCII. Each part stays well below StringValue's limit.
function Transport.Split(Payload: string): {string}
	local Parts = {}
	for Start = 1, #Payload, Transport.PartCharacters do
		table.insert(Parts, string.sub(Payload, Start, Start + Transport.PartCharacters - 1))
	end
	return Parts
end

function Transport.Write(Name: string, Payload: string)
	local Folder = Instance.new("Folder")
	Folder.Name = Name
	local Parts = Transport.Split(Payload)
	Folder:SetAttribute("TransportVersion", 1)
	Folder:SetAttribute("Parts", #Parts)
	Folder:SetAttribute("Characters", #Payload)
	for Index, Value in Parts do
		local Part = Instance.new("StringValue")
		Part.Name = "Part_" .. Index
		Part.Value = Value
		Part.Parent = Folder
	end
	return Folder
end

-- Replication can deliver attributes, children and values in any order.
-- Return nil until the complete payload is available; callers cache only success.
function Transport.Read(Source): string?
	if Source:IsA("StringValue") then
		return if Source.Value ~= "" then Source.Value else nil
	end
	if not Source:IsA("Folder") or Source:GetAttribute("TransportVersion") ~= 1 then return nil end
	local Count, Characters = Source:GetAttribute("Parts"), Source:GetAttribute("Characters")
	if type(Count) ~= "number" or type(Characters) ~= "number" then return nil end
	if Characters < 1 or Characters % 1 ~= 0 or Count ~= math.ceil(Characters / Transport.PartCharacters) then return nil end
	local Parts = {}
	for Index = 1, Count do
		local Part = Source:FindFirstChild("Part_" .. Index)
		local Expected = math.min(Transport.PartCharacters, Characters - (Index - 1) * Transport.PartCharacters)
		if not Part or not Part:IsA("StringValue") or #Part.Value ~= Expected then return nil end
		Parts[Index] = Part.Value
	end
	return table.concat(Parts)
end

return Transport
