--!strict
local Stats = {}
function Stats.Summarize(Samples)
 assert(#Samples>0,"No rendered frames collected")
 local Ordered=table.clone(Samples)
 table.sort(Ordered)
 local Total,Slow=0,0
 for _,Value in Ordered do Total+=Value;if Value>50 then Slow+=1 end end
 return {frames=#Ordered,meanMs=Total/#Ordered,p95Ms=Ordered[math.ceil(#Ordered*0.95)],
  p99Ms=Ordered[math.ceil(#Ordered*0.99)],maxMs=Ordered[#Ordered],over50Ms=Slow}
end
return table.freeze(Stats)
