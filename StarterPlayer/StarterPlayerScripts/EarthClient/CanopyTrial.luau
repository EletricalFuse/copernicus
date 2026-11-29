--!strict
local Run=game:GetService("RunService")
local Storage=game:GetService("ReplicatedStorage")
local Batch=require(script.Parent.CanopyBatch)
local Builder=require(script.Parent.CanopyMeshBuilder)
local Trial={}
Trial.__index=Trial

local function Dispose(Parts)
 for _,Record in Parts do
  Record.Part:Destroy()
  if Record.Editable then Record.Editable:Destroy() end
 end
end

function Trial.New(Owner)
 local Self=setmetatable({Owner=Owner,Enabled=false,Parts={},Keys={},Hidden={},Token=0,Geometry={},Samples={},SampleIndex=0,ReportTime=0,Warmup=60,Status="Trees",Building=false},Trial)
 Self.Connection=Run.RenderStepped:Connect(function(Delta)
  if Self.Building or Self.Isolating or (Self.Isolated and (Self.Owner.Selecting or not Self:IsPaused())) then return end
  if Self.Warmup>0 then Self.Warmup-=1;return end
  Self.SampleIndex=Self.SampleIndex%240+1;Self.Samples[Self.SampleIndex]=Delta*1000
  Self.ReportTime+=Delta
  if Self.ReportTime<1 then return end
  Self.ReportTime=0
  local Ordered=table.clone(Self.Samples)
  table.sort(Ordered)
  local Total,Slow=0,0
  for _,Value in Ordered do Total+=Value;if Value>50 then Slow+=1 end end
  local Folder=Owner.Folder
  Folder:SetAttribute("TrialFrameMean",Total/#Ordered)
  Folder:SetAttribute("TrialFrameP95",Ordered[math.ceil(#Ordered*0.95)])
  Folder:SetAttribute("TrialFrameMax",Ordered[#Ordered]);Folder:SetAttribute("TrialSlowFrames",Slow)
  Folder:SetAttribute("TrialFrameSamples",#Ordered)
 end)
 return Self
end

function Trial:Restore()
 for Key,Model in self.Hidden do
  -- A released pooled model may already represent a different tree.
  if self.Owner.Visible[Key]==Model then Model.Parent=self.Owner.Folder end
 end
 self.Hidden={}
end

function Trial:Reset()
 local Isolated=self.Isolated
 self.Isolated=false;self:RestoreOutside()
 self.Token+=1;self:Restore();Dispose(self.Parts)
 self.Building=false
 self.Parts={};self.Keys={};self.Pinned={};self.Geometry={};self.Groups=nil;self.DenseGroup=nil;self.Cell=nil;self.Failed=nil;self.Ready=false;self.SourceIssue=nil
 self.TreeCount=0;self.Triangles=0;self.Vertices=0;self.BuildMilliseconds=0;self.StaticCount=0
 self.BakeIssues=0;self.CapturedCells=0
 self.Generation=self.Owner.Active;self.Density=self.Owner.Density
 self.Budget=self.Owner.Budget
 self.LastAttempt=nil
 self.Samples={};self.SampleIndex=0;self.Warmup=60
 self.Isolated=Isolated
end

function Trial:RestoreOutside()
 for Key,Model in self.Outside or {} do if self.Owner.Visible[Key]==Model then Model.Parent=self.Owner.Folder end end
 self.Outside={};self.IsolationReady=false
end

function Trial:HideNew(Key,Model)
 if self.Isolated and (self.IsolationReady or self.Isolating) and not self.KeySet[Key] then
  self.Outside[Key]=Model;return true
 end
 return false
end

function Trial:Released(Key,Model)
 if self.Hidden[Key]==Model then self.Hidden[Key]=nil end
 if self.Outside and self.Outside[Key]==Model then self.Outside[Key]=nil end
end

function Trial:RequestIsolation(Enabled)
 self.Isolated=Enabled==true
 self.Samples={};self.SampleIndex=0;self.Warmup=60
 self.Owner.Folder:SetAttribute("TrialFrameSamples",0)
 if not self.Isolated then self:RestoreOutside() end
 self:Sync()
end

function Trial:Isolate()
 if self.IsolationReady or self.Isolating then return end
 self.Isolating=true;self.Outside=self.Outside or {};self.KeySet={}
 for _,Key in self.Keys do self.KeySet[Key]=true end
 local Token=self.Token
 task.spawn(function()
  local LastYield=os.clock()
  for Key,Model in self.Owner.Visible do
   if not self.Isolated or self.Destroyed or Token~=self.Token then break end
   if not self.KeySet[Key] then self.Outside[Key]=Model;Model.Parent=nil end
   if os.clock()-LastYield>=0.002 then task.wait();LastYield=os.clock() end
  end
  self.Isolating=false
  if not self.Destroyed and Token==self.Token and self.Isolated then
   self.IsolationReady=true;self.Samples={};self.SampleIndex=0;self.Warmup=60
  end
 end)
end

function Trial:IsPaused()
 return not self.Destroyed and self.Isolated==true and #self.Parts>0 and self.Ready==true
  and self.Generation==self.Owner.Active and self.Density==self.Owner.Density
  and self.Budget==self.Owner.Budget
end

function Trial:Request(Enabled)
 self.Enabled=Enabled==true
 self.LastAttempt=nil
 self.Samples={};self.SampleIndex=0;self.ReportTime=0;self.Warmup=60
 self.Owner.Folder:SetAttribute("TrialFrameSamples",0)
 if not self.Enabled then self:Restore();self.Status="Trees"
 else self.Failed=nil;self.Status="Waiting for foliage queue" end
 self:Sync()
end

function Trial:Publish()
 local Folder=self.Owner.Folder
 local Variants={}
 for _,Group in self.Groups or {} do
  for _,Item in Group.Items do if Item.Variant then Variants[Item.Variant]=true end end
 end
 local Names={};for Name in Variants do table.insert(Names,Name) end;table.sort(Names)
 local LargestTriangles,LargestVertices=0,0
 for _,Group in self.Groups or {} do
  LargestTriangles=math.max(LargestTriangles,Group.TriangleCount)
  LargestVertices=math.max(LargestVertices,Group.VertexCount)
 end
 for Key,Value in {CanopyTrial=self.Status,TrialCell=self.Cell or "",TrialTrees=self.TreeCount or 0,
  TrialMeshes=#self.Parts,TrialTriangles=self.Triangles or 0,TrialVertices=self.Vertices or 0,
  TrialBuildMilliseconds=self.BuildMilliseconds or 0,TrialStaticMeshes=self.StaticCount or 0,
  TrialBackgroundPaused=self:IsPaused(),TrialBakeIssues=self.BakeIssues or 0,
  TrialMeshSource=if self.Building then "Building "..(if self.Live then "Live" else "Baked") elseif #self.Parts>0 then (if self.AppliedLive then "Live" else "Baked") elseif self.Failed then (if self.Live then "Live failed" else "Baked failed") else (if self.Live then "Live (waiting)" else "Baked"),
  TrialSourceIssue=self.SourceIssue or "",TrialScopeCells=self.ScopeCells or 1,TrialCapturedCells=self.CapturedCells or 0,TrialProbeLimit=self.TreeLimit or 0,
  TrialProbeCapacity=if self.DenseGroup then #self.DenseGroup.Items else 0,
  TrialProbeVariants=table.concat(Names,","),TrialMeshTriangleLimit=Batch.ProbeMaxTriangles,
  TrialMeshVertexLimit=Batch.ProbeMaxVertices,TrialLargestMeshTriangles=LargestTriangles,
  TrialLargestMeshVertices=LargestVertices} do Folder:SetAttribute(Key,Value) end
end

function Trial:RequestScope(Cells)
 assert(Cells==1 or Cells==4 or Cells==8,"Invalid capture scope")
 if self.Building or self.Isolating or self.Destroyed then return false end
 if (self.ScopeCells or 1)==Cells then return true end
 self:Reset();self.ScopeCells=Cells;self.TreeLimit=0;self.Live=false
 self:Sync();return true
end

function Trial:ProbeGroups(Dense,Limit,Checkpoint)
 if (self.ScopeCells or 1)==1 then return Batch.Probe(Dense,Limit,Checkpoint) end
 local ByCell,Order={},{}
 for Index,Item in Dense.Items do
  if Limit>0 and Index>Limit then break end
  local Cell=Item.CellKey
  if not ByCell[Cell] then ByCell[Cell]={};table.insert(Order,Cell) end
  table.insert(ByCell[Cell],Item)
 end
 local Groups={}
 for _,Cell in Order do
  for _,Group in Batch.Pack(ByCell[Cell],Checkpoint,{Triangles=Batch.ProbeMaxTriangles,Vertices=Batch.ProbeMaxVertices}) do table.insert(Groups,Group) end
 end
 assert(#Groups<=16,"Regional capture exceeds 16-mesh safety limit")
 return Groups
end

function Trial:RequestTreeLimit(Limit)
 assert(type(Limit)=="number" and Limit==Limit and Limit>=0 and Limit<=4096 and Limit%1==0,"Invalid probe tree limit")
 if self.Building or self.Isolating or self.Destroyed then return false end
 local Previous=self.TreeLimit or 0
 self.TreeLimit=Limit;self.SourceIssue=nil;self.Failed=nil;self.LastAttempt=nil
 if not self.DenseGroup or #self.Parts==0 then self:Sync();return true end
 if Limit==Previous then self:Publish();return true end
 local Dense,Token,Mode=self.DenseGroup,self.Token,self.Live==true
 self.Building=true;self:Publish()
 task.spawn(function()
  local Parts,Groups,Keys={},{},{}
  local Started,LastYield=os.clock(),os.clock()
  local function Checkpoint()
   if self.Destroyed or Token~=self.Token then error("Probe size comparison cancelled") end
   if os.clock()-LastYield>=0.002 then task.wait();LastYield=os.clock() end
  end
  local Success,Message=pcall(function()
   Groups=self:ProbeGroups(Dense,Limit,Checkpoint)
   for _,Group in Groups do
    for _,Item in Group.Items do table.insert(Keys,Item.Key) end
    table.insert(Parts,Builder.Build(Group,Checkpoint,Mode))
    if (self.ScopeCells or 1)>1 then assert(Parts[#Parts].Static,"Regional bake failed; previous meshes retained") end
   end
   Checkpoint()
  end)
  if Success and Token==self.Token and not self.Destroyed then
   -- Restore the old membership before hiding the new prefix. Keep the full
   -- dense snapshot pinned so increasing size cannot select different trees.
   local Isolated=self.Isolated
   self.Isolated=false;self:RestoreOutside();self:Restore();Dispose(self.Parts)
   self.Parts=Parts;self.Groups=Groups;self.Keys=Keys;self.Isolated=Isolated
   self.TreeCount=#Keys;self.Triangles=0;self.Vertices=0;self.StaticCount=0;self.BakeIssues=0
   for Index,Group in Groups do
    self.Triangles+=Group.TriangleCount;self.Vertices+=Group.VertexCount
    if Parts[Index].Static then self.StaticCount+=1 end
    if Parts[Index].BakeIssue then self.BakeIssues+=1 end
   end
   self.AppliedLive=Mode;self.BuildMilliseconds=(os.clock()-Started)*1000
  else
   Dispose(Parts)
   if Token==self.Token and not self.Destroyed then
    self.TreeLimit=Previous;self.SourceIssue=tostring(Message)
    warn("[Canopy size comparison] Previous meshes retained: "..self.SourceIssue)
   end
  end
  if Token==self.Token then
   self.Building=false;self.Samples={};self.SampleIndex=0;self.Warmup=60
   if not self.Destroyed then self:Sync() end
  end
 end)
 return true
end

function Trial:RequestSource(Live)
 if self.Building or self.Destroyed then return end
 if Live and (self.ScopeCells or 1)>1 then self.SourceIssue="Regional captures require Baked; select Single batch for Live";self:Publish();return end
 local Previous=self.Live
 self.Live=Live==true;self.SourceIssue=nil;self.Failed=nil;self.LastAttempt=nil
 if not self.Groups or #self.Parts==0 then self:Sync();return end
 local Token=self.Token
 local Mode=self.Live
 local Groups=self.Groups
 self.Building=true;self.Samples={};self.SampleIndex=0;self.Warmup=60
 self.Owner.Folder:SetAttribute("TrialFrameSamples",0);self:Publish()
 task.spawn(function()
  local Ready={}
  local Started,LastYield=os.clock(),os.clock()
  local function Checkpoint()
   if self.Destroyed or Token~=self.Token then error("Mesh source comparison cancelled") end
   if os.clock()-LastYield>=0.002 then task.wait();LastYield=os.clock() end
  end
  local Success,Message=pcall(function()
   for _,Group in Groups do Checkpoint();table.insert(Ready,Builder.Build(Group,Checkpoint,Mode))
    if (self.ScopeCells or 1)>1 then assert(Ready[#Ready].Static,"Regional bake failed; previous meshes retained") end end
   Checkpoint()
  end)
  if Success and Token==self.Token and not self.Destroyed then
   Dispose(self.Parts);self.Parts=Ready;self.AppliedLive=Mode
   self.StaticCount=0;self.BakeIssues=0
   for _,Record in Ready do
    if Record.Static then self.StaticCount+=1 end
    if Record.BakeIssue then self.BakeIssues+=1 end
   end
   self.BuildMilliseconds=(os.clock()-Started)*1000
  else
   Dispose(Ready)
   if Token==self.Token and not self.Destroyed then
    self.Live=Previous;self.SourceIssue=tostring(Message);warn("[Canopy source comparison] Previous meshes retained: "..self.SourceIssue)
   end
  end
  if Token==self.Token then
   self.Building=false;self.Samples={};self.SampleIndex=0;self.Warmup=60
   if not self.Destroyed then self:Sync() end
  end
 end)
end

function Trial:Pin(Options,Position,Radius,Budget)
 -- Keep the exact comparison trees in both modes. This is a fixed-patch test,
 -- still charged to the normal visible budget. A benchmark snapshot stays
 -- fixed even when inspected up close or from outside its original radius.
 if self.Generation~=self.Owner.Active or self.Density~=self.Owner.Density then return end
 if #(self.Pinned or {})>Budget then return end
 for _,Saved in self.Pinned or {} do
  local Option=table.clone(Saved)
  -- Retain captured distance so inspecting it cannot swap Inner to Outer.
  Option.Priority=-1
  table.insert(Options,Option)
 end
end

function Trial:Sync()
 if self.Destroyed then return end
 if self.Generation~=self.Owner.Active or self.Density~=self.Owner.Density or self.Budget~=self.Owner.Budget then self:Reset() end
 if #self.Parts>0 then
  local Ready=true
  local Pending=self.Owner.Pending
  for _,Key in self.Keys do
   local Model=self.Owner.Visible[Key]
   if not Model or Model:GetAttribute("CanopyRole")~="Inner" or not Pending or not Pending.Desired[Key] then Ready=false;break end
  end
  self.Ready=Ready
  if self.Isolated and Ready then self:Isolate() end
  local Complete=self.Enabled and Ready
  if Complete then
   for _,Key in self.Keys do
    local Model=self.Owner.Visible[Key]
    if self.Hidden[Key]~=Model then self.Hidden[Key]=Model;Model.Parent=nil end
   end
   for _,Record in self.Parts do if Record.Part.Parent~=self.Owner.Folder then Record.Part.Parent=self.Owner.Folder end end
   self.Status="Meshes"
  else
   self:Restore()
   for _,Record in self.Parts do Record.Part.Parent=nil end
   self.Status=if self.Enabled then "Meshes cached; cell outside selection" else "Trees"
  end
 elseif (self.Enabled or self.Isolated) and not self.Building and not self.Failed then
  local Pending=self.Owner.Pending
  -- Only the fixed patch must finish; the rest of the forest can keep loading.
  local Now=os.clock()
  if Pending and not self.Owner.Selecting and Pending.ReleaseIndex>#Pending.Releases and (not self.LastAttempt or Now-self.LastAttempt>=1) then
   self.LastAttempt=Now;self:Start(Pending)
  end
 end
 self:Publish()
end

function Trial:Start(Pending)
 local Assets=Storage:FindFirstChild("Foliage")
 local DataScript=if Assets then Assets:FindFirstChild("CanopyGeometry") else nil
 if not DataScript then self.Failed="Missing crown geometry";self.Status=self.Failed;return end
 local Data=require(DataScript)
 if Data.Version~=1 then self.Failed="Unsupported crown geometry";self.Status=self.Failed;return end
 local Cell,Options=nil,{}
 local Complete=true
 local SelectedCells,CellTrees,CellCount={},{},0
 local Scope=self.ScopeCells or 1
 for _,Option in Pending.TrialOptions or Pending.Options do
  -- The selector supplies up to 4,096 nearby interior trees across cells.
  -- Preserve real positions rather than duplicating a small cell.
  if Pending.Desired[Option.Key] and Option.CanopyTerrain and Option.Priority==1 and Option.Distance>=80
   and (Option.Candidate[11] or 0)>8 then
   if Scope>1 then
    if not SelectedCells[Option.CellKey] and CellCount<Scope then SelectedCells[Option.CellKey]=true;CellCount+=1 end
    if not SelectedCells[Option.CellKey] or (CellTrees[Option.CellKey] or 0)>=1024/Scope then continue end
    CellTrees[Option.CellKey]=(CellTrees[Option.CellKey] or 0)+1
   end
   Cell=Cell or Option.CellKey;table.insert(Options,Option)
   local Model=self.Owner.Visible[Option.Key]
   if not Model or Model:GetAttribute("CanopyRole")~="Inner" then Complete=false end
  end
 end
 if not Cell then self.Status="Waiting for a distant forest interior";return end
 if not Complete then self.Status="Waiting for test patch trees";return end
 if #Options==0 or #Options>4096 then self.Failed="Test patch exceeds 4,096-tree safety limit";self.Status=self.Failed;return end
 -- Freeze the same placed Inner trees for both renderers; surrounding foliage
 -- and Outer/near trunks stay on the pooled renderer.
 local Token=self.Token
 local Mode=self.Live==true
 self.Pinned={}
 for _,Option in Options do table.insert(self.Pinned,table.clone(Option)) end
 self.Building=true;self.Status="Building fixed-patch comparison"
 task.spawn(function()
  local Ready,Keys,Groups,Dense={},{},nil,nil
  local LastYield=os.clock()
  local function Checkpoint()
   if self.Destroyed or Token~=self.Token then error("Canopy trial cancelled") end
   if os.clock()-LastYield>=0.002 then task.wait();LastYield=os.clock() end
  end
  local Started=os.clock()
  local Success,Message=pcall(function()
   local Items={}
   for _,Option in Options do
    Checkpoint()
    local Model=self.Owner.Visible[Option.Key]
    assert(Model and Model:GetAttribute("CanopyRole")=="Inner","Test cell changed during preparation")
    local Template,_,Issue,Parameters,ColorPart=self.Owner:Template(Option.Candidate,Option.Distance,"Inner")
    assert(Template,Issue)
    local Crown=assert(Template:FindFirstChild(ColorPart,true),"Missing template crown")
    local Placed=assert(Model:FindFirstChild(ColorPart,true),"Missing placed crown")
    assert(Placed.Transparency==0 and not Placed:FindFirstChildOfClass("SurfaceAppearance"),"Test needs opaque material-only crowns")
    local Geometry=self.Geometry[Template]
    if not Geometry then
     Geometry=Batch.Geometry(assert(Data.Variants[Template.Name],"Missing exported "..Template.Name),Template,Crown)
     self.Geometry[Template]=Geometry
    end
    table.insert(Items,{Key=Option.Key,CellKey=Option.CellKey,Variant=Template.Name,Geometry=Geometry,Frame=Model:GetPivot(),Scale=Model:GetAttribute("VariationScale") or Parameters.Scale,
     Color=Placed.Color,Material=Placed.Material,MaterialVariant=Placed.MaterialVariant,CastShadow=Placed.CastShadow,Reflectance=Placed.Reflectance})
    table.insert(Keys,Option.Key)
   end
   Groups=Batch.Pack(Items,Checkpoint)
   -- Diagnose the same near-limit batch in both sources without retaining
   -- dozens of live editable meshes. Packing still uses geometry ceilings.
   Dense=if Scope==1 then Groups[1] else {Items=Items}
   Groups=self:ProbeGroups(Dense,self.TreeLimit or 0,Checkpoint);Keys={}
   for _,Group in Groups do for _,Item in Group.Items do table.insert(Keys,Item.Key) end end
   for _,Group in Groups do
    Checkpoint();table.insert(Ready,Builder.Build(Group,Checkpoint,Mode))
    if Scope>1 then assert(Ready[#Ready].Static,"Regional bake failed; original trees retained") end
   end
   Checkpoint()
   self.TreeCount=#Keys;self.Triangles=0;self.Vertices=0;self.StaticCount=0;self.BakeIssues=0
   for Index,Group in Groups do
    self.Triangles+=Group.TriangleCount;self.Vertices+=Group.VertexCount
    if Ready[Index].Static then self.StaticCount+=1 end
    if Ready[Index].BakeIssue then self.BakeIssues+=1 end
   end
  end)
  if Success and Token==self.Token and not self.Destroyed then
   self.Parts=Ready;self.Keys=Keys;self.Groups=Groups;self.DenseGroup=Dense;self.AppliedLive=Mode;self.Cell=Cell;self.BuildMilliseconds=(os.clock()-Started)*1000
   local Included={};for _,Item in Dense.Items do Included[Item.Key]=true end
   local Pins={};for _,Option in self.Pinned do if Included[Option.Key] then table.insert(Pins,Option) end end
   self.Pinned=Pins
   local Cells={};self.CapturedCells=0
   for _,Item in Dense.Items do if not Cells[Item.CellKey] then Cells[Item.CellKey]=true;self.CapturedCells+=1 end end
   for _,Record in Ready do if Record.BakeIssue then warn("[Canopy bake validation] Using original live geometry: "..Record.BakeIssue);break end end
   self.Samples={};self.SampleIndex=0;self.Warmup=60
   self.Owner.Folder:SetAttribute("TrialFrameSamples",0)
  else
   Dispose(Ready)
   if Token==self.Token and not self.Destroyed then self.Pinned={};self.Failed=tostring(Message);self.Status="Canopy test failed; trees retained: "..self.Failed;warn(self.Status) end
  end
  if Token==self.Token then
   self.Building=false
   if not self.Destroyed then self:Sync() end
  end
 end)
end

function Trial:Destroy()
 self.Destroyed=true;self:Reset();self.Connection:Disconnect()
end
return Trial
