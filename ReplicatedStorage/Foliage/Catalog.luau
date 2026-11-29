--!strict
local Temperate = table.freeze({Path = {"Trees", "Temperate"},
	Variants = {"Temperate_1", "Temperate_2", "Temperate_3", "Temperate_4", "Temperate_5"}, GroundPart = "Wood"})
return table.freeze({
	Version = "pine-canopy-v1",
	Species = table.freeze({
		Pine = table.freeze({Path = {"Trees", "Pine"},
			Variants = {"Pine_1_Outer", "Pine_2_Outer", "Pine_3_Outer", "Pine_4_Outer", "Pine_5_Outer"},
			InnerVariants = {"Pine_1_Inner", "Pine_2_Inner", "Pine_3_Inner", "Pine_4_Inner", "Pine_5_Inner"},
			GroundPart = "Wood", GroundAtPivot = true, InheritGroundColor = false}),
		Temperate = Temperate,
		GenericTree = Temperate, -- Existing biome/world revisions use this species ID.
	}),
})
