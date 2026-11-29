--!strict
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("EarthShared")
local Placement = require(Shared.FoliagePlacement)
local Transport = require(Shared.FoliageTransport)
local Region = require(Shared.ForestRegion)
local Http = game:GetService("HttpService")
local Task = {}
function Task.Preload() Placement.Preload();Region.Preload() end
function Task.Build(Mesh, Settings, Biome, Checkpoint)
 if not Settings.FoliageEnabled or not Biome then return nil end
 Checkpoint()
 local Started = os.clock()
 local Regional=Region.Matches(Settings)
 local PlanSettings=Settings
 if Regional then PlanSettings=table.clone(Settings);PlanSettings.FoliageForestPatch=false end
 local Candidates, Ground = Placement.Plan(Mesh, PlanSettings, Biome, Checkpoint)
 if Regional then
  local Kept,Supports={},{}
  for Index,C in Candidates do
   if C[1]~="Pine" or Region.Mask(C[2],C[4])==0 then table.insert(Kept,C);table.insert(Supports,Ground[Index]) end
   if Index%128==0 then Checkpoint() end
  end
  Candidates,Ground=Kept,Supports
 end
 local Packed = Transport.PackGround(Ground, Checkpoint)
 Checkpoint()
 local Counts = {["1"] = 0, ["2"] = 0, ["4"] = 0, ["8"] = 0}
 for Index, Candidate in Candidates do
  for Density in Counts do if Placement.Tier(Candidate) <= tonumber(Density) then Counts[Density] += 1 end end
  if Index % 128 == 0 then Checkpoint() end
 end
 local CandidatePayload = Http:JSONEncode(Candidates)
 Checkpoint()
 local GroundPayload = Http:JSONEncode(Packed)
 Checkpoint()
 local Terrain=if Regional then Region.BuildTerrain(Mesh,Settings,Biome,Checkpoint) else nil
 local CanopyPayload=if Terrain then Http:JSONEncode(Terrain) else nil
 Checkpoint()
 return {CandidatePayload = CandidatePayload, GroundPayload = GroundPayload, Count = #Candidates,
  DensityCounts = Counts, CanopyPayload=CanopyPayload, Milliseconds = (os.clock() - Started) * 1000}
end
return table.freeze(Task)
