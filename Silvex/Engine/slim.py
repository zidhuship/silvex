# SPDX-License-Identifier: GPL-3.0-or-later
"""What pack.py and repack.py share: programs without their symbol tables, and the smallest archive macOS can unpack by itself."""
import lzma, os, struct, subprocess, threading
from array import array

def slim(data):
    """A Windows program without its COFF symbol table, which only debuggers read. Everything Windows or Wine loads stays."""
    if data[:2] != b"MZ" or len(data) < 256: return data
    head = struct.unpack_from("<I", data, 60)[0]
    if data[head:head + 4] != b"PE\0\0": return data
    sections, = struct.unpack_from("<H", data, head + 6)
    table, count = struct.unpack_from("<II", data, head + 12)
    options, = struct.unpack_from("<H", data, head + 20)
    if not table: return data
    first = head + 24 + options
    end = max((size + at for size, at in (struct.unpack_from("<II", data, first + i * 40 + 16) for i in range(sections)) if at), default=0)
    names = table + count * 18
    # Only a table at the very end is cut off, never something that follows it, such as a signature.
    if table < end or names + 4 > len(data) or data[names + struct.unpack_from("<I", data, names)[0]:].strip(b"\0"): return data
    cut = bytearray(data[:table])
    struct.pack_into("<II", cut, head + 12, 0, 0)
    if struct.unpack_from("<I", cut, head + 88)[0]:
        struct.pack_into("<I", cut, head + 88, 0)
        words = array("H")
        words.frombytes(bytes(cut) + b"\0" * (len(cut) % 2))
        total = sum(words)
        while total >> 16: total = (total & 0xFFFF) + (total >> 16)
        struct.pack_into("<I", cut, head + 88, total + len(cut))
    return bytes(cut)

def slim_folder(folder):
    count = saved = 0
    for place, _, files in os.walk(folder):
        for name in files:
            path = place + "/" + name
            if os.path.islink(path): continue
            with open(path, "rb") as file: data = file.read()
            less = slim(data)
            if len(less) == len(data): continue
            with open(path, "r+b") as file: file.write(less); file.truncate()
            count += 1; saved += len(data) - len(less)
    print("symbol tables left out: %d programs, %d MB" % (count, saved >> 20))

def archive(stage, out):
    """Files of one kind side by side, and x86 code prepared for the compressor. tar on macOS 15 and later reads both."""
    import shutil
    names = []
    for place, folders, files in os.walk(stage):
        names += [os.path.relpath(place + "/" + n, stage) for n in files + [f for f in folders if os.path.islink(place + "/" + f)]]
    names.sort(key=lambda n: (os.path.splitext(n)[1], n))
    tar = subprocess.Popen(["/usr/bin/tar", "--no-xattrs", "--no-mac-metadata", "--uid", "0", "--gid", "0", "--uname", "", "--gname", "",
                            "-cf", "-", "-C", stage, "--null", "-T", "-"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    threading.Thread(target=lambda: (tar.stdin.write(b"\0".join(os.fsencode("./" + n) for n in names) + b"\0"), tar.stdin.close())).start()
    xz_bin = next((p for p in (shutil.which("xz"), "/opt/homebrew/bin/xz", "/usr/local/bin/xz") if p and os.path.exists(p)), None)
    if xz_bin:
        with open(out, "wb") as file:
            xz = subprocess.Popen([xz_bin, "-T0", "-9e", "-C", "crc64", "--x86", "--lzma2=dict=64MiB"],
                                  stdin=tar.stdout, stdout=file)
            tar.stdout.close()
            assert xz.wait() == 0, "xz stopped"
    else:
        filters = [{"id": lzma.FILTER_X86}, {"id": lzma.FILTER_LZMA2, "preset": 9 | lzma.PRESET_EXTREME, "dict_size": 64 << 20}]
        with lzma.open(out, "wb", format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC64, filters=filters) as file:
            for block in iter(lambda: tar.stdout.read(1 << 20), b""): file.write(block)
    assert tar.wait() == 0, "tar stopped"
