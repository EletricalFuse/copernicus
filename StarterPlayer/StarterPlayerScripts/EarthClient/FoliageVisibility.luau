--!strict
local Visibility={CellStuds=64,NearStuds=60,PaddingStuds=24,RetentionSeconds=8}
Visibility.__index=Visibility

function Visibility.New()
 return setmetatable({History={},ProbeCursor=0,Epoch=0},Visibility)
end

function Visibility:Reset()
 self.History={};self.ValidationFrame=nil;self.ProbeCursor=0
end

function Visibility:Begin(Camera,Root,Now,Trace)
 self.SelectedCells=0;self.CulledCells=0
 self.Camera=Camera;self.Root=Root;self.Now=Now;self.Trace=Trace;self.Probes={};self.ProbeKeys={}
 if Camera then
  self.Frame=Camera.CFrame
  local Size=Camera.ViewportSize
  self.TanY=math.tan(math.rad(Camera.FieldOfView)*0.5)*1.2
  self.TanX=self.TanY*math.max(Size.X,1)/math.max(Size.Y,1)
  if not self.ValidationFrame or (self.Frame.Position-self.ValidationFrame.Position).Magnitude>4
   or self.Frame.LookVector:Dot(self.ValidationFrame.LookVector)<0.995 then
   self.Epoch+=1;self.ValidationFrame=self.Frame
  end
 else self.Frame=nil end
 for Key,H in self.History do if Now-H.Touched>12 then self.History[Key]=nil end end
end

function Visibility:Moved(Camera)
 if not self.Frame then return Camera~=nil end
 return not Camera or (Camera.CFrame.Position-self.Frame.Position).Magnitude>16
  or Camera.CFrame.LookVector:Dot(self.Frame.LookVector)<0.966
end

function Visibility:Test(Min,Max)
 local DX=math.max(Min.X-self.Root.X,0,self.Root.X-Max.X)
 local DY=math.max(Min.Y-self.Root.Y,0,self.Root.Y-Max.Y)
 local DZ=math.max(Min.Z-self.Root.Z,0,self.Root.Z-Max.Z)
 if not self.Frame or DX*DX+DY*DY+DZ*DZ<=Visibility.NearStuds^2 then return 0 end
 local Center=(Min+Max)*0.5
 local Radius=(Max-Min).Magnitude*0.5+Visibility.PaddingStuds
 local Point=self.Frame:PointToObjectSpace(Center)
 local Depth=-Point.Z
 if Depth+Radius<=0 then return nil end
 if math.abs(Point.X)>Depth*self.TanX+Radius*math.sqrt(1+self.TanX^2)
  or math.abs(Point.Y)>Depth*self.TanY+Radius*math.sqrt(1+self.TanY^2) then return nil end
 return 1
end

function Visibility:Classify(Key,Min,Max,Probe)
 local H=self.History[Key] or {Seen=-math.huge,Blocked=0}
 self.History[Key]=H;H.Touched=self.Now
 local Priority=self:Test(Min,Max)
 if Priority==1 and Probe and self.Trace and not self.ProbeKeys[Key] then
  self.ProbeKeys[Key]=true;table.insert(self.Probes,{Key=Key,Min=Min,Max=Max})
 end
 if Priority==1 and H.Epoch==self.Epoch and H.Blocked>=2 then Priority=nil end
 if Priority~=nil then H.Seen=self.Now;return Priority end
 return if self.Now-H.Seen<=Visibility.RetentionSeconds then 2 else nil
end

-- Conservative cell probes, never per-tree rays. Require two blocked samples
-- separated in time, and invalidate confidence when the camera moves or turns.
function Visibility:ProbeQueued()
 local Count=#self.Probes
 if Count==0 then return 0 end
 local Rays=0
 for _=1,math.min(4,Count) do
  self.ProbeCursor=self.ProbeCursor%Count+1
  local P=self.Probes[self.ProbeCursor]
  local H=self.History[P.Key]
  if H.ProbedAt and H.Epoch==self.Epoch and self.Now-H.ProbedAt<0.75 then continue end
  local Pad=Visibility.PaddingStuds
  local Min,Max=P.Min-Vector3.new(Pad,Pad,Pad),P.Max+Vector3.new(Pad,Pad,Pad)
  local Blocked=true
  for _,X in {Min.X,Max.X} do for _,Y in {Min.Y,Max.Y} do for _,Z in {Min.Z,Max.Z} do
   Rays+=1
   if not self.Trace(self.Frame.Position,Vector3.new(X,Y,Z)) then Blocked=false end
  end end end
  Rays+=1
  if not self.Trace(self.Frame.Position,(Min+Max)*0.5) then Blocked=false end
  H.Blocked=if Blocked then (if H.Epoch==self.Epoch then H.Blocked+1 else 1) else 0
  H.ProbedAt=self.Now;H.Epoch=self.Epoch
 end
 return Rays
end

function Visibility.Cells(Options,Prefix,Checkpoint)
 local Cells={}
 for Index,Option in Options do
  local P=Option.Position
  local Key=Prefix..":"..math.floor(P.X/Visibility.CellStuds)..":"..math.floor(P.Z/Visibility.CellStuds)
  local Cell=Cells[Key]
  if not Cell then Cell={Key=Key,Min=P,Max=P,Options={}};Cells[Key]=Cell end
  Cell.Min=Vector3.new(math.min(Cell.Min.X,P.X),math.min(Cell.Min.Y,P.Y),math.min(Cell.Min.Z,P.Z))
  Cell.Max=Vector3.new(math.max(Cell.Max.X,P.X),math.max(Cell.Max.Y,P.Y),math.max(Cell.Max.Z,P.Z))
  table.insert(Cell.Options,Option)
  if Index%128==0 then Checkpoint() end
 end
 return Cells
end

function Visibility:Append(Cells,Options,Checkpoint)
 local Selected,Culled=0,0
 for _,Cell in Cells do
  local Priority=self:Classify(Cell.Key,Cell.Min,Cell.Max,true)
  if Priority~=nil then
   Selected+=1
   local Distance=((Cell.Min+Cell.Max)*0.5-self.Root).Magnitude
   for Index,Cached in Cell.Options do
    -- Each selection owns its metadata. The builder can consume the previous
    -- plan while this pass yields without changing its distance or priority.
    local Option=table.clone(Cached)
    Option.Priority=Priority;Option.CellKey=Cell.Key;Option.CellDistance=Distance
    table.insert(Options,Option)
    if Index%128==0 then Checkpoint() end
   end
  else Culled+=1 end
  Checkpoint()
 end
 self.SelectedCells+=Selected;self.CulledCells+=Culled
 return Selected,Culled
end

return Visibility
