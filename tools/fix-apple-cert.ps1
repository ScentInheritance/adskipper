<#
    fix-apple-cert.ps1
    作用：把 Apple 根证书装进 Windows 受信任根存储，修复
          "基础连接已经关闭: 未能为 SSL/TLS 安全通道建立信任关系"
          "schannel: SEC_E_UNTRUSTED_ROOT (0x80090325)"
          iTunes "连接 Apple 账户服务器时出错"
    用法：右键「以管理员身份运行」，或
          powershell -ExecutionPolicy Bypass -File fix-apple-cert.ps1
#>

$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$proj = Split-Path -Parent $here
$certDir = Join-Path $proj 'dist\certs'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Write-Host ("管理员权限: {0}" -f $isAdmin) -ForegroundColor $(if($isAdmin){'Green'}else{'Yellow'})

# ---------- 1. 准备证书 ----------
$files = @(
    (Join-Path $certDir 'AppleIncRootCertificate.cer'),
    (Join-Path $certDir 'AppleRootCA-G2.cer'),
    (Join-Path $certDir 'AppleRootCA-G3.cer')
)

$missing = $files | Where-Object { -not (Test-Path $_) }
if ($missing) {
    Write-Host '本地证书缺失，尝试从 Apple 官方下载...' -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path $certDir | Out-Null
    $UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
    $map = @{
        'AppleIncRootCertificate.cer' = 'https://www.apple.com/appleca/AppleIncRootCertificate.cer'
        'AppleRootCA-G2.cer'          = 'https://www.apple.com/certificateauthority/AppleRootCA-G2.cer'
        'AppleRootCA-G3.cer'          = 'https://www.apple.com/certificateauthority/AppleRootCA-G3.cer'
    }
    foreach ($k in $map.Keys) {
        $out = Join-Path $certDir $k
        $ok = $false
        foreach ($px in @('http://127.0.0.1:7897', '')) {
            $args = @('-s','-L','-A',$UA,'-H','Referer: https://www.apple.com/certificateauthority/','-o',$out,'--max-time','30')
            if ($px) { $args += @('-x', $px) }
            $args += $map[$k]
            & curl.exe @args 2>$null
            if ((Test-Path $out) -and (Get-Item $out).Length -gt 400 -and (Get-Item $out).Length -lt 20000) { $ok = $true; break }
        }
        if ($ok) { Write-Host ("  下载 {0} OK" -f $k) -ForegroundColor Green }
        else { Write-Host ("  下载 {0} 失败" -f $k) -ForegroundColor Red }
    }
}

# ---------- 2. 导入 ----------
$expected = @{
    '611E5B662C593A08FF58D14AE22452D198DF6C60' = 'Apple Root CA'
    '14698989BFB2950921A42452646D37B50AF017E2' = 'Apple Root CA - G2'
    'B52CB02FD567E0359FE8FA4D4C41037970FE01B0' = 'Apple Root CA - G3'
}

$stores = @('CurrentUser')
if ($isAdmin) { $stores += 'LocalMachine' }

foreach ($file in $files) {
    if (-not (Test-Path $file)) { continue }
    try {
        $c = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($file)
    } catch {
        Write-Host ("跳过 {0}（不是有效证书）" -f (Split-Path $file -Leaf)) -ForegroundColor Red
        continue
    }
    $known = $expected.ContainsKey($c.Thumbprint)
    if (-not $known) {
        Write-Host ("警告：{0} 指纹未在已知列表中，仍继续导入" -f $c.Subject) -ForegroundColor Yellow
    }
    foreach ($loc in $stores) {
        try {
            $st = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', $loc)
            $st.Open('ReadWrite')
            $st.Add($c)
            $st.Close()
            Write-Host ("  [{0}] 导入 {1}" -f $loc, $c.Subject) -ForegroundColor Green
        } catch {
            Write-Host ("  [{0}] 导入失败 {1} : {2}" -f $loc, $c.Subject, $_.Exception.Message) -ForegroundColor Red
        }
    }
}

# ---------- 3. 中间证书 ----------
$inter = Join-Path $certDir 'appleserverauthca1.der'
if (Test-Path $inter) {
    foreach ($loc in $stores) {
        try {
            $st = New-Object System.Security.Cryptography.X509Certificates.X509Store('CA', $loc)
            $st.Open('ReadWrite')
            $st.Add((New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($inter)))
            $st.Close()
            Write-Host ("  [{0}] 导入中间证书 Apple Server Authentication CA" -f $loc) -ForegroundColor Green
        } catch {}
    }
}

# ---------- 4. 验证 ----------
Write-Host ''
Write-Host '=== 验证 TLS 链路 ===' -ForegroundColor Cyan
$targets = @(
    @{ Name='gsa.apple.com';            Url='https://gsa.apple.com/grandslam/GsService2'; Post=$true },
    @{ Name='idmsa.apple.com';          Url='https://idmsa.apple.com';                     Post=$false },
    @{ Name='developerservices2';       Url='https://developerservices2.apple.com';         Post=$false },
    @{ Name='www.apple.com';            Url='https://www.apple.com';                        Post=$false }
)
$allGood = $true
foreach ($t in $targets) {
    $a = @('-s','-o','NUL','-w','%{http_code}','--max-time','20')
    if ($t.Post) { $a += @('-X','POST','-H','Content-Type: text/xml','--data','<plist version="1.0"><dict/></plist>') }
    $a += $t.Url
    $code = (& curl.exe @a 2>&1)
    $good = ($code -match '^[1-5]\d\d$')
    if (-not $good) { $allGood = $false }
    $color = if ($good) { 'Green' } else { 'Red' }
    Write-Host ("  {0,-24} HTTP {1}" -f $t.Name, $code) -ForegroundColor $color
}

Write-Host ''
if ($allGood) {
    Write-Host '结论：TLS 链路正常，可以登录 Apple 账号了。' -ForegroundColor Green
    if (-not $isAdmin) {
        Write-Host '提示：当前只写入了「当前用户」存储。要让 iTunes / 系统级程序也生效，请以管理员身份再跑一次本脚本。' -ForegroundColor Yellow
    }
} else {
    Write-Host '结论：仍有域名 TLS 失败。检查代理是否开启，或网络是否可达。' -ForegroundColor Red
}
Write-Host ''
if ($env:NO_PAUSE -ne '1') {
    Write-Host '按任意键退出...'
    try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch {}
}
