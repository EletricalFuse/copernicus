--!strict

local DebugController = require(script.Parent:WaitForChild("DebugController"))
local FoliageController = require(script.Parent:WaitForChild("FoliageController"))
local FoliageSettings = require(script.Parent:WaitForChild("FoliageSettings"))

local WorldController = {}

function WorldController.Start()
	local Plants = FoliageController.New()
	if game:GetService("RunService"):IsStudio() then
		require(script.Parent:WaitForChild("FoliageBenchmark")).Start(Plants)
	end
	local SettingsUI = FoliageSettings.New(Plants)
	local Destroyed = false
	local DebugControllerInstance
	-- Decoration runs independently of the diagnostic UI and its server status.
	task.spawn(function()
		local Status = game:GetService("ReplicatedStorage"):WaitForChild("EarthStatus", 30)
		if Destroyed then return end
		if not Status then
			warn("[Earth client] EarthStatus missing; foliage controller is still running")
			return
		end
		DebugControllerInstance = DebugController.New(Status)
		DebugControllerInstance:Start()
	end)
	return {Destroy = function()
		Destroyed = true
		Plants:Destroy()
		SettingsUI:Destroy()
		if DebugControllerInstance then DebugControllerInstance:Destroy() end
	end}
end

return table.freeze(WorldController)
