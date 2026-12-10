"""
macho.py — 最小 Mach-O 注入器（纯 Python，无外部依赖）

给 iOS 主可执行文件追加一条 LC_LOAD_DYLIB，让它启动时加载我们的 dylib。
只改 load commands 区域，不移动任何段数据，所以对 iOS 15+ 的
dyld chained fixups 二进制同样安全。

用法（库）：
    from macho import inject_thin, inject_fat, is_fat, has_dylib

限制：
    - 只在 load commands 尾部有足够 padding 时注入（真实 App 几乎总是满足，
      因为 __TEXT 第一个 section 从 0x4000 起，留给 LC 的空间有 16KB）。
    - 空间不足时抛 InInjectError，让上层提示改用 Sideloadly / insert_dylib。
"""

from __future__ import annotations

import struct

MH_MAGIC_64 = 0xFEEDFACF
MH_CIGAM_64 = 0xCFFAEDFE
MH_MAGIC = 0xFEEDFACE
MH_CIGAM = 0xCEFAEDFE

FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
FAT_MAGIC_64 = 0xCAFEBABF
FAT_CIGAM_64 = 0xBFBAFECA

LC_LOAD_DYLIB = 0x0C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_SEGMENT_64 = 0x19
LC_SEGMENT = 0x01
LC_CODE_SIGNATURE = 0x1D
LC_REQ_DYLD_LC_LOAD_DYLIB = LC_LOAD_DYLIB

MACH_HEADER_64_SIZE = 32
MACH_HEADER_SIZE = 28
SEGMENT_COMMAND_64_SIZE = 72
SECTION_64_SIZE = 80


class InjectError(Exception):
    pass


def _align8(n: int) -> int:
    return (n + 7) & ~7


# --------------------------------------------------------------------------
# 解析
# --------------------------------------------------------------------------

def _parse_header(data: bytes, off: int = 0):
    magic = struct.unpack_from(">I", data, off)[0]
    if magic in (MH_MAGIC_64, MH_CIGAM_64):
        # 小端 64 位：magic 读成大端是 0xCFFAEDFE，用 < 再读一次确认
        magic_le = struct.unpack_from("<I", data, off)[0]
        if magic_le == MH_MAGIC_64:
            endian = "<"
            is64 = True
        else:
            endian = ">"
            is64 = True
    elif magic in (MH_MAGIC, MH_CIGAM):
        magic_le = struct.unpack_from("<I", data, off)[0]
        if magic_le == MH_MAGIC:
            endian = "<"
            is64 = False
        else:
            endian = ">"
            is64 = False
    else:
        raise InjectError(f"not a Mach-O (magic=0x{magic:08x})")

    if is64:
        (cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, _res) = struct.unpack_from(
            endian + "iIIIIII", data, off + 4
        )
        header_size = MACH_HEADER_64_SIZE
    else:
        (cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags) = struct.unpack_from(
            endian + "iIIIII", data, off + 4
        )
        header_size = MACH_HEADER_SIZE

    return {
        "endian": endian,
        "is64": is64,
        "cputype": cputype,
        "cpusubtype": cpusubtype,
        "filetype": filetype,
        "ncmds": ncmds,
        "sizeofcmds": sizeofcmds,
        "flags": flags,
        "header_size": header_size,
        "header_off": off,
    }


def _iter_commands(data: bytes, hdr: dict):
    endian = hdr["endian"]
    p = hdr["header_off"] + hdr["header_size"]
    end = p + hdr["sizeofcmds"]
    for _ in range(hdr["ncmds"]):
        if p + 8 > end:
            break
        cmd, cmdsize = struct.unpack_from(endian + "II", data, p)
        yield p, cmd, cmdsize
        if cmdsize == 0:
            break
        p += cmdsize


def _text_first_section_offset(data: bytes, hdr: dict) -> int:
    """__TEXT 段中第一个 section 的文件偏移，即 load commands 区的上界。"""
    endian = hdr["endian"]
    best = None
    for p, cmd, cmdsize in _iter_commands(data, hdr):
        if cmd == LC_SEGMENT_64:
            segname = data[p + 8:p + 24].rstrip(b"\x00")
            if segname != b"__TEXT":
                continue
            nsects = struct.unpack_from(endian + "I", data, p + 64)[0]
            sect_off = p + SEGMENT_COMMAND_64_SIZE
            for _ in range(nsects):
                soff = struct.unpack_from(endian + "I", data, sect_off + 48)[0]
                size = struct.unpack_from(endian + "Q", data, sect_off + 40)[0]
                if soff > 0 and size > 0:
                    best = soff if best is None else min(best, soff)
                sect_off += SECTION_64_SIZE
        elif cmd == LC_SEGMENT:
            segname = data[p + 8:p + 24].rstrip(b"\x00")
            if segname != b"__TEXT":
                continue
            nsects = struct.unpack_from(endian + "I", data, p + 48)[0]
            sect_off = p + 56
            for _ in range(nsects):
                soff = struct.unpack_from(endian + "I", data, sect_off + 40)[0]
                size = struct.unpack_from(endian + "I", data, sect_off + 44)[0]
                if soff > 0 and size > 0:
                    best = soff if best is None else min(best, soff)
                sect_off += 68
    return best if best is not None else hdr["header_size"] + hdr["sizeofcmds"]


def list_dylibs(path_or_bytes) -> list[str]:
    data = _load(path_or_bytes)
    if is_fat(data):
        out = []
        for off, _size in _fat_slices(data):
            out.extend(list_dylibs(data[off:off + _size]))
        return out
    hdr = _parse_header(data)
    endian = hdr["endian"]
    names = []
    for p, cmd, cmdsize in _iter_commands(data, hdr):
        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB):
            name_off = struct.unpack_from(endian + "I", data, p + 8)[0]
            raw = data[p + name_off:p + cmdsize]
            names.append(raw.split(b"\x00", 1)[0].decode("utf-8", "replace"))
    return names


# --------------------------------------------------------------------------
# FAT
# --------------------------------------------------------------------------

def is_fat(data: bytes) -> bool:
    if len(data) < 8:
        return False
    magic = struct.unpack_from(">I", data, 0)[0]
    return magic in (FAT_MAGIC, FAT_CIGAM, FAT_MAGIC_64, FAT_CIGAM_64)


def _fat_slices(data: bytes):
    magic = struct.unpack_from(">I", data, 0)[0]
    nfat = struct.unpack_from(">I", data, 4)[0]
    out = []
    if magic == FAT_MAGIC:
        for i in range(nfat):
            _ct, _st, off, size, _align = struct.unpack_from(">iIIII", data, 8 + i * 20)
            out.append((off, size))
    elif magic == FAT_MAGIC_64:
        for i in range(nfat):
            _ct, _st, off, size, _align, _res = struct.unpack_from(">iIQQII", data, 8 + i * 32)
            out.append((off, size))
    return out


# --------------------------------------------------------------------------
# 注入
# --------------------------------------------------------------------------

def _make_dylib_cmd(dylib_path: str, endian: str) -> bytes:
    name = dylib_path.encode("utf-8") + b"\x00"
    cmdsize = _align8(24 + len(name))
    body = struct.pack(endian + "IIIIII", LC_LOAD_DYLIB, cmdsize, 24, 2, 0x00010000, 0x00010000)
    payload = body + name
    payload += b"\x00" * (cmdsize - len(payload))
    return payload


def inject_thin(data: bytes, dylib_path: str, strip_codesig: bool = False) -> bytes:
    hdr = _parse_header(data)

    if dylib_path in list_dylibs(data):
        raise InjectError(f"already injected: {dylib_path}")

    endian = hdr["endian"]
    lc_start = hdr["header_off"] + hdr["header_size"]
    lc_end = lc_start + hdr["sizeofcmds"]
    limit = _text_first_section_offset(data, hdr)

    cmd_bytes = _make_dylib_cmd(dylib_path, endian)
    need = len(cmd_bytes)

    if lc_end + need > limit:
        raise InjectError(
            f"not enough padding after load commands "
            f"(need {need} bytes, have {limit - lc_end}). Use Sideloadly's "
            f"dylib injection or insert_dylib instead."
        )

    buf = bytearray(data)
    buf[lc_end:lc_end + need] = cmd_bytes

    ncmds = hdr["ncmds"] + 1
    sizeofcmds = hdr["sizeofcmds"] + need
    struct.pack_into(endian + "II", buf, hdr["header_off"] + 16, ncmds, sizeofcmds)

    if strip_codesig:
        hdr2 = _parse_header(bytes(buf))
        for p, cmd, cmdsize in _iter_commands(bytes(buf), hdr2):
            if cmd == LC_CODE_SIGNATURE:
                struct.pack_into(endian + "II", buf, p + 8, 0, 0)

    return bytes(buf)


def inject_fat(data: bytes, dylib_path: str, strip_codesig: bool = False) -> bytes:
    slices = _fat_slices(data)
    if not slices:
        raise InjectError("bad fat header")

    new_slices = [inject_thin(data[o:o + s], dylib_path, strip_codesig) for o, s in slices]

    magic = struct.unpack_from(">I", data, 0)[0]
    is64 = magic == FAT_MAGIC_64
    nfat = len(new_slices)

    table_size = nfat * (32 if is64 else 20)
    cursor = _align8(8 + table_size)

    table = bytearray()
    blobs = bytearray()
    for i, blob in enumerate(new_slices):
        if i:
            blobs += b"\x00" * ((-len(blobs)) % 8)
        off = cursor + len(blobs)
        blobs += blob
        h = _parse_header(blob)
        if is64:
            table += struct.pack(">iIQQII", h["cputype"], h["cpusubtype"] & 0xFFFFFFFF,
                                 off, len(blob), 4, 0)
        else:
            table += struct.pack(">iIIII", h["cputype"], h["cpusubtype"] & 0xFFFFFFFF,
                                 off, len(blob), 4)

    out = bytearray(data[:8])
    out += table
    out += b"\x00" * (cursor - len(out))
    out += blobs
    return bytes(out)


def inject(data: bytes, dylib_path: str, strip_codesig: bool = False) -> bytes:
    if is_fat(data):
        return inject_fat(data, dylib_path, strip_codesig)
    return inject_thin(data, dylib_path, strip_codesig)


def has_dylib(data: bytes, needle: str) -> bool:
    try:
        return any(needle in n for n in list_dylibs(data))
    except Exception:
        return False


def _load(src) -> bytes:
    if isinstance(src, (bytes, bytearray)):
        return bytes(src)
    with open(src, "rb") as f:
        return f.read()
