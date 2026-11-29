--!strict

local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Geo = require(Shared.Geo)

local SpawnService = {}
SpawnService.__index = SpawnService

function SpawnService.New(Owner: Instance)
	return setmetatable({
		Owner                = Owner,
		Pad                  = nil :: SpawnLocation?,
		Enabled              = false,
		Destroyed            = false,
		Previous             = {} :: {[Player]: any},
		CharacterConnections = {} :: {[Player]: RBXScriptConnection},
		Connections          = {} :: {RBXScriptConnection},
	}, SpawnService)
end

function SpawnService:MoveCharacter(Character: Model)
	local Root = Character:WaitForChild("HumanoidRootPart", 10)

	if self.Destroyed or not self.Enabled or not self.Pad or not Root or not Character.Parent then
		return
	end

	Character:PivotTo(self.Pad.CFrame + Vector3.new(0, 6, 0));
	(Root :: BasePart).AssemblyLinearVelocity = Vector3.zero
end

function SpawnService:Attach(Player: Player)
	if self.Previous[Player] then
		return
	end

	self.Previous[Player] = {RespawnLocation = Player.RespawnLocation}
	Player.RespawnLocation = self.Pad

	self.CharacterConnections[Player] = Player.CharacterAdded:Connect(function(Character)
		if self.Enabled then
			self:MoveCharacter(Character)
		end
	end)

	if Player.Character then
		task.spawn(function()
			self:MoveCharacter(Player.Character :: Model)
		end)
	end
end

function SpawnService:Detach(Player: Player)
	local Previous = self.Previous[Player]

	if Previous and Player.RespawnLocation == self.Pad then
		local Target = Previous.RespawnLocation
		Player.RespawnLocation = if Target and Target.Parent then Target else nil
	end

	local Connection = self.CharacterConnections[Player]

	if Connection then
		Connection:Disconnect()
	end

	self.CharacterConnections[Player], self.Previous[Player] = nil, nil
end

function SpawnService:SetLocation(Point)
	if not self.Pad then
		local Pad = Instance.new("SpawnLocation")
		Pad.Name = "EarthSpawn"
		Pad.Size = Vector3.new(24, 1, 24)
		Pad.Anchored = true
		Pad.Neutral = true
		Pad.Duration = 0
		Pad.Material = Enum.Material.Metal
		Pad.Color = Color3.fromRGB(45, 64, 76)
		Pad.TopSurface = Enum.SurfaceType.Smooth
		Pad.BottomSurface = Enum.SurfaceType.Smooth

		self.Pad = Pad
		Pad.Parent = self.Owner
	end

	self.Pad.CFrame = CFrame.new(Point.X, Point.Y, Point.Z)
end

function SpawnService:Prepare(Grid, Settings)
	if not Settings.SpawnPlayers then
		self.Enabled = false

		for Player in self.Previous do
			self:Detach(Player)
		end

		if self.Pad then
			self.Pad:Destroy()
			self.Pad = nil
		end

		return
	end

	self.Enabled = true

	local Point = Geo.ToStuds({
		X = 0,
		Y = Grid.MaxElevation,
		Z = 0,
	}, Settings)

	Point.Y += 16
	self:SetLocation(Point)

	if #self.Connections == 0 then
		table.insert(self.Connections, Players.PlayerAdded:Connect(function(Player)
			if self.Enabled then
				self:Attach(Player)
			end
		end))

		table.insert(self.Connections, Players.PlayerRemoving:Connect(function(Player)
			self:Detach(Player)
		end))
	end

	for _, Player in Players:GetPlayers() do
		self:Attach(Player)
	end
end

function SpawnService:Commit(Model: Model, Grid, Settings)
	if not Settings.SpawnPlayers then
		return
	end

	local Top = Geo.ToStuds({
		X = 0,
		Y = Grid.MaxElevation,
		Z = 0,
	}, Settings)

	local Bottom = Geo.ToStuds({
		X = 0,
		Y = Grid.MinElevation - Settings.CollisionDepthMeters,
		Z = 0,
	}, Settings)

	local Parameters = RaycastParams.new()
	Parameters.FilterType = Enum.RaycastFilterType.Include
	Parameters.FilterDescendantsInstances = {Model}

	local Hit = workspace:Raycast(
		Vector3.new(Top.X, Top.Y + 100, Top.Z),
		Vector3.new(0, Bottom.Y - Top.Y - 200, 0),
		Parameters
	)

	assert(Hit, "Terrain collision raycast failed; the safe loading platform has been retained")

	self:SetLocation({
		X = Hit.Position.X,
		Y = Hit.Position.Y + 4,
		Z = Hit.Position.Z,
	})

	for _, Player in Players:GetPlayers() do
		if Player.Character then
			task.spawn(function()
				self:MoveCharacter(Player.Character :: Model)
			end)
		end
	end
end

function SpawnService:Destroy()
	self.Destroyed, self.Enabled = true, false

	for _, Connection in self.Connections do
		Connection:Disconnect()
	end

	for Player in self.Previous do
		self:Detach(Player)
	end

	if self.Pad then
		self.Pad:Destroy()
		self.Pad = nil
	end
end

return SpawnService
