# 等待最新一次 CI 跑完，并抓失败日志 / 下载产物
param(
  [string]$Repo = 'ScentInheritance/adskipper',
  [string]$Workflow = 'Build dylib (Linux + Theos)',
  [int]$MaxMinutes = 25
)

$ErrorActionPreference = 'Continue'
$tokenFile = Join-Path $env:TEMP 'gh_pat_adskipper.txt'
if (Test-Path $tokenFile) {
  $env:GH_TOKEN = (Get-Content $tokenFile -Raw).Trim()
}
$env:HTTPS_PROXY = 'http://127.0.0.1:7897'
$env:HTTP_PROXY  = $env:HTTPS_PROXY

$deadline = (Get-Date).AddMinutes($MaxMinutes)
$runId = $null

while ((Get-Date) -lt $deadline) {
  $raw = & gh run list -R $Repo --workflow $Workflow --limit 1 --json databaseId,status,conclusion 2>$null
  $j = ($raw | Out-String).Trim()
  if ($j -notmatch '^\[\{') { Write-Host "poll-error: $j"; Start-Sleep 20; continue }

  $o = $j | ConvertFrom-Json
  $runId  = $o[0].databaseId
  $status = $o[0].status
  Write-Host ("[{0:HH:mm:ss}] run={1} status={2}" -f (Get-Date), $runId, $status)

  if ($status -eq 'completed') { break }
  Start-Sleep 20
}

if (-not $runId) { Write-Host 'NO_RUN'; exit 1 }

$info = (& gh run view $runId -R $Repo --json status,conclusion 2>$null | Out-String).Trim()
Write-Host "RUN=$runId $info"

if ($info -match 'failure') {
  Write-Host '---- FAILED LOG (tail) ----'
  & gh run view $runId -R $Repo --log-failed 2>&1 | Select-Object -Last 60 | Out-String | Write-Host
  exit 1
}

if ($info -match 'success') {
  $dest = Join-Path (Get-Location) 'dist\ci'
  if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  & gh run download $runId -R $Repo -D $dest 2>&1 | Out-String | Write-Host
  Write-Host '---- DOWNLOADED ----'
  Get-ChildItem -Recurse -File $dest | ForEach-Object {
    '{0}  {1} bytes' -f $_.FullName.Replace((Get-Location).Path + '\', ''), $_.Length
  }
}
