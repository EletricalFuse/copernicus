local fs,luau,task=require("@lune/fs"),require("@lune/luau"),require("@lune/task")
local Prefetch=luau.load(fs.readFile("ServerScriptService/EarthServer/HttpPackPrefetch.luau"),{environment={task=task}})()
local Batch=luau.load(fs.readFile("ServerScriptService/EarthServer/HttpTileBatch.luau"))()
local Tiles,Documents={},{}
for Column=-4,7 do
 local Tile={Id=tostring(Column),Column=Column,Row=-1}
 table.insert(Tiles,Tile)
 local PackColumn=math.floor(Column/2)
 local Key=string.format("/packs/2/%d/-1.json",PackColumn)
 if not Documents[Key] then Documents[Key]={Version=1,Size=2,Id="test",Column=PackColumn,Row=-1,Tiles={}} end
 table.insert(Documents[Key].Tiles,{Column=Column,Row=-1,Grid={Value=Column}})
end
local function Step(Force) if Force then task.wait() end end
local function Run(Workers,Failure)
 local Source=Batch.New(Tiles,512)
 local Requests,Active,Peak,Validated={},0,0,0
 local function Fetch(Tile,Checkpoint)
  return Source:Get(Tile,"test",function(Path)
   Requests[Path]=(Requests[Path] or 0)+1;Active+=1;Peak=math.max(Peak,Active)
   -- Different response order; the consumer must still see the original tile order.
   task.wait(if Tile.Column<0 then 0.045 else 0.015)
   Active-=1;Checkpoint()
   if Failure and Tile.Column==0 then error("test HTTP failure") end
   return Documents[Path]
  end,function() Validated+=1 end,Checkpoint)
 end
 local Started=os.clock()
 local Pipeline=Prefetch.New(Tiles,Workers,Fetch,Step)
 local Values={}
 local Success,Error=pcall(function()
  for _,Tile in Tiles do
   local Grid=Pipeline:Wait(Tile,Step) or Fetch(Tile,Step)
   table.insert(Values,Grid.Value)
  end
 end)
 if not Success then Pipeline:Cancel() end
 while Pipeline.Running>0 do task.wait() end
 if Failure then assert(not Success and string.find(tostring(Error),"test HTTP failure",1,true))
 else
  assert(Success and Validated==#Tiles)
  for Index,Tile in Tiles do assert(Values[Index]==Tile.Column) end
  for _,Count in Requests do assert(Count==1,"Pack fetched twice") end
  for _,Pack in Source.Packs do assert(next(Pack.Grids)==nil,"Consumed batch grid retained") end
  for _,Job in Pipeline.Jobs do assert(Job.Grid==nil,"Representative grid retained") end
  assert(Peak<=Workers and Peak==Workers)
 end
 return (os.clock()-Started)*1000
end
local Before,After=Run(1),Run(2)
Run(2,true)
print(string.format("PASS bounded pack overlap: %.1f -> %.1fms (simulated HTTP latency); exact ordered grids, one fetch/pack, validated partial negative packs and failure cleanup",Before,After))
local Cancelled,Calls=false,0
local Pipeline=Prefetch.New(Tiles,2,function(_,Checkpoint)
 Calls+=1;task.wait(0.04);Checkpoint();return {}
end,function() if Cancelled then error("test generation cancelled") end end)
task.wait(0.01);Cancelled=true;Pipeline:Cancel()
while Pipeline.Running>0 do task.wait() end
assert(Calls==2 and not pcall(Pipeline.Wait,Pipeline,Tiles[1],Step))
for _,Job in Pipeline.Jobs do assert(Job.Grid==nil) end
assert(not pcall(Prefetch.New,Tiles,5,function()end,Step))
print("PASS cancellation stops queued requests, discards pending results and exits all workers")
