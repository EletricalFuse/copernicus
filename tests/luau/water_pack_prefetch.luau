local fs,luau,serde,task,process=require("@lune/fs"),require("@lune/luau"),require("@lune/serde"),require("@lune/task"),require("@lune/process")
local Root=assert(process.args[1],"Pass the real cached full 20km pack directory")
local Manifest=serde.decode("json",fs.readFile(Root.."/manifest.json"))
local function Node(Path)
 return setmetatable({Path=Path},{__index=function(_,Name)
  if Name=="Parent" then return Node(string.match(Path,"^(.*)/[^/]+$") or "") end
  if Name=="WaitForChild" then return function(_,Child) return Node(Path.."/"..Child) end end
  return Node(Path.."/"..Name)
 end})
end
local Modules,Load={},nil
Load=function(Reference)
 local Path=if type(Reference)=="string" then Reference else Reference.Path..".luau"
 if not Modules[Path] then Modules[Path]=luau.load(fs.readFile(Path),{environment={
  script=Node(string.gsub(Path,"%.luau$","")),require=Load,task=task,
  game={GetService=function(_,Name) return Node(Name) end}}})() end
 return Modules[Path]
end
local Provider=Load("ServerScriptService/EarthServer/HttpTileProvider.luau")
local Source=string.gsub(fs.readFile("ServerScriptService/EarthServer/HttpTileProvider.luau"),"\r\n","\n")
local Replacements
Source,Replacements=string.gsub(Source,"if self.Settings.TileBatchSize == 2 then\n\t\t\tPrefetch =", "if false then\n\t\t\tPrefetch =")
assert(Replacements==1,"Reference must disable only the prefetch launch")
local Data=Load("ReplicatedStorage/EarthShared/StreamData.luau")
local OldData=table.clone(Data)
function OldData.PresenceForTiles(Layer,Tiles,Checkpoint)
 local Presence={}
 for _,Tile in Tiles do Presence[Tile]=#Data.ForTile(Layer,Tile)>0;Checkpoint() end
 return Presence
end
local function ReferenceLoad(Reference)
 if type(Reference)~="string" and Reference.Path=="ReplicatedStorage/EarthShared/StreamData" then return OldData end
 return Load(Reference)
end
local Serial=luau.load(Source,{environment={script=Node("ServerScriptService/EarthServer/HttpTileProvider"),require=ReferenceLoad,task=task,
 game={GetService=function(_,Name) return Node(Name) end}}})()
local Settings=Load("ReplicatedStorage/EarthShared/TestPresets.luau").GetStartup()
local Tiles=Load("ReplicatedStorage/EarthShared/TileMath.luau").Plan(Settings)
local Streams=Load("ServerStorage/EarthData/AlpsStreams20km.luau")
local function Equal(A,B)
 assert(type(A)==type(B))
 if type(A)~="table" then assert(A==B,"Changed real source color/evidence");return end
 for Key,Value in A do Equal(Value,B[Key]) end
 for Key in B do assert(A[Key]~=nil) end
end
local function Run(Prototype)
 local Calls,Active,Peak={},0,0
 local P=setmetatable({Settings=Settings,Grid=Manifest,Path="",Streams=Streams,FetchMilliseconds=0,Http={}},Prototype)
 function P.Http:Get(Path,Checkpoint)
  Calls[Path]=(Calls[Path] or 0)+1;Active+=1;Peak=math.max(Peak,Active)
  task.wait(0.003);Checkpoint();Active-=1
  local Column,Row=string.match(Path,"/packs/2/(%-?%d+)/(%-?%d+)%.json$")
  return serde.decode("json",fs.readFile(Root..string.format("/pack-%s-%s.json",Column,Row)))
 end
 P:Validate(Tiles,Settings)
 local function Checkpoint(Force) if Force then task.wait() end end
 local Started=os.clock()
 P:PrepareWaterColors(Checkpoint)
 local Milliseconds=(os.clock()-Started)*1000
 for _,Count in Calls do assert(Count==1,"Pack requested twice") end
 for _,Tile in Tiles do
  local Result=P:GetTile(Tile,Checkpoint)
  local Grid=Result.Grid
  assert(Grid.MinX==Tile.MinX-Grid.Spacing and Grid.MinZ==Tile.MinZ-Grid.Spacing)
  Equal(Result.Streams,Data.ForTile(Streams,Tile,P.StreamColors))
  if Prototype==Provider then assert(P.StreamCandidates[Tile],"Provider must reuse candidates, including empty lists") end
 end
 for _,Pack in P.Batch.Packs do assert(next(Pack.Grids)==nil) end
 assert(next(P.PreparedGrids)==nil and Peak<=2)
 return P,Milliseconds,Calls,Peak
end
local Old,Before,OldCalls=Run(Serial)
local New,After,NewCalls,Peak=Run(Provider)
Equal(Old.WaterColors,New.WaterColors);Equal(Old.StreamColors,New.StreamColors)
Equal(Old.NetworkColorDiagnostics,New.NetworkColorDiagnostics);Equal(OldCalls,NewCalls)
assert(Peak==2)
print(string.format("PASS real full 20km imagery/network: exact lake/stream colors, confidence/inheritance, requests and consumed grids; two in-flight packs; %.1f -> %.1fms (cached data with simulated HTTP waits, not Roblox rate-limited time)",Before,After))
