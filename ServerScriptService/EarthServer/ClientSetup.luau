--!strict
local Setup = {}

function Setup.Check(StarterPlayer: Instance, ReplicatedStorage: Instance): string?
	local Scripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
	local Main = if Scripts then Scripts:FindFirstChild("ClientMain") else nil
	if not Main then return "Missing StarterPlayer.StarterPlayerScripts.ClientMain LocalScript" end
	if not Main:IsA("LocalScript") then return "ClientMain must be a LocalScript; found " .. Main.ClassName end
	if Main.Disabled then return "ClientMain is disabled; enable it before publishing" end
	local Modules = Scripts:FindFirstChild("EarthClient")
	for _, Name in {"WorldController", "FoliageController", "FoliageVariation", "FoliageSettings", "ForestStreamer", "FoliageVisibility", "FoliagePool", "FoliageSelection", "CanopyBatch", "CanopyMeshBuilder", "CanopyTrial","CanopyStream", "FoliageStress", "DebugController"} do
		local Module = if Modules then Modules:FindFirstChild(Name) else nil
		if not Module or not Module:IsA("ModuleScript") then return "Missing EarthClient." .. Name .. " ModuleScript" end
	end
	local Shared = ReplicatedStorage:FindFirstChild("EarthShared")
	for _, Name in {"FoliageGrounding", "FoliagePlacement", "FoliageTransport", "ForestRegion", "ForestRegionData"} do
		local Module = if Shared then Shared:FindFirstChild(Name) else nil
		if not Module or not Module:IsA("ModuleScript") then return "Missing EarthShared." .. Name .. " ModuleScript" end
	end
	return nil
end

function Setup.Report()
	local Issue = Setup.Check(game:GetService("StarterPlayer"), game:GetService("ReplicatedStorage"))
	if Issue then
		warn("[Earth client setup] " .. Issue .. "; sync StarterPlayerScripts and EarthShared, then publish")
	else
		print("[Earth client setup] ClientMain LocalScript enabled | dependencies present | check Client Output for startup")
	end
end

return table.freeze(Setup)
