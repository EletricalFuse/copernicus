local fs,luau,R=require("@lune/fs"),require("@lune/luau"),require("@lune/roblox")
local Placement=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliagePlacement.luau"))()
local V=luau.load(fs.readFile("StarterPlayer/StarterPlayerScripts/EarthClient/FoliageVariation.luau"),{environment={
 game={GetService=function() return {WaitForChild=function() return {WaitForChild=function() return Placement end} end} end},
 require=function(Value) return Value end,Vector3=R.Vector3,CFrame=R.CFrame,Color3=R.Color3}})()
local G=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliageGrounding.luau"))()
local Model={Attributes={}}
function Model:GetAttribute(Name) return self.Attributes[Name] end
local Samples={}
for Index=1,100 do
 local Candidate={"Pine",Index*37.3,0,Index*-41.7}
 local A,Issues=V.Resolve(Model,Candidate)
 local B=V.Resolve(Model,Candidate)
 assert(#Issues==0 and A.Scale==B.Scale and A.Orientation==B.Orientation and A.HueDegrees==B.HueDegrees)
 assert(A.Scale>=0.75 and A.Scale<=1.25 and A.RotationDegrees>=0 and A.RotationDegrees<=360 and A.TiltDegrees>=0 and A.TiltDegrees<=5 and math.abs(A.HueDegrees)<=5)
 Samples[A.HueDegrees]=true
 Model.Attributes.ScaleMin,Model.Attributes.ScaleMax=2,2
 assert(V.Resolve(Model,Candidate).HueDegrees==A.HueDegrees,"Scale settings must not reshuffle colors")
 Model.Attributes={}
end
local Count=0; for _ in Samples do Count+=1 end; assert(Count>95)
Model.Attributes={ScaleMin=1.5,ScaleMax=1.5,RotationMin=90,RotationMax=90,TiltMin=5,TiltMax=5,FoliageHueMin=0,FoliageHueMax=0}
local Candidate={"Pine",0,0,0}
local Fixed=V.Resolve(Model,Candidate)
assert(Fixed.Scale==1.5 and Fixed.RotationDegrees==90 and Fixed.TiltDegrees==5 and Fixed.HueDegrees==0)
for _,Invalid in {{ScaleMin=2,ScaleMax=1},{ScaleMin=0},{ScaleMin=0/0},{RotationMax=math.huge},{TiltMin=-1},{FoliageHueMax="green"}} do
 Model.Attributes=Invalid
 local A,Issues=V.Resolve(Model,Candidate)
 assert(#Issues==1 and A.Scale>=0.75 and A.Scale<=1.25 and math.abs(A.HueDegrees)<=5)
end
local Base=R.Color3.fromHSV(0.99,0.6,0.4)
local H,S,B=V.Color(Base,10):ToHSV()
assert(math.abs(H-((0.99+10/360)%1))<1e-5 and math.abs(S-0.6)<1e-5 and math.abs(B-0.4)<1e-5)
local Grey=R.Color3.fromRGB(80,80,80)
assert(V.Color(Grey,5)==Grey)
local Inherit={InheritGroundColor=true}
Model.Attributes={FoliageHueMin=0,FoliageHueMax=0}
local function Ground(Surface,Color)
	return V.Resolve(Model,{"Pine",0,1500,0,0,1,Surface,Color},Inherit)
end
assert(Ground("Snow",0xEEEEEE).GroundColor==R.Color3.fromRGB(238,238,238))
assert(Ground("Snow",0x555555).GroundColor==R.Color3.fromRGB(222,235,245))
assert(Ground("Grass",0xEEEEEE).ColorSource=="Snow","Snow imagery on forest-class ground must be recognized")
assert(Ground("Grass",0x328746).GroundColor==R.Color3.fromRGB(50,135,70))
for _,Color in {-1,0/0,math.huge,16777216,0.5,"green"} do assert(Ground("Grass",Color).GroundColor==nil) end
assert(Ground("Grass",0x885522).GroundColor==nil and Ground("Rock",0x328746).GroundColor==nil)
assert(V.Resolve(Model,{"Pine",0,1500,0,0,1},Inherit).GroundColor==nil,"Legacy candidate fallback")
Model.Attributes.InheritGroundColor=false
assert(Ground("Snow",0xEEEEEE).GroundColor==nil,"Per-model opt out")
Model.Attributes.InheritGroundColor=true
assert(V.Resolve(Model,{"Temperate",0,1500,0,0,1,"Grass",0x328746},{}).GroundColor~=nil,"Per-model opt in")
Model.Attributes.InheritGroundColor="yes"
local InvalidInherit,ColorIssues=Ground("Snow",0xEEEEEE)
assert(#ColorIssues==1 and InvalidInherit.GroundColor~=nil)
Model.Attributes={}
local Wood={Size=R.Vector3.new(2,6,2),CFrame=R.CFrame.new(50,53,70),IsA=function(_,Class) return Class=="BasePart" end}
function Model:FindFirstChild(Name) return if Name=="Wood" then Wood else nil end
function Model:GetPivot() return R.CFrame.new(50,50,70) end
local Bounds=V.TrunkBounds(Model,"Wood",Fixed)
assert(Bounds.MinY<0 and Bounds.BaseMaxY>0)
local Flat={{-100,0,-100,100,0,-100,100,0,100,0},{-100,0,-100,100,0,100,-100,0,100,0}}
local Slope={{-100,-20,-100,100,20,-100,100,20,100,0},{-100,-20,-100,100,20,100,-100,-20,100,0}}
local Settings={StudsPerMeter=1,ElevationExaggeration=1,WorldOffsetY=0,ElevationOriginMeters=0,FootprintStuds=8}
for _,Terrain in {Flat,Slope} do
 local Y=assert(G.Seat(Candidate,Terrain,Bounds,Settings))
 local PivotY=assert(G.PivotSeat(Candidate,Terrain,Bounds,Settings))
 assert(math.abs(PivotY-Y-0.04)<1e-8,"Small-model burial must be 0.01 studs")
 for _,X in {-1,1} do for _,Z in {-1,1} do
  local Point=Fixed.Orientation:VectorToWorldSpace(R.Vector3.new(X,0,Z)*Fixed.Scale)
  local Height=assert(G.Height(Terrain,Point.X,Point.Z))
  assert(Y+Point.Y<=Height-0.049,"Tilted/scaled base corner must be buried")
  assert(PivotY+Point.Y<=Height-0.009,"Paired tree bases must remain seated on slopes")
 end end
end
local Huge=table.clone(Fixed); Huge.Scale=100
assert(G.Seat(Candidate,Flat,V.TrunkBounds(Model,"Wood",Huge),Settings)==nil)
print("PASS variation: stable independent ranges, overrides/invalid values, HSV wrap/preservation, varied colors, transformed grounding on flats/slopes, supported footprint limit")
