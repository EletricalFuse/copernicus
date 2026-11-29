--!strict

local RenderMetrics = {}

local Fields = table.freeze({
	"MeshParts", "VisualParts", "CollisionParts", "VisualTriangles", "CollisionTriangles",
	"ColliderMilliseconds", "VisualMilliseconds", "GrassParts", "RockParts", "SnowParts", "WaterParts", "SandParts",
	"StreamTriangles", "StreamParts", "StreamBuildMilliseconds",
	"StreamUploadMilliseconds", "StreamCompactMilliseconds", "StreamBakeMilliseconds", "StreamMeshPartMilliseconds",
	"VisualRemovedAttributes", "VisualCompactMilliseconds",
})

function RenderMetrics.New()
	local Metrics = {Chunks = 0}
	for _, Name in Fields do Metrics[Name] = 0 end
	return Metrics
end

function RenderMetrics.Add(Totals, Sample)
	Totals.Chunks += 1
	for _, Name in Fields do Totals[Name] += Sample[Name] or 0 end
end

function RenderMetrics.Publish(Status, Totals)
	Status:SetAttribute("RenderChunks", Totals.Chunks)
	for _, Name in Fields do Status:SetAttribute("Render" .. Name, Totals[Name]) end
end

function RenderMetrics.Format(Totals, Mode, AppearanceMode)
	return string.format(
		"[Earth] Renderer: %s | Classification: %s"
			.. "\nMeshParts: %d | Visual: %d | Colliders: %d"
			.. "\nVisual triangles: %d | Collision triangles: %d"
			.. "\nCollider build: %.1fms | Separate visuals: %.1fms (wall)"
			.. "\nMaterial parts: Grass %d | Rock %d | Snow %d"
			.. "\nWater %d | Sand %d | Shared chunk collision",
		Mode, if AppearanceMode == "Dual" then "WorldCover + slope + lake masks" else "elevation/slope + lake masks",
		Totals.MeshParts, Totals.VisualParts, Totals.CollisionParts,
		Totals.VisualTriangles, Totals.CollisionTriangles, Totals.ColliderMilliseconds, Totals.VisualMilliseconds,
		Totals.GrassParts, Totals.RockParts, Totals.SnowParts, Totals.WaterParts, Totals.SandParts
	)
end

return table.freeze(RenderMetrics)
