param([string]$Bridge='http://localhost:3002')
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$items=@(
 @{File='ReplicatedStorage/EarthShared/BenchmarkStats.luau';Parent='game.ReplicatedStorage.EarthShared';Name='BenchmarkStats';Class='ModuleScript'},
 @{File='ServerScriptService/EarthServer/FoliageBenchmark.server.luau';Parent='game.ServerScriptService.EarthServer';Name='FoliageBenchmark';Class='Script'},
 @{File='StarterPlayer/StarterPlayerScripts/EarthClient/FoliageBenchmark.luau';Parent='game.StarterPlayer.StarterPlayerScripts.EarthClient';Name='FoliageBenchmark';Class='ModuleScript'},
 @{File='StarterPlayer/StarterPlayerScripts/EarthClient/WorldController.luau';Parent='game.StarterPlayer.StarterPlayerScripts.EarthClient';Name='WorldController';Class='ModuleScript'}
)
function Invoke-Studio($Name,$Body) {
 $response=Invoke-RestMethod "$Bridge/mcp/$Name" -Method Post -ContentType 'application/json' -Body ($Body|ConvertTo-Json -Depth 5 -Compress) -TimeoutSec 35
 if ($response.isError) {throw "Studio rejected $Name"}
 $result=$response.content[0].text|ConvertFrom-Json
 return $result
}
foreach ($item in $items) {
 $path=$item.Parent+'.'+$item.Name
 $children=Invoke-Studio 'get_instance_children' @{instancePath=$item.Parent}
 if (-not ($children.children | Where-Object name -eq $item.Name)) {
  $created=Invoke-Studio 'create_object' @{className=$item.Class;parent=$item.Parent;name=$item.Name}
  if ($created.error) {throw $created.error}
 }
 $source=Get-Content -LiteralPath (Join-Path $root $item.File) -Raw
 $written=Invoke-Studio 'set_script_source' @{instancePath=$path;source=$source}
 if ($written.error) {throw $written.error}
 $read=Invoke-Studio 'get_script_source' @{instancePath=$path}
 if ($read.source.Replace("`r`n","`n").Trim() -ne $source.Replace("`r`n","`n").Trim()) {throw "Readback mismatch: $path"}
 Write-Output "Synced and verified $path"
}
