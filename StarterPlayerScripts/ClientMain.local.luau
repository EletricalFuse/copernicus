--!strict

-- Log before requiring anything so a missing dependency cannot hide startup.
print("[Earth client] ClientMain running | foliage-bootstrap-v2")

local function Wait(Parent: Instance, Name: string): Instance
	local Child = Parent:WaitForChild(Name, 15)
	assert(Child, "Missing " .. Parent:GetFullName() .. "." .. Name .. "; sync this dependency and publish")
	return Child
end

local Controller
local Destroyed = false

script.Destroying:Connect(function()
	Destroyed = true
	if Controller then
		Controller:Destroy()
	end
end)

local Success, Failure = xpcall(function()
	local Modules = Wait(script.Parent, "EarthClient")
	for _, Name in {"WorldController", "FoliageController", "FoliageVariation", "FoliageSettings", "DebugController"} do
		assert(Wait(Modules, Name):IsA("ModuleScript"), Name .. " must be a ModuleScript")
	end
	local Shared = Wait(game:GetService("ReplicatedStorage"), "EarthShared")
	for _, Name in {"FoliageGrounding", "FoliagePlacement", "FoliageTransport"} do
		assert(Wait(Shared, Name):IsA("ModuleScript"), Name .. " must be a ModuleScript")
	end
	if Destroyed then return end
	Controller = require(Modules.WorldController).Start()
	if Destroyed and Controller then Controller:Destroy() end
end, debug.traceback)

if not Success then
	warn("[Earth client] Initialization failed: " .. tostring(Failure))
end
