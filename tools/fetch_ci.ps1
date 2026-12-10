# Wait for the dylib workflow run, then download its artifacts into dist/ci
param([string]$RunId = '')

$ErrorActionPreference = 'Stop'
$env:GH_TOKEN = (Get-Content (Join-Path $env:TEMP 'gh_pat_adskipper.txt') -Raw).Trim()
$env:HTTPS_PROXY = 'http://127.0.0.1:7897'
$env:HTTP_PROXY  = 'http://127.0.0.1:7897'

$repo = 'ScentInheritance/adskipper'

if (-not $RunId) {
    $runs = & gh api "repos/$repo/actions/workflows/dylib.yml/runs?per_page=1" 2>$null | ConvertFrom-Json
    $RunId = [string]$runs.workflow_runs[0].id
}
Write-Host "RUN_ID=$RunId"

$deadline = (Get-Date).AddMinutes(25)
$j = $null
while ((Get-Date) -lt $deadline) {
    $j = (& gh api "repos/$repo/actions/runs/$RunId" 2>$null | ConvertFrom-Json)
    if ($j) { Write-Host ("STATUS={0} CONCLUSION={1}" -f $j.status, $j.conclusion) }
    if ($j -and $j.status -eq 'completed') { break }
    Start-Sleep -Seconds 20
}

if (-not $j -or $j.status -ne 'completed') { Write-Host 'RESULT=TIMEOUT'; exit 1 }

if ($j.conclusion -ne 'success') {
    Write-Host "RESULT=FAILED ($($j.conclusion))"
    Write-Host '---- failed log tail ----'
    & gh run view $RunId -R $repo --log-failed 2>&1 | Select-Object -Last 80
    exit 2
}

$outDir = Join-Path (Get-Location) 'dist\ci'
if (Test-Path $outDir) { Remove-Item $outDir -Recurse -Force }
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
& gh run download $RunId -R $repo -D $outDir 2>&1
Write-Host 'RESULT=OK'
Get-ChildItem $outDir -Recurse -File | ForEach-Object {
    Write-Host ("  {0,10:N2} KB  {1}" -f ($_.Length / 1KB), $_.FullName)
}
