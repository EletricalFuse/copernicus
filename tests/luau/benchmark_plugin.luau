local fs,luau,serde=require("@lune/fs"),require("@lune/luau"),require("@lune/serde")
local Source=fs.readFile("studio-plugin/plugin.server.luau")
luau.compile(Source)
local Start=assert(string.find(Source,"local BenchmarkSetting",1,true))
local Stop=assert(string.find(Source,"local function updateUIState",Start,true))
local Setting,Queue,Args,Result=nil,{},nil,{success=true,phases={{mode="Live",frames=300}}}
local Tests={EditModeActive=true,ExecutePlayModeAsync=function(_,Value) Args=Value;return Result end}
local Present=true
local Handlers={}
luau.load(string.sub(Source,Start,Stop-1),{environment={
 handlers=Handlers,plugin={GetSetting=function() return Setting end,SetSetting=function(_,_,Value) Setting=Value end},
 HttpService={JSONEncode=function(_,Value) return serde.encode("json",Value) end,
  JSONDecode=function(_,Value) return serde.decode("json",Value) end,GenerateGUID=function() return "job-id" end},
 game={GetService=function() return Tests end,ServerScriptService={FindFirstChild=function() return Present end},
  StarterPlayer={StarterPlayerScripts={FindFirstChild=function() return Present end}}},
 task={defer=function(Callback) table.insert(Queue,Callback) end},
}})()
assert(Handlers.getFoliageBenchmark().state=="idle")
assert(not pcall(Handlers.startFoliageBenchmark,{density=3}))
assert(not pcall(Handlers.startFoliageBenchmark,{sampleSeconds=math.huge}))
Present=false;assert(not pcall(Handlers.startFoliageBenchmark,{}));Present=true
local Job=Handlers.startFoliageBenchmark({})
assert(Job.state=="running" and #Queue==1 and Args==nil,"Start must not wait for the engine test")
assert(Handlers.startFoliageBenchmark({}).error)
Queue[1]()
Job=Handlers.getFoliageBenchmark()
assert(Job.state=="completed" and Job.result.phases[1].frames==300)
assert(Args.kind=="earth-foliage-benchmark-v1" and Args.density==8)
Result=nil
Handlers.startFoliageBenchmark({});Queue[2]()
assert(Handlers.getFoliageBenchmark().state=="failed")
Tests.EditModeActive=false
assert(Handlers.startFoliageBenchmark({}).error)
print("PASS benchmark plugin: asynchronous jobs, duplicate/busy guards, config validation, report persistence and interrupted test failure")
