$ErrorActionPreference = 'Stop'
$Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$HealthUrl = 'http://127.0.0.1:8791/health'

try {
    $Existing = Invoke-RestMethod -Uri $HealthUrl -TimeoutSec 2
}
catch {
    $Existing = $null
}

if ($Existing) {
    if ($Existing.Service -ne 'earth-elevation-v1') {
        throw 'Port 8791 is occupied by another service; refusing to replace it.'
    }
    Write-Output 'The local elevation service is already running on port 8791.'
    return
}

$Temporary = Join-Path $Root 'tmp'
New-Item -ItemType Directory -Path $Temporary -Force | Out-Null
$Python = (Get-Command python -ErrorAction Stop).Source
$Service = Start-Process -FilePath $Python -ArgumentList @('-u', 'tools/terrain/tile_service.py') `
    -WorkingDirectory $Root -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $Temporary 'earth-service.log') `
    -RedirectStandardError (Join-Path $Temporary 'earth-service-error.log')

for ($Attempt = 0; $Attempt -lt 20; $Attempt++) {
    Start-Sleep -Milliseconds 250
    if ($Service.HasExited) {
        throw "Elevation service exited. See tmp/earth-service-error.log."
    }
    try {
        $Health = Invoke-RestMethod -Uri $HealthUrl -TimeoutSec 1
        if ($Health.Service -eq 'earth-elevation-v1') {
            Set-Content -LiteralPath (Join-Path $Temporary 'earth-service.pid') -Value $Service.Id
            Write-Output "Local elevation service ready on port 8791 (PID $($Service.Id))."
            return
        }
    }
    catch {
        continue
    }
}

throw 'Elevation service did not become ready. See tmp/earth-service-error.log.'
