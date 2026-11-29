local fs,luau=require("@lune/fs"),require("@lune/luau")
local R=require("@lune/roblox")
local Stats=luau.load(fs.readFile("ReplicatedStorage/EarthShared/BenchmarkStats.luau"))()
local function Scenario(Fallback,Unfocused,Sweep,Regional,Streaming)
 local Result,Clock,SampleCallback=nil,0,nil
 local Args={kind="earth-foliage-benchmark-v1",timeoutSeconds=120,warmupSeconds=1,sampleSeconds=5,batchSizes=if Sweep then {1,0} else {0}}
 if Regional or Streaming then Args.batchSizes=nil end
 local Trial={Keys={"a","b"},Parts={{}},Ready=true,IsolationReady=true,StaticCount=1}
 local Modes={}
 local Plants={Trial=Trial,Folder={GetAttributes=function() return {TrialTrees=2,Position=R.Vector3.zero} end}}
 function Plants:SetDensity(Value) assert(Value==8) end
 function Plants:SetCanopyIsolation(Value) assert(Value) end
 function Plants:SetCanopyTest(Value) table.insert(Modes,if Value then "Meshes" else "Trees") end
 function Plants:SetCanopyMeshSource(Live) Trial.StaticCount=if Live or Fallback then 0 else 1 end
 function Plants:SetCanopyScope(Cells) assert(Cells==4 or Cells==8);return true end
 function Plants:SetCanopyProbeSize(Limit)
  Trial.Keys=if Limit==1 then {"a"} else {"a","b"}
  return true
 end
 if Streaming then
  Plants.Stream={CacheHits=0,Cells={a={Cell="a",Ready=true,Models={},Parts={}},b={Cell="b",Ready=true,Models={},Parts={}},c={Cell="c",Ready=true,Models={},Parts={}},d={Cell="d",Ready=true,Models={},Parts={}}}}
  Plants.Stream.Original=Plants.Stream.Cells;Plants.Stream.Cache=Plants.Stream.Original
  function Plants:SetCanopyStreaming(Value) self.Stream.Enabled=Value end
  function Plants.Folder:GetAttribute(Name)
   return if Name=="StreamCells" then (if Plants.Stream.Enabled then 4 else 0) elseif Name=="StreamMeshes" then (if Plants.Stream.Enabled then 4 else 0) elseif Name=="StreamTrees" then (if Plants.Stream.Enabled then 256 else 0) else nil
  end
  Plants.Visible={};Plants.Pending={Frame=R.CFrame.new(1,2,3)}
 end
 local Remote={InvokeServer=function(_,Action,Value)
  if Action=="config" then return Args end
  assert(Action=="result");Result=Value
 end}
 local Storage={EarthShared={BenchmarkStats=Stats},WaitForChild=function() return Remote end,
  FindFirstChild=function() return {GetAttribute=function(_,Name) return if Name=="State" then "Ready" else nil end,
   GetAttributes=function() return {State="Ready",ElapsedSeconds=150} end} end}
 local Run={IsStudio=function() return true end,RenderStepped={Connect=function(_,Callback)
  SampleCallback=Callback;return {Disconnect=function() SampleCallback=nil end}
 end}}
 local FocusCallback,ReleasedCallback
 local Services={ReplicatedStorage=Storage,RunService=Run,LogService={MessageOut={Connect=function() return {Disconnect=function() end} end}},
  Stats={InstanceCount=25,MemoryTrackingEnabled=false,GetTotalMemoryUsageMb=function() return 100+Clock end},
  UserInputService={WindowFocused={Connect=function(_,Callback) FocusCallback=Callback;return {Disconnect=function() end} end},
   WindowFocusReleased={Connect=function(_,Callback) ReleasedCallback=Callback;return {Disconnect=function() end} end}}}
 local Env={game={GetService=function(_,Name) return assert(Services[Name]) end},
  require=function(Value) return Value end,Enum={CameraType={Scriptable="Scriptable"},MessageType={}},
  workspace={CurrentCamera={CFrame=R.CFrame.new(1,2,3)}},Vector3=R.Vector3,CFrame=R.CFrame,
  os={clock=function() return Clock end},task={spawn=function(Callback) Callback() end,wait=function(Duration)
   Clock+=Duration or 0.1
   if FocusCallback then
    if Unfocused then ReleasedCallback() else FocusCallback() end
    FocusCallback=nil
   end
   if SampleCallback then for _=1,300 do SampleCallback(1/60) end end
  end}}
 if Streaming then
  local Wait=Env.task.wait
  Env.task.wait=function(Duration)
   Wait(Duration)
   Plants.Pending.Frame=Env.workspace.CurrentCamera.CFrame
   if Plants.Pending.Frame.LookVector:Dot(R.CFrame.new(1,2,3).LookVector)<0 then
    Plants.Stream.Cells={turned={Ready=true,Models={},Parts={}}};Plants.Stream.Turned=true
   elseif Plants.Stream.Turned then
    Plants.Stream.Cells=Plants.Stream.Original;Plants.Stream.CacheHits+=1;Plants.Stream.Turned=false
   end
  end
 end
 luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageBenchmark.luau"),{environment=Env})().Start(Plants)
 assert(Result and Result.success==not Fallback)
 assert(Result.phases[1].mode==(if Streaming then "Streaming" else "Trees") and Result.phases[1].frames==300)
 assert(Result.phases[1].performanceComparable==not Unfocused)
 assert(Result.phases[1].unfocusedFrames==(if Unfocused then 300 else 0))
 assert(Result.foliage.Position==nil,"Report must be JSON serializable")
 assert(Result.world.ElapsedSeconds==150)
 if Streaming then
  assert(#Result.phases==4 and Result.phases[1].mode=="Streaming" and Result.phases[2].mode=="Streaming turned" and Result.phases[3].mode=="Streaming returned" and Result.phases[4].mode=="Trees restored")
  assert(Result.transitions.removedCellsAfterTurn==4 and Result.transitions.disableRestoredTrees)
  assert(Result.scope=="bounded streaming, camera turn, cached return and disable" and Result.phases[1].functionalOnly)
 elseif Fallback then
  assert(#Result.phases==1 and string.find(Result.error,"fell back to live",1,true))
 else
  assert(#Result.phases==(if Regional then 4 elseif Sweep then 6 else 3) and Result.phases[2].mode=="Baked")
  if Regional then assert(Result.phases[3].requestedCells==8 and Result.phases[3].mode=="Trees") else assert(Result.phases[3].mode=="Live") end
  assert(Result.phases[1].memory.peak.totalMb>Result.phases[1].memory.before.totalMb and Result.phases[1].memory.before.instances==25)
  assert(Result.scope==(if Regional then "bounded regional capture, patch only" else "batch size sweep, patch only") and Result.visualValidation=="not performed")
  if Sweep then assert(Result.phases[1].actualTrees==1 and Result.phases[4].actualTrees==2 and Result.phases[4].requestedTrees==0) end
 end
end
Scenario(false,false);Scenario(true,false);Scenario(false,true)
Scenario(false,false,true)
print("PASS foliage benchmark: frame sampling, exact batch, JSON-safe report and rejected bake fallback")

Scenario(false,false,false,true)

Scenario(false,false,false,false,true)
