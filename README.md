# AdSkipper — iOS 开屏广告跳过 + 摇一摇(陀螺仪)广告屏蔽

面向 **iOS 17.3.1**。两个独立能力，外加 App Store 跳转拦截。

| 能力 | 原理 | hook 点 |
|---|---|---|
| 开屏广告自动跳过 | 遍历视图树找「跳过 / Skip / 关闭」控件并模拟点击；找不到就按类名（`*Splash*`）直接 dismiss | `-[UIWindow makeKeyAndVisible]`、`-[UIViewController viewDidAppear:]`、`-[UIViewController presentViewController:animated:completion:]` + 前台看门狗轮询 |
| 摇一摇广告屏蔽 | 在 `CMMotionManager` 的 block 回调层丢弃「摇动」采样，SDK 永远等不到触发条件 | `startAccelerometerUpdatesToQueue:withHandler:` 等 6 个运动 API、`isXxxAvailable`、`-[UIWindow motionEnded:withEvent:]` |
| 商店跳转拦截 | `itms-apps://` / App Store 直接拦，落地页加载失败后自动关闭 | `-[UIApplication openURL:]`、`-[SKStoreProductViewController loadProductWithParameters:completionBlock:]`、`-[LSApplicationWorkspace openApplicationWithBundleID:]` |

**零 Substrate 依赖**：所有 hook 用 `class_replaceMethod` + 原始 IMP 调用实现，产出物只加载系统框架。越狱 deb 和免越狱 dylib 注入两条路跑的是同一份二进制。

---

## 0. iOS 17.3.1 的现实约束（先看这段）

| 你的机型 | 可行路线 |
|---|---|
| **A12 及以上**（iPhone XR / XS / 11 ~ 16 全系） | ❌ 无公开越狱 → **自签注入 IPA**（第 2 节） |
| **A11 及以下**（iPhone 8 / 8 Plus / X / SE1） | ✅ **palera1n rootless 越狱** → 装 deb（第 1 节） |

TrollStore 最高到 17.0，17.3.1 用不了。Dopamine / Serotonin 只覆盖 16.x。

> 非越狱路线必须用**已砸壳**的 IPA。往 FairPlay 加密的二进制里注入 dylib，启动时会被 amfid 杀掉。

---

## 1. 路线 A：越狱 + 装 deb（仅 A11 及以下）

```bash
# 设备
palera1n -l

# 电脑（macOS / Linux / WSL + Theos）
export THEOS=~/theos
make package FINALPACKAGE=1                          # rootful
THEOS_PACKAGE_SCHEME=rootless make package FINALPACKAGE=1   # rootless
```

```bash
scp packages/*.deb root@<iPhone-IP>:/var/mobile/
ssh root@<iPhone-IP> "dpkg -i /var/mobile/*.deb && killall -9 SpringBoard"
```

装完去 **设置 → AdSkipper** 配置。默认只注入 `layout/Library/MobileSubstrate/DynamicLibraries/AdSkipper.plist` 里列的 16 个 App。

---

## 2. 路线 B：自签注入 IPA（iOS 17.3.1 主力）

### 2.1 准备三样东西

1. **砸壳 IPA**：`frida-ios-dump` / `TrollDecrypt`（需越狱机），或现成的已砸壳包。
2. **`AdSkipper.dylib`**：推到 GitHub 跑一次 `.github/workflows/build.yml`，Artifacts 里直接有。
3. **签名工具**：Windows 用 **Sideloadly**（自带 dylib 注入），iOS 端用 **Esign / Scarlet**。

### 2.2 Windows + Sideloadly（最省事）

1. IPA 选砸壳包，Apple ID 填自己的。
2. **Advanced Options → Dylib Injection** → 加 `AdSkipper.dylib`。
3. Start → 设备上 **设置 → 通用 → VPN与设备管理** 信任证书。
4. 打开目标 App，Mac 上 `Console.app` 搜 `AdSkipper` 看 hook 是否装上（首行是 `AdSkipper hooks installed`）。

免费账号 7 天，付费开发者证书 1 年。

### 2.3 macOS / Linux 手动注入

```bash
unzip app.ipa -d work
APP=$(ls -d work/Payload/*.app | head -1)
BIN="$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"

cp AdSkipper.dylib "$APP/"

codesign -d --entitlements :- "$BIN" > ent.plist 2>/dev/null || true

insert_dylib --inplace --strip-codesig "@executable_path/AdSkipper.dylib" "$BIN"

ldid -S"ent.plist" "$BIN"
ldid -S "$APP/AdSkipper.dylib"
codesign -f -s - --deep "$APP"

cd work && zip -qry ../app_patched.ipa Payload && cd ..
```

iOS 17 的 **chained fixups** 会让老版 `insert_dylib` 失效——优先用 Sideloadly / Esign 内置注入。

### 2.4 非越狱下配置怎么改

`-[ASConfig loadDict]` 按序读：

1. `/var/mobile/Library/Preferences/com.yg.adskipper.plist`（越狱）
2. `NSHomeDirectory()/Library/Preferences/com.yg.adskipper.plist`（App 沙箱）
3. App 包内 `AdSkipperConfig.plist`（兜底）

自签用户把根目录的 `AdSkipperConfig.plist` 一起打进 `.app` 即可，不需要任何越狱权限。

---

## 3. 编译

```bash
brew install ldid xz
git clone --recursive https://github.com/theos/theos.git ~/theos
mkdir -p ~/theos/sdks && curl -L https://github.com/theos/sdks/archive/master.tar.gz \
  | tar -xz -C ~/theos/sdks --strip-components=1

export THEOS=~/theos
make package FINALPACKAGE=1
```

Windows 本地配 Theos 麻烦，**直接用仓库里的 GitHub Actions**：push → Actions → Artifacts，rootful deb / rootless deb / 裸 dylib 一次全出。

---

## 4. 配置项

| key | 默认 | 说明 |
|---|---|---|
| `EnableAdSkip` | true | 开屏广告自动跳过 |
| `AggressiveDismiss` | false | 找不到按钮时直接 dismiss 类名含 Splash 的 VC，激进 |
| `EnableGyroShield` | true | 过滤摇动采样 |
| `HardBlockSensors` | false | `isAccelerometerAvailable` 等一律 NO。App 自己的摇一摇会失效 |
| `BlockStoreJump` | true | 拦 `itms-apps://` / App Store 跳转 |
| `VerboseLog` | true | `[AdSkipper]` 前缀日志 |
| `GyroThreshold` | 0.22 | 加速度模长偏离 1g 超过此值即判定摇动并丢弃 |
| `FirstDelay` | 0.7 | 首次扫描延迟（秒） |
| `ScanRounds` | 4 | 扫描轮数 |
| `ScanInterval` | 0.45 | 轮间隔（秒） |
| `ScanThrottle` | 0.5 | 两次扫描最小间隔，防抖 |

调参：

- **跳不掉** → `FirstDelay` 调到 `1.2~1.8`，`ScanRounds` 调到 `6~8`。看门狗本身还会兜底扫 20 秒。
- **误点** → 关 `AggressiveDismiss`。
- **摇一摇还是跳** → `GyroThreshold` 降到 `0.12`；仍不行就开 `HardBlockSensors`。
- **崩溃** → 先关 `HardBlockSensors`，再关 `AggressiveDismiss`。

---

## 5. 代码结构

```
ios-adskipper/
├── Makefile                  # library.mk（不用 tweak.mk，避免链接 libsubstrate）
├── control                   # deb 元信息，无 mobilesubstrate 依赖
├── ASCore.h / ASCore.m       # 配置、视图树扫描、传感器 handler 包装、看门狗
├── ASHooks.m                 # 全部 runtime hook（ASReplace/ASReplaceClass + 原始 IMP）
├── AdSkipperConfig.plist     # 免越狱兜底配置
├── Prefs/                    # 设置面板（PreferenceLoader bundle）
│   ├── Makefile
│   ├── ASRootListController.{h,m}
│   ├── Resources/Root.plist
│   ├── entry.plist
│   └── include/Preferences/  # 最小私有头（PSListController / PSSpecifier）
├── layout/
│   ├── DEBIAN/postinst
│   ├── Library/MobileSubstrate/DynamicLibraries/AdSkipper.plist   # 注入白名单
│   ├── Library/PreferenceLoader/Preferences/AdSkipper.plist
│   └── var/mobile/Library/Preferences/com.yg.adskipper.plist      # 默认配置
└── .github/workflows/build.yml
```

**为什么不用 Logos**：Logos 生成 `MSHookMessageEx`，产出物带 `LC_LOAD_DYLIB libsubstrate.dylib`。免越狱注入时没有 substrate，dylib 加载即崩。`class_replaceMethod` 是 libobjc 公开 API，零运行时依赖。

---

## 6. 摇一摇屏蔽的实现细节（最容易写错的地方）

广告 SDK 的判定通常长这样：

```objc
CMMotionManager *m = [CMMotionManager new];
[m startAccelerometerUpdatesToQueue:q withHandler:^(CMAccelerometerData *d, NSError *e) {
    CMAcceleration a = d.acceleration;
    double mag = sqrt(a.x*a.x + a.y*a.y + a.z*a.z);
    if (fabs(mag - 1.0) > 0.25) { /* 触发跳转 */ }
}];
```

`CMAcceleration` 是只读结构体，也没法直接 hook 属性返回值。所以在 **handler 层**包一层：

```objc
return ^(CMAccelerometerData *data, NSError *error) {
    if (ASAccelerationIsShake(data.acceleration, threshold)) return; // 丢弃
    original(data, error);
};
```

静止时模长 ≈ 1.0g，晃动会偏离 0.3~2g。阈值 0.22 = 「偏离 1g 超过 0.22g 的采样不交给 SDK」，SDK 侧永远看到"设备纹丝不动"。

陀螺仪数据用 ivar 偏移抹零：

```objc
Ivar iv = class_getInstanceVariable([CMGyroData class], "_rotationRate");
memcpy((uint8_t *)(__bridge void *)data + ivar_getOffset(iv), &zero, sizeof(zero));
```

`HardBlockSensors` 打开后 App 自己的摇一摇（微信摇一摇、抖音摇一摇切歌）也会失效，默认关。

---

## 7. 已知局限

1. **纯代理方案**（Quantumult X / Surge）只能拦广告网络请求，**拦不住摇一摇**——触发在本地传感器，不经过网络。这是必须走注入的原因。
2. **加固/反调试的 App**（银行、部分游戏）注入后闪退，正常现象，别在这类 App 上用。
3. 跳过按钮若是**纯手势视图**（极少见），只能靠 `AggressiveDismiss` 兜底。
4. **自签 7 天过期**，需重签；长期用要付费证书或 AltStore 自动续签。
5. iOS 17 的 **chained fixups** 让老 `insert_dylib` 失效，务必用 Sideloadly / Esign 的内置注入。

---

## 8. 直接产出一个可自签的 IPA

仓库里带了一个 `tester/` 最小 App，专门用来验证 tweak 有没有生效：启动 0.8 秒后弹一个模拟开屏广告页，右上角有「跳过 5」按钮，页面里跑 `CMMotionManager`，摇一摇会弹「摇一摇广告」对话框。

装上之后：

- 跳过按钮在你反应过来之前就没了 → 自动跳过生效
- 疯狂摇手机也只看到 `[Tester]` 日志、不弹对话框 → 陀螺仪屏蔽生效
- 如果摇一摇弹了 → 翻 `GyroThreshold` 到 0.12，或直接开 `HardBlockSensors`

### 8.1 云端一键（推荐，不用 Mac）

```
push 到 GitHub → Actions → Build Self-Signable IPA → Run workflow
→ 跑完在 Artifacts 下载 AdSkipperTester-ipa
```

里面有：

```
AdSkipperTester.ipa     ← 拖进 Sideloadly 直接装
AdSkipper.dylib         ← 可单独注入到任意已砸壳 App
```

### 8.2 本机 macOS 构建

```bash
brew install ldid xz
git clone --recursive https://github.com/theos/theos.git ~/theos
mkdir -p ~/theos/sdks && curl -L https://github.com/theos/sdks/archive/master.tar.gz \
  | tar -xz -C ~/theos/sdks --strip-components=1

export THEOS=~/theos
./tools/build_ipa.sh
# 产物：dist/AdSkipperTester.ipa
```

`build_ipa.sh` 干的事：theos 编 dylib → theos 编 tester App → 打未签名 IPA → 调 `inject_ipa.py` 注入 → 出成品。

### 8.3 把 dylib 注入到你自己要用的 App

这条才是日常用法：**任意已砸壳 IPA** + 本地纯 Python 注入，不需要 Mac。

```bash
# 先看看这个 IPA 是什么、有没有加密
python tools/inject_ipa.py --ipa 抖音.ipa --list

# 注入 + 打包
python tools/inject_ipa.py \
    --ipa 抖音.ipa \
    --dylib AdSkipper.dylib \
    --config AdSkipperConfig.plist \
    --out 抖音-sk.ipa
```

`--list` 里如果看到 `Encrypted : YES`，说明没砸壳，注入完装上会闪退，先换一个砸壳版本。

选项：

| 参数 | 作用 |
|---|---|
| `--strip-codesig` | 把 `LC_CODE_SIGNATURE` 清零，个别自签工具需要 |
| `--keep-codesig` | 保留原 `_CodeSignature/`（默认会删掉，交给自签工具重签） |
| `--force` | 加密二进制也强行注入 |
| `--list` | 只打印 App 信息 + 已链接 dylib，不动文件 |

支持 thin arm64 / arm64e 和 fat 二进制，只往 load commands 尾部 padding 里写，不动任何段数据，所以对 iOS 17 的 chained fixups 安全。

自测：

```bash
python tools/test_macho.py     # 构造最小 Mach-O，字节级验证注入结果
python tools/test_ipa.py       # 造一个假 IPA，跑完整注入流程
```

---

## 9. 自签安装（iOS 17.3.1）

### Windows + Sideloadly

1. 装 [Sideloadly](https://sideloadly.io/) 和 iTunes（微软商店版就行，要它带的驱动）
2. 手机 USB 连电脑，信任此电脑
3. 把 `AdSkipperTester.ipa` 拖进 Sideloadly
4. `Apple ID` 填你的账号 → Start
5. 手机上：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书
6. iOS 16+ 还要开 **设置 → 隐私与安全性 → 开发者模式**，重启一次

### 免电脑（Esign / AltStore）

1. Esign 导入 IPA → 用共享证书或自己的 p12 签名 → 安装
2. AltStore 走同一套，7 天自动续签

### 有效期

| 证书 | 有效期 | 设备数 |
|---|---|---|
| 免费 Apple ID | 7 天 | 3 |
| 付费开发者 $99/年 | 1 年 | 100 |
| 企业共享证书 | 看证书 | 看证书 |

7 天到期表现为「一打开就闪退」，重签一次即可，配置不丢。

---

## 10. 路径 C：LiveContainer（iPhone 13 Pro / iOS 17.3.1 推荐）

A12 及以上（含 A15 的 13 Pro）在 17.3.1 上没有越狱，TrollStore 又只到 17.0，所以「一次签名、多个 App 共用」只能靠 LiveContainer。

**它干的事**：LiveContainer 自己是一个被签名的普通 App，你把别的 IPA 丢进去，它在你手机本地把那些 App 跑起来，数据各自隔离。签一次 LiveContainer，后面加多少 App 都不用再签。

### 10.1 为什么比「每个 App 单独签」省事

| | 单独签 | LiveContainer |
|---|---|---|
| 签名次数 | 每个 App 一次 | 只签容器一次 |
| 7 天到期 | 每个 App 分别过期 | 只过期容器一个 |
| 加新 App | 重新走一遍 Sideloadly | 丢个 IPA 进去 |
| 设备数占用 | 每个 App 占一个 | 只占一个 |

### 10.2 装 LiveContainer

1. 从它的 GitHub Releases 拿 `LiveContainer.ipa`
2. **必须用仓库自带的 `entitlements.plist` 签名**，缺了 App 起不来：
   - Sideloadly：`Advanced Options → Entitlements` 选那个 plist
   - 或在 IPA 里替换 entitlements 后整体重签
3. 手机上信任证书 + 打开开发者模式

### 10.3 把 AdSkipper 挂上去

先打包：

```bash
python tools/make_lc_tweak.py --dylib dist/AdSkipper.dylib
# → dist/AdSkipper-tweak/  和  dist/AdSkipper-tweak.zip
```

然后两种方式，任选其一：

**方式一：tweak 目录（快，但依赖 LiveContainer 版本）**

把 `AdSkipper.dylib` 放进 LiveContainer 的 tweak 文件夹（在 LiveContainer 里给目标 App 打开 Tweaks 开关，它会显示具体路径），再给该 App 打开 Tweaks。

**方式二：直接注入 IPA（稳，推荐）**

```bash
python tools/inject_ipa.py --ipa 抖音.ipa --dylib dist/AdSkipper.dylib \
       --config AdSkipperConfig.plist --out 抖音-lc.ipa
```

把这个已经注入好的 IPA 导入 LiveContainer。这条路不依赖 LiveContainer 的 tweak 加载逻辑，它升级也不会失效。

### 10.4 改配置（不用重签）

LiveContainer 给每个 App 独立的沙箱，所以：

```
Files → 我的 iPhone → LiveContainer → Applications → <App名> → Documents
```

把 `AdSkipperConfig.plist` 丢进去，重启该 App 生效。代码里的查找顺序是：

1. `/var/mobile/Library/Preferences/com.yg.adskipper.plist`（越狱才有）
2. `<沙箱>/Library/Preferences/com.yg.adskipper.plist`
3. `<沙箱>/Documents/AdSkipperConfig.plist` ← LiveContainer 用这档
4. IPA 内 `AdSkipperConfig.plist`
5. 内置默认值

### 10.5 前置条件与已知限制

**必须已砸壳**：LiveContainer 不能解密，App Store 原版 IPA 导入后一样闪退。

**这些 App 大概率跑不完整**（LiveContainer 给不了它们的特权）：

- 强依赖推送的（微信收消息会有问题）
- 依赖 App Group / Keychain 共享的（登录态、支付）
- 有反调试/加固的（银行、部分游戏）
- 需要后台常驻的

**建议用法**：只把「开屏广告最烦、又不强依赖推送」的那几个（小红书、知乎、网易云、微博、高德）丢进 LiveContainer 去广告；微信、支付宝这类留在系统里原样用。

### 10.6 7 天过期怎么解决

LiveContainer 自己过期，里面所有 App 一起打不开。两条路：

- **SideStore + StikDebug**：在手机上自助续签，不再需要电脑（首次要用电脑生成一次配对文件）
- **付费开发者账号**：签一次管一年

