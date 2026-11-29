local fs,luau=require("@lune/fs"),require("@lune/luau")
local Selection=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageSelection.luau"))()
local Options={}
for I=1,139314 do
 local Cell=(I*7919)%100
 Options[I]={Priority=I%3,CellDistance=100+Cell*10,CellKey="forest:"..Cell,Distance=(I*3571)%235000/100,Tier=I%8,Key="tree:"..I}
end
local Expected=table.clone(Options)
local Started=os.clock();table.sort(Expected,Selection.Before);local Native=(os.clock()-Started)*1000
local Checks,Last,Max=0,os.clock(),0
Started=os.clock()
Selection.Order(Options,function()
 Checks+=1;local Now=os.clock();Max=math.max(Max,Now-Last);Last=Now
end)
local Incremental=(os.clock()-Started)*1000
for I,Option in Options do assert(Option==Expected[I],"selection order changed") end
assert(Checks>1000)
assert(not pcall(Selection.Order,Options,function()error("cancelled")end))
assert(#Selection.Order({},function()end)==0)
local One={Expected[1]};assert(Selection.Order(One,function()end)[1]==One[1])
print(string.format("PASS 139,314-candidate ordering/cancellation: native %.1fms; checkpointed %.1fms; max checkpoint interval %.2fms; %d checkpoints (local, no waits)",Native,Incremental,Max*1000,Checks))
