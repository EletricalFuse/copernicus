--!strict

local ServerScriptService = game:GetService("ServerScriptService")

local Modules = ServerScriptService:WaitForChild("EarthServer")
local Actor = script:GetActor()

if script:GetAttribute("EarthWorker") == true then
	assert(Actor, "Earth worker bootstrap must belong to an Actor")

	require(Modules.Worker).Start(Actor)
	return
end

require(Modules:WaitForChild("ClientSetup")).Report()
local WorldService = require(Modules.WorldService)
local TestPresets = require(game:GetService("ReplicatedStorage"):WaitForChild("EarthShared"):WaitForChild("TestPresets"))
local Data = require(game:GetService("ServerStorage"):WaitForChild("EarthData"):WaitForChild("Rainier"))
local World = WorldService.New(script, Data, TestPresets.GetStartup())

script.Destroying:Connect(function()
	World:Destroy()
end)

game:BindToClose(function()
	World:Destroy()
end)

local Success, Failure = pcall(function()
	World:Generate()
end)

if not Success then
	World.Status:SetAttribute("State", "Failed")
	World.Status:SetAttribute("LastError", tostring(Failure))

	warn("[Earth] " .. tostring(Failure))
end
