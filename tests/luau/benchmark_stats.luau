local fs,luau=require("@lune/fs"),require("@lune/luau")
local Stats=luau.load(fs.readFile("ReplicatedStorage/EarthShared/BenchmarkStats.luau"))()
local Samples={100,10,20,50,60}
local Result=Stats.Summarize(Samples)
assert(Result.frames==5 and Result.meanMs==48 and Result.maxMs==100)
assert(Result.over50Ms==2 and Result.p95Ms==100 and Result.p99Ms==100)
assert(Samples[1]==100,"Stats mutated chronological measurements")
local Values={};for Index=1,100 do Values[Index]=Index end
Result=Stats.Summarize(Values)
assert(Result.p95Ms==95 and Result.p99Ms==99)
assert(not pcall(Stats.Summarize,{}),"An empty run must fail, not report good performance")
print("PASS benchmark statistics: percentiles, threshold, empty-run rejection and immutable samples")
