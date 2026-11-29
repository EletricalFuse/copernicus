local fs, luau = require("@lune/fs"), require("@lune/luau")
local Modules, Load = {}, nil
Load = function(Name)
	if not Modules[Name] then
		Modules[Name] = luau.load(fs.readFile("ReplicatedStorage/EarthShared/" .. Name .. ".luau"), {
			environment = {script = {Parent = setmetatable({}, {__index = function(_, Key) return Key end})}, require = Load},
		})()
	end
	return Modules[Name]
end
local Network, Lookup, Rules = Load("WaterNetworkColors"), Load("WaterColorLookup"), Load("AppearanceRules")
local function Checkpoint() end
local function Face(Body, X, Z)
	return {BodyIndex = Body, MinX = X - 10, MaxX = X + 10, MinZ = Z - 10, MaxZ = Z + 10,
		Points = {{X = X - 10, Z = Z - 10}, {X = X + 10, Z = Z - 10}, {X = X, Z = Z + 10}}}
end
local Layer = {Nodes = {{"a", 0, 0}, {"b", 100, 0}, {"far", 5000, 0}}, Edges = {{1, 2, 2}, {2, 3, 2}}}
local Colors, Lakes, Diagnostics = Network.Build(Layer, {[1] = 0xFFFFFF, [2] = 0x39788C}, {[1] = 0.25, [2] = 1}, {}, {}, Checkpoint)
assert(Colors[1] ~= 0xFFFFFF and Diagnostics.Confidence[1] < Diagnostics.Confidence[2], "Weak pale samples must have limited influence")
assert(Diagnostics.Confidence[3] < Diagnostics.Confidence[2], "Network distance must reduce confidence")
local Existing = Lookup.Build({[3] = {Sample = {X = 200, Z = 200, Color = 0x345678}}}, Checkpoint)
Colors, Lakes, Diagnostics = Network.Build(Layer, {[1] = 0x39788C}, {[1] = 1},
	{Face(1, 50, 0), Face(2, 50, 25), Face(3, 200, 200)}, Existing, Checkpoint)
assert(Diagnostics.InheritedLakes == 1 and Lookup.Sample(Lakes, 1, 50, 0) ~= -1, "A segment crossing between nodes must color its connected missing lake")
assert(Lakes[2] == nil, "A nearby lake must remain isolated")
assert(Lakes[3] == Existing[3] and Lookup.Sample(Lakes, 3, 200, 200) == 0x345678, "Existing satellite lake colors must remain exact")
local NoFeedback = Network.Build(Layer, {}, {}, {Face(1, 50, 0)}, {[1] = Lakes[1]}, Checkpoint)
assert(NoFeedback[1] == Rules.PaletteColor("Water"), "Inherited lake colors must never become new source evidence")
local _, Empty, EmptyDiagnostics = Network.Build(Layer, {}, {}, {Face(1, 50, 0)}, {}, Checkpoint)
assert(next(Empty) == nil and EmptyDiagnostics.InheritedLakes == 0, "Unseeded water networks must not invent or reinforce colors")
local Linked = {Nodes = {{"a", 0, 0}, {"b", 48, 0}, {"c", 52, 0}, {"d", 100, 0}}, Edges = {{1, 2, 2}, {3, 4, 2}}}
Colors = Network.Build(Linked, {[1] = 0x345678}, {[1] = 1}, {Face(1, 50, 0)}, {}, Checkpoint)
assert(Colors[4] ~= Rules.PaletteColor("Water"), "Mapped lake contacts must connect entering and exiting streams")
Linked.Connections = {{2, 3, 4}}
Colors = Network.Build(Linked, {[1] = 0x345678}, {[1] = 1}, {}, {}, Checkpoint)
assert(Colors[4] ~= Rules.PaletteColor("Water"), "Underground connections must retain color propagation")
assert(not pcall(Network.Build, Layer, {[1] = 1}, {}, {}, {}, function() error("cancelled") end), "Cancellation must propagate")
print("PASS confidence blending, distance fade, lake segment intersections, lake network joins, imagery preservation, isolated/unseeded fallback and tunnel connectivity")

local FullScan = luau.load(fs.readFile("tests/luau/fixtures/water_network_full_scan.luau"), {
 environment={script={Parent=setmetatable({}, {__index=function(_,Name) return Name end})}, require=Load}})()
local function Equal(A,B)
 assert(type(A)==type(B), "Oracle type mismatch")
 if type(A)~="table" then assert(A==B,"Oracle value mismatch"); return end
 for Key,Value in A do Equal(Value,B[Key]) end
 for Key in B do assert(A[Key]~=nil,"Oracle extra key") end
end
local function Compare(Data, Seeds, Confidence, Faces, Existing)
 local A,B,C=FullScan.Build(Data,Seeds,Confidence,Faces,Existing,Checkpoint)
 local X,Y,Z=Network.Build(Data,Seeds,Confidence,Faces,Existing,Checkpoint)
 Equal(A,X);Equal(B,Y);Equal(C,Z)
end
local Faces={Face(1,-120,-120),Face(2,-120,-120),Face(3,120,120)}
for Index=4,304 do table.insert(Faces,Face(Index,(Index%21-10)*160,(math.floor(Index/21)-7)*180)) end
for Run=1,12 do
 local Data={Nodes={},Edges={},Connections={{1,2,4}}}
 for Index=1,80 do
  local X,Z=(Index%13-6)*170,(math.floor(Index/13)-3)*150
  if Index<=4 then X,Z=-120+({0,0.00001,-0.00001,10})[Index],-130 end
  table.insert(Data.Nodes,{tostring(Index),X,Z})
  if Index>1 then table.insert(Data.Edges,{Index-1,Index,2}) end
 end
 -- Long crossing, tangency, zero-length and disconnected edges.
 table.insert(Data.Nodes,{"same",Data.Nodes[80][2],Data.Nodes[80][3]})
 table.insert(Data.Edges,{80,81,2});table.insert(Data.Edges,{1,80,2})
 Compare(Data,{[Run]=0x39788C,[80]=0x345678},{[Run]=0.8,[80]=1},Faces,Existing)
end
Compare(Layer,{},{},nil,{})
local CancelCalls=0
assert(not pcall(Network.Build,Layer,{},{},Faces,{},function()
 CancelCalls+=1;if CancelCalls==3 then error("cancel during index build") end
end))
print("PASS spatial index matches independent full-scan oracle: overlaps/ties, tolerance, negative coordinates, long/zero-length edges, colors/confidence/inherited lakes and cancellation")

local Process,Serde=require("@lune/process"),require("@lune/serde")
if not Process.args[1] then return end
local Manifest=Serde.decode("json",fs.readFile(Process.args[1].."/manifest.json"))
local Parent=setmetatable({}, {__index=function(_,Name) return Name end})
local RealLayer=luau.load(fs.readFile("ServerStorage/EarthData/AlpsStreams20km.luau"), {environment={
 script={Parent=Parent}, require=function(Name) return luau.load(fs.readFile("ServerStorage/EarthData/"..Name..".luau"))() end}})()
local RealFaces=Load("WaterData").ForTile(Manifest.Water,{MinX=0,MinZ=0,Size=40000},20000)
local Seeds,Confidence={},{}
for Index=1,RealLayer.VisibleNodeCount or #RealLayer.Nodes do
 if Index%131==0 then Seeds[Index]=0x39788C+Index%128;Confidence[Index]=0.8 end
end
local Started=os.clock()
local A,B,C=FullScan.Build(RealLayer,Seeds,Confidence,RealFaces,{},Checkpoint)
local Before=(os.clock()-Started)*1000
Started=os.clock()
local X,Y,Z=Network.Build(RealLayer,Seeds,Confidence,RealFaces,{},Checkpoint)
local After=(os.clock()-Started)*1000
Equal(A,X);Equal(B,Y);Equal(C,Z)
print(string.format("PASS real full 20km topology: %d edges/%d lake faces; exact colors/confidence/inheritance; %.1f -> %.1fms (%.2fx), excluding waits, synthetic color seeds",#RealLayer.Edges,#RealFaces,Before,After,Before/After))
