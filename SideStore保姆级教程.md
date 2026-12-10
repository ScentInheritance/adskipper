# SideStore + WireGuard 保姆级教程

> 适用设备：iPhone 13 Pro / iOS 17.3.1 / Windows 电脑 / 免费 Apple ID
> 目标：装上 SideStore 后**手机自身自动续签**，7 天到期不用连电脑
> 配套文件：`dist/SideStore.conf`（官方 WireGuard 配置）、`dist/SideStore-conf.zip`

---

## 目录

- [第 0 章 你要准备什么](#第-0-章-你要准备什么)
- [第 1 章 先搞懂你在干什么](#第-1-章-先搞懂你在干什么)
- [第 2 章 电脑环境检查](#第-2-章-电脑环境检查)
- [第 3 章 过掉 503 这道墙](#第-3-章-过掉-503-这道墙)
- [第 4 章 iloader 装 SideStore](#第-4-章-iloader-装-sidestore)
- [第 5 章 手机装 WireGuard 并导入配置](#第-5-章-手机装-wireguard-并导入配置)
- [第 6 章 手机端两件必做的事](#第-6-章-手机端两件必做的事)
- [第 7 章 SideStore 首次启动并自刷新](#第-7-章-sidestore-首次启动并自刷新)
- [第 8 章 配对文件出问题怎么修](#第-8-章-配对文件出问题怎么修)
- [第 9 章 把去广告 App 装进去](#第-9-章-把去广告-app-装进去)
- [第 10 章 验证广告真的被跳过](#第-10-章-验证广告真的被跳过)
- [第 11 章 7 天到期怎么维护](#第-11-章-7-天到期怎么维护)
- [第 12 章 突破「最多 3 个 App」限制](#第-12-章-突破最多-3-个-app限制)
- [第 13 章 故障排查全书](#第-13-章-故障排查全书)
- [附录 A 下载地址汇总](#附录-a-下载地址汇总)
- [附录 B 命令速查](#附录-b-命令速查)

---

## 第 0 章 你要准备什么

### 硬件 / 软件清单

- [ ] iPhone 13 Pro，**已设锁屏密码**（免费签名必须有密码）
- [ ] 能做数据连接的 Lightning 线
- [ ] Windows 电脑
- [ ] 免费 Apple ID（不用付费开发者账号）
- [ ] 家庭宽带 + 一部能开热点的手机（用来换出口 IP）
- [ ] 目标 App 的**已砸壳 IPA**（不是 App Store 原版）

### 下载清单（提前下好，别中途到处找）

| 东西 | 从哪下 | 大小 |
|---|---|---|
| iTunes（Windows 版） | https://apple.co/ms | ~200MB |
| iloader | https://github.com/nab138/iloader/releases/latest/download/iloader-windows-x64.exe | ~30MB |
| idevice_pair | https://github.com/jkcoxson/idevice_pair/releases/latest | ~13MB |
| WireGuard（iOS） | App Store 搜 `WireGuard` | 免费 |
| `dist/SideStore.conf` | 本项目自带 | 235 字节 |
| `dist/SideStore-conf.zip` | 本项目自带 | 325 字节 |

> **iTunes 一定要从 apple.com 官网下**。微软商店那个是 UWP 阉割版，不带 Apple Mobile Device 驱动，iloader 认不到手机。

---

## 第 1 章 先搞懂你在干什么

很多人卡住是因为不知道每一步为什么做。花两分钟看完这张图，后面会顺很多。

```
你的电脑                          你的手机
   │                                │
   │ ① iloader 用你的 Apple ID      │
   │    申请开发证书 + 配对文件      │
   │ ──────────────────────────────▶│
   │                                │  ② SideStore 装好了
   │                                │
   │                                │  ③ WireGuard 造一个虚拟网卡
   │                                │     (10.7.0.10)
   │                                │
   │                                │  ④ SideStore 在上面开个小服务
   │                                │     (10.7.0.1)
   │                                │
   │                                │  ⑤ 自我续签：自己给自己重新签名
   │                                │     ← 这就是「自动续签」
```

### 三个关键认知

**① 为什么必须有 VPN？**
iOS 不允许普通 App 随意监听端口。SideStore 需要在自己手机内部跑一个「安装服务」，靠的是给设备造一个 VPN 虚拟网卡（utun），把地址 `10.7.0.1` 挂上去，然后 SideStore 才能绑定这个地址。WireGuard 就是干这个的 —— **它不上网，只造网卡**。

**② 为什么要有配对文件？**
配对文件（pairing file）是电脑和手机之间的「信任凭证」。SideStore 拿它冒充电脑，才能调用 iPhone 的安装接口。没有它，SideStore 就是个空壳。

**③ 为什么 SideStore 要装两次的感觉？**
第一次是电脑（iloader）装进去，第二次是它在手机里「自己装自己」—— 第二次成功后，它才真正拥有独立续签的能力。第 7 章做的就是第二次。

### 为什么你的 iOS 17.3.1 是个优势

| 事情 | 要求 | 你的 17.3.1 |
|---|---|---|
| 配对文件方式 | < 17.4 用 `lockdown`（简单）<br>≥ 17.4 用 `remote pairing`（麻烦） | ✅ 走简单的那条 |
| 突破 3 个 App 限制 | SparseRestore 需 17.0 ~ 18.1β4 | ✅ 在范围内 |

---

## 第 2 章 电脑环境检查

### 2.1 装 iTunes

1. 打开 https://apple.co/ms
2. 下载 **Windows 版 iTunes**（不是 Microsoft Store 版本）
3. 一路下一步装完
4. **打开一次 iTunes，然后关掉**（不用登录）

### 2.2 验证驱动

手机插上电脑，解锁，点「信任」，输密码。

然后开 PowerShell 跑：

```powershell
Get-Service "Apple Mobile Device Service" | Select-Object Name, Status
```

**你应该看到：**

```
Name                        Status
----                        ------
Apple Mobile Device Service Running
```

**如果看到：**

| 现象 | 说明 | 怎么办 |
|---|---|---|
| 报错「找不到服务」 | 装的是商店版 iTunes | 卸载，重装官网版 |
| `Status = Stopped` | 服务没起来 | `Start-Service "Apple Mobile Device Service"` |
| `Running` | ✅ 正常 | 继续 |

再确认设备真的被识别：

```powershell
Get-PnpDevice -Class USB | Where-Object {$_.FriendlyName -like "*Apple*"} | Select-Object FriendlyName, Status
```

应该出现 `Apple iPhone` 且 `Status = OK`。

> **关于 iTunes 报「连接 Apple 账户服务器时出错」**：这条报错可以完全无视。iTunes 对这套流程的唯一价值就是上面那个驱动服务，登录功能我们根本不用。

---

## 第 3 章 过掉 503 这道墙

### 3.1 这是什么问题

iloader 登录时会 POST 到 `https://gsa.apple.com/grandslam/GsService2`。如果这个请求返回 `503 Service Temporarily Unavailable`，说明**你的出口 IP 到 Apple 认证服务器的链路被挡了或限流了**。

跟账号、跟密码、跟软件版本都没关系。

### 3.2 先诊断

```powershell
curl.exe -s -o NUL -w "status=%{http_code}  time=%{time_total}s`n" -X POST `
  -H "Content-Type: text/xml" `
  --data "<plist version=`"1.0`"><dict/></plist>" `
  https://gsa.apple.com/grandslam/GsService2 -m 20
```

**判读结果：**

| 返回 | 含义 | 下一步 |
|---|---|---|
| `status=200` 或 `status=400` | 链路通 | 直接去第 4 章 |
| `status=503` | 出口 IP 被限 | 做 3.3 |
| 无返回 / 超时 | 完全连不上 | 做 3.3 + 查 DNS |

### 3.3 换出口 IP（最有效）

按顺序试，每次试完重跑 3.2 的命令：

**A. 手机开热点**

1. 手机：设置 → 个人热点 → 打开
2. 电脑：断开 WiFi，连手机热点
3. 重跑 3.2

> 这一步解决 80% 的情况。你家宽带那个 IP 段被 Apple 限了，换移动网络的 IP 就通了。

**B. 挂代理**

1. 打开你的代理软件（Clash / v2ray 等）
2. **必须开「系统代理」或 TUN 模式**，不能只在浏览器里
3. 重跑 3.2

> 注意：这套流程后面是要连 Apple 的，**代理要保持开着**直到 SideStore 装完并登录成功。

**C. 换 DNS**

```powershell
# 看当前 DNS
Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object {$_.ServerAddresses} | Select-Object InterfaceAlias, ServerAddresses
```

改成 `114.114.114.114` 或 `8.8.8.8`（设置 → 网络和 Internet → 你的适配器 → DNS 服务器分配 → 手动）。

**D. 检查 hosts 有没有被改**

```powershell
Select-String -Path C:\Windows\System32\drivers\etc\hosts -Pattern "apple","gsa","idmsa" -SimpleMatch
```

有输出 → 管理员身份打开 hosts，把含 apple 的行全删掉。

**E. 查系统时间**

```powershell
Get-Date
```

如果年份明显不对（不是当前真实日期），去 设置 → 时间和语言 → 打开「自动设置时间」→ 点「立即同步」。时间错了 TLS 会直接失败。

### 3.4 如果所有方法都 503

那就走「证书签名」路线（Esign / 轻松签 + 现成 .p12），完全绕开 Apple 登录。但那不是本教程范围，回来找我。

---

## 第 4 章 iloader 装 SideStore

> **前置条件**：第 3 章的命令返回 `200` 或 `400`

### 4.1 为什么必须用 iloader

官方排障文档明确写：SideStore 打不开时的第一处理方式是 **"Make sure you installed SideStore through iloader"**。

用 Sideloadly 签的 SideStore 大概率启动即崩，因为它需要一组特殊 entitlement，Sideloadly 给不了。**这一步别想着绕。**

### 4.2 操作

1. 手机插线 → 解锁 → 点「信任」→ 输锁屏密码
2. 双击 `iloader-windows-x64.exe`
   - Windows 可能弹「已保护你的电脑」→ 点「更多信息」→「仍要运行」
3. 界面出现后，点 **Sign in with your Apple Account**
4. 填 Apple ID

   | 注意点 | 说明 |
   |---|---|
   | **填主密码** | 不是 App 专用密码！GrandSlam 流程只认主密码，填专用密码必报 `-20970` |
   | 大小写 | 密码区分大小写，检查 CapSlock |
   | 2FA | 会弹验证码，要么手机弹窗点允许，要么输 6 位短信码 |

5. 登录成功后，下拉设备列表 → 选中你的 `iPhone (iOS 17.3.1)`
6. 点 **Install SideStore (Stable)**

### 4.3 等待期间会发生什么

iloader 会依次做这些事（进度条会显示）：

```
① 向 anisette 服务器申请一个伪造的 Mac 身份  → 你的 Apple ID 设备列表里会多出一台 Mac，正常
② GrandSlam 登录                                → 已完成
③ 申请 Xcode 开发者 token                      → 是这一步需要 503 那条链路
④ 注册 App ID + App Group
⑤ 申请/复用开发证书
⑥ 下载 provisioning profile
⑦ 用证书签名 SideStore
⑧ 通过 AFC 传到手机 + 安装
```

耗时 30 秒 ~ 3 分钟。

### 4.4 成功标志

桌面出现 **SideStore** 图标（可能显示为白色图标或加载中状态）。

**先别点开**，因为还没配 VPN 和配对文件。点开会崩或者转圈。

---

## 第 5 章 手机装 WireGuard 并导入配置

### 5.1 装 WireGuard

App Store 搜 `WireGuard` → 认准开发商 **WireGuard Development Team** → 免费安装。

### 5.2 传配置到手机

用微信/QQ/邮件把 **`SideStore-conf.zip`** 发给自己，手机上保存到「文件」App。

> ⚠️ **必须传 zip**。直接传 `.conf` 文件，微信可能把它改名成 `.txt`，WireGuard 就不认了。zip 里那个 `.conf` 是安全的。

### 5.3 导入

1. 打开 WireGuard
2. 右上角 **`+`**
3. 选 **`从文件或压缩包创建`**（Create from file or archive）
4. 浏览到刚才那个 zip → 选中
5. 弹窗问隧道名字 → 填 `SideStore` → 保存

### 5.4 核对配置（重要）

点进刚导入的隧道，点右上角编辑，确认内容**一模一样**：

```ini
[Interface]
PrivateKey = AIIeeUDvk3NeAFJ9BWCQvPJize/9WZibMnGJ/0rt5k4=
Address = 10.7.0.10/24

[Peer]
PublicKey = kHDoekeYhBvfW9a9UQ+UCmpbG423eejTjcjW+DT+JF0=
AllowedIPs = 10.7.0.1/32
Endpoint = 127.0.0.1:51820
PersistentKeepalive = 25
```

**关键字段解释：**

| 字段 | 值 | 含义 |
|---|---|---|
| `Address` | `10.7.0.10/24` | 给手机造的虚拟网卡地址 |
| `AllowedIPs` | `10.7.0.1/32` | 只路由到 10.7.0.1，不碰真实网络 |
| `Endpoint` | `127.0.0.1:51820` | 指向自己，所以永远握手失败 —— **这是设计如此** |

> 这套配置**不加密任何真实流量**，它只是给系统造一个带 `10.7.0.x` 段的接口。你上网速度、流量、隐私都不受影响。

### 5.5 打开隧道

1. 回到隧道列表
2. 点 `SideStore` 右边的开关
3. 弹「WireGuard 想要添加 VPN 配置」→ **允许** → 输锁屏密码
4. 开关变绿 / 显示「已连接」

**如果你看到黄色感叹号或「无握手」**：正常，忽略。检查点是**开关是绿的**。

### 5.6 打开「按需连接」

编辑隧道 → 找到 **按需连接（On-Demand）** → 打开 → 选「始终连接」或「Wi-Fi 时连接」。

这样 SideStore 要用 VPN 时系统会自动拉起，不用每次手动开。

---

## 第 6 章 手机端两件必做的事

这两步任何一步漏了，App 都会**点开闪一下就没，而且不报任何错误**，特别坑。

### 6.1 信任开发者证书

设置 → **通用** → **VPN 与设备管理** → 在「开发者 App」区域找到你的 Apple ID 邮箱 → 点进去 → **信任 "xxx@xxx.com"** → 弹窗点**允许** → 输密码 → 重启手机

**验证成功标志**：这一步做完，`VPN 与设备管理` 页面里那个 Apple ID 会从「未信任」变成正常条目。

### 6.2 打开开发者模式

设置 → **隐私与安全性** → 拉到最底部 → **开发者模式** → 开关打开 → 系统要求重启 → 点**重新启动**

**重启后关键一步**：解锁手机时会弹窗「要打开开发者模式吗？」→ 点 **打开** → 输密码

> 如果重启后没弹这个窗，说明开关没真正生效 —— 回去重新打开一次开关再重启。

### 6.3 检查清单

做完后确认：

- [ ] WireGuard 隧道开关是绿的
- [ ] 证书已信任
- [ ] 开发者模式显示「开」
- [ ] 手机有锁屏密码

---

## 第 7 章 SideStore 首次启动并自刷新

**这一步成功 = 你以后不用电脑了。**

### 7.1 打开 SideStore

桌面点 SideStore 图标。

**可能出现的三种情况：**

| 情况 | 说明 | 处理 |
|---|---|---|
| 正常打开，出现引导页 | ✅ | 继续 7.2 |
| 闪一下退回桌面 | 证书没信任 / 开发者模式没开 | 回第 6 章 |
| 卡在白屏转圈 | VPN 没开 | 打开 WireGuard 隧道再试 |

### 7.2 登录 Apple ID

1. 进入 Settings 或弹出登录界面
2. 填**同一个** Apple ID（跟 iloader 里用的一致）
3. 主密码 + 2FA

### 7.3 自刷新（核心步骤）

1. 底部切到 **My Apps** 标签
2. 找到 **SideStore** 自己那一行
3. 右边有个 **`7 DAYS`** 数字 —— 这是剩余天数
4. **点它**
5. 弹窗问「吊销现有证书并重新创建？」→ 点 **Yes** / **Refresh Now**

### 7.4 等待并确认

- 屏幕会跳回桌面
- 顶部可能弹一条通知：「SideStore 已更新」
- 几秒后桌面 SideStore 图标恢复可点

**再次打开 SideStore → My Apps → 那个数字应该还是 7 DAYS，但这次是「刚续过」的 7 天。**

阶段性的成功标志：**你能在「设置 → 通用 → VPN 与设备管理」里看到 SideStore 的 provisioning profile 是刚更新的**。

### 7.5 如果卡住

看第 13 章对应条目。最常见的是 **AFC 连接失败**（VPN 没连）和 **配对文件无效**（做第 8 章）。

---

## 第 8 章 配对文件出问题怎么修

### 8.1 什么时候需要做这章

SideStore 报以下任一错误时：

- `No valid pairing file`
- `The pairing file format is ambiguous`
- `AFC Connection Failure`（且 VPN 已确认连接）
- 自刷新卡在 90% 不动

### 8.2 第一步：重置

1. SideStore → **Settings** → 找 **Pairing File Management**
2. 点 **Reset Pairing Files**
3. **从后台彻底关闭 SideStore**（上滑划掉，不是按 Home）

### 8.3 第二步：电脑生成配对文件

1. 双击 `idevice_pair--windows-x86_64.exe`
2. Windows 弹「已保护你的电脑」→ 更多信息 → 仍要运行
3. 手机插线，解锁，**保持停在主屏幕**
4. idevice_pair 里下拉选中你的设备
5. 选 **`lockdown`** 这一栏

   > 你是 iOS 17.3.1，**低于 17.4，必须走 lockdown**。
   > 17.4 以上才需要 `remote pairing`。选错了会一直失败。

6. 点 **`load`**
7. 手机上会弹「要信任此电脑吗」→ 点**信任** → 输密码
8. idevice_pair 里出现配对文件内容（一长串 plist）

### 8.4 第三步：推送到手机

1. 在 idevice_pair 里向下滚动，找到 **SideStore** 区域
2. 点它下面的 **`install`**
3. 出现绿色 **`Success`** = 成功

> 如果你用的是 LiveContainer + SideStore 组合，区域名字可能是 `LiveContainer`。选对应的那个。

### 8.5 第四步：重启 SideStore

关掉 SideStore 再打开。它应该会自动找到配对文件，不再弹提示。

### 8.6 手动放配对文件（install 失败时的兜底）

如果 idevice_pair 的 `install` 报错，手动放：

**①** idevice_pair 里点 `load` 后，配对文件会保存到你电脑的用户目录，找这个文件：

```
C:\Users\wangl\<设备UDID>.mobiledevicepairing
```

**②** 把它压缩成 zip（重要，防止传输时扩展名被改）

**③** 传到手机，用「文件」App 解压

**④** 放到对应位置：

| 你的情况 | 目标路径 |
|---|---|
| 单独装 SideStore | `我的 iPhone → SideStore → ALTPairingFile.mobiledevicepairing` |
| LiveContainer + SideStore | `我的 iPhone → LiveContainer → SideStore → Documents → ALTPairingFile.mobiledevicepairing` |

**⑤** 重启 SideStore

---

## 第 9 章 把去广告 App 装进去

### 9.1 前提

你已经把 `AdSkipper.dylib` 注入进目标 App，得到 `目标App-lc.ipa`。

如果还没做，在项目目录跑：

```powershell
cd C:\Users\wangl\Documents\DSH\workspace\ios-adskipper
python tools\inject_ipa.py --ipa "C:\路径\目标App.ipa" --dylib "dist\AdSkipper.dylib" --config "AdSkipperConfig.plist" --out "C:\路径\目标App-lc.ipa"
```

或者直接把 IPA 拖到 `一键注入.bat` 上。

### 9.2 方式 A：SideStore 直接装

1. 确认 WireGuard 隧道开着
2. SideStore → 右下角 **`+`**
3. 选 `目标App-lc.ipa`
4. 等进度条走完 → 桌面出现图标

**限制**：免费账号同时最多 3 个签名 App。超了看第 12 章。

### 9.3 方式 B：LiveContainer 里装（推荐）

**优势**：LiveContainer 只占 1 个 App 位，里面能装无数个 App。

1. SideStore 里搜/导入 `LiveContainer.ipa` 装上
2. 打开 LiveContainer
3. 右上角 **`+`** → 选 `目标App-lc.ipa`
4. 等解压完成（几十秒到几分钟，**别锁屏**）
5. 列表里出现图标 → 点它启动

**如果启动后广告没跳**：

LiveContainer → 目标 App 右边的设置图标 → 找 **`Tweaks` / `插件` / `Dylib`** 开关 → 打开 → 重启该 App。

> 各版本措辞不同，按功能找。开关打开后里面的 dylib 才会真正加载。

### 9.4 把配置文件放到正确位置

改参数不用重签，只要把 `AdSkipperConfig.plist` 放到这个路径：

```
我的 iPhone → LiveContainer → Applications → <目标App名> → Documents
```

（如果你用方式 A 直接装的，路径是 `我的 iPhone → <目标App名> → Documents`，需要通过「文件」App 访问 App 的 Documents，某些 App 不暴露，那就在注入时把配置直接打进 IPA 里。）

改完重启 App 生效。

---

## 第 10 章 验证广告真的被跳过

### 10.1 先拿测试 App 试水

如果你构建过 `AdSkipperTester.ipa`，先装它：

| 你看到的 | 结论 |
|---|---|
| 广告页一闪就没 | ✅ 跳过生效 |
| 「跳过 5」一直倒数到 0 | ❌ 没生效，看 10.3 |
| 疯狂摇手机不弹对话框 | ✅ 陀螺仪屏蔽生效 |
| 摇一下弹对话框 | ❌ 调 `GyroThreshold` |

测试 App 主界面有实时日志，**看到 `[AdSkipper]` 前缀 = dylib 加载成功**，剩下只是参数问题。

### 10.2 目标 App 验证

打开目标 App，观察开屏：

- 广告画面出现后**立刻**跳进主界面 = 成功
- 广告停留几秒然后自己消失 = 部分成功，按钮没找到，调参数
- 广告完整播完 = 没加载，看 10.4

### 10.3 调参数（不重签）

编辑 `AdSkipperConfig.plist`：

| 参数 | 默认 | 什么时候改 |
|---|---|---|
| `FirstDelay` | 0.7 | 跳不掉 → 加到 1.2 ~ 1.8 |
| `ScanRounds` | 4 | 跳不掉 → 加到 6 ~ 8 |
| `GyroThreshold` | 0.22 | 摇一摇还触发 → 降到 0.12 |
| `HardBlockSensors` | false | 还不行 → true |
| `AggressiveDismiss` | false | 找不到按钮 → true |

> `HardBlockSensors = true` 会让 App 自己的摇一摇全废（微信摇一摇、抖音切歌）。只在别的招都不行时开。

### 10.4 完全没日志

说明 dylib 根本没加载。检查：

1. LiveContainer 里 Tweaks 开关是否打开
2. 注入时 `--list` 是否显示 `Encrypted: no`
3. IPA 是不是真的被注入过（重新跑一次 inject，看是否报「已存在」）

---

## 第 11 章 7 天到期怎么维护

### 11.1 怎么知道快到期了

- SideStore → My Apps → 每个 App 右边显示剩余天数
- 到期表现：点 App 图标 → **闪一下就退回桌面**（不是崩溃报告，就是直接退出）

### 11.2 续签操作

**完全在手机上，不用电脑：**

1. 打开 WireGuard，确认隧道绿着
2. 打开 SideStore
3. My Apps → 找到要续的 App
4. 点右边的天数数字
5. 等进度条走完

**全程 20 秒。** 数据不丢。

### 11.3 让它自动续

SideStore 支持后台自动续签。确认这几项：

1. SideStore → Settings → 找 **Background Refresh** 相关开关 → 打开
2. 系统设置 → 通用 → 后台 App 刷新 → SideStore 打开
3. WireGuard 的「按需连接」是开的
4. **每 7 天内至少打开一次 SideStore**

> 实际上最稳的做法是：设个每周提醒，点开 SideStore 点两下。别赌自动。

### 11.4 证书被吊销的情况

如果同一个 Apple ID 在别处（另一台电脑的 AltStore、另一台手机）也签了 App，可能互相吊销。

表现：所有 App 同时失效。处理：SideStore → 重新登录 → 它会在刷新时新建证书。

### 11.5 「全自动」到底能做到什么程度（重要）

**结论：做不到 100% 全自动。天花板是「每周自动打开一次 SideStore，它自己刷新」。**

#### 为什么做不到

| 层级 | 卡点 | 能不能绕过 |
|---|---|---|
| Apple 服务器 | 免费账号证书**硬性 7 天**，服务器端决定 | ❌ 任何方案都只能续签，不能延长 |
| iOS 系统 | 后台任务（BGTaskScheduler）由系统随机调度，可能几周不给一次机会 | ❌ 无法强制 |
| SideStore | 刷新时必须：VPN 在跑 + 设备已解锁 + App 有执行时间 | ❌ 三者缺一失败 |

社区实测：后台自动刷新**成功率不稳定**，多数人最终还是要每周手动点一次。

#### 能做到的最高自动化配置（照做，把「每周点一下」降到「每周什么都不用做」）

**第一步：SideStore 内部设置**

Settings 里找所有含 `Refresh` 的开关，全部打开。重点找：

- `Auto Refresh` / `Background Refresh` → 开
- 若有 `Refresh only on Wi-Fi` → 按需（家里有 WiFi 就开）

**第二步：iOS 系统设置**

- 设置 → 通用 → **后台 App 刷新** → SideStore → 开
- 设置 → 电池 → **低电量模式** → 关（低电量会掐掉所有后台任务）
- 设置 → 电池 → 充电优化不影响，不用管

**第三步：WireGuard 按需连接（关键，不能漏）**

编辑 SideStore 隧道 → **按需连接 / On-Demand** → 打开。

> 这样 SideStore 需要 VPN 时系统会自动拉起，不用你手动开。
> 不设这个，后台刷新 100% 失败 —— 因为刷新那一刻 VPN 是关的。

**第四步：用快捷指令做「定时唤醒」（把最后那一下也省掉）**

这是免费方案里最接近全自动的招：

1. 打开**快捷指令** App → 底部**自动化** → 右上角 **`+`**
2. 选 **时间** → 每周 → 选周日 → 时间填 `21:00` → 下一步
3. 搜索动作 **`打开 App`** → 选 **SideStore**
4. **关掉「运行前询问」**（这一项必须关，否则还是要你点确认）
5. 完成

效果：每周日晚 9 点，手机自动打开 SideStore → SideStore 启动时检测到快到期 → 自动刷新 → 刷新完你可以不管它（它会自己退出）。

> 唯一条件：那个时间点手机**没锁屏**或**你正在用**。iOS 的时间自动化在锁屏状态下打开 App 会被要求解锁，这是系统限制，无解。
> 折中办法：把时间设在你通常玩手机的时间段（比如晚上 9 点），或者干脆设成「每天早上第一次解锁时」。

**第五步：每周扫一眼**

SideStore → My Apps → 看数字。只要不是 `0 DAYS`，就一切正常。

#### 各方案「全自动」真实对比

| 方案 | 有效期 | 自动程度 | 代价 | 你的设备能用吗 |
|---|---|---|---|---|
| **SideStore + WireGuard** | 7 天 | 每周自动打开 + 可能自动续 | 免费 | ✅ |
| AltStore + AltServer | 7 天 | 需电脑同 WiFi 常开 | 免费 | ✅ 但更麻烦 |
| **TrollStore** | **永久，零续签** | **真·全自动（根本不用续）** | 免费 | ❌ 需 iOS ≤ 17.0，你 17.3.1 超了 |
| 付费开发者账号 | **1 年** | 一年手动续一次 | $99/年 | ✅ |
| 企业证书签名 | 数月~1年 | 装完不管 | 几百块，**掉签风险高** | ✅ |

#### 一句话选择建议

- **每周能碰一次手机** → SideStore + WireGuard + 快捷指令定时唤醒，够用
- **完全不想管，也不想花钱** → 你的 17.3.1 没有这条路（TrollStore 上不去）
- **愿意一年花一次钱省下所有折腾** → 付费开发者账号 $99，签出来的 App **一年有效，不需要续签**，这才是字面意义的「全自动」

---

## 第 12 章 突破「最多 3 个 App」限制

> **你的 iOS 17.3.1 在 SparseRestore 支持范围内（17.0 ~ 18.1 beta 4，不含 17.7.1）**

### 12.1 前提条件

- [ ] 至少 1 个空闲 App 位
- [ ] SideStore 版本 ≥ 0.5.9
- [ ] **关闭「查找我的 iPhone」**

关闭方法：设置 → 顶部你的名字 → 查找 → 查找我的 iPhone → 关闭 → 输密码

> 如果关不掉，先关「失窃设备保护」（设置 → 隐私与安全性 → 失窃设备保护）。

### 12.2 操作

1. 装 **SparseBox**：
   https://github.com/khanhduytran0/SparseBox/releases/download/0.0.1/com.kdt.sparsebox_0.0.1.ipa
   （用 SideStore 的 `+` 导入安装）

2. SideStore → Settings → 勾上 **Disable App Limit**

3. **彻底关闭 SideStore**（后台划掉）

4. 打开 **SparseBox** → 选中的配对文件 → 点 **`Bypass 3-app limit`**

5. 等日志出现以下任一行：

   ```
   idevicebackup2 exited with code -18
   idevicebackup2 exited with code 2
   ```

6. 关掉 SparseBox

7. 重开 SideStore → Settings → 拉到底 → **`clear cache`**

8. 测试：装第 4 个 App。能装上 = 成功。

### 12.3 注意

- 每多装 3 个 App 要**重做一次**
- 用完可以重新打开「查找我的 iPhone」
- 这**不影响** Apple ID 一周 10 个 App ID 的全局限制

### 12.4 替代方案：Lara

如果 SparseRestore 不灵，用 Lara（Darksword 漏洞）：

- 支持 iOS 17.0 ~ 18.7.1（**M5 / A19 设备除外** —— 你的 A15 没问题）
- 需要最新 SideStore Nightly

下载：https://github.com/rooootdev/lara/releases/

流程：Open Lara → Run Exploit → （首次）Fetch Kernel Cache → Initialize System → 点底部 Lara logo → Apps → 3-App Bypass → Bypass

> 执行期间**不要**从后台划掉 Lara。每装一个新 App 都要重做。

---

## 第 13 章 故障排查全书

### A. 登录类

| 错误 | 原因 | 处理 |
|---|---|---|
| `-20970` 账号信息不正确 | 填了 App 专用密码 | 改填**主密码** |
| `-20970` 仍然出现 | 密码真错 / 账号待验证 | 去 appleid.apple.com 登录一次，接受条款 |
| `503 Service Temporarily Unavailable` | 出口 IP 被限 | 见第 3 章 |
| `503` 换热点也不行 | 代理问题 | 挂代理或换 DNS |
| 2FA 收不到验证码 | 受信任号码过期 | appleid.apple.com 更新号码 |
| 手机号当 Apple ID 报错 | 解析不了 | 换成邮箱形式的 Apple ID |
| 登录卡住不动 | anisette 服务器挂了 | 换 anisette 服务器（见下面「D. anisette」） |

### B. 安装 / 启动类

| 现象 | 原因 | 处理 |
|---|---|---|
| SideStore 点开闪退 | 用 Sideloadly 装的 | 必须用 iloader 装 |
| SideStore 点开闪退 | 证书没信任 | 设置 → 通用 → VPN 与设备管理 → 信任 |
| SideStore 点开闪退 | 开发者模式没开 | 设置 → 隐私与安全性 → 开发者模式 |
| 白屏转圈 | WireGuard 没连 | 打开隧道 |
| 装 App 卡 90% | AFC 连接问题 | 见下面「C. AFC」 |
| 装 App 报 cert 错误 | 证书被吊销 | 侧载时选「新建证书」 |

### C. AFC Connection Failure

按顺序试，每试一步重试一次：

1. 确认用的是 **WireGuard/LocalDevVPN**，不是别的 VPN
2. 关掉所有 DNS 拦截类工具（AdGuard、圈X 等）
3. 确认 **WireGuard 连着，WiFi 也连着**
4. 疯狂点那个按钮几下（真的有用）
5. 重启 SideStore
6. 重启 WireGuard 隧道
7. 重新生成配对文件（第 8 章）
8. 用 iloader 重装 SideStore

### D. anisette 相关（登录 503 / -22441 / -45063）

SideStore → Settings：

1. **User Customizations** → **On-Device Anisette** → **关**
2. **Anisette Servers** → 选 **`SideStore (new)`**
3. **Anisette Servers** → **Enable Auto Rotation** → **关**
4. **User Customizations** → **Anisette Client Config** → 拉到底 → 点 **Remote Server Sync** → 保存为 override
5. **User Customizations** → **Reset adi.pb**（保留 headers）
6. 重新登录

不行就换 anisette 服务器，可用的有：

- `SideStore (Windows ADI)`
- `jkcoxson`
- `jkcoxson (Windows ADI)`
- `Lill q`

### E. 装好的 App 类

| 现象 | 原因 | 处理 |
|---|---|---|
| 目标 App 闪退 | IPA 没砸壳 | `--list` 看 `Encrypted` |
| 目标 App 闪退 | 注入后签名失效 | 重新签名安装 |
| App 里没有 `[AdSkipper]` 日志 | dylib 没加载 | LiveContainer 开 Tweaks 开关 |
| 微信/支付宝异常 | 容器限制 | 这俩别放容器，系统里原样用 |
| 摇一摇还触发 | 阈值太宽 | `GyroThreshold` 降 + `HardBlockSensors` |

### F. 什么时候该找官方

- SideStore Discord：https://dis.sidestore.io
- 官方错误码表：https://docs.sidestore.io/docs/troubleshooting/error-codes
- 官方排障：https://docs.sidestore.io/docs/troubleshooting

> 提问前先说明：设备型号、iOS 版本、SideStore 版本、用了哪个 VPN、完整报错文本。

---

## 附录 A 下载地址汇总

| 名称 | 地址 |
|---|---|
| iTunes（Windows 官网版） | https://apple.co/ms |
| iloader | https://github.com/nab138/iloader/releases/latest |
| idevice_pair | https://github.com/jkcoxson/idevice_pair/releases/latest |
| WireGuard iOS | https://apps.apple.com/app/wireguard/id1441195209 |
| SideStore.ipa | https://github.com/SideStore/SideStore/releases/latest |
| SideStore 官方 WireGuard 配置 | https://github.com/SideStore/SideStore/releases/download/0.3.1/SideStore.conf |
| LiveContainer | https://github.com/LiveContainer/LiveContainer/releases |
| SparseBox（破 3 App 限制） | https://github.com/khanhduytran0/SparseBox/releases |
| Lara（Darksword 破限制） | https://github.com/rooootdev/lara/releases |

---

## 附录 B 命令速查

```powershell
# 驱动是否在
Get-Service "Apple Mobile Device Service" | Select-Object Name, Status

# 设备是否被识别
Get-PnpDevice -Class USB | Where-Object {$_.FriendlyName -like "*Apple*"} | Select-Object FriendlyName, Status

# 服务没起来就启
Start-Service "Apple Mobile Device Service"

# 测 Apple 认证链路（关键）
curl.exe -s -o NUL -w "status=%{http_code}  time=%{time_total}s`n" -X POST -H "Content-Type: text/xml" --data "<plist version=`"1.0`"><dict/></plist>" https://gsa.apple.com/grandslam/GsService2 -m 20

# DNS + 端口连通
foreach ($h in 'gsa.apple.com','idmsa.apple.com','developerservices2.apple.com') {
    $ip = (Resolve-DnsName $h -Type A -ErrorAction SilentlyContinue | Where-Object {$_.IPAddress}).IPAddress -join ','
    $t  = Test-NetConnection $h -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue
    "{0,-32} DNS={1,-45} TCP443={2}" -f $h, $ip, $t
}

# hosts 是否被改
Select-String -Path C:\Windows\System32\drivers\etc\hosts -Pattern "apple","gsa","idmsa" -SimpleMatch

# 系统代理
netsh winhttp show proxy
Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" | Select-Object ProxyEnable,ProxyServer

# 注入 IPA
cd C:\Users\wangl\Documents\DSH\workspace\ios-adskipper
python tools\inject_ipa.py --ipa "你的.ipa" --list
python tools\inject_ipa.py --ipa "你的.ipa" --dylib "dist\AdSkipper.dylib" --config "AdSkipperConfig.plist" --out "输出.ipa"
```

---

## 最后：最短路径总结

```
① 装官网 iTunes → 确认 Apple Mobile Device Service 在跑
② 手机热点 / 挂代理 → 过掉 503
③ iloader 登录（主密码）→ Install SideStore
④ 手机装 WireGuard → 导入 SideStore-conf.zip → 打开隧道 → 开按需连接
⑤ 信任证书 + 开开发者模式（漏了必闪退）
⑥ SideStore 登录 → My Apps → 点 7 DAYS 自刷新
⑦ 装 LiveContainer → 灌入注入好的 IPA
⑧ 开 Tweaks 开关 → 验证广告被跳过
```

卡在哪一步，把**那一步的报错原文**贴出来。
