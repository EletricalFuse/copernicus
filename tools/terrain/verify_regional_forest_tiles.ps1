$ErrorActionPreference = 'Stop'
$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$files = @(Get-ChildItem -LiteralPath (Join-Path $workspaceRoot 'ReplicatedStorage/EarthShared') -Filter 'ForestRegionTile*.luau')
if ($files.Count -ne 247) { throw 'Expected 247 forest mask modules' }
# Independent read-only checks can share a bounded request pool.
$results = @($files | ForEach-Object -Parallel {
    try {
        $body = @{ instancePath = "game.ReplicatedStorage.EarthShared.$($_.BaseName)" } | ConvertTo-Json -Compress
        $response = Invoke-RestMethod -Uri 'http://localhost:3002/mcp/get_script_source' -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 60
        $result = $response.content[0].text | ConvertFrom-Json
        $localSource = Get-Content -LiteralPath $_.FullName -Raw
        if ($null -eq $result.source) { throw 'Missing source' }
        if ($localSource.Replace("`r`n","`n").Trim() -ne $result.source.Replace("`r`n","`n").Trim()) { throw 'Source mismatch' }
        @{ File = $_.Name; Match = $true }
    } catch { @{ File = $_.Name; Match = $false; Error = $_.Exception.Message } }
} -ThrottleLimit 8)
$failed = @($results | Where-Object { -not $_.Match })
if ($results.Count -ne 247 -or $failed.Count -gt 0) { $failed | ConvertTo-Json; throw 'Forest source verification failed' }
Write-Output 'All 247 Studio forest mask sources exactly match the staged workspace modules.'
