local fs,luau=require("@lune/fs"),require("@lune/luau")
local Parent=setmetatable({}, {__index=function(_,Name) return Name end})
local Modules,Load={},nil
Load=function(Name)
 if not Modules[Name] then Modules[Name]=luau.load(fs.readFile("ReplicatedStorage/EarthShared/"..Name..".luau"),{
  environment={script={Parent=Parent},require=Load}})() end
 return Modules[Name]
end
local Data,TileMath,Presets=Load("StreamData"),Load("TileMath"),Load("TestPresets")
local function Step() end
local function Equal(A,B)
 assert(type(A)==type(B),"Ribbon field type changed")
 if type(A)~="table" then assert(A==B,"Ribbon field changed");return end
 assert(#A==#B,"Ribbon count/order changed")
 for Index,Value in A do Equal(Value,B[Index]) end
end
local function Compare(Layer,Tiles)
 local Started=os.clock()
 local Old={}
 for _,Tile in Tiles do Old[Tile]=#Data.ForTile(Layer,Tile)>0 end
 local Before=(os.clock()-Started)*1000
 Started=os.clock()
 local Presence=Data.PresenceForTiles(Layer,Tiles,Step)
 local After=(os.clock()-Started)*1000
 for _,Tile in Tiles do assert((Presence[Tile]==true)==Old[Tile],"Presence differs from full ribbon generation") end
 Started=os.clock()
 local IndexedPresence,Candidates=Data.PresenceForTiles(Layer,Tiles,Step,true)
 local IndexTime=(os.clock()-Started)*1000
 local Colors={}
 for Index in Layer.Nodes do Colors[Index]=if Index%3==0 then -1 else (Index*7919)%16777216 end
 local FullTime,IndexedTime,References=0,0,0
 for _,Tile in Tiles do
  assert((IndexedPresence[Tile]==true)==Old[Tile] and Candidates[Tile],"Missing explicit empty candidate list")
  References+=#Candidates[Tile]
  Started=os.clock()
  local Expected=Data.ForTile(Layer,Tile,Colors)
  FullTime+=(os.clock()-Started)*1000
  Started=os.clock()
  local Actual=Data.ForTile(Layer,Tile,Colors,Candidates[Tile])
  IndexedTime+=(os.clock()-Started)*1000
  Equal(Expected,Actual)
  Equal(Data.ForTile(Layer,Tile),Data.ForTile(Layer,Tile,nil,Candidates[Tile]))
 end
 print(string.format("PASS exact ribbons: %d references; full scan %.1fms -> index %.1fms + generation %.1fms (local, no waits)",References,FullTime,IndexTime,IndexedTime))
 return Before,After
end
local Tiles={}
for X=-3,3 do for Z=-3,3 do
 if not (X==0 and Z==0) then table.insert(Tiles,{MinX=X*100,MinZ=Z*100,Size=100}) end
end end
local Cases={
 {Nodes={},Edges={},Connections={}},
 {Nodes={{"a",-1,50},{"b",-1,50}},Edges={{1,2,2}}},
 {Nodes={{"a",101,50},{"b",201,50}},Edges={{1,2,2}}},
 {Nodes={{"a",-800,-800},{"b",800,800}},Edges={{1,2,100,true,true}}},
 {Nodes={{"a",-201,-100},{"b",201,-100}},Edges={{1,2,2,true,true}}},
 {Nodes={{"a",-500,0},{"b",500,0}},Edges={},Connections={{1,2,1000}}},
}
for _,Layer in Cases do Compare(Layer,Tiles) end
assert(next(Data.PresenceForTiles(Cases[1],{},Step))==nil)
assert(not pcall(Data.PresenceForTiles,Cases[2],{{MinX=1,MinZ=0,Size=100}},Step))
assert(not pcall(Data.PresenceForTiles,Cases[2],Tiles,function() error("cancelled") end))
assert(not pcall(Data.PresenceForTiles,Cases[2],Tiles,function() error("cancelled") end,true))
print("PASS exact stream presence: inclusive borders, widths/jitter, negative coordinates, long/zero-length edges, sparse plans, empty/hidden-only layers and cancellation")
for _,Entry in {{2000,"AlpsStreams"},{5000,"AlpsStreams5km"},{10000,"AlpsStreams10km"},{20000,"AlpsStreams20km"}} do
 local Layer=luau.load(fs.readFile("ServerStorage/EarthData/"..Entry[2]..".luau"),{environment={script={Parent=Parent},
  require=function(Name) return luau.load(fs.readFile("ServerStorage/EarthData/"..Name..".luau"))() end}})()
 local Settings=table.clone(Presets.GetStartup());Settings.RegionRadiusMeters=Entry[1]
 local Plan=TileMath.Plan(Settings)
 local Before,After=Compare(Layer,Plan)
 print(string.format("PASS real %dkm: %d tile flags identical; %.1f -> %.1fms (local no-wait presence benchmark)",Entry[1]/1000,#Plan,Before,After))
end
