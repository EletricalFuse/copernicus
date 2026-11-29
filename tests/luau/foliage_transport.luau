local fs,luau=require("@lune/fs"),require("@lune/luau")
local Instances={}
local function New(Class)
 local Object={ClassName=Class,Attributes={},Value=""}
 function Object:IsA(Name) return self.ClassName==Name end
 function Object:SetAttribute(Name,Value) self.Attributes[Name]=Value end
 function Object:GetAttribute(Name) return self.Attributes[Name] end
 function Object:FindFirstChild(Name)
  for _,Child in Instances do if Child.Parent==self and Child.Name==Name then return Child end end
  return nil
 end
 table.insert(Instances,Object)
 return Object
end
local Transport=luau.load(fs.readFile("ReplicatedStorage/EarthShared/FoliageTransport.luau"),{environment={Instance={new=New}}})()
for _,Size in {2,59999,60000,60001,199999,200000,247215,1000000} do
 local Payload=string.rep("7",Size)
 local Source=Transport.Write("Tile_0_0",Payload)
 for _,Part in Instances do if Part.Parent==Source then assert(#Part.Value<=60000 and #Part.Value<200000) end end
 assert(Transport.Read(Source)==Payload)
 local Part=Source:FindFirstChild("Part_1")
 Part.Parent=nil; assert(Transport.Read(Source)==nil)
 Part.Parent=Source
 local Saved=Part.Value; Part.Value=""; assert(Transport.Read(Source)==nil)
 Part.Value=Saved; assert(Transport.Read(Source)==Payload)
 Source:SetAttribute("Parts",nil); assert(Transport.Read(Source)==nil)
end
local Legacy=New("StringValue"); Legacy.Value="[]"
assert(Transport.Read(Legacy)=="[]")
Legacy.Value=""; assert(Transport.Read(Legacy)==nil)
local Triangle={0,1,0,10,2,0,0,1,10,0}
local Packed=Transport.PackGround({{Triangle},{table.clone(Triangle)},{Triangle}})
assert(Packed.Schema==2 and #Packed.Triangles==1 and #Packed.References==3)
for Index=1,3 do assert(Transport.GroundFor(Packed,Index)[1]==Triangle) end
assert(Transport.GroundFor(Packed,4)==nil)
assert(Transport.GroundFor({{Triangle}},1)[1]==Triangle)
print("PASS foliage transport: size boundaries, 247215-character regression, server writer, delayed replication and legacy payloads")
