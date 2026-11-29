--!strict

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local DebugController = {}
DebugController.__index = DebugController

function DebugController.New(Status: Instance)
	return setmetatable({
		Status      = Status,
		Gui         = nil :: ScreenGui?,
		Connections = {} :: {RBXScriptConnection},
		Destroyed   = false,
		Pending     = false,
		Hidden      = false,
	}, DebugController)
end

function DebugController:Start()
	local PlayerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	assert(not PlayerGui:FindFirstChild("EarthDebug"), "EarthDebug already exists")

	local Gui = Instance.new("ScreenGui")
	Gui.Name = "EarthDebug"
	Gui.ResetOnSpawn = false
	Gui.DisplayOrder = 10

	local Panel = Instance.new("TextLabel")
	Panel.Name = "Status"
	Panel.Position = UDim2.fromOffset(16, 64)
	Panel.Size = UDim2.fromOffset(430, 330)
	Panel.AutomaticSize = Enum.AutomaticSize.Y
	Panel.BackgroundColor3 = Color3.fromRGB(19, 29, 37)
	Panel.BackgroundTransparency = 0.12
	Panel.BorderSizePixel = 0
	Panel.TextColor3 = Color3.fromRGB(224, 235, 238)
	Panel.TextSize = 14
	Panel.Font = Enum.Font.Code
	Panel.TextXAlignment = Enum.TextXAlignment.Left
	Panel.TextYAlignment = Enum.TextYAlignment.Top
	Panel.TextWrapped = true
	Panel.Parent = Gui

	local Padding = Instance.new("UIPadding")
	Padding.PaddingTop = UDim.new(0, 12)
	Padding.PaddingLeft = UDim.new(0, 12)
	Padding.PaddingRight = UDim.new(0, 12)
	Padding.Parent = Panel

	local Corner = Instance.new("UICorner")
	Corner.CornerRadius = UDim.new(0, 8)
	Corner.Parent = Panel

	local Credit = Instance.new("TextLabel")
	Credit.Name = "WaterAttribution"
	Credit.AnchorPoint = Vector2.new(0, 1)
	Credit.Position = UDim2.new(0, 16, 1, -12)
	Credit.Size = UDim2.new(1, -32, 0, 44)
	Credit.AutomaticSize = Enum.AutomaticSize.Y
	Credit.BackgroundColor3 = Color3.fromRGB(19, 29, 37)
	Credit.BackgroundTransparency = 0.15
	Credit.BorderSizePixel = 0
	Credit.TextColor3 = Color3.fromRGB(224, 235, 238)
	Credit.TextSize = 12
	Credit.Font = Enum.Font.Code
	Credit.TextWrapped = true
	Credit.Parent = Gui

	self.Gui = Gui

	local function Update()
		if self.Destroyed then
			return
		end

		local function Value(Name, Fallback)
			local Found = self.Status:GetAttribute(Name)
			return if Found == nil then Fallback else Found
		end

		Panel.Visible = Value("ShowDebug", true) and not self.Hidden
		local Credits = {}
		for _, Name in {"WaterAttribution", "AppearanceAttribution"} do
			local Text = Value(Name, "")
			if Text ~= "" then table.insert(Credits, Text) end
		end
		Credit.Text = table.concat(Credits, "\010")
		Credit.Visible = Credit.Text ~= ""

		local ErrorText = Value("LastError", "")

		Panel.Text = string.format(
			"EARTH / ELEVATION TEST                   [F8]\010%s | %s\010%.4f, %.4f | Radius %.1f km\010Scale %.2f studs/m | Mesh %.0f m\010%s | Steepness %.2fx | Seed %d\010Chunks %d/%d | Surface triangles %d\010Compute %.1f ms | Build %.1f ms (wall)\010HTTP %d | Download %.1f KiB | Fetch %.1f s\010Server memory %.1f MB | Peak %.1f MB\010Generation %d | Elapsed %.2f s\010\010%s",
			Value("State", "Connecting"),
			Value("Executor", "Serial"),
			Value("Latitude", 0),
			Value("Longitude", 0),
			Value("RegionRadiusMeters", 0) / 1000,
			Value("StudsPerMeter", 1),
			Value("SampleSpacingMeters", 30),
			Value("Mesher", "Grid"),
			Value("ElevationExaggeration", 1),
			Value("TerrainSeed", 1),
			Value("ReadyChunks", 0),
			Value("TotalChunks", 0),
			Value("SurfaceTriangles", 0),
			Value("ComputeMilliseconds", 0),
			Value("BuildMilliseconds", 0),
			Value("HttpRequests", 0),
			Value("DownloadBytes", 0) / 1024,
			Value("FetchMilliseconds", 0) / 1000,
			Value("ServerMemoryMb", 0),
			Value("PeakServerMemoryMb", 0),
			Value("Generation", 0),
			Value("ElapsedSeconds", 0),
			if ErrorText ~= "" then ErrorText else Value("ElevationProvider", "USGS")
				.. (if Value("AppearanceMode", "Legacy") == "Dual" then " elevation. WorldCover + Sentinel-2 colors. Water: "
					else " elevation. Colors are illustrative. Water: ") .. Value("WaterMode", "None")
				.. " | Blue triangles: " .. Value("WaterTriangles", 0)
		)
		local WaterPhase = Value("WaterPreparationPhase", "Idle")
		if WaterPhase ~= "Idle" then
			Panel.Text ..= string.format("\010Water prep: %s | tiles %d/%d | %.1fs\010Fetch %.1fs | samples %.1fs | network %.1fs (wall)",
				WaterPhase, Value("WaterPreparationTilesDone", 0), Value("WaterPreparationTilesTotal", 0),
				Value("WaterPreparationTotalMilliseconds", 0) / 1000, Value("WaterPreparationFetchMilliseconds", 0) / 1000,
				Value("WaterPreparationSampleMilliseconds", 0) / 1000, Value("WaterPreparationNetworkMilliseconds", 0) / 1000)
		end
		local Plants = workspace:FindFirstChild("EarthLocalFoliage")
		if Plants then
			if Plants:GetAttribute("FoliageStress") then
				Panel.Text ..= string.format("\010Persistent stress: %s | trees/meshes %d/%d\010Triangles %d | source vertices %d\010Sources done/ready %d/%d | pending %d\010Rejected/unsupported/failures %d/%d/%d\010Current %s | batch %.1fs",
					if Plants:GetAttribute("StressPaused") then "Paused" else "Running",
					Plants:GetAttribute("StressTrees") or 0,Plants:GetAttribute("StressMeshes") or 0,
					Plants:GetAttribute("StressTriangles") or 0,Plants:GetAttribute("StressVertices") or 0,
					Plants:GetAttribute("StressJobsDone") or 0,Plants:GetAttribute("StressJobsReady") or 0,
					Plants:GetAttribute("StressPendingPayloads") or 0,Plants:GetAttribute("StressRejected") or 0,
					Plants:GetAttribute("StressUnsupported") or 0,Plants:GetAttribute("StressFailures") or 0,
					Plants:GetAttribute("StressTile") or "",(Plants:GetAttribute("StressBuildMilliseconds") or 0)/1000)
				Panel.Text ..= string.format("\010Client memory/peak %.0f/%.0f MB\010Stress frame avg/p95/max %.1f/%.1f/%.1f ms",
					Plants:GetAttribute("StressClientMemoryMb") or 0,Plants:GetAttribute("StressClientPeakMb") or 0,
					Plants:GetAttribute("StressFrameMean") or 0,Plants:GetAttribute("StressFrameP95") or 0,Plants:GetAttribute("StressFrameMax") or 0)

				if (Plants:GetAttribute("StressIssue") or "")~="" then Panel.Text ..= "\010"..Plants:GetAttribute("StressIssue") end
			end

			Panel.Text ..= string.format("\010Foliage visible/nearby %d/%d | total %d\010Nearest pine %d studs | missing/pending/rejected %d/%d/%d",
				Plants:GetAttribute("Visible") or 0, Plants:GetAttribute("Nearby") or 0, Plants:GetAttribute("Candidates") or 0,
				Plants:GetAttribute("NearestPineStuds") or -1, Plants:GetAttribute("MissingAssets") or 0,
				Plants:GetAttribute("PendingGround") or 0, Plants:GetAttribute("RejectedFootprints") or 0)
			Panel.Text ..= string.format("\010Canopy inner/outer %d/%d | budget %d\010Nearest forest patch %d studs",
				Plants:GetAttribute("InnerVisible") or 0, Plants:GetAttribute("OuterVisible") or 0,
				Plants:GetAttribute("MaxVisible") or 0, Plants:GetAttribute("NearestForestStuds") or -1)
			Panel.Text ..= string.format("\010Tree changes new/swap %d/%d | duplicates skipped %d",
				Plants:GetAttribute("CreatedThisUpdate") or 0, Plants:GetAttribute("ReplacedThisUpdate") or 0,
				Plants:GetAttribute("DuplicateCandidates") or 0)
			Panel.Text ..= string.format("\010Forest tiles %d | cells kept/culled %d/%d",Plants:GetAttribute("ForestTiles") or 0,Plants:GetAttribute("EligibleCells") or 0,Plants:GetAttribute("CulledCells") or 0)
			Panel.Text ..= string.format("\010Tree pool idle/total %d/%d | reused %d | queued %d",
				Plants:GetAttribute("PoolIdle") or 0,Plants:GetAttribute("PoolTotal") or 0,
				Plants:GetAttribute("ReusedThisUpdate") or 0,Plants:GetAttribute("QueuedTrees") or 0)
			Panel.Text ..= string.format("\010Selection wall/max slice %.1f/%.1f ms",Plants:GetAttribute("SelectionWallMilliseconds") or 0,Plants:GetAttribute("SelectionMaxSliceMilliseconds") or 0)
			Panel.Text ..= string.format("\010Mesh streaming: %s | cells/trees/meshes %d/%d/%d\010Stream queued %d | failures %d | build %.1f s",
				if Plants:GetAttribute("CanopyStreaming") then "On" else "Off",Plants:GetAttribute("StreamCells") or 0,
				Plants:GetAttribute("StreamTrees") or 0,Plants:GetAttribute("StreamMeshes") or 0,
				Plants:GetAttribute("StreamQueuedCells") or 0,Plants:GetAttribute("StreamFailures") or 0,(Plants:GetAttribute("StreamBuildMilliseconds") or 0)/1000)
			Panel.Text ..= string.format("\010Stream cache cells/meshes %d/%d | hits %d | held trees %d",
				Plants:GetAttribute("StreamCachedCells") or 0,Plants:GetAttribute("StreamCachedMeshes") or 0,
				Plants:GetAttribute("StreamCacheHits") or 0,Plants:GetAttribute("StreamHeldTrees") or 0)
			Panel.Text ..= "\010Selection cache hits: "..tostring(Plants:GetAttribute("SelectionCacheHits") or 0)
			if (Plants:GetAttribute("StreamLastIssue") or "")~="" then Panel.Text ..= "\010Stream build failed; original trees retained" end
			Panel.Text ..= string.format("\010Canopy test: %s\010Test trees/meshes %d/%d | triangles %d\010Mesh build %.1f s | baked %d/%d",
				Plants:GetAttribute("CanopyTrial") or "Trees",Plants:GetAttribute("TrialTrees") or 0,Plants:GetAttribute("TrialMeshes") or 0,
				Plants:GetAttribute("TrialTriangles") or 0,(Plants:GetAttribute("TrialBuildMilliseconds") or 0)/1000,
				Plants:GetAttribute("TrialStaticMeshes") or 0,Plants:GetAttribute("TrialMeshes") or 0)
			Panel.Text ..= "\010Background foliage: "..(if Plants:GetAttribute("TrialBackgroundPaused") then "paused" else "running")
			Panel.Text ..= string.format("\010Bake checks rejected %d",Plants:GetAttribute("TrialBakeIssues") or 0)
			Panel.Text ..= "\010Mesh source: "..(Plants:GetAttribute("TrialMeshSource") or "Baked")
			Panel.Text ..= "\010Capture cells: "..tostring(Plants:GetAttribute("TrialCapturedCells") or 0).." / "..tostring(Plants:GetAttribute("TrialScopeCells") or 1)
			local Limit=Plants:GetAttribute("TrialProbeLimit") or 0
			Panel.Text ..= "\010Mesh probe: "..(if Limit==0 then "Full batch" else tostring(Limit).." trees").." | capacity "..tostring(Plants:GetAttribute("TrialProbeCapacity") or 0)
			Panel.Text ..= "\010Probe vertices: "..tostring(Plants:GetAttribute("TrialVertices") or 0).." | variants: "..tostring(Plants:GetAttribute("TrialProbeVariants") or "")
			Panel.Text ..= string.format("\010Per mesh max tris/verts %d/%d | caps %d/%d",Plants:GetAttribute("TrialLargestMeshTriangles") or 0,Plants:GetAttribute("TrialLargestMeshVertices") or 0,Plants:GetAttribute("TrialMeshTriangleLimit") or 0,Plants:GetAttribute("TrialMeshVertexLimit") or 0)
			if (Plants:GetAttribute("TrialSourceIssue") or "")~="" then Panel.Text ..= "\010Probe switch failed; previous meshes retained" end
			Panel.Text ..= string.format("\010Frame avg/p95/max %.1f/%.1f/%.1f ms\010Frames over 50 ms %d/%d",
				Plants:GetAttribute("TrialFrameMean") or 0,Plants:GetAttribute("TrialFrameP95") or 0,Plants:GetAttribute("TrialFrameMax") or 0,
				Plants:GetAttribute("TrialSlowFrames") or 0,Plants:GetAttribute("TrialFrameSamples") or 0)
		end
	end
	local function ScheduleUpdate()
		if self.Pending then
			return
		end

		self.Pending = true

		task.defer(function()
			self.Pending = false
			Update()
		end)
	end
	local Plants = workspace:FindFirstChild("EarthLocalFoliage")
	if Plants then table.insert(self.Connections, Plants.AttributeChanged:Connect(ScheduleUpdate)) end
	table.insert(self.Connections, self.Status.AttributeChanged:Connect(ScheduleUpdate))

	table.insert(self.Connections, UserInputService.InputBegan:Connect(function(Input, Processed)
		if not Processed and Input.KeyCode == Enum.KeyCode.F8 then
			self.Hidden = not self.Hidden
			Update()
		end
	end))

	Update()
	Gui.Parent = PlayerGui
end

function DebugController:Destroy()
	self.Destroyed = true

	for _, Connection in self.Connections do
		Connection:Disconnect()
	end

	if self.Gui then
		self.Gui:Destroy()
	end
end

return DebugController
