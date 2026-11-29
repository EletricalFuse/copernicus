local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local V=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageVisibility.luau"),{environment={Vector3=R.Vector3}})()
local Camera={CFrame=R.CFrame.new(),FieldOfView=70,ViewportSize=R.Vector2.new(1920,1080)}
local View=V.New()
local Root=R.Vector3.zero
local FrontMin,FrontMax=R.Vector3.new(-32,0,-600),R.Vector3.new(32,25,-550)
local BackMin,BackMax=R.Vector3.new(-32,0,550),R.Vector3.new(32,25,600)
View:Begin(Camera,Root,0)
assert(View:Classify("front",FrontMin,FrontMax,true)==1)
assert(View:Classify("back",BackMin,BackMax,true)==nil)
assert(View:Test(R.Vector3.new(-1,0,20),R.Vector3.new(1,5,40))==0,"nearby trees behind camera must remain resident")
-- A crown/cell can intersect the frustum even when its center is outside.
assert(View:Test(R.Vector3.new(600,0,-600),R.Vector3.new(780,100,-550))==1)
Camera.CFrame=R.CFrame.Angles(0,math.pi,0)
View:Begin(Camera,Root,0.5)
assert(View:Classify("front",FrontMin,FrontMax,true)==2 and View:Classify("back",BackMin,BackMax,true)==1)
View:Begin(Camera,Root,9)
assert(View:Classify("front",FrontMin,FrontMax,true)==nil)
assert(View:Moved({CFrame=R.CFrame.new(100,0,0)}))
Camera.CFrame=R.CFrame.new()
View:Reset()
local Rays=0
local Blocked=function()Rays+=1;return true end
View:Begin(Camera,Root,3,Blocked)
assert(View:Classify("hill",FrontMin,FrontMax,true)==1);assert(View:ProbeQueued()==9)
View:Begin(Camera,Root,4,Blocked)
assert(View:Classify("hill",FrontMin,FrontMax,true)==1);assert(View:ProbeQueued()==9)
View:Begin(Camera,Root,13,Blocked)
assert(View:Classify("hill",FrontMin,FrontMax,true)==nil,"confirmed occlusion must expire visible retention")
Camera.CFrame=R.CFrame.new(10,0,0)
View:Begin(Camera,Root,13.1,Blocked)
assert(View:Classify("hill",FrontMin,FrontMax,true)==1,"camera movement invalidates occlusion confidence")
local Calls=0
local ClearCorner=function()Calls+=1;return Calls%9~=1 end
View:Reset()
for Time=7,10 do
 View:Begin(Camera,Root,Time,ClearCorner)
 assert(View:Classify("gap",FrontMin,FrontMax,true)==1)
 View:ProbeQueued()
end
View:Begin(Camera,Root,11,Blocked)
for I=1,100 do View:Classify("budget"..I,FrontMin,FrontMax,true)end
assert(View:ProbeQueued()<=36,"occlusion ray budget is independent of tree count")
View:Begin(nil,Root,12)
assert(View:Classify("headless",BackMin,BackMax,true)==0)
local Options={}
for I=1,10000 do table.insert(Options,{Position=R.Vector3.new(I%64,0,-500-math.floor(I/64))})end
local Cells=V.Cells(Options,"forest",function()end)
local Output={};View:Append(Cells,Output,function()end)
assert(#Output==#Options)
local First=Output[1]
local Priority,Distance=First.Priority,First.CellDistance
View:Begin(nil,R.Vector3.new(500,0,0),29)
local NextOutput={};View:Append(Cells,NextOutput,function()end)
assert(NextOutput[1]~=First and First.Priority==Priority and First.CellDistance==Distance,"new selections must not mutate the builder's committed options")
assert(Options[1].Priority==nil,"cached candidate metadata stays immutable")
View:Begin(nil,Root,45);assert(next(View.History)==nil)
print("PASS visibility: near safety, conservative frustum bounds, turn retention/expiry, terrain confirmations, clear-corner safety, camera invalidation, 36-ray ceiling, cell grouping and history eviction")
