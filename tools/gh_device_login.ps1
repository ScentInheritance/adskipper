# Manual GitHub OAuth device-code flow (bypasses gh client polling issues).
# client_id is GitHub CLI's public client id, so the token works with `gh auth login --with-token`.

$ErrorActionPreference = 'Stop'
$env:HTTPS_PROXY = 'http://127.0.0.1:7897'
$env:HTTP_PROXY  = 'http://127.0.0.1:7897'

$cid = 'Iv1.b507a08c87ecfe98'
$tokenFile = Join-Path $env:TEMP 'gh_token_adskipper.txt'

$scope = 'repo+workflow'
$r = & curl.exe -s --max-time 30 -X POST https://github.com/login/device/code `
        -H 'Accept: application/json' `
        --data "client_id=$cid&scope=$scope" 2>$null
$j = $r | ConvertFrom-Json
if (-not $j.device_code) {
    Write-Host "DEVICE_CODE_REQUEST_FAILED"
    Write-Host $r
    exit 1
}

Write-Host "USER_CODE=$($j.user_code)"
Write-Host "VERIFY_URL=$($j.verification_uri)"
Write-Host "EXPIRES_IN=$($j.expires_in)"

$interval = [int]$j.interval
if ($interval -lt 5) { $interval = 5 }
$deadline = (Get-Date).AddSeconds([int]$j.expires_in - 60)

while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds $interval
    $p = & curl.exe -s --max-time 30 -X POST https://github.com/login/oauth/access_token `
            -H 'Accept: application/json' `
            --data "client_id=$cid&device_code=$($j.device_code)&grant_type=urn:ietf:params:oauth:grant-type:device_code" 2>$null
    $pj = $null
    try { $pj = $p | ConvertFrom-Json } catch { continue }
    if ($null -eq $pj) { continue }

    if ($pj.access_token) {
        Set-Content -Path $tokenFile -Value $pj.access_token -NoNewline -Encoding ASCII
        Write-Host "TOKEN_OK"
        Write-Host "GRANTED_SCOPE=$($pj.scope)"
        Write-Host "TOKEN_FILE=$tokenFile"
        exit 0
    }
    if ($pj.error -eq 'authorization_pending') { continue }
    if ($pj.error -eq 'slow_down') { $interval += 5; continue }
    Write-Host "POLL_ERROR=$($pj.error)"
    Write-Host "DESC=$($pj.error_description)"
    exit 1
}
Write-Host "EXPIRED"
exit 1
