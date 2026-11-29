--!strict
local Build = require(script.Parent.BuildProfiler)
local Compute = require(script.Parent.ComputeProfiler)
local Summary = {}

function Summary.Format(Status, Settings, Grid, Provider, Render, BuildTotals, ComputeTotals, Plants)
	local function A(Name) return Status:GetAttribute(Name) or 0 end
	local Lines = {
		string.format("[Earth] Ready #%d | %.1fkm | mesh/DEM %g/%gm | %.2fx", A("Generation"), Settings.RegionRadiusMeters / 1000, Settings.SampleSpacingMeters, Grid.Spacing, Settings.ElevationExaggeration)
			.. (if (Settings.SourceRegionRadiusMeters or 0) > Settings.RegionRadiusMeters then string.format(" | source %.0fkm", Settings.SourceRegionRadiusMeters / 1000) else ""),
		string.format("%s/%s | %s | batch %dx%d | collision %s", Settings.Mesher, if Settings.Executor == "Actors" then string.format("Actors(%d)", Settings.WorkerCount) else Settings.Executor, Settings.RenderMode, Settings.TileBatchSize, Settings.TileBatchSize, Settings.CollisionFidelity),
		string.format("Chunks %d | HTTP %d | %.1fKiB | elapsed %.2fs | memory %.1fMB", A("ReadyChunks"), A("HttpRequests"), A("DownloadBytes") / 1024, A("ElapsedSeconds"), A("ServerMemoryMb")),
		string.format("Compute %.2fs | build %.2fs | fetch %.2fs | budgets %.1f/%.1fms", A("ComputeMilliseconds") / 1000, A("BuildMilliseconds") / 1000, A("FetchMilliseconds") / 1000, Settings.ComputeBudgetMilliseconds, Settings.BudgetMilliseconds),
		string.format("Triangles surface/water %d/%d | visual/collision %d/%d", A("SurfaceTriangles"), A("WaterTriangles"), Render.VisualTriangles, Render.CollisionTriangles),
		string.format("Parts %d = %d visual + %d collider | G/R/S/W/Sand %d/%d/%d/%d/%d", Render.MeshParts, Render.VisualParts, Render.CollisionParts, Render.GrassParts, Render.RockParts, Render.SnowParts, Render.WaterParts, Render.SandParts),
		string.format("Collider/visual build %.1f/%.1fms (wall)", Render.ColliderMilliseconds, Render.VisualMilliseconds),
	}
	if Settings.Provider == "Http" and Settings.TileServiceMode == "OnDemand" then
		table.insert(Lines, string.format("%s | %.6f,%.6f | %s | request prep %.2fs", Grid.Provider, Grid.Latitude, Grid.Longitude, Grid.VerticalDatum, (Provider.PreparationMilliseconds or 0) / 1000))
		if Grid.FallbackReason ~= "" then table.insert(Lines, "Source fallback: " .. Grid.FallbackReason) end
	end
	if A("WaterPreparationTotalMilliseconds") > 0 then
		table.insert(Lines, string.format("Water prep %.2fs | fetch %.2f | samples %.2f | network %.2f (wall)",
			A("WaterPreparationTotalMilliseconds") / 1000, A("WaterPreparationFetchMilliseconds") / 1000,
			A("WaterPreparationSampleMilliseconds") / 1000, A("WaterPreparationNetworkMilliseconds") / 1000))
	end
	if Grid.Water then table.insert(Lines, string.format("Lakes %d | omitted %d | shoreline %gm | solid; DEM-derived levels", #Grid.Water.Bodies, #Grid.Water.Skipped, Settings.ShorelineBlendMeters)) end
	if Grid.Appearance then
		local T = Grid.Appearance
		table.insert(Lines, string.format("Dual | WorldCover/Sentinel-2 2021 | cached source prep %.2fs", T.PreparationMilliseconds / 1000))
		table.insert(Lines, string.format("Coverage land/RGB %.1f/%.1f%% | imagery/palette %d/%d", T.LandCoverValidSamples / T.SampleCount * 100, T.ImageryValidSamples / T.SampleCount * 100, A("AppearanceImageryFaces"), A("AppearancePaletteFaces")))
		table.insert(Lines, string.format("Class fallback %d | water RGB/fill/blue %d/%d/%d", A("AppearanceClassFallbackFaces"), A("AppearanceWaterImageryFaces"), A("AppearanceWaterInterpolatedFaces"), A("AppearanceWaterPaletteFaces")))
	end
	if Plants then table.insert(Lines, string.format("Foliage %s 1/2/4/8x %d/%d/%d/%d | %.0fKiB | plan %.2fs", if Settings.FoliageForestRegion then "baseline" else Plants.Biome, A("FoliageCandidates1x"), A("FoliageCandidates2x"), A("FoliageCandidates4x"), A("FoliageCandidates8x"), A("FoliageDataBytes") / 1024, Plants.Milliseconds / 1000)) end
	if Grid.WorldRevision and Settings.StreamMode ~= "Prototype" then table.insert(Lines, "World revision: " .. string.sub(Grid.WorldRevision, 1, 12)) end
	if Settings.StreamMode == "Prototype" then
		table.insert(Lines, string.format("Streams | edges %d | faces %d | parts %d | compute/build %.2f/%.2fs",
			A("StreamSegments"), A("RenderStreamTriangles"), A("RenderStreamParts"),
			A("StreamComputeMilliseconds") / 1000, A("RenderStreamBuildMilliseconds") / 1000))
		if Settings.ProfileBuild then
			table.insert(Lines, string.format("Stream ms | upload %.0f | prune %.0f | bake %.0f | part %.0f (wall)",
				A("RenderStreamUploadMilliseconds"), A("RenderStreamCompactMilliseconds"),
				A("RenderStreamBakeMilliseconds"), A("RenderStreamMeshPartMilliseconds")))
		end
	end
	if (Settings.ProfileBuild or Settings.ProfileCompute) and Settings.StreamMode ~= "Prototype" then
		table.insert(Lines, "Profiles: summed chunk wall; phases exclude waits, not CPU")
	end
	if Settings.ProfileBuild then table.insert(Lines, Build.FormatCompact(BuildTotals)) end
	if Settings.ProfileCompute then table.insert(Lines, Compute.FormatCompact(ComputeTotals)) end
	return table.concat(Lines, "\010")
end

return table.freeze(Summary)
