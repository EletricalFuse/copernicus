local Benchmark={}
function Benchmark.Start(Plants)
 if not game:GetService("RunService"):IsStudio() then return end
 task.spawn(function()
  local Storage=game:GetService("ReplicatedStorage")
  local Remote=Storage:WaitForChild("EarthFoliageBenchmark",10)
  if not Remote then return end
  local Args=Remote:InvokeServer("config")
  if type(Args)~="table" or Args.kind~="earth-foliage-benchmark-v1" then return end
  local Run=game:GetService("RunService")
  local Stats=require(Storage.EarthShared.BenchmarkStats)
  local EngineStats
  pcall(function() EngineStats=game:GetService("Stats") end)
  local function Memory()
   local Values={}
   if not EngineStats then return Values end
   pcall(function() Values.totalMb=EngineStats:GetTotalMemoryUsageMb() end)
   pcall(function() Values.instances=EngineStats.InstanceCount end)
   pcall(function()
    Values.categoryTracking=EngineStats.MemoryTrackingEnabled
    if not Values.categoryTracking then return end
    for _,Name in {"GraphicsMeshParts","LuaHeap","Instances"} do
     local Ok,Value=pcall(function() return EngineStats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag[Name]) end)
     if Ok then Values[Name.."Mb"]=Value end
    end
   end)
   return Values
  end
  local Started=os.clock()
  local Deadline=Started+(Args.timeoutSeconds or 900)-5
  local Messages,Phases={},{}
  local WorldStatus
  local Input=game:GetService("UserInputService")
  local Focus,FocusChanges="unknown",0
  local Focused=Input.WindowFocused:Connect(function() Focus="focused";FocusChanges+=1 end)
  local Released=Input.WindowFocusReleased:Connect(function() Focus="unfocused";FocusChanges+=1 end)
  local Logs=game:GetService("LogService").MessageOut:Connect(function(Message,Kind)
   if #Messages<100 and (Kind==Enum.MessageType.MessageError or Kind==Enum.MessageType.MessageWarning) then
    table.insert(Messages,{message=Message,kind=Kind.Name})
   end
  end)
  local function Await(Label,Predicate)
   while not Predicate() do
    assert(os.clock()<Deadline,"Timed out waiting for "..Label)
    task.wait(0.1)
   end
  end
  local function Attributes(Folder)
   local Result={}
   for Key,Value in Folder:GetAttributes() do
    if type(Value)=="number" or type(Value)=="string" or type(Value)=="boolean" then Result[Key]=Value end
   end
   return Result
  end
  local StreamingRun=not Args.batchSizes and Plants.Stream~=nil
  local Transitions={}
  local function Sample(Mode,Frame,Cells,Limit,Snapshot)
    task.wait(Args.warmupSeconds or 3)
    local Samples={}
    local Before,Peak=Memory(),{}
    for Key,Value in Before do if type(Value)=="number" then Peak[Key]=Value end end
    local MemoryElapsed=0
    local InitialFocus,InitialChanges=Focus,FocusChanges
    local UnfocusedFrames,UnknownFrames=0,0
    local Connection=Run.RenderStepped:Connect(function(Delta)
     table.insert(Samples,Delta*1000)
     MemoryElapsed+=Delta
     if MemoryElapsed>=1 then
      MemoryElapsed=0
      for Key,Value in Memory() do if type(Value)=="number" then Peak[Key]=math.max(Peak[Key] or Value,Value) end end
     end
     if Focus=="unfocused" then UnfocusedFrames+=1 elseif Focus=="unknown" then UnknownFrames+=1 end
    end)
    task.wait(Args.sampleSeconds or 15)
    Connection:Disconnect()
    local Measurement=Stats.Summarize(Samples)
    Measurement.memory={before=Before,after=Memory(),peak=Peak};Measurement.requestedCells=Cells
    Measurement.mode=Mode;Measurement.requestedTrees=Limit;Measurement.actualTrees=if StreamingRun then Plants.Folder:GetAttribute("StreamTrees") or 0 else #Snapshot
    Measurement.attributes=Attributes(Plants.Folder)
    Measurement.camera={Frame:GetComponents()}
    Measurement.focusAtStart=InitialFocus;Measurement.focusAtEnd=Focus
    Measurement.focusChanges=FocusChanges-InitialChanges
    Measurement.unfocusedFrames=UnfocusedFrames;Measurement.unknownFocusFrames=UnknownFrames
    Measurement.performanceComparable=InitialFocus=="focused" and UnfocusedFrames==0 and UnknownFrames==0 and FocusChanges==InitialChanges
    table.insert(Phases,Measurement)
  end
  local Success,Failure=xpcall(function()
   Plants:SetDensity(Args.density or 8)
   Await("world status",function() WorldStatus=Storage:FindFirstChild("EarthStatus");return WorldStatus~=nil end)
   if StreamingRun and Plants.Stress then Plants:SetFoliageStress(true) end
   Await("world generation",function()
    assert(WorldStatus:GetAttribute("State")~="Failed",WorldStatus:GetAttribute("LastError") or "World generation failed")
    if Plants.Stress and Plants.Stress.Enabled and WorldStatus:GetAttribute("State")~="Ready" then
     Transitions.persistentBeforeWorldReadyTrees=math.max(Transitions.persistentBeforeWorldReadyTrees or 0,Plants.Stress.Trees)
    end
    return WorldStatus:GetAttribute("State")=="Ready"
   end)
   local Camera=assert(workspace.CurrentCamera,"Missing camera")
   Camera.CameraType=Enum.CameraType.Scriptable
   if Args.camera then
    local P,T=Args.camera.position,Args.camera.target
    Camera.CFrame=CFrame.lookAt(Vector3.new(P[1],P[2],P[3]),Vector3.new(T[1],T[2],T[3]))
   end
   local Frame=Camera.CFrame
   if StreamingRun then
    if Plants.Stress then
     Await("persistent mesh batches",function()
      assert(Plants.Stress.Failures==0,Plants.Stress.Issue)
      return Plants.Stress.Trees>=256
     end)
     Plants:PauseFoliageStress(true)
     Await("paused stress upload cleanup",function() return not Plants.Stress.Worker end)
     local Count=Plants.Stress.Trees
     local Parts=table.clone(Plants.Stress.Parts)
     assert(Plants.Pool.Total==0,"Direct stress meshes retained source models")
     local Root=game:GetService("Players").LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
     local RootFrame,WasAnchored=Root.CFrame,Root.Anchored
     Root.Anchored=true
     Root.CFrame=RootFrame*CFrame.new(5000,0,0)
     Camera.CFrame=Frame*CFrame.Angles(0,math.pi,0)
     Sample("Persistent stress paused after movement",Camera.CFrame,0,0,{})
     Phases[#Phases].actualTrees=Count;Phases[#Phases].functionalOnly=true
     assert(Plants.Stress.Trees==Count,"Paused stress generation advanced")
     for _,Record in Parts do assert(Record.Part.Parent==Plants.Folder,"Movement removed a persistent mesh") end
     Transitions.persistentTrees=Count;Transitions.persistentMeshes=#Parts;Transitions.persistentPoolModels=Plants.Pool.Total
     Root.CFrame=RootFrame;Root.Anchored=WasAnchored;Camera.CFrame=Frame
     Plants:PauseFoliageStress(false)
     Await("persistent stress resume",function()
      assert(Plants.Stress.Failures==0,Plants.Stress.Issue)
      return Plants.Stress.Trees>Count
     end)
     Plants:SetFoliageStress(false)
     Await("stress upload cancellation",function() return not Plants.Stress.Worker end)
     assert(#Plants.Stress.Parts==0 and Plants.Stress.Trees==0,"Stress disable retained mesh allocations")
     Transitions.persistentMovementKeptMeshes=true;Transitions.persistentResume=true;Transitions.persistentDisableCleared=true
    end
    Plants:SetCanopyStreaming(true)
    Await("four streamed cells",function() return (Plants.Folder:GetAttribute("StreamCells") or 0)>=4 end)
    Sample("Streaming",Frame,32,0,{})
    Phases[#Phases].functionalOnly=true
    local Before,Models,OriginalParts={},{},{}
    for Cell,Entry in Plants.Stream.Cells do
     if Entry.Ready then Before[Cell]=true;OriginalParts[Cell]=Entry.Parts;for Key,Model in Entry.Models do Models[Key]=Model end end
    end
    Camera.CFrame=Frame*CFrame.Angles(0,math.pi,0)
    local Turned=Camera.CFrame
    Await("streaming selection after camera turn",function()
     local Pending=Plants.Pending
     return not Plants.Selecting and Pending and Pending.Frame and Pending.Frame.LookVector:Dot(Turned.LookVector)>0.99
    end)
    Await("streamed cells after camera turn",function() return (Plants.Folder:GetAttribute("StreamCells") or 0)>=1 end)
    local Removed=0
    for Cell in Before do if not Plants.Stream.Cells[Cell] then Removed+=1 end end
    assert(Removed>0,"Camera turn did not release any captured streaming cells")
    Transitions.removedCellsAfterTurn=Removed
    Sample("Streaming turned",Turned,32,0,{})
    Phases[#Phases].functionalOnly=true
    local CachedParts={}
    for _,Entry in Plants.Stream.Cache do CachedParts[Entry.Cell]=Entry.Parts end
    local Hits=Plants.Stream.CacheHits
    local ReturnStarted=os.clock()
    Camera.CFrame=Frame
    Await("cached mesh return",function()
     local Pending=Plants.Pending
     return not Plants.Selecting and Pending and Pending.Frame and Pending.Frame.LookVector:Dot(Frame.LookVector)>0.99 and Plants.Stream.CacheHits>Hits
    end)
    local Reused=0
    for Cell,Parts in OriginalParts do
     local Entry=Plants.Stream.Cells[Cell]
     if Entry and Entry.Parts==Parts then Reused+=1 end
    end
    local ReusedCached=0
    for Cell,Parts in CachedParts do
     local Entry=Plants.Stream.Cells[Cell]
     if Entry and Entry.Parts==Parts then ReusedCached+=1 end
    end
    assert(ReusedCached>0,"Returning camera view did not reuse an existing cached baked mesh")
    Transitions.reusedCachedCells=ReusedCached
    Transitions.returnDelaySeconds=os.clock()-ReturnStarted
    Transitions.reusedOriginalCells=Reused
    Sample("Streaming returned",Frame,32,0,{})
    Phases[#Phases].functionalOnly=true
    Plants:SetCanopyStreaming(false)
    assert(Plants.Folder:GetAttribute("StreamMeshes")==0,"Disabling streaming retained meshes")
    for Key,Model in Models do if Plants.Visible[Key]==Model then assert(Model.Parent==Plants.Folder,"Original tree was not restored") end end
    Transitions.disableRestoredTrees=true
    Sample("Trees restored",Frame,0,0,{})
    Phases[#Phases].functionalOnly=true
    return
   end
   Plants:SetCanopyIsolation(true);Plants:SetCanopyTest(true)
   local Trial=Plants.Trial
   local function Ready()
    assert(not Trial.Failed,Trial.Failed)
    assert(not Trial.SourceIssue,Trial.SourceIssue)
    return not Trial.Building and Trial.Ready and Trial.IsolationReady and not Trial.Isolating and not Plants.Selecting
   end
   Await("captured canopy batch",Ready)
   for _,Cells in (if Args.batchSizes then {1} else {4,8}) do
    if Cells>1 then
     assert(Plants:SetCanopyScope(Cells),"Capture scope request was busy")
     Await("regional capture "..Cells,Ready)
    end
   local DenseKeys=table.clone(Trial.Keys)
   for _,Limit in Args.batchSizes or {0} do
    assert(Plants:SetCanopyProbeSize(Limit),"Probe size request was busy")
    Await("probe size "..Limit,Ready)
    local Snapshot=table.clone(Trial.Keys)
    local Expected=if Limit==0 then #DenseKeys else math.min(Limit,#DenseKeys)
    assert(#Snapshot==Expected,"Probe size does not match frozen dense batch")
    for Index,Key in Snapshot do assert(Key==DenseKeys[Index],"Size probe selected different trees") end
    for _,Mode in (if Cells==1 then {"Trees","Baked","Live"} else {"Trees","Baked"}) do
    assert(os.clock()<Deadline,"Benchmark deadline reached")
    Camera.CFrame=Frame
    if Mode=="Trees" then Plants:SetCanopyTest(false)
    else
     Plants:SetCanopyTest(true)
     Plants:SetCanopyMeshSource(Mode=="Live")
    end
    Await(Mode.." renderer",Ready)
    assert(#Trial.Keys==#Snapshot,"Captured batch changed")
    for Index,Key in Snapshot do assert(Trial.Keys[Index]==Key,"Captured trees changed") end
    if Mode=="Baked" then assert(Trial.StaticCount==#Trial.Parts,"Baked mode fell back to live geometry") end
    Sample(Mode,Frame,Cells,Limit,Snapshot)
    end
   end
   end
  end,debug.traceback)
  Logs:Disconnect();Focused:Disconnect();Released:Disconnect()
  Remote:InvokeServer("result",{success=Success,error=if Success then nil else tostring(Failure),
   elapsedSeconds=os.clock()-Started,phases=Phases,clientMessages=Messages,
   foliage=Attributes(Plants.Folder),world=if WorldStatus then Attributes(WorldStatus) else {},
   transitions=Transitions,scope=if StreamingRun then "bounded streaming, camera turn, cached return and disable" elseif Args.batchSizes then "batch size sweep, patch only" else "bounded regional capture, patch only",
   memoryScope="Client session totals include retained reference trees and cached meshes; not production memory savings",visualValidation="not performed"})
 end)
end
return Benchmark
