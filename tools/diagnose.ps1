# ============================================================
# Apple 签名链路诊断器  diagnose.ps1
# 用法:  pwsh -ExecutionPolicy Bypass -File diagnose.ps1
# 作用:  一次性检查 503 / 网络 / DNS / hosts / 代理 / 驱动 / 工具
#        不改任何东西，只做检测并给出结论
# ============================================================

$ErrorActionPreference = 'Continue'
$sep = ('-' * 62)
function Sec($t) { Write-Host ''; Write-Host "=== $t ===" -ForegroundColor Cyan }

Sec '1. 系统时间（TLS 失败的头号原因之一）'
$now = Get-Date
Write-Host ("  本机时间 : {0}" -f $now.ToString('yyyy-MM-dd HH:mm:ss'))
Write-Host ("  时区     : {0}" -f (Get-TimeZone).Id)
$netTime = $null
try {
    $netTime = [DateTime]::Parse((Invoke-RestMethod 'https://worldtimeapi.org/api/ip' -TimeoutSec 8).datetime)
    $diff = [math]::Abs(($now.ToUniversalTime() - $netTime.ToUniversalTime()).TotalSeconds)
    if ($diff -lt 120) { Write-Host ("  与网络时间偏差 {0:N0} 秒  -> OK" -f $diff) -ForegroundColor Green }
    else { Write-Host ("  与网络时间偏差 {0:N0} 秒  -> 时间不准，会影响 TLS!" -f $diff) -ForegroundColor Yellow }
} catch { Write-Host '  无法取网络时间（可能被墙，非致命）' -ForegroundColor DarkGray }

Sec '2. 网络接口与出口 IP'
Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
    Select-Object InterfaceAlias, IPAddress, PrefixLength | Format-Table -AutoSize | Out-String | Write-Host

$egress = $null
foreach ($u in 'https://api.ipify.org', 'https://ifconfig.me/ip', 'https://icanhazip.com') {
    try { $egress = (Invoke-RestMethod $u -TimeoutSec 8).ToString().Trim(); break } catch {}
}
if ($egress) { Write-Host ("  出口公网 IP : {0}" -f $egress) -ForegroundColor Green }
else { Write-Host '  取不到出口 IP（可能全部超时）' -ForegroundColor Yellow }

Sec '3. DNS 解析'
foreach ($h in 'gsa.apple.com', 'idmsa.apple.com', 'developerservices2.apple.com', 'ocsp.apple.com') {
    $ips = @()
    try { $ips = (Resolve-DnsName $h -Type A -ErrorAction Stop | Where-Object { $_.IPAddress }).IPAddress } catch {}
    if ($ips) { Write-Host ("  {0,-34} -> {1}" -f $h, ($ips -join ', ')) }
    else { Write-Host ("  {0,-34} -> 解析失败!" -f $h) -ForegroundColor Yellow }
}

Sec '4. TCP 443 连通性'
foreach ($h in 'gsa.apple.com', 'idmsa.apple.com', 'developerservices2.apple.com') {
    $ok = Test-NetConnection $h -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue -ErrorAction SilentlyContinue
    $c = if ($ok) { 'Green' } else { 'Red' }
    $s = if ($ok) { 'OPEN' } else { 'BLOCKED/TIMEOUT' }
    Write-Host ("  {0,-34} -> {1}" -f $h, $s) -ForegroundColor $c
}

Sec '5. GrandSlam 登录接口实测（核心：503 就在这里）'
$body = '<plist version="1.0"><dict/></plist>'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$code = $null; $ms = $null; $snippet = ''
try {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-WebRequest -Uri 'https://gsa.apple.com/grandslam/GsService2' -Method POST `
        -ContentType 'text/xml' -Body $body -TimeoutSec 25 -UseBasicParsing
    $sw.Stop()
    $code = [int]$r.StatusCode
    $ms = [math]::Round($sw.Elapsed.TotalMilliseconds)
    $snippet = ($r.Content -replace '\s+', ' ')
} catch {
    $we = $_.Exception
    $resp = $null
    if ($we.PSObject.Properties['Response'] -and $we.Response) { $resp = $we.Response }
    elseif ($we.InnerException -and $we.InnerException.Response) { $resp = $we.InnerException.Response }
    if ($resp -and $resp.StatusCode) {
        $code = [int]$resp.StatusCode
        $ms = 'n/a'
        try {
            $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
            $snippet = ($sr.ReadToEnd() -replace '\s+', ' ')
            $sr.Close()
        } catch {}
    } else {
        Write-Host ("  请求异常: {0}" -f $we.Message) -ForegroundColor Red
    }
}
if ($code -ne $null) {
    if ($code -eq 200 -or $code -eq 400) {
        Write-Host ("  HTTP {0}  ({1} ms)  -> 链路通，可以登录" -f $code, $ms) -ForegroundColor Green
    } elseif ($code -eq 503) {
        Write-Host ("  HTTP 503  ({0} ms)  -> 出口 IP 被限流/拦截" -f $ms) -ForegroundColor Red
    } else {
        Write-Host ("  HTTP {0}  ({1} ms)  -> 异常状态码" -f $code, $ms) -ForegroundColor Yellow
    }
    if ($snippet) {
        if ($snippet.Length -gt 300) { $snippet = $snippet.Substring(0, 300) + '...' }
        Write-Host ("  响应片段: {0}" -f $snippet) -ForegroundColor DarkGray
    }
}

Sec '6. hosts 文件是否被改'
$hosts = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$hits = Select-String -Path $hosts -Pattern 'apple', 'gsa', 'idmsa', 'icloud' -SimpleMatch -ErrorAction SilentlyContinue
if ($hits) {
    Write-Host '  发现可疑条目:' -ForegroundColor Yellow
    $hits | ForEach-Object { Write-Host ("    L{0}: {1}" -f $_.LineNumber, $_.Line.Trim()) }
} else { Write-Host '  hosts 干净' -ForegroundColor Green }

Sec '7. 代理设置'
$winhttp = (netsh winhttp show proxy) -join ' '
Write-Host ("  WinHTTP : {0}" -f ($winhttp -replace '\s+', ' '))
$ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
Write-Host ("  系统代理: ProxyEnable={0}  ProxyServer={1}" -f $ie.ProxyEnable, $ie.ProxyServer)
if ($ie.ProxyEnable -eq 1) { Write-Host '  -> 当前开着系统代理，登录时请保持开着' -ForegroundColor Yellow }

Sec '8. Apple 驱动服务'
$svc = Get-Service 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
if ($svc) {
    $c = if ($svc.Status -eq 'Running') { 'Green' } else { 'Yellow' }
    Write-Host ("  {0} : {1}" -f $svc.Name, $svc.Status) -ForegroundColor $c
} else { Write-Host '  未安装 Apple Mobile Device Service -> 需要装官网版 iTunes' -ForegroundColor Red }

$dev = Get-PnpDevice -Class USB -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -like '*Apple*' }
if ($dev) { $dev | ForEach-Object { Write-Host ("  设备: {0} [{1}]" -f $_.FriendlyName, $_.Status) } }
else { Write-Host '  未检测到 Apple 设备（手机没插，或没信任）' -ForegroundColor DarkGray }

Sec '9. iTunes 安装形态'
$itunesPaths = @(
    'C:\Program Files\iTunes\iTunes.exe',
    'C:\Program Files (x86)\iTunes\iTunes.exe',
    "$env:LOCALAPPDATA\Microsoft\WindowsApps\iTunes.exe"
)
$found = $false
foreach ($p in $itunesPaths) { if (Test-Path $p) { Write-Host ("  找到: {0}" -f $p) -ForegroundColor Green; $found = $true } }
if (-not $found) { Write-Host '  未找到 iTunes 可执行文件' -ForegroundColor Yellow }
$uwp = Get-AppxPackage -Name '*iTunes*' -ErrorAction SilentlyContinue
if ($uwp) { Write-Host '  检测到 Microsoft Store 版 iTunes（阉割版，不含驱动）' -ForegroundColor Yellow }

Sec '10. 签名工具是否就位'
$toolDir = 'C:\Users\wangl\Documents\DSH\workspace\ios-adskipper'
Get-ChildItem $toolDir -Recurse -Include 'iloader*.exe', 'idevice_pair*.exe', 'SideStore*.ipa' -ErrorAction SilentlyContinue |
    Select-Object @{n='文件';e={$_.Name}}, @{n='大小MB';e={[math]::Round($_.Length/1MB,2)}}, @{n='路径';e={$_.FullName}} |
    Format-Table -AutoSize | Out-String | Write-Host
$dl = Join-Path $env:USERPROFILE 'Downloads'
Get-ChildItem $dl -Recurse -Include 'iloader*.exe', 'idevice_pair*.exe' -ErrorAction SilentlyContinue |
    Select-Object @{n='文件';e={$_.Name}}, @{n='大小MB';e={[math]::Round($_.Length/1MB,2)}}, @{n='路径';e={$_.FullName}} |
    Format-Table -AutoSize | Out-String | Write-Host

Sec '诊断结束'
Write-Host @'
对照结论:
  第5节 200/400 -> 网络没问题，直接去 iloader 登录（注意 -20209 要先解锁账号）
  第5节 503     -> 出口 IP 被限，开手机热点让电脑连上再跑本脚本
  第4节 全红    -> DNS 或防火墙问题
  第8节 无服务  -> 装官网版 iTunes
  第7节 代理开  -> 登录全程保持代理开着
'@ -ForegroundColor DarkCyan
