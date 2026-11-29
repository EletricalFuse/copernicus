local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local Pool=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliagePool.luau"))()
local Placement=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliagePlacement.luau"))()
local Variation=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageVariation.luau"),{environment={
 require=function(V)return V end,game={GetService=function()return {WaitForChild=function()return {WaitForChild=function()return Placement end}end}end},Vector3=R.Vector3,CFrame=R.CFrame,Color3=R.Color3}})()
local function Template(Name)
 local T={Name=Name}
 function T:GetScale()return 1 end
 function T:Clone()
  local Part={Name="Foliage",Color=R.Color3.fromRGB(30,90,45),UsePartColor=false}
  function Part:IsA(Class)return Class=="BasePart" or Class=="UnionOperation" end
  local M={Name=Name,Destroyed=false}
  function M:GetDescendants()return {Part}end
  function M:ScaleTo(Scale)self.Scale=Scale end
  function M:SetAttribute(Key,Value)self[Key]=Value end
  function M:Destroy()self.Destroyed=true;self.Parent=nil end
  return M
 end
 return T
end
local Outer,Inner=Template("Pine_1_Outer"),Template("Pine_1_Inner")
local P=Pool.New()
local A=assert(P:Acquire(Outer,2));A.Model.Parent={}
local Params={Scale=1.1,RotationDegrees=30,TiltDegrees=3,TiltDirectionDegrees=15,HueDegrees=40,ColorSource="Original"}
Variation.Apply(A.Model,Outer,Params,"Foliage",A.Defaults)
local Color=A.Model:GetDescendants()[1].Color
P:Release(A,1);assert(P.Total==1 and P.Idle==1 and A.Model.Parent==nil and not A.Model.Destroyed)
local B,Reused=P:Acquire(Outer,2)
assert(B==A and Reused and P.Created==1 and P.Reused==1)
Params.HueDegrees=-70;Params.Scale=0.8
Variation.Apply(B.Model,Outer,Params,"Foliage",B.Defaults)
P:Release(B,1)
local C=P:Acquire(Outer,2)
Params.HueDegrees=40;Params.Scale=1.1
Variation.Apply(C.Model,Outer,Params,"Foliage",C.Defaults)
assert(C.Model:GetDescendants()[1].Color==Color and C.Model.Scale==1.1,"reuse must not accumulate hue/scale")
Params.HueDegrees=0;Variation.Apply(C.Model,Outer,Params,"Foliage",C.Defaults)
assert(C.Model:GetDescendants()[1].Color==C.Defaults[C.Model:GetDescendants()[1]].Color and not C.Model:GetDescendants()[1].UsePartColor)
local D=assert(P:Acquire(Inner,2));assert(D~=C and D.Model.Name==Inner.Name)
assert(P:Acquire(Outer,2)==nil,"active objects cannot be evicted for another clone")
P:Release(C,1)
local E=assert(P:Acquire(Inner,2));assert(E.Model.Name==Inner.Name and C.Model.Destroyed and P.Total==2)
P:Release(D,0);P:Release(E,0);assert(P.Total==0 and P.Idle==0)
-- Repeated visits across variants keep active+idle bounded, rather than growing
-- with the number of destination trees visited.
local Templates={Outer,Inner,Template("Pine_2_Outer"),Template("Pine_2_Inner")}
for Round=1,100 do
 local Active={}
 for I=1,100 do table.insert(Active,(assert(P:Acquire(Templates[(Round+I)%4+1],100))));assert(P.Total<=100)end
 for _,Record in Active do P:Release(Record,20);assert(P.Idle<=20 and P.Total<=100)end
end
local Held={};for Record in P.Records do table.insert(Held,Record)end
P:Reset();for _,Record in Held do assert(Record.Model.Destroyed)end
assert(P.Total==0 and P.Idle==0 and next(P.Records)==nil)
print("PASS pool: role/variant isolation, active+idle hard cap, bounded reserve, cold clones/warm reuse, authored color/union flags, no hue/scale drift, 10,000 assignments and full cleanup")
