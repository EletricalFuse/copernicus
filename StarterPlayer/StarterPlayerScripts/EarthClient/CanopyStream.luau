--!strict
local Storage=game:GetService("ReplicatedStorage")
local Batch=require(script.Parent.CanopyBatch)
local Builder=require(script.Parent.CanopyMeshBuilder)
local Stream={}
Stream.__index=Stream
Stream.MaxCells=32
Stream.TreesPerCell=128
Stream.MeshesPerCell=4
Stream.MaxCachedCells=64
Stream.MaxCachedMeshes=128
Stream.MinDistance=0

local function Dispose(Parts)
 for _,Record in Parts do
  Record.Part:Destroy()
  if Record.Editable then Record.Editable:Destroy() end
 end
end
local function Eligible(Option)
 return Option.CanopyTerrain and (Option.Priority==0 or Option.Priority==1) and Option.Distance>=Stream.MinDistance
  and Option.Candidate[1]=="Pine"
end
Stream.Eligible=Eligible

local function Signature(Cell,Options)
 local Keys={}
 for _,Option in Options do table.insert(Keys,tostring(#Option.Key)..":"..Option.Key) end
 table.sort(Keys)
 return Cell.."|"..table.concat(Keys,"|")
end

local function Same(Previous,Options)
 if #Previous~=#Options then return false end
 local Keys={};for _,Option in Previous do Keys[Option.Key]=true end
 for _,Option in Options do if not Keys[Option.Key] then return false end end
 return true
end

function Stream.New(Owner)
 return setmetatable({Owner=Owner,Enabled=false,Cells={},ByKey={},Order={},Geometry={},Cache={},CacheByKey={},CacheClock=0,CacheHits=0,Failures=0,BuildMilliseconds=0},Stream)
end

function Stream:Forget(Key)
 local Entry=self.Cache[Key]
 if not Entry then return false end
 for TreeKey,Record in Entry.Held or {} do
  self.Owner.Pool:Release(Record,0)
  if self.CacheByKey[TreeKey]==Entry then self.CacheByKey[TreeKey]=nil end
 end
 for _,Option in Entry.Options do if self.CacheByKey[Option.Key]==Entry then self.CacheByKey[Option.Key]=nil end end
 Dispose(Entry.Parts);self.Cache[Key]=nil
 return true
end

function Stream:EvictOldest()
 local Oldest,Stamp
 for Key,Entry in self.Cache do
  if not Stamp or Entry.CachedAt<Stamp then Oldest,Stamp=Key,Entry.CachedAt end
 end
 return if Oldest then self:Forget(Oldest) else false
end

function Stream:Remember(Entry)
 self.CacheClock+=1;Entry.CachedAt=self.CacheClock;Entry.Held=Entry.Held or {}
 local Obsolete={}
 for Key,Saved in self.Cache do if Saved.Cell==Entry.Cell and Saved~=Entry then table.insert(Obsolete,Key) end end
 for _,Key in Obsolete do self:Forget(Key) end
 local Key=Signature(Entry.Cell,Entry.Options)
 if self.Cache[Key] and self.Cache[Key]~=Entry then self:Forget(Key) end
 self.Cache[Key]=Entry
 for _,Option in Entry.Options do self.CacheByKey[Option.Key]=Entry end
 for _,Record in Entry.Parts do Record.Part.Parent=nil end
 while true do
  local Count,Meshes=0,0
  for _,Saved in self.Cache do Count+=1;Meshes+=#Saved.Parts end
  if Count<=Stream.MaxCachedCells and Meshes<=Stream.MaxCachedMeshes then break end
  self:EvictOldest()
 end
end

function Stream:Hold(Key,Record)
 local Entry=self.CacheByKey[Key]
 if not Entry or Entry.Models[Key]~=Record.Model then return false end
 Entry.Held[Key]=Record;Record.Model.Parent=nil
 return true
end

function Stream:RestoreHeld(Key)
 local Entry=self.CacheByKey[Key]
 local Record=if Entry then Entry.Held[Key] else nil
 if not Record or self.Owner.Visible[Key] then return end
 Entry.Held[Key]=nil
 self.Owner.Records[Key]=Record;self.Owner.Visible[Key]=Record.Model
 if Record.Model:GetAttribute("CanopyRole")=="Inner" then self.Owner.InnerVisible+=1 else self.Owner.OuterVisible+=1 end
 Record.Model.Parent=self.Owner.Folder
end

function Stream:Drop(Cell,Keep)

 local Entry=self.Cells[Cell]
 if not Entry then return end
 Entry.Cancelled=true
 for Key,Model in Entry.Models or {} do
  if self.Owner.Visible[Key]==Model then Model.Parent=if not Keep or (self.Owner.Pending and self.Owner.Pending.Desired[Key]) then self.Owner.Folder else nil end
  if self.ByKey[Key]==Entry then self.ByKey[Key]=nil end
 end
 if Keep and Entry.Ready and not self.Destroyed then self:Remember(Entry) else Dispose(Entry.Parts or {}) end
 self.Cells[Cell]=nil
end

function Stream:Reset()
 local Keys={};for Key in self.Cells do table.insert(Keys,Key) end
 for _,Key in Keys do self:Drop(Key) end
 while self:EvictOldest() do end
 self.Order={};self.Geometry={};self.Generation=self.Owner.Active
 self.Density=self.Owner.Density;self.Budget=self.Owner.Budget
 -- An in-flight upload retains the serial worker slot until its checkpoint
 -- disposes it. A reset must never start a second editable upload concurrently.
end

function Stream:Request(Enabled)
 self.Enabled=Enabled==true
 self:Reset();self:Publish()
 if self.Enabled and self.Owner.Pending then self:Reconcile(self.Owner.Pending) end
end

function Stream:Released(Key)
 local Entry=self.ByKey[Key]
 if Entry then self:Drop(Entry.Cell,true) end
end

function Stream:Reconcile(Pending)
 if not self.Enabled or self.Destroyed then return end
 if self.Generation~=self.Owner.Active or self.Density~=self.Owner.Density or self.Budget~=self.Owner.Budget then self:Reset() end
 local Selected,Order={},{}
 for _,Option in Pending.StreamOptions or Pending.Options do
  if Pending.Desired[Option.Key] and Eligible(Option) then
   local Cell=Option.CellKey
   if not Selected[Cell] and #Order<Stream.MaxCells then Selected[Cell]={};table.insert(Order,Cell) end
   if Selected[Cell] and #Selected[Cell]<Stream.TreesPerCell then table.insert(Selected[Cell],Option) end
  end
 end
 -- One unavailable/rejected source model must not hold an entire cell
 -- indefinitely. Bake a meaningful ready subset and grow it on later plans.
 self.WaitingTrees=0
 for _,Cell in Order do
  local Wanted=Selected[Cell]
  local Ready={}
  for _,Option in Wanted do
   local Model=self.Owner.Visible[Option.Key]
   if Model and Model:GetAttribute("CanopyRole")=="Inner" then table.insert(Ready,Option) else self.WaitingTrees+=1 end
  end
  if #Ready>=math.min(16,#Wanted) then Selected[Cell]=Ready end
 end
 local Removed={}
 for Cell,Entry in self.Cells do
  if not Selected[Cell] then table.insert(Removed,Cell) end
 end
 for _,Cell in Removed do self:Drop(Cell,true) end
 for _,Cell in Order do
  local Previous=self.Cells[Cell]
  if not Previous then
   for _,Saved in self.Cache do
    if Saved.Cell==Cell and (not Previous or Saved.CachedAt>Previous.CachedAt) then Previous=Saved end
   end
  end
  if Previous then
   local Stable,Seen={},{}
   for _,Old in Previous.Options do
    local Option=Pending.Desired[Old.Key]
    local Model=self.Owner.Visible[Old.Key]
    local Cached=self.CacheByKey[Old.Key]
    local Held=if Cached then Cached.Held[Old.Key] else nil
    if type(Option)=="table" and Eligible(Option) and Option.CellKey==Cell
     and ((Model and Model:GetAttribute("CanopyRole")=="Inner") or Held) then table.insert(Stable,Option);Seen[Option.Key]=true end
   end
   for _,Option in Selected[Cell] do if not Seen[Option.Key] and #Stable<Stream.TreesPerCell then table.insert(Stable,Option);Seen[Option.Key]=true end end
   Selected[Cell]=Stable
  end
  -- Recover held source records without cloning. They remain charged to the
  -- normal pool budget while warm, and cache eviction releases that budget.
  for _,Option in Selected[Cell] do self:RestoreHeld(Option.Key) end
  local Entry=self.Cells[Cell]
  if Entry and not Same(Entry.Options,Selected[Cell]) then self:Drop(Cell,true);Entry=nil end
  if not Entry then
   local Key=Signature(Cell,Selected[Cell])
   local Saved=self.Cache[Key]
   if Saved then
    local Complete=true
    local Models={}
    for _,Option in Selected[Cell] do
     local Model=self.Owner.Visible[Option.Key]
     if not Model or Model:GetAttribute("CanopyRole")~="Inner" then Complete=false;break end
     Models[Option.Key]=Model
    end
    if Complete then
     for TreeKey,Record in Saved.Held or {} do
      if self.Owner.Records[TreeKey]~=Record then self.Owner.Pool:Release(Record,0) end
     end
     Saved.Held={}
     self.Cache[Key]=nil;Saved.Cancelled=false;Saved.Options=Selected[Cell];Saved.Models=Models
     self.Cells[Cell]=Saved;self.CacheHits+=1
     for TreeKey,Model in Models do
      self.ByKey[TreeKey]=Saved
      if self.CacheByKey[TreeKey]==Saved then self.CacheByKey[TreeKey]=nil end
      Model.Parent=nil
     end
     for _,Record in Saved.Parts do Record.Part.Parent=self.Owner.Folder end
     Entry=Saved
    end
   end
   if not Entry then self.Cells[Cell]={Cell=Cell,Options=Selected[Cell],Parts={}} end
  end
 end
 self.Order=Order;self:Publish()
end

function Stream:Valid(Entry)
 if not self.Enabled or self.Destroyed or Entry.Cancelled or self.Cells[Entry.Cell]~=Entry then return false end
 if self.Generation~=self.Owner.Active or self.Density~=self.Owner.Density or self.Budget~=self.Owner.Budget then return false end
 local Pending=self.Owner.Pending
 if not Pending then return false end
 for _,Option in Entry.Options do
  local Desired=Pending.Desired[Option.Key]
  local Model=self.Owner.Visible[Option.Key]
  if type(Desired)~="table" or not Eligible(Desired) or not Model or Model:GetAttribute("CanopyRole")~="Inner" then return false end
  if Entry.Models and Entry.Models[Option.Key]~=Model then return false end
 end
 return true
end

function Stream:Start(Entry)
 local Models={}
 for _,Option in Entry.Options do Models[Option.Key]=self.Owner.Visible[Option.Key] end
 Entry.Models=Models
 for Key in Models do self.ByKey[Key]=Entry end
 self.Worker=Entry
 task.spawn(function()
  local Parts={}
  local Started,LastYield=os.clock(),os.clock()
  local function Checkpoint()
   assert(not Entry.Cancelled and self.Enabled and not self.Destroyed,"Streaming canopy build cancelled")
   if os.clock()-LastYield>=0.002 then task.wait();LastYield=os.clock() end
  end
  local Success,Issue=pcall(function()
   local Assets=Storage:FindFirstChild("Foliage")
   local Data=require(assert(Assets and Assets:FindFirstChild("CanopyGeometry"),"Missing canopy geometry"))
   assert(Data.Version==1,"Unsupported canopy geometry")
   local Items={}
   for _,Option in Entry.Options do
    Checkpoint()
    local Model=Models[Option.Key]
    local Template,_,Error,Parameters,ColorPart=self.Owner:Template(Option.Candidate,Option.Distance,"Inner")
    assert(Template,Error)
    local Crown=assert(Template:FindFirstChild(ColorPart,true),"Missing template crown")
    local Placed=assert(Model:FindFirstChild(ColorPart,true),"Missing placed crown")
    assert(Placed.Transparency==0 and not Placed:FindFirstChildOfClass("SurfaceAppearance"),"Streaming needs opaque material-only crowns")
    local Geometry=self.Geometry[Template]
    if not Geometry then Geometry=Batch.Geometry(assert(Data.Variants[Template.Name],"Missing exported crown"),Template,Crown);self.Geometry[Template]=Geometry end
    table.insert(Items,{Key=Option.Key,Geometry=Geometry,Frame=Model:GetPivot(),Scale=Model:GetAttribute("VariationScale") or Parameters.Scale,
     Color=Placed.Color,Material=Placed.Material,MaterialVariant=Placed.MaterialVariant,CastShadow=Placed.CastShadow,Reflectance=Placed.Reflectance})
   end
   local Groups=Batch.Pack(Items,Checkpoint,{Triangles=Batch.ProbeMaxTriangles,Vertices=Batch.ProbeMaxVertices})
   assert(#Groups<=Stream.MeshesPerCell,"Streaming cell exceeds mesh budget")
   for _,Group in Groups do
    Checkpoint();table.insert(Parts,Builder.Build(Group,Checkpoint,false))
    assert(Parts[#Parts].Static,"Streaming bake failed; original trees retained")
   end
   Checkpoint();assert(self:Valid(Entry),"Streaming cell changed during upload")
  end)
  if Success then
   -- No yields between showing the complete cell and hiding its originals.
   Entry.Parts=Parts;Entry.Ready=true;Entry.Trees=#Entry.Options
   for _,Record in Parts do Record.Part.Name="StreamedCanopy";Record.Part:SetAttribute("CellKey",Entry.Cell);Record.Part.Parent=self.Owner.Folder end
   for _,Model in Models do Model.Parent=nil end
   Entry.Milliseconds=(os.clock()-Started)*1000;self.BuildMilliseconds=Entry.Milliseconds
  else
   Dispose(Parts)
   if not Entry.Cancelled and self.Cells[Entry.Cell]==Entry then
    Entry.RetryAt=os.clock()+10;Entry.Issue=tostring(Issue);self.LastIssue=Entry.Issue;self.Failures+=1
   end
  end
  if self.Worker==Entry then self.Worker=nil end
  if not self.Destroyed then self:Publish() end
 end)
end

function Stream:Step()
 if not self.Enabled or self.Destroyed then return end
 if self.Generation~=self.Owner.Active or self.Density~=self.Owner.Density or self.Budget~=self.Owner.Budget then self:Reset();return end
 local Invalid={}
 for Cell,Entry in self.Cells do if Entry.Ready and not self:Valid(Entry) then table.insert(Invalid,Cell) end end
 for _,Cell in Invalid do self:Drop(Cell,true) end
 -- The committed entry is immutable while selection yields. Its checkpoint
 -- and membership validation cancel it if the next plan actually changes it.
 if self.Worker then return end
 for _,Cell in self.Order do
  local Entry=self.Cells[Cell]
  if Entry and not Entry.Ready and (not Entry.RetryAt or os.clock()>=Entry.RetryAt) and self:Valid(Entry) then
   self:Start(Entry);break
  end
 end
 self:Publish()
end

function Stream:Publish()
 local Cached,CacheMeshes,Held=0,0,0
 for _,Entry in self.Cache do
  Cached+=1;CacheMeshes+=#Entry.Parts
  for _ in Entry.Held or {} do Held+=1 end
 end
 local Cells,Trees,Meshes,Queued=0,0,0,0
 for _,Entry in self.Cells do
  if Entry.Ready then Cells+=1;Trees+=Entry.Trees;Meshes+=#Entry.Parts else Queued+=1 end
 end
 for Key,Value in {CanopyStreaming=self.Enabled,StreamCells=Cells,StreamTrees=Trees,StreamMeshes=Meshes,
  StreamWaitingTrees=self.WaitingTrees or 0,StreamCachedCells=Cached,StreamCachedMeshes=CacheMeshes,StreamHeldTrees=Held,StreamCacheHits=self.CacheHits,
  StreamQueuedCells=Queued,StreamBuilding=self.Worker~=nil,StreamFailures=self.Failures,StreamLastIssue=self.LastIssue or "",
  StreamBuildMilliseconds=self.BuildMilliseconds,StreamCellLimit=Stream.MaxCells,StreamTreeLimit=Stream.MaxCells*Stream.TreesPerCell,
  StreamMeshLimit=Stream.MaxCells*Stream.MeshesPerCell} do self.Owner.Folder:SetAttribute(Key,Value) end
end

function Stream:Destroy()
 self.Destroyed=true;self.Enabled=false;self:Reset()
end
return Stream
