--!strict
local Selection={}
function Selection.Before(A,B)
 if A.Priority~=B.Priority then return A.Priority<B.Priority end
 if A.Priority~=0 then
  if A.CellDistance~=B.CellDistance then return A.CellDistance<B.CellDistance end
  if A.CellKey~=B.CellKey then return A.CellKey<B.CellKey end
 end
 return if A.Distance~=B.Distance then A.Distance<B.Distance elseif A.Tier~=B.Tier then A.Tier<B.Tier else A.Key<B.Key
end

local function OrderArray(Options,Before,Checkpoint)
 local Count=#Options
 local Input,Output=Options,table.create(Count)
 -- Only tiny native sorts; merge checkpoints are outside comparators.
 for First=1,Count,128 do
  local Block={}
  for Index=First,math.min(First+127,Count) do table.insert(Block,Options[Index]) end
  table.sort(Block,Before)
  for Index,Option in Block do Options[First+Index-1]=Option end
  Checkpoint()
 end
 local Width,Work=128,0
 while Width<Count do
  for First=1,Count,Width*2 do
   local Middle,Last=math.min(First+Width,Count+1),math.min(First+Width*2-1,Count)
   local Left,Right=First,Middle
   for Index=First,Last do
    if Left<Middle and (Right>Last or not Before(Input[Right],Input[Left])) then
     Output[Index]=Input[Left];Left+=1
    else Output[Index]=Input[Right];Right+=1 end
    Work+=1
    if Work==128 then Work=0;Checkpoint() end
   end
  end
  Input,Output=Output,Input;Width*=2
 end
 if Input~=Options then for Index,Option in Input do
  Options[Index]=Option
  if Index%128==0 then Checkpoint() end
 end end
 Checkpoint()
 return Options
end

function Selection.Order(Options,Checkpoint)
 local Groups,Map={},{}
 for Index,Option in Options do
  local Key=if Option.Priority==0 then "near" else Option.Priority..":"..Option.CellKey
  local Group=Map[Key]
  if not Group then
   Group={Priority=Option.Priority,CellDistance=Option.CellDistance,CellKey=Option.CellKey,Options={}}
   Map[Key]=Group;table.insert(Groups,Group)
  end
  table.insert(Group.Options,Option)
  if Index%128==0 then Checkpoint() end
 end
 OrderArray(Groups,function(A,B)
  if A.Priority~=B.Priority then return A.Priority<B.Priority end
  if A.CellDistance~=B.CellDistance then return A.CellDistance<B.CellDistance end
  return A.CellKey<B.CellKey
 end,Checkpoint)
 local Written=0
 for _,Group in Groups do
  OrderArray(Group.Options,function(A,B)
   return if A.Distance~=B.Distance then A.Distance<B.Distance elseif A.Tier~=B.Tier then A.Tier<B.Tier else A.Key<B.Key
  end,Checkpoint)
  for _,Option in Group.Options do
   Written+=1;Options[Written]=Option
   if Written%128==0 then Checkpoint() end
  end
 end
 Checkpoint()
 return Options
end
return table.freeze(Selection)
