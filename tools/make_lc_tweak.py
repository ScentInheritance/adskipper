"""
make_lc_tweak.py — 把 AdSkipper 打包成 LiveContainer 能直接吃的 tweak 目录。

用法：
    python tools/make_lc_tweak.py --dylib dist/AdSkipper.dylib
    python tools/make_lc_tweak.py --dylib AdSkipper.dylib --out dist

产物：
    dist/AdSkipper-tweak/AdSkipper.dylib
    dist/AdSkipper-tweak/AdSkipperConfig.plist
    dist/AdSkipper-tweak/放置说明.txt
    dist/AdSkipper-tweak.zip
"""

from __future__ import annotations

import argparse
import os
import shutil
import sys
import zipfile

NOTE = """AdSkipper — LiveContainer tweak 包
=====================================

这个目录整个丢给 LiveContainer 用。

两种加载方式，任选其一
----------------------

【方式一】tweak 目录（推荐，不用改 IPA）
  1. 把 AdSkipper.dylib 拷到 LiveContainer 的 tweak 文件夹
     （LiveContainer 里给目标 App 打开 Tweaks 开关，它会告诉你路径；
       多数版本是 LiveContainer 的 Documents/Tweaks，也可以整目录导入）
  2. 在 LiveContainer 里给该 App 打开 Tweaks
  3. 启动 App，看控制台有没有 [AdSkipper] 前缀日志

【方式二】直接注入 IPA（最稳，路径完全可控）
  用 tools/inject_ipa.py 先把 dylib 注进 IPA，再把这个 IPA 导入 LiveContainer。
  这种方式不依赖 LiveContainer 的 tweak 加载逻辑，版本更新也不会失效。

改配置
------
优先级从高到低：
  1. /var/mobile/Library/Preferences/com.yg.adskipper.plist   （越狱才有）
  2. <App 沙箱>/Library/Preferences/com.yg.adskipper.plist
  3. <App 沙箱>/Documents/AdSkipperConfig.plist              ← LiveContainer 用这个
  4. IPA 内 AdSkipperConfig.plist
  5. 内置默认值

LiveContainer 下最方便的是第 3 条：在 Files 里进 LiveContainer 的
「我的 iPhone → LiveContainer → Applications → <App名> → Documents」，
把 AdSkipperConfig.plist 丢进去即可，改完重启 App 生效。

排查
----
- 完全没反应 → dylib 没被加载。先确认 LiveContainer 的 Tweaks 开关是开的，
  或者改用方式二直接注入。
- 有日志但不跳 → FirstDelay 调 1.2~1.8，ScanRounds 调 6~8。
- 摇一摇还跳 → GyroThreshold 降到 0.12；还不行 HardBlockSensors 设 true。
- 一启动就闪退 → 目标 App 有加固/反调试，或 IPA 没砸壳，换一个版本。
"""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dylib", required=True, help="AdSkipper.dylib 路径")
    ap.add_argument("--config", default=None, help="AdSkipperConfig.plist 路径")
    ap.add_argument("--out", default="dist", help="输出目录")
    args = ap.parse_args()

    if not os.path.exists(args.dylib):
        print(f"错误：找不到 {args.dylib}", file=sys.stderr)
        return 1

    stage = os.path.join(args.out, "AdSkipper-tweak")
    if os.path.isdir(stage):
        shutil.rmtree(stage)
    os.makedirs(stage, exist_ok=True)

    shutil.copy2(args.dylib, os.path.join(stage, "AdSkipper.dylib"))

    cfg = args.config
    if cfg is None:
        here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        cand = os.path.join(here, "AdSkipperConfig.plist")
        cfg = cand if os.path.exists(cand) else None

    if cfg and os.path.exists(cfg):
        shutil.copy2(cfg, os.path.join(stage, "AdSkipperConfig.plist"))
    else:
        print("  提示：没找到 AdSkipperConfig.plist，将使用内置默认值")

    with open(os.path.join(stage, "放置说明.txt"), "w", encoding="utf-8") as f:
        f.write(NOTE)

    zip_path = os.path.join(args.out, "AdSkipper-tweak.zip")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
        for name in sorted(os.listdir(stage)):
            zf.write(os.path.join(stage, name), f"AdSkipper-tweak/{name}")

    print(f"目录 : {stage}")
    for name in sorted(os.listdir(stage)):
        p = os.path.join(stage, name)
        print(f"       {name:26s} {os.path.getsize(p):>8d} B")
    print(f"压缩 : {zip_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
