local fs,luau=require("@lune/fs"),require("@lune/luau")
local function Scenario(Status,DestroyBeforeStatus)
 local Counts={Plants=0,PlantDestroyed=0,Debug=0,DebugStarted=0,DebugDestroyed=0,Warnings=0,Settings=0,SettingsDestroyed=0}
 local Queue={}
 local Plants={New=function()
  Counts.Plants+=1
  return {Destroy=function() Counts.PlantDestroyed+=1 end}
 end}
 local Debug={New=function(Received)
  assert(Received==Status)
  Counts.Debug+=1
  return {Start=function() Counts.DebugStarted+=1 end,Destroy=function() Counts.DebugDestroyed+=1 end}
 end}
 local Settings={New=function() Counts.Settings+=1; return {Destroy=function() Counts.SettingsDestroyed+=1 end} end}
 local Modules={FoliageController=Plants,DebugController=Debug,FoliageSettings=Settings}
 Modules.FoliageVariation={IsA=function(_,Class) return Class=="ModuleScript" end}
 function Modules:WaitForChild(Name) return assert(self[Name]) end
 function Modules:GetFullName() return "StarterPlayerScripts.EarthClient" end
 for _,Module in {Plants,Debug,Settings} do function Module:IsA(Class) return Class=="ModuleScript" end end
 local Shared={}
 for _,Name in {"FoliageGrounding","FoliagePlacement","FoliageTransport"} do Shared[Name]={IsA=function(_,Class) return Class=="ModuleScript" end} end
 function Shared:WaitForChild(Name) return self[Name] end
 function Shared:GetFullName() return "ReplicatedStorage.EarthShared" end
 local RS={WaitForChild=function(_,Name,Timeout)
  if Name=="EarthShared" then assert(Timeout==15); return Shared end
  assert(Name=="EarthStatus" and Timeout==30 and Counts.Plants==1)
  return Status
 end}
 function RS:GetFullName() return "ReplicatedStorage" end
 local Controller=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/WorldController.luau"),{environment={
  script={Parent=Modules},require=function(Value) return Value end,
  game={GetService=function(NameSelf,Name)
   if Name=="RunService" then return {IsStudio=function() return false end} end
   assert(Name=="ReplicatedStorage"); return RS
  end},
  task={spawn=function(Callback) table.insert(Queue,Callback) end},warn=function() Counts.Warnings+=1 end,
 }})()
 Modules.WorldController={IsA=function(_,Class) return Class=="ModuleScript" end,Exports=Controller}
 local Scripts={WaitForChild=function(_,Name) assert(Name=="EarthClient"); return Modules end,GetFullName=function() return "StarterPlayerScripts" end}
 local OnDestroy
 luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/ClientMain.client.luau"),{environment={
  script={Parent=Scripts,Destroying={Connect=function(_,Callback) OnDestroy=Callback end}},
  require=function(Value) return Value.Exports or Value end,
  game={GetService=function(_,Name) assert(Name=="ReplicatedStorage"); return RS end},
  warn=function(Message) error("Unexpected bootstrap error: " .. Message) end,
 }})()
 assert(Counts.Plants==1 and Counts.Debug==0 and #Queue==1 and OnDestroy)
 if DestroyBeforeStatus then OnDestroy() end
 Queue[1]()
 if DestroyBeforeStatus then
  assert(Counts.PlantDestroyed==1 and Counts.Debug==0)
 elseif Status then
  assert(Counts.Debug==1 and Counts.DebugStarted==1 and Counts.Warnings==0)
  OnDestroy(); assert(Counts.PlantDestroyed==1 and Counts.DebugDestroyed==1)
 else
  assert(Counts.Warnings==1 and Counts.PlantDestroyed==0 and Counts.Debug==0)
  OnDestroy(); assert(Counts.PlantDestroyed==1)
 end
 assert(Counts.Settings==1 and Counts.SettingsDestroyed==1)
end
Scenario(nil,false)
Scenario({},false)
Scenario({},true)
local Warning
luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/ClientMain.client.luau"),{environment={
 script={Parent={WaitForChild=function(_,Name,Timeout) assert(Name=="EarthClient" and Timeout==15); return nil end,GetFullName=function() return "PlayerScripts" end},Destroying={Connect=function() end}},
 warn=function(Message) Warning=Message end,
}})()
assert(Warning and string.find(Warning,"Missing PlayerScripts.EarthClient",1,true))
print("PASS client entry point: foliage starts before status, survives status timeout, debug attaches later and cleanup handles pending startup")
