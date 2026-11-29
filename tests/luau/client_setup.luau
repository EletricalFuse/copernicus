local fs,luau=require("@lune/fs"),require("@lune/luau")
local function New(Class,Children)
 local Object={ClassName=Class,Children=Children or {},Disabled=false}
 function Object:IsA(Name) return self.ClassName==Name end
 function Object:FindFirstChild(Name) return self.Children[Name] end
 return Object
end
local Setup=luau.load(fs.readFile("ServerScriptService/EarthServer/ClientSetup.luau"))()
local Main=New("LocalScript")
local Modules=New("Folder",{WorldController=New("ModuleScript"),FoliageController=New("ModuleScript"),FoliageVariation=New("ModuleScript"),ForestStreamer=New("ModuleScript"),FoliageSettings=New("ModuleScript"),DebugController=New("ModuleScript")})
local Scripts=New("StarterPlayerScripts",{ClientMain=Main,EarthClient=Modules})
Modules.Children.FoliageVisibility=New("ModuleScript");Modules.Children.FoliagePool=New("ModuleScript")
for _,Name in {"FoliageSelection","CanopyBatch","CanopyMeshBuilder","CanopyTrial","CanopyStream","FoliageStress"} do Modules.Children[Name]=New("ModuleScript") end
local Player=New("StarterPlayer",{StarterPlayerScripts=Scripts})
local Shared=New("Folder",{FoliageGrounding=New("ModuleScript"),FoliagePlacement=New("ModuleScript"),FoliageTransport=New("ModuleScript"),ForestRegion=New("ModuleScript"),ForestRegionData=New("ModuleScript")})
local Storage=New("ReplicatedStorage",{EarthShared=Shared})
assert(Setup.Check(Player,Storage)==nil)
Main.Disabled=true; assert(string.find(Setup.Check(Player,Storage),"disabled",1,true))
Main.Disabled=false; Main.ClassName="ModuleScript"; assert(string.find(Setup.Check(Player,Storage),"must be a LocalScript",1,true))
Main.ClassName="LocalScript"; Scripts.Children.ClientMain=nil; assert(string.find(Setup.Check(Player,Storage),"Missing StarterPlayer",1,true))
Scripts.Children.ClientMain=Main
Modules.Children.FoliageController=nil; assert(Setup.Check(Player,Storage)=="Missing EarthClient.FoliageController ModuleScript")
Modules.Children.FoliageController=New("ModuleScript")
Shared.Children.FoliageTransport=nil; assert(Setup.Check(Player,Storage)=="Missing EarthShared.FoliageTransport ModuleScript")
print("PASS published client setup: complete, missing/disabled/wrong-class entry point, missing renderer and shared transport")
