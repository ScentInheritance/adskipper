"""
inject_ipa.py — 给已砸壳的 iOS IPA 注入 AdSkipper.dylib，直接产出可自签的 IPA。

纯 Python 标准库，Windows / macOS / Linux 都能跑。

用法：
    python tools/inject_ipa.py --ipa WeChat.ipa --dylib AdSkipper.dylib --out WeChat-sk.ipa
    python tools/inject_ipa.py --ipa WeChat.ipa --list
    python tools/inject_ipa.py --ipa App.ipa --dylib AdSkipper.dylib --no-config

前置条件（重要）：
    --ipa 必须是【已砸壳】的 IPA。App Store 下载的加密 IPA 注入后无法运行，
    dumpdecrypted / frida-ios-dump / TrollDecrypt 之类先处理过才行。
"""

from __future__ import annotations

import argparse
import io
import os
import plistlib
import shutil
import struct
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import macho  # noqa: E402

DYLIB_NAME = "AdSkipper.dylib"
CONFIG_NAME = "AdSkipperConfig.plist"


# --------------------------------------------------------------------------
# IPA 结构探测
# --------------------------------------------------------------------------

class IpaError(Exception):
    pass


def find_app_dir(zf: zipfile.ZipFile) -> str:
    names = [n for n in zf.namelist() if n.startswith("Payload/") and ".app/" in n]
    if not names:
        raise IpaError("找不到 Payload/*.app —— 这个 zip 不是合法 IPA")
    apps = {n.split(".app/")[0] + ".app/" for n in names}
    if len(apps) > 1:
        raise IpaError(f"IPA 里有多个 .app，无法确定主 App：{sorted(apps)}")
    return apps.pop()


def read_info_plist(zf: zipfile.ZipFile, app_dir: str) -> dict:
    path = app_dir + "Info.plist"
    try:
        raw = zf.read(path)
    except KeyError:
        raise IpaError(f"找不到 {path}")
    return plistlib.loads(raw)


def find_executable(zf: zipfile.ZipFile, app_dir: str) -> str:
    info = read_info_plist(zf, app_dir)
    exe = info.get("CFBundleExecutable")
    if not exe:
        raise IpaError("Info.plist 缺 CFBundleExecutable")
    path = app_dir + exe
    if path not in zf.namelist():
        raise IpaError(f"Info.plist 指向的可执行文件不存在：{path}")
    return path


# --------------------------------------------------------------------------
# 打包
# --------------------------------------------------------------------------

def _is_executable(name: str, exe_path: str) -> bool:
    return name == exe_path


def repack(src_zip: zipfile.ZipFile, dst_path: str, replacements: dict[str, bytes],
           additions: list[tuple[str, bytes, bool]], drop_prefixes: tuple[str, ...],
           exe_path: str) -> None:
    written: set[str] = set()
    add_names = {n for n, _d, _x in additions if not n.endswith("/")}
    buf = io.BytesIO()

    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED, allowZip64=True) as out:
        for item in src_zip.infolist():
            name = item.filename
            if any(name.startswith(p) for p in drop_prefixes):
                continue
            # 同名条目以我们的版本为准，避免 zip 里出现重复项
            if name in add_names:
                continue

            if name in replacements:
                data = replacements[name]
                written.add(name)
                zi = zipfile.ZipInfo(name, date_time=item.date_time)
                zi.compress_type = zipfile.ZIP_DEFLATED
                zi.external_attr = item.external_attr or (
                    (0o100755 << 16) if _is_executable(name, exe_path) else (0o100644 << 16)
                )
                out.writestr(zi, data)
                continue

            # 原样拷贝，保留权限位
            zi = zipfile.ZipInfo(name, date_time=item.date_time)
            zi.compress_type = item.compress_type
            zi.external_attr = item.external_attr
            zi.create_system = item.create_system
            out.writestr(zi, src_zip.read(name))

        for name, data, exec_bit in additions:
            if name in written:
                continue
            zi = zipfile.ZipInfo(name, date_time=(2024, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o100755 if exec_bit else 0o100644) << 16
            out.writestr(zi, data)

    data = buf.getvalue()
    with open(dst_path, "wb") as f:
        f.write(data)


# --------------------------------------------------------------------------
# 主流程
# --------------------------------------------------------------------------

def cmd_list(ipa: str) -> int:
    with zipfile.ZipFile(ipa) as zf:
        app_dir = find_app_dir(zf)
        exe = find_executable(zf, app_dir)
        info = read_info_plist(zf, app_dir)
        print(f"App        : {app_dir.rstrip('/')}")
        print(f"BundleID   : {info.get('CFBundleIdentifier')}")
        print(f"Version    : {info.get('CFBundleShortVersionString')} "
              f"({info.get('CFBundleVersion')})")
        print(f"MinOS      : {info.get('MinimumOSVersion')}")
        print(f"Executable : {exe}")
        raw = zf.read(exe)
        print(f"ExeSize    : {len(raw)}")

        # 加密检测：LC_ENCRYPTION_INFO(_64) 的 cryptid != 0
        enc = _detect_encrypted(raw)
        print(f"Encrypted  : {'YES  <-- 未砸壳，注入后无法运行' if enc else 'no'}")

        print("Linked dylibs:")
        for n in macho.list_dylibs(raw):
            print(f"  - {n}")
    return 0


def _detect_encrypted(raw: bytes) -> bool:
    LC_ENCRYPTION_INFO = 0x21
    LC_ENCRYPTION_INFO_64 = 0x2C
    slices = []
    if macho.is_fat(raw):
        for off, size in macho._fat_slices(raw):
            slices.append(raw[off:off + size])
    else:
        slices.append(raw)
    for blob in slices:
        try:
            hdr = macho._parse_header(blob)
        except macho.InjectError:
            continue
        for p, cmd, cmdsize in macho._iter_commands(blob, hdr):
            if cmd in (LC_ENCRYPTION_INFO, LC_ENCRYPTION_INFO_64):
                cryptid_off = p + 16
                if cryptid_off + 4 <= len(blob):
                    cryptid = struct.unpack_from("<I", blob, cryptid_off)[0]
                    if cryptid != 0:
                        return True
    return False


def cmd_inject(args) -> int:
    if not os.path.exists(args.ipa):
        raise IpaError(f"IPA 不存在：{args.ipa}")
    if not os.path.exists(args.dylib):
        raise IpaError(f"dylib 不存在：{args.dylib}")

    out_path = args.out or args.ipa.replace(".ipa", "-sk.ipa")
    dylib_bytes = open(args.dylib, "rb").read()

    with zipfile.ZipFile(args.ipa) as zf:
        app_dir = find_app_dir(zf)
        exe_path = find_executable(zf, app_dir)
        info = read_info_plist(zf, app_dir)

        print(f"[1/4] App       : {app_dir.rstrip('/')}")
        print(f"       BundleID : {info.get('CFBundleIdentifier')}")
        print(f"       Exe      : {exe_path}")

        raw_exe = zf.read(exe_path)

        if _detect_encrypted(raw_exe):
            print("\n  !! 检测到 LC_ENCRYPTION_INFO cryptid != 0 —— 这是 App Store 加密二进制。")
            print("     注入能成功，但装到设备上启动会直接闪退。请先用砸壳工具处理：")
            print("       - 越狱设备 + frida-ios-dump / dumpdecrypted")
            print("       - 或直接从第三方站点拿已砸壳 IPA")
            if not args.force:
                print("\n     加 --force 可以无视此警告继续。")
                return 2

        # --- 注入 ---
        dylib_install_path = f"@executable_path/Frameworks/{DYLIB_NAME}"
        try:
            patched = macho.inject(raw_exe, dylib_install_path,
                                   strip_codesig=args.strip_codesig)
        except macho.InjectError as e:
            print(f"\n[!] 注入失败：{e}")
            print("    方案：把 AdSkipper.dylib 直接拖进 Sideloadly 的 dylib 注入框，")
            print("    Sideloadly 会用它内置的 insert_dylib 处理，最后仍然是一键自签。")
            return 3

        print(f"[2/4] 注入 LC_LOAD_DYLIB -> {dylib_install_path}")
        print(f"      ncmds {macho._parse_header(raw_exe)['ncmds']} -> "
              f"{macho._parse_header(patched)['ncmds']}")

        replacements = {exe_path: patched}
        additions: list[tuple[str, bytes, bool]] = []
        drop_prefixes: list[str] = []

        # dylib 本体
        fw_dir = app_dir + "Frameworks/"
        additions.append((fw_dir, b"", False))
        additions.append((fw_dir + DYLIB_NAME, dylib_bytes, True))
        print(f"[3/4] 放入 {fw_dir + DYLIB_NAME}")

        # 配置文件（可选）
        if args.config and os.path.exists(args.config):
            cfg = open(args.config, "rb").read()
            additions.append((app_dir + CONFIG_NAME, cfg, False))
            print(f"      配置 {app_dir + CONFIG_NAME}")

        if args.clean_codesig:
            drop_prefixes += [app_dir + "_CodeSignature/", app_dir + "SC_Info/"]
            print("      清除旧签名目录 _CodeSignature/ SC_Info/（交给自签工具重签）")

        repack(zf, out_path, replacements, additions, tuple(drop_prefixes), exe_path)

    size_mb = os.path.getsize(out_path) / 1024 / 1024
    print(f"[4/4] 完成 -> {out_path}  ({size_mb:.1f} MB)")
    print("\n下一步：把该 IPA 拖进 Sideloadly / Esign / TrollStore 自签安装。")
    print("      Sideloadly 会自动用你的 Apple ID 重签，无需额外操作。")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="给已砸壳 IPA 注入 AdSkipper.dylib")
    ap.add_argument("--ipa", required=True, help="输入 IPA")
    ap.add_argument("--dylib", help="要注入的 dylib")
    ap.add_argument("--out", help="输出 IPA，默认 <输入>-sk.ipa")
    ap.add_argument("--config", default=None, help="随包投放的 AdSkipperConfig.plist")
    ap.add_argument("--list", action="store_true", help="只打印 IPA 信息，不注入")
    ap.add_argument("--no-config", dest="config", action="store_const", const=None)
    ap.add_argument("--strip-codesig", action="store_true",
                    help="把 LC_CODE_SIGNATURE 清零（部分自签工具需要）")
    ap.add_argument("--keep-codesig", dest="clean_codesig", action="store_false",
                    help="保留 _CodeSignature/ 目录")
    ap.add_argument("--force", action="store_true", help="加密二进制也强行注入")
    ap.set_defaults(clean_codesig=True)
    args = ap.parse_args()

    try:
        if args.list:
            return cmd_list(args.ipa)
        if not args.dylib:
            ap.error("--dylib 必填（或用 --list 只看信息）")
        return cmd_inject(args)
    except IpaError as e:
        print(f"错误：{e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
