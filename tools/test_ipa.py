"""
test_ipa.py — 端到端自测：造一个假 IPA -> 跑 inject_ipa -> 校验产物。

跑法：python tools/test_ipa.py
"""

from __future__ import annotations

import os
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import macho  # noqa: E402
from test_macho import build_minimal_arm64  # noqa: E402

PY = sys.executable


def build_fake_ipa(path: str) -> None:
    app = "Payload/FakeApp.app/"
    info = {
        "CFBundleExecutable": "FakeApp",
        "CFBundleIdentifier": "com.yg.fakeapp",
        "CFBundleName": "FakeApp",
        "CFBundleShortVersionString": "1.0.0",
        "CFBundleVersion": "1",
        "MinimumOSVersion": "14.0",
        "CFBundlePackageType": "APPL",
    }
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        zi = zipfile.ZipInfo(app + "FakeApp")
        zi.external_attr = (0o100755 << 16)
        zf.writestr(zi, build_minimal_arm64())
        zf.writestr(app + "Info.plist", plistlib.dumps(info))
        zf.writestr(app + "_CodeSignature/CodeResources", b"<plist/>")
        zf.writestr(app + "Assets.car", b"\x00" * 64)
        zf.writestr(app + "PkgInfo", b"APPL????")


def main() -> int:
    ok = True

    def check(cond, msg):
        nonlocal ok
        print(("  PASS  " if cond else "  FAIL  ") + msg)
        if not cond:
            ok = False

    tmp = tempfile.mkdtemp(prefix="adsk_")
    try:
        ipa = os.path.join(tmp, "FakeApp.ipa")
        out = os.path.join(tmp, "FakeApp-sk.ipa")
        dylib = os.path.join(tmp, "AdSkipper.dylib")
        cfg = os.path.join(tmp, "AdSkipperConfig.plist")

        build_fake_ipa(ipa)
        open(dylib, "wb").write(b"\xcf\xfa\xed\xfe" + b"\x00" * 4096)
        open(cfg, "wb").write(plistlib.dumps({"enableAdSkip": True, "gyroThreshold": 0.22}))

        print("== --list ==")
        r = subprocess.run([PY, os.path.join(HERE, "inject_ipa.py"), "--ipa", ipa, "--list"],
                           capture_output=True, text=True, encoding="utf-8")
        print(r.stdout)
        check("com.yg.fakeapp" in r.stdout, "--list 读出 BundleID")
        check("Encrypted  : no" in r.stdout, "--list 未加密判定正确")

        print("== inject ==")
        r = subprocess.run([PY, os.path.join(HERE, "inject_ipa.py"),
                            "--ipa", ipa, "--dylib", dylib, "--out", out, "--config", cfg],
                           capture_output=True, text=True, encoding="utf-8")
        print(r.stdout, r.stderr)
        check(r.returncode == 0, f"注入退出码 0（实际 {r.returncode}）")
        check(os.path.exists(out), "输出 IPA 存在")

        with zipfile.ZipFile(out) as zf:
            names = zf.namelist()
            app = "Payload/FakeApp.app/"
            check(app + "Frameworks/AdSkipper.dylib" in names, "dylib 已放进 Frameworks/")
            check(app + "AdSkipperConfig.plist" in names, "配置文件已随包投放")
            check(not any(n.startswith(app + "_CodeSignature/") for n in names),
                  "_CodeSignature 已清除")
            check(app + "Info.plist" in names, "Info.plist 保留")
            check(app + "Assets.car" in names, "其他资源保留")

            exe = zf.read(app + "FakeApp")
            libs = macho.list_dylibs(exe)
            print(f"  libs = {libs}")
            check("@executable_path/Frameworks/AdSkipper.dylib" in libs,
                  "可执行文件已注入 LC_LOAD_DYLIB")
            check(exe[0x4000:0x4200] == b"\xcc" * 0x200, "__text 段未被破坏")

            info = plistlib.loads(zf.read(app + "Info.plist"))
            check(info["CFBundleIdentifier"] == "com.yg.fakeapp", "Info.plist 内容完好")

            zi = zf.getinfo(app + "FakeApp")
            check((zi.external_attr >> 16) & 0o777 == 0o755, "主可执行文件保留 0755")

        # 二次注入
        print("== re-inject ==")
        r = subprocess.run([PY, os.path.join(HERE, "inject_ipa.py"),
                            "--ipa", out, "--dylib", dylib, "--out", out + "2.ipa"],
                           capture_output=True, text=True, encoding="utf-8")
        check("already injected" in (r.stdout + r.stderr), "重复注入被拒绝")

    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    print("\nRESULT:", "ALL PASS" if ok else "FAILURES")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
