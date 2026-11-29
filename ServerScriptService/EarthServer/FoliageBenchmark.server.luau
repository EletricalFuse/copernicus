-- This runner is dormant outside a specifically requested Studio test.
local RunService=game:GetService("RunService")
if not RunService:IsStudio() then return end
local Tests=game:GetService("StudioTestService")
local OK,Args=pcall(function() return Tests:GetTestArgs() end)
if not OK or type(Args)~="table" or Args.kind~="earth-foliage-benchmark-v1" then return end
local Storage=game:GetService("ReplicatedStorage")
local LogService=game:GetService("LogService")
local Errors={}
local Connection=LogService.MessageOut:Connect(function(Message,Kind)
 if #Errors<100 and (Kind==Enum.MessageType.MessageError or Kind==Enum.MessageType.MessageWarning) then
  table.insert(Errors,{message=Message,kind=Kind.Name})
 end
end)
local Remote=Instance.new("RemoteFunction")
Remote.Name="EarthFoliageBenchmark";Remote.Parent=Storage
local Finished=false
local function Finish(Result)
 if Finished then return end
 Finished=true;Connection:Disconnect()
 Result.serverMessages=Errors
 Tests:EndTest(Result)
end
Remote.OnServerInvoke=function(Player,Action,Result)
 if Action=="config" then return Args end
 if Action=="result" and type(Result)=="table" then
  task.defer(Finish,Result)
  return true
 end
 return nil
end
task.delay(Args.timeoutSeconds or 900,function()
 Finish({success=false,error="Benchmark watchdog timed out",timeoutSeconds=Args.timeoutSeconds or 900})
end)
