param([string]$Bridge = 'http://localhost:3003', [int]$TimeoutSeconds=900, [int]$SampleSeconds=15, [int]$WarmupSeconds=3)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
function Invoke-Benchmark($Name,$Body) {
 $response=Invoke-RestMethod "$Bridge/mcp/$Name" -Method Post -ContentType 'application/json' -Body ($Body|ConvertTo-Json -Depth 10 -Compress) -TimeoutSec 35
 $value=$response.content[0].text|ConvertFrom-Json
 if ($value.error) { throw $value.error }
 return $value
}
$job=Invoke-Benchmark 'start_foliage_benchmark' @{density=8;timeoutSeconds=$TimeoutSeconds;sampleSeconds=$SampleSeconds;warmupSeconds=$WarmupSeconds}
Write-Output "Started $($job.jobId)"
$deadline=[DateTime]::UtcNow.AddSeconds($TimeoutSeconds+90)
do {
 Start-Sleep -Seconds 10
 $result=Invoke-Benchmark 'get_foliage_benchmark' @{}
 if ($result.jobId -ne $job.jobId) { throw 'Benchmark job changed unexpectedly' }
 if ([DateTime]::UtcNow -gt $deadline) { throw 'Bridge stopped returning a finished job; check Studio' }
} while ($result.state -eq 'running')
$directory=Join-Path $root 'benchmark-results'
New-Item -ItemType Directory -Force -Path $directory | Out-Null
$path=Join-Path $directory ((Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+$job.jobId+'.json')
$result|ConvertTo-Json -Depth 30|Set-Content -LiteralPath $path -Encoding utf8
Write-Output "Saved $path ($($result.state))"
if ($result.state -ne 'completed') { throw "Benchmark failed; inspect $path" }
