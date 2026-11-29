--!strict
local Pool={}
Pool.__index=Pool

function Pool.New()
 return setmetatable({Stock={},Records={},Total=0,Idle=0,Created=0,Reused=0,Disposed=0},Pool)
end

function Pool:Evict()
 for _,Stock in self.Stock do
  local Record=next(Stock)
  if Record then
   Stock[Record]=nil;self.Records[Record]=nil
   Record.Model:Destroy();self.Total-=1;self.Idle-=1;self.Disposed+=1
   return true
  end
 end
 return false
end

function Pool:Release(Record,Reserve)
 assert(self.Records[Record] and not Record.Idle,"Invalid foliage pool release")
 Record.Model.Parent=nil
 if self.Idle>=Reserve then
  Record.Model:Destroy();self.Records[Record]=nil;self.Total-=1;self.Disposed+=1
 else
  Record.Idle=true;self.Idle+=1
  self.Stock[Record.Template]=self.Stock[Record.Template] or {}
  self.Stock[Record.Template][Record]=true
 end
end

function Pool:Acquire(Template,Budget)
 -- All allocated models, including idle ones, share the same hard ceiling.
 if self.Total>Budget then return nil end
 local Stock=self.Stock[Template]
 local Record=if Stock then next(Stock) else nil
 if Record then
  Stock[Record]=nil;Record.Idle=false;self.Idle-=1;self.Reused+=1
  return Record,true
 end
 if self.Total>=Budget and not self:Evict() then return nil end
 local Model=Template:Clone()
 local Defaults={}
 for _,Part in Model:GetDescendants() do if Part:IsA("BasePart") then
  Defaults[Part]={Color=Part.Color,UsePartColor=if Part:IsA("UnionOperation") then Part.UsePartColor else nil}
 end end
 Record={Template=Template,Model=Model,Defaults=Defaults,Idle=false}
 self.Records[Record]=true;self.Total+=1;self.Created+=1
 return Record,false
end

function Pool:Reset()
 for Record in self.Records do Record.Model:Destroy() end
 self.Stock={};self.Records={};self.Total=0;self.Idle=0
end

return Pool
