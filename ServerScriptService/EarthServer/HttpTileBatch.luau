--!strict

local HttpTileBatch = {}
HttpTileBatch.__index = HttpTileBatch

local function Key(Column, Row)
	return string.format("%d:%d", Column, Row)
end

function HttpTileBatch.New(Tiles, MaxChunks, SourceTiles)
	assert(#Tiles > 0 and #Tiles <= MaxChunks and MaxChunks <= 512, "Batch plan exceeds the tile budget")
	local Packs = {}
	for _, Tile in Tiles do
		local Column, Row = math.floor(Tile.Column / 2), math.floor(Tile.Row / 2)
		local PackKey = Key(Column, Row)
		local Pack = Packs[PackKey]
		if not Pack then
			Pack = {
				Column = Column,
				Row    = Row,
				Tiles  = {},
				Count  = 0,
				State  = "Empty",
				Grids  = nil,
				Error  = nil,
			}
			Packs[PackKey] = Pack
		end
		local TileKey = Key(Tile.Column, Tile.Row)
		assert(not Pack.Tiles[TileKey], "Duplicate tile in batch plan")
		Pack.Tiles[TileKey] = Tile
		Pack.Count += 1
		assert(Pack.Count <= 4, "Batch plan exceeds 2x2 coverage")
	end

	for _, Pack in Packs do Pack.SourceTiles, Pack.SourceCount = Pack.Tiles, Pack.Count end
	if SourceTiles then
		assert(#SourceTiles <= MaxChunks, "Source batch plan exceeds tile budget")
		for _, Pack in Packs do Pack.SourceTiles, Pack.SourceCount = {}, 0 end
		for _, Tile in SourceTiles do
			local Pack = Packs[Key(math.floor(Tile.Column / 2), math.floor(Tile.Row / 2))]
			if Pack then
				local TileKey = Key(Tile.Column, Tile.Row)
				assert(not Pack.SourceTiles[TileKey], "Duplicate source tile")
				Pack.SourceTiles[TileKey] = Tile; Pack.SourceCount += 1
			end
		end
		for _, Pack in Packs do
			assert(Pack.SourceCount <= 4, "Invalid source pack coverage")
			for TileKey in Pack.Tiles do assert(Pack.SourceTiles[TileKey], "Requested tile missing from source plan") end
		end
	end
	return setmetatable({Packs = Packs}, HttpTileBatch)
end

function HttpTileBatch:Get(Tile, DatasetId, Fetch, ValidateGrid, Checkpoint)
	Checkpoint()
	local Pack = self.Packs[Key(math.floor(Tile.Column / 2), math.floor(Tile.Row / 2))]
	local TileKey = Key(Tile.Column, Tile.Row)
	assert(Pack and Pack.Tiles[TileKey] == Tile, "Tile is not in the validated batch plan")

	while Pack.State == "Loading" do
		Checkpoint(true)
	end

	if Pack.State == "Empty" then
		Pack.State = "Loading"
		local Success, Result = pcall(function()
			local Document = Fetch(string.format("/packs/2/%d/%d.json", Pack.Column, Pack.Row))
			assert(Document.Version == 1 and Document.Size == 2 and Document.Id == DatasetId,
				"Invalid tile pack version, size, or dataset")
			assert(Document.Column == Pack.Column and Document.Row == Pack.Row, "Misaligned tile pack")
			assert(type(Document.Tiles) == "table" and #Document.Tiles == Pack.SourceCount,
				"Tile pack does not cover the planned tiles")

			local Grids, Seen = {}, {}
			local Count = 0
			for Index, Entry in Document.Tiles do
				assert(type(Index) == "number" and Index % 1 == 0 and Index >= 1 and Index <= Pack.SourceCount,
					"Tile pack must contain a dense array")
				assert(type(Entry) == "table" and type(Entry.Column) == "number" and type(Entry.Row) == "number"
					and (Entry.Column == Pack.Column * 2 or Entry.Column == Pack.Column * 2 + 1)
					and (Entry.Row == Pack.Row * 2 or Entry.Row == Pack.Row * 2 + 1), "Invalid tile pack member")
				local EntryKey = Key(Entry.Column, Entry.Row)
				local Planned = Pack.Tiles[EntryKey]
				local Source = Pack.SourceTiles[EntryKey]
				assert(Source and not Seen[EntryKey], "Unplanned or duplicate tile pack member")
				Seen[EntryKey] = true
				ValidateGrid(Planned or Source, Entry.Grid)
				if Planned then Grids[EntryKey] = Entry.Grid; Count += 1 end
				Checkpoint()
			end
			assert(Count == Pack.Count, "Incomplete tile pack")
			return Grids
		end)

		if Success then
			Pack.Grids = Result
			Pack.State = "Ready"
		else
			Pack.Error = tostring(Result)
			Pack.State = "Failed"
		end
	end

	if Pack.State == "Failed" then
		error(Pack.Error, 0)
	end

	Checkpoint()
	local Grid = Pack.Grids[TileKey]
	assert(Grid, "Batch tile has already been consumed")
	Pack.Grids[TileKey] = nil
	return Grid
end

return HttpTileBatch
