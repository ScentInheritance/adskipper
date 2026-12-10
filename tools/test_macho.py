"""
test_macho.py — 自测：构造最小 arm64 Mach-O，验证 inject_thin 的字节级正确性。

跑法：python tools/test_macho.py
"""

from __future__ import annotations

import struct
import sys
import os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import macho  # noqa: E402


def build_minimal_arm64(text_off: int = 0x4000) -> bytes:
    """造一个合法的最小 MH_EXECUTE：__TEXT(含 __text section) + __LINKEDIT。"""

    # section_64 = sectname[16] + segname[16] + addr(8) + size(8) + offset(4)
    #              + align(4) + reloff(4) + nreloc(4) + flags(4) + reserved1..3(4*3)
    def sect(name, seg, addr, size, offset):
        return (
            name.ljust(16, b"\x00")
            + seg.ljust(16, b"\x00")
            + struct.pack("<QQIIIIIIII", addr, size, offset, 4, 0, 0, 0x80000400, 0, 0, 0)
        )

    # segment_command_64
    def seg(name, vmaddr, vmsize, fileoff, filesize, nsects, initprot):
        return (
            struct.pack("<II", macho.LC_SEGMENT_64, 72 + 80 * nsects)
            + name.ljust(16, b"\x00")
            + struct.pack("<QQQQIIII", vmaddr, vmsize, fileoff, filesize, 7, initprot, nsects, 0)
        )

    text = seg(b"__TEXT", 0x100000000, text_off + 0x200, 0, text_off + 0x200, 1, 5)
    text += sect(b"__text", b"__TEXT", 0x100000000 + text_off, 0x200, text_off)

    linkedit_off = text_off + 0x200
    le = seg(b"__LINKEDIT", 0x100000000 + linkedit_off, 0x100, linkedit_off, 0x100, 0, 1)

    cmds = text + le
    header = struct.pack(
        "<IiiIIIII",
        macho.MH_MAGIC_64,
        0x0100000C,   # CPU_TYPE_ARM64
        0,            # CPU_SUBTYPE_ARM64_ALL
        2,            # MH_EXECUTE
        2,            # ncmds
        len(cmds),    # sizeofcmds
        0x00200085,   # flags (PIE | NOUNDEFS | DYLDLINK)
        0,
    )

    blob = bytearray(header + cmds)
    blob += b"\x00" * (text_off - len(blob))
    blob += b"\xcc" * 0x200          # __text 区
    blob += b"\xdd" * 0x100          # __LINKEDIT 区
    return bytes(blob)


def main() -> int:
    ok = True

    def check(cond, msg):
        nonlocal ok
        print(("  PASS  " if cond else "  FAIL  ") + msg)
        if not cond:
            ok = False

    original = build_minimal_arm64()
    print(f"[in] original size = {len(original)}")

    dylib = "@executable_path/Frameworks/AdSkipper.dylib"
    out = macho.inject(original, dylib)
    print(f"[out] injected size = {len(out)}")
    check(len(out) == len(original), "注入不改变文件长度（只写 LC 区 padding）")

    h_in = macho._parse_header(original)
    h_out = macho._parse_header(out)
    check(h_out["ncmds"] == h_in["ncmds"] + 1, f"ncmds {h_in['ncmds']} -> {h_out['ncmds']}")
    check(h_out["sizeofcmds"] > h_in["sizeofcmds"], "sizeofcmds 增大")

    libs = macho.list_dylibs(out)
    print(f"[libs] {libs}")
    check(libs == [dylib], "新 dylib 能被正确读回")

    # 校验 cmdsize 8 字节对齐、name_offset 合法
    hdr = macho._parse_header(out)
    found = False
    for p, cmd, cmdsize in macho._iter_commands(out, hdr):
        if cmd == macho.LC_LOAD_DYLIB:
            found = True
            check(cmdsize % 8 == 0, f"cmdsize={cmdsize} 是 8 的倍数")
            name_off = struct.unpack_from("<I", out, p + 8)[0]
            check(name_off == 24, "name_offset = 24")
            raw = out[p + 24:p + cmdsize].split(b"\x00", 1)[0]
            check(raw.decode() == dylib, "dylib 路径字节正确")
    check(found, "找到注入的 LC_LOAD_DYLIB")

    # 幂等性：二次注入应报错
    try:
        macho.inject(out, dylib)
        check(False, "重复注入应抛 InjectError")
    except macho.InjectError as e:
        check("already injected" in str(e), f"重复注入被拒绝：{e}")

    # __TEXT 段数据未被破坏
    check(out[0x4000:0x4200] == b"\xcc" * 0x200, "__text 段数据完好")
    check(out[0x4200:0x4300] == b"\xdd" * 0x100, "__LINKEDIT 段数据完好")

    print("\nRESULT:", "ALL PASS" if ok else "FAILURES")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
