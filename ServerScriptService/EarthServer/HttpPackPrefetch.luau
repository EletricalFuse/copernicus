--!strict
local Prefetch = {}
Prefetch.__index = Prefetch

local function Key(Tile)
	return string.format("%d:%d", math.floor(Tile.Column / 2), math.floor(Tile.Row / 2))
end

function Prefetch.New(Tiles, Concurrency, FetchGrid, Checkpoint)
	assert(Concurrency >= 1 and Concurrency <= 4 and Concurrency % 1 == 0, "Invalid prefetch concurrency")
	local Queue, Jobs = {}, {}
	for _, Tile in Tiles do
		local Id = Key(Tile)
		if not Jobs[Id] then
			local Job = {Tile = Tile, State = "Queued"}
			Jobs[Id] = Job; table.insert(Queue, Job)
		end
	end
	local Self = setmetatable({Jobs = Jobs, Running = 0, Error = nil, Cancelled = false}, Prefetch)
	local Next = 1
	local function Active()
		assert(not Self.Cancelled and not Self.Error, Self.Error or "Water pack prefetch cancelled")
	end
	local function Step(ForceYield, OnYield, Limit)
		Active(); Checkpoint(ForceYield, OnYield, Limit); Active()
	end
	for _ = 1, math.min(Concurrency, #Queue) do
		Self.Running += 1
		task.spawn(function()
			local Success, Failure = pcall(function()
				while not Self.Cancelled and not Self.Error do
					local Job = Queue[Next]
					if not Job then break end
					Next += 1; Job.State = "Loading"
					local Grid = FetchGrid(Job.Tile, Step)
					Active()
					Job.Grid, Job.State = Grid, "Ready"
				end
			end)
			if not Success and not Self.Cancelled and not Self.Error then Self.Error = tostring(Failure) end
			Self.Running -= 1
		end)
	end
	return Self
end

function Prefetch:Wait(Tile, Checkpoint)
	local Job = assert(self.Jobs[Key(Tile)], "Tile missing from water pack prefetch")
	while true do
		if self.Error then error(self.Error, 0) end
		assert(not self.Cancelled, "Water pack prefetch cancelled")
		if Job.State == "Ready" then break end
		Checkpoint(true)
	end
	-- The pack fetch consumes one representative tile; its remaining members
	-- stay in the validated batch cache until the ordered consumer takes them.
	if Job.Tile == Tile then
		local Grid = assert(Job.Grid, "Prefetched representative already consumed")
		Job.Grid = nil
		return Grid
	end
	return nil
end

function Prefetch:Cancel()
	self.Cancelled = true
	for _, Job in self.Jobs do Job.Grid = nil end
end

return table.freeze(Prefetch)
