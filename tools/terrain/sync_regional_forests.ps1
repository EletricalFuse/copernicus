param([switch]$SkipTiles,[string]$Bridge='http://localhost:3002')
# Sync code only; preserve every authored Studio model and attribute.
$ErrorActionPreference = 'Stop'
$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$items = @()
foreach ($name in @('Config','Types','TestPresets','FoliagePlacement','ForestRegion','ForestRegionData')) {
    $items += @{ File = "ReplicatedStorage/EarthShared/$name.luau"; Instance = "game.ReplicatedStorage.EarthShared.$name" }
}
foreach ($file in $(if (-not $SkipTiles) { Get-ChildItem -LiteralPath (Join-Path $workspaceRoot 'ReplicatedStorage/EarthShared') -Filter 'ForestRegionTile*.luau' })) {
    $items += @{ File = "ReplicatedStorage/EarthShared/$($file.Name)"; Instance = "game.ReplicatedStorage.EarthShared.$($file.BaseName)" }
}
foreach ($name in @('FoliageTask','ClientSetup','WorldService','WorldSummary')) {
    $items += @{ File = "ServerScriptService/EarthServer/$name.luau"; Instance = "game.ServerScriptService.EarthServer.$name" }
}
foreach ($name in @('FoliageController','ForestStreamer','FoliageVariation','FoliageVisibility','FoliagePool','FoliageSelection','CanopyBatch','CanopyMeshBuilder','CanopyTrial','CanopyStream','FoliageStress','FoliageSettings','DebugController')) {
    $items += @{ File = "StarterPlayer/StarterPlayerScripts/EarthClient/$name.luau"; Instance = "game.StarterPlayer.StarterPlayerScripts.EarthClient.$name" }
}
$items += @{ File = 'ReplicatedStorage/Foliage/CanopyGeometry.luau'; Instance = 'game.ReplicatedStorage.Foliage.CanopyGeometry' }
function Read-StudioSource($instancePath) {
    $body = @{ instancePath = $instancePath } | ConvertTo-Json -Compress
    $response = Invoke-RestMethod -Uri "$Bridge/mcp/get_script_source" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 30
    if (-not $response.content[0].text) { throw "Missing source response: $instancePath" }
    $result = $response.content[0].text | ConvertFrom-Json
    if ($null -eq $result.source) { throw "No source field: $instancePath" }
    return [string]$result.source
}
function Normalize-Source([string]$source) { return $source.Replace("`r`n", "`n").Trim() }
$updated = 0
$checked = 0
foreach ($item in $items) {
    $source = Get-Content -LiteralPath (Join-Path $workspaceRoot $item.File) -Raw
    if ($item.Instance.EndsWith('.CanopyStream') -or $item.Instance.EndsWith('.FoliageStress')) {
        $parent=$item.Instance.Substring(0,$item.Instance.LastIndexOf('.'))
        $response=Invoke-RestMethod "$Bridge/mcp/get_instance_children" -Method Post -ContentType 'application/json' -Body (@{instancePath=$parent}|ConvertTo-Json -Compress) -TimeoutSec 30
        $children=$response.content[0].text|ConvertFrom-Json
        if (-not ($children.children | Where-Object name -eq ($item.Instance.Split('.')[-1]))) {
            $created=Invoke-RestMethod "$Bridge/mcp/create_object" -Method Post -ContentType 'application/json' -Body (@{className='ModuleScript';parent=$parent;name=$item.Instance.Split('.')[-1]}|ConvertTo-Json -Compress) -TimeoutSec 30
            if ($created.isError) {throw ('Unable to create '+$item.Instance)}
        }
    }
    $studioSource = Read-StudioSource $item.Instance
    if ((Normalize-Source $source) -ne (Normalize-Source $studioSource)) {
        $body = @{ instancePath = $item.Instance; source = $source } | ConvertTo-Json -Compress
        $response = Invoke-RestMethod -Uri "$Bridge/mcp/set_script_source" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 30
        if ($response.isError) { throw "Source update failed: $($item.Instance)" }
        $studioSource = Read-StudioSource $item.Instance
        if ((Normalize-Source $source) -ne (Normalize-Source $studioSource)) { throw "Readback mismatch: $($item.Instance)" }
        $updated++
        Write-Output "Updated and verified $($item.Instance)"
    }
    $checked++
    if ($checked % 50 -eq 0) { Write-Output "Verified $checked sources" }
}
Write-Output "Verified $checked sources; updated $updated. Authored assets were not modified."
