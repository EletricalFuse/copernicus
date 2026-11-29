--!strict

local MaterialRules = {
	Order = table.freeze({"Grass", "Rock", "Snow", "Water", "Sand"}),
	Materials = table.freeze({
		Grass = "Grass",
		Rock  = "Rock",
		Snow  = "Snow",
		Water = "SmoothPlastic",
		Sand  = "Sand",
	}),
}

return table.freeze(MaterialRules)
