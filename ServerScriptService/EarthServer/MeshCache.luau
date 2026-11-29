--!strict

local MeshCache = {}
MeshCache.__index = MeshCache

function MeshCache.New(Capacity: number)
	return setmetatable({
		Capacity = Capacity,
		Entries  = {} :: {[string]: any},
		Clock    = 0,
		Count    = 0,
	}, MeshCache)
end

function MeshCache:Get(Key: string)
	local Entry = self.Entries[Key]

	if not Entry then
		return nil
	end

	self.Clock += 1
	Entry.Used = self.Clock

	return Entry.Value
end

function MeshCache:Set(Key: string, Value)
	if not self.Entries[Key] and self.Count >= self.Capacity then
		local OldestKey, OldestTime = nil, math.huge

		for Candidate, Entry in self.Entries do
			if Entry.Used < OldestTime then
				OldestKey, OldestTime = Candidate, Entry.Used
			end
		end

		if OldestKey then
			self.Entries[OldestKey] = nil
			self.Count -= 1
		end
	end

	if not self.Entries[Key] then
		self.Count += 1
	end

	self.Clock += 1
	self.Entries[Key] = {
		Value = Value,
		Used  = self.Clock,
	}
end

function MeshCache:Destroy()
	table.clear(self.Entries)
	self.Count = 0
end

return MeshCache
