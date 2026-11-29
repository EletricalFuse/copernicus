--!strict
local Players = game:GetService("Players")
local Settings = {}

function Settings.New(Controller)
	local State = {Destroyed = false, Gui = nil, Connections = {}}
	task.spawn(function()
		local Player = Players.LocalPlayer
		local PlayerGui = Player:WaitForChild("PlayerGui", 15)
		if State.Destroyed or not PlayerGui then return end
		local Gui = Instance.new("ScreenGui")
		Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "EarthFoliageSettings", false, 11
		local Button = Instance.new("TextButton")
		Button.Name = "Density"
		Button.AnchorPoint = Vector2.new(1, 0)
		Button.Position = UDim2.new(1, -16, 0, 64)
		Button.Size = UDim2.fromOffset(210, 40)
		Button.BackgroundColor3 = Color3.fromRGB(19, 29, 37)
		Button.BackgroundTransparency = 0.12
		Button.TextColor3 = Color3.fromRGB(224, 235, 238)
		Button.TextSize, Button.Font = 16, Enum.Font.Gotham
		Button.BorderSizePixel = 0
		local Corner = Instance.new("UICorner")
		Corner.CornerRadius = UDim.new(0, 8)
		Corner.Parent = Button
		Button.Parent = Gui
		local Test=Button:Clone()
		Test.Name="CanopyTest";Test.Position=UDim2.new(1,-16,0,110)
		Test.Parent=Gui
		local function RefreshTest()
			Test.Text="Canopy test: "..(if Player:GetAttribute("FoliageCanopyTest") then "Meshes" else "Trees")
		end
		table.insert(State.Connections,Test.Activated:Connect(function()
			Controller:SetCanopyTest(not Player:GetAttribute("FoliageCanopyTest"))
		end))
		table.insert(State.Connections,Player:GetAttributeChangedSignal("FoliageCanopyTest"):Connect(RefreshTest))
		RefreshTest()
		local Isolate=Button:Clone()
		Isolate.Name="CanopyIsolate";Isolate.Position=UDim2.new(1,-16,0,156);Isolate.Parent=Gui
		local function RefreshIsolation()
			Isolate.Text="Test view: "..(if Player:GetAttribute("FoliageCanopyIsolate") then "Patch only" else "Full forest")
		end
		table.insert(State.Connections,Isolate.Activated:Connect(function()
			Controller:SetCanopyIsolation(not Player:GetAttribute("FoliageCanopyIsolate"))
		end))
		table.insert(State.Connections,Player:GetAttributeChangedSignal("FoliageCanopyIsolate"):Connect(RefreshIsolation))
		RefreshIsolation()
		local Source=Button:Clone()
		Source.Name="CanopyMeshSource";Source.Position=UDim2.new(1,-16,0,202);Source.Parent=Gui
		local function RefreshSource()
			Source.Text="Mesh source: "..(Controller.Folder:GetAttribute("TrialMeshSource") or "Baked")
		end
		table.insert(State.Connections,Source.Activated:Connect(function()
			Controller:SetCanopyMeshSource(not Controller.Trial.Live)
		end))
		table.insert(State.Connections,Controller.Folder:GetAttributeChangedSignal("TrialMeshSource"):Connect(RefreshSource))
		RefreshSource()
		local Probe=Button:Clone()
		Probe.Name="CanopyProbeSize";Probe.Position=UDim2.new(1,-16,0,248);Probe.Parent=Gui
		local Sizes={1,8,32,64,128,0}
		local function RefreshProbe()
			local Limit=Controller.Folder:GetAttribute("TrialProbeLimit") or 0
			Probe.Text="Probe size: "..(if Limit==0 then "Full batch" else tostring(Limit).." trees")
		end
		table.insert(State.Connections,Probe.Activated:Connect(function()
			local Current=Controller.Folder:GetAttribute("TrialProbeLimit") or 0
			local Index=table.find(Sizes,Current) or #Sizes
			Controller:SetCanopyProbeSize(Sizes[Index%#Sizes+1])
		end))
		table.insert(State.Connections,Controller.Folder:GetAttributeChangedSignal("TrialProbeLimit"):Connect(RefreshProbe))
		RefreshProbe()
		local Scope=Button:Clone()
		Scope.Name="CanopyScope";Scope.Position=UDim2.new(1,-16,0,294);Scope.Parent=Gui
		local Scopes={1,4,8}
		local function RefreshScope()
			local Cells=Controller.Folder:GetAttribute("TrialScopeCells") or 1
			Scope.Text="Capture: "..(if Cells==1 then "Single batch" else tostring(Cells).." cells")
		end
		table.insert(State.Connections,Scope.Activated:Connect(function()
			local Current=Controller.Folder:GetAttribute("TrialScopeCells") or 1
			Controller:SetCanopyScope(Scopes[(table.find(Scopes,Current) or 1)%#Scopes+1])
		end))
		table.insert(State.Connections,Controller.Folder:GetAttributeChangedSignal("TrialScopeCells"):Connect(RefreshScope))
		RefreshScope()
		local Streaming=Button:Clone()
		Streaming.Name="CanopyStreaming";Streaming.Position=UDim2.new(1,-16,0,340);Streaming.Parent=Gui
		local function RefreshStreaming()
			Streaming.Text="Mesh streaming: "..(if Controller.Folder:GetAttribute("CanopyStreaming") then "On" else "Off")
		end
		table.insert(State.Connections,Streaming.Activated:Connect(function()
			Controller:SetCanopyStreaming(not Controller.Folder:GetAttribute("CanopyStreaming"))
		end))
		table.insert(State.Connections,Controller.Folder:GetAttributeChangedSignal("CanopyStreaming"):Connect(RefreshStreaming))
		RefreshStreaming()
		local Stress=Button:Clone()
		Stress.Name="FoliageStress";Stress.Position=UDim2.new(1,-16,0,386);Stress.Parent=Gui
		local Pause=Button:Clone()
		Pause.Name="FoliageStressPause";Pause.Position=UDim2.new(1,-16,0,432);Pause.Parent=Gui
		local function RefreshStress()
			local Enabled=Controller.Folder:GetAttribute("FoliageStress")==true
			Stress.Text="Persistent stress: "..(if Enabled then "On" else "Off")
			Pause.Visible=Enabled
			Pause.Text=if Controller.Folder:GetAttribute("StressPaused") then "Resume foliage generation" else "Pause foliage generation"
		end
		table.insert(State.Connections,Stress.Activated:Connect(function()
			Controller:SetFoliageStress(not Controller.Folder:GetAttribute("FoliageStress"))
		end))
		table.insert(State.Connections,Pause.Activated:Connect(function()
			Controller:PauseFoliageStress(not Controller.Folder:GetAttribute("StressPaused"))
		end))
		for _,Name in {"FoliageStress","StressPaused"} do
			table.insert(State.Connections,Controller.Folder:GetAttributeChangedSignal(Name):Connect(RefreshStress))
		end
		RefreshStress()

		local function Refresh()
			local Density = Player:GetAttribute("FoliageDensity")
			local Label = if Density == 8 then "Ultra (8x)" elseif Density == 4 then "High (4x)" elseif Density == 2 then "Medium (2x)" else "Low (1x)"
			Button.Text = "Foliage: " .. Label
		end
		table.insert(State.Connections, Button.Activated:Connect(function()
			local Density = Player:GetAttribute("FoliageDensity")
			Controller:SetDensity(if Density == 1 then 2 elseif Density == 2 then 4 elseif Density == 4 then 8 else 1)
		end))
		table.insert(State.Connections, Player:GetAttributeChangedSignal("FoliageDensity"):Connect(Refresh))
		Refresh()
		State.Gui = Gui
		Gui.Parent = PlayerGui
	end)
	return {Destroy = function()
		State.Destroyed = true
		for _, Connection in State.Connections do Connection:Disconnect() end
		if State.Gui then State.Gui:Destroy() end
	end}
end

return table.freeze(Settings)
