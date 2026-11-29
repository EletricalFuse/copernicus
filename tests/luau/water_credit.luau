--!strict

local FileSystem = require("@lune/fs")
local Luau = require("@lune/luau")
local Roblox = require("@lune/roblox")
local Objects, Connections = {}, {}
local function Signal()
	local Result = {}
	function Result:Connect(Callback)
		self.Callback = Callback
		local Connection = {Disconnected = false}
		function Connection:Disconnect() self.Disconnected = true end
		table.insert(Connections, Connection)
		return Connection
	end
	return Result
end
local Input = {InputBegan = Signal()}
local Status = {Attributes = {WaterAttribution = "OpenStreetMap contributors / ODbL 1.0", ShowDebug = false}, AttributeChanged = Signal()}
function Status:GetAttribute(Name) return self.Attributes[Name] end
local PlayerGui = {FindFirstChild = function() return nil end}
local Controller = Luau.load(FileSystem.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/DebugController.luau"), {
	environment = {
		Instance = {new = function(Class)
			local Object = {ClassName = Class}
			function Object:Destroy() self.Destroyed = true end
			table.insert(Objects, Object)
			return Object
		end},
		game = {GetService = function(_, Name)
			return if Name == "UserInputService" then Input else {LocalPlayer = {WaitForChild = function() return PlayerGui end}}
		end},
		task    = {defer = function(Callback) Callback() end},
		UDim2   = Roblox.UDim2,
		UDim    = Roblox.UDim,
		Vector2 = Roblox.Vector2,
		Color3  = Roblox.Color3,
		Enum    = Roblox.Enum,
	},
})()
local Active = Controller.New(Status)
Active:Start()
local Named = {}
for _, Object in Objects do if Object.Name then Named[Object.Name] = Object end end
assert(Named.WaterAttribution.Visible and not Named.Status.Visible)
Input.InputBegan.Callback({KeyCode = Roblox.Enum.KeyCode.F8}, false)
assert(Named.WaterAttribution.Visible and not Named.Status.Visible)
Status.Attributes.ShowDebug = true
Input.InputBegan.Callback({KeyCode = Roblox.Enum.KeyCode.F8}, false)
assert(Named.WaterAttribution.Visible and Named.Status.Visible)
Status.Attributes.WaterAttribution = ""
Status.AttributeChanged.Callback()
assert(not Named.WaterAttribution.Visible)
Status.Attributes.AppearanceAttribution = "ESA WorldCover 2021 / modified Sentinel data / CC-BY 4.0"
Status.Attributes.AppearanceMode = "Dual"
Status.Attributes.ShowDebug = false
Status.AttributeChanged.Callback()
assert(Named.WaterAttribution.Visible and not Named.Status.Visible)
assert(string.find(Named.WaterAttribution.Text, "ESA WorldCover", 1, true))
assert(Named.WaterAttribution.AutomaticSize == Roblox.Enum.AutomaticSize.Y)
Status.Attributes.WaterAttribution = "OpenStreetMap contributors"
Input.InputBegan.Callback({KeyCode = Roblox.Enum.KeyCode.F8}, false)
assert(string.find(Named.WaterAttribution.Text, "OpenStreetMap", 1, true)
	and string.find(Named.WaterAttribution.Text, "ESA WorldCover", 1, true))
Status.Attributes.AppearanceAttribution, Status.Attributes.WaterAttribution = "", ""
Status.AttributeChanged.Callback()
assert(not Named.WaterAttribution.Visible)
Active:Destroy()
assert(Named.EarthDebug.Destroyed)
for _, Connection in Connections do assert(Connection.Disconnected) end
print("PASS water credits remain visible independently of F8/debug settings and clean up with the controller")
