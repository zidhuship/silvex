#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make the next engine from the last one when Wine did not change:
repack.py <last Engine.tar.xz> <engine checkout with target/metal built> <output folder> <version>

Wine and everything else built stay as they were packed before (pack.py makes those), but for symbol tables, which are left out. When a Rust file changed,
the loader and the native program have to be built again as well. It stops when a Wine patch changed, because Wine would then be older than
its source.
"""
import hashlib, os, re, shutil, subprocess, sys
import slim

last, src, out = map(os.path.abspath, sys.argv[1:4])
version = sys.argv[4]
assert re.fullmatch(r"\d+\.\d+-\d+", version), "A version such as 1.3-14."
stage = out + "/engine-stage"
HOME = os.path.expanduser("~").encode()
NEUTRAL = b"/Users/" + b"_" * (len(HOME) - 7)
assert HOME.startswith(b"/Users/"), "Pack from a normal user account."
NAME = "silvex"
BEFORE = "winmac" # what engines before 1.3-33 were called, also inside the Wine that was built for them
BUILT = (f"metal/x86_64-unix/{NAME}_metal.so", f"metal/x86_64-unix/{NAME}-msc-worker", "metal/x86_64-unix/dualsense-volume",
         f"metal/x86_64-windows/{NAME}_metal.dll", f"metal/arm64-unix/{NAME}_metal.dylib", "metal/gpu-family", f"metal/{NAME}-family.h")

# Wine's own small tools that nothing here starts and that antivirus programs take for malware. SECURITY.md says why.
LEFT_OUT = {"fsutil.exe"}

def run(*command):
    return subprocess.run(command, check=True, stdout=subprocess.PIPE).stdout
_cache = {}
def read(path):
    if path not in _cache:
        with open(path, "rb") as file: _cache[path] = file.read()
    return _cache[path]
def read_fresh(path):
    with open(path, "rb") as file:
        data = file.read()
    _cache[path] = data
    return data
def neutral(data):
    return data.replace(HOME, NEUTRAL).replace(HOME.decode().encode("utf-16-le"), NEUTRAL.decode().encode("utf-16-le"))

assert not run("git", "-C", src, "status", "--porcelain"), "Commit the engine first."
os.makedirs(out, exist_ok=True)
shutil.rmtree(stage, ignore_errors=True)
os.makedirs(stage)
run("/usr/bin/tar", "-xJf", last, "-C", stage)
for folder, _, files in os.walk(stage + "/target/wine-cx"):
    for name in LEFT_OUT.intersection(files):
        os.remove(folder + "/" + name)
        print("left out:", name)

# 0. Silvex's name in what was built under the earlier one. The names are equally long, so nothing moves inside a program.
SPELLED = [(a.encode(code), b.encode(code)) for a, b in ((BEFORE, NAME), (BEFORE.upper(), NAME.upper()), ("WinMac", "Silvex"))
           for code in ("ascii", "utf-16-le")]
assert all(len(a) == len(b) for a, b in SPELLED)
def renamed(data):
    for a, b in SPELLED: data = data.replace(a, b)
    return data
def is_mach(data): return data[:4] == b"\xcf\xfa\xed\xfe"
again = 0
for folder, _, files in os.walk(stage + "/target"):
    for name in files:
        path = folder + "/" + name
        if not os.path.islink(path):
            data = read(path)
            new = renamed(neutral(data))
            if new != data:
                assert len(new) == len(data)
                with open(path, "r+b") as file: file.write(new)
                if is_mach(new): subprocess.run(["codesign", "--force", "--sign", "-", path], check=True, stderr=subprocess.DEVNULL)
                again += 1
        if BEFORE in name: os.rename(path, folder + "/" + name.replace(BEFORE, NAME))
print("renamed inside:", again)

# 1. The source, exactly as committed. What needs a program that is not built here may not differ.
tracked = [n for n in run("git", "-C", src, "ls-files", "-z").decode().split("\0") if n]
changed = [n for n in tracked if not os.path.isfile(stage + "/" + n) or read(stage + "/" + n) != neutral(read(src + "/" + n))]
gone = [n for n in (os.path.relpath(f + "/" + x, stage) for f, _, files in os.walk(stage) for x in files)
        if not n.startswith(("target/", "licenses/")) and n not in tracked and (n == ".silvex-root" or not n.startswith(".silvex"))]
def same_patch(name): # only the name differs
    old = stage + "/" + name
    return os.path.isfile(old) and os.path.isfile(src + "/" + name) and renamed(read(old)) == renamed(neutral(read(src + "/" + name)))
stale = [n for n in changed + gone if n.startswith("tools/macos/patches/") and not same_patch(n)]
assert not stale, "These need a full build and pack.py: " + ", ".join(stale)
rust = [n for n in changed if n.endswith((".rs", "Cargo.lock", "Cargo.toml", ".s", ".def")) and not n.startswith("xtask/")]
for name in gone: os.remove(stage + "/" + name)
print("gone:", ", ".join(gone) or "nothing")
for name in changed:
    os.makedirs(os.path.dirname(stage + "/" + name), exist_ok=True)
    shutil.copy2(src + "/" + name, stage + "/" + name)
# On the player's Mac nothing may be compiled: there is no Rust. A merge once lost these lines.
ready = read(src + "/tools/macos/silvex.sh").decode().split('if [ -f "$ROOT/.silvex-prebuilt" ]; then', 1)[1].split("elif", 1)[0]
assert "_SVX_WIN_BUILT=1" in ready and "_SVX_NATIVE_BUILT=1" in ready, "silvex.sh would compile the ready-built engine again"
print("changed:", ", ".join(changed) or "nothing")

# 2. The bridge, newer than its source, without debug data.
newest = max(os.path.getmtime(src + "/" + n) for n in tracked if n.startswith("tools/metal/bridge/") or n == "tools/macos/metal-bridge.sh")
for name in BUILT:
    assert os.path.getmtime(src + "/target/" + name) >= newest, "Build the bridge again: " + name
    shutil.copy2(src + "/target/" + name, stage + "/target/" + name)
programs = (f"x86_64-pc-windows-gnullvm/release/{NAME}.exe", f"release/{NAME}") if rust else ()
if rust: newest = max(os.path.getmtime(src + "/" + n) for n in rust)
for name in programs:
    assert os.path.getmtime(src + "/target/" + name) >= newest, "Build it again: " + name
    shutil.copy2(src + "/target/" + name, stage + "/target/" + name)
dll = stage + f"/target/metal/x86_64-windows/{NAME}_metal.dll"
strip = next((p for p in [shutil.which("x86_64-w64-mingw32-strip"), "/opt/homebrew/bin/x86_64-w64-mingw32-strip", os.environ.get("MINGW_STRIP")] if p and os.path.exists(p)), None)
assert strip, "Set MINGW_STRIP to an x86_64-w64-mingw32-strip."
mark = read(dll)[0x40:0x60]
subprocess.run([strip, "--strip-debug", dll], check=True)
assert mark.startswith(b"Wine ") and read_fresh(dll)[0x40:0x60] == mark, "Lost Wine's mark"
if rust: subprocess.run([strip, "--strip-debug", stage + "/target/" + programs[0]], check=True)

slim.slim_folder(stage + "/target")

# 3. No path of this Mac, a signature for each changed program, one time for all.
for name in changed + ["target/" + n for n in BUILT + programs]:
    path = stage + "/" + name
    data = read_fresh(path)
    if neutral(data) != data:
        with open(path, "r+b") as file: file.write(neutral(data))
    if data[:4] == b"\xcf\xfa\xed\xfe":
        subprocess.run(["codesign", "--force", "--sign", "-", path], check=True, stderr=subprocess.DEVNULL)
count = size = 0
minimum = (0, 0)
for folder, _, files in os.walk(stage):
    for name in files:
        path = folder + "/" + name
        when = 1767225600 if folder.startswith(stage + "/target") else 1767139200
        if not os.path.islink(path):
            size += os.path.getsize(path)
            data = read(path)
            assert neutral(data) == data, "Private path left in " + path
            assert not folder.startswith(stage + "/target") or renamed(data) == data, "The earlier name is left in " + path
            if data[:4] == b"\xcf\xfa\xed\xfe":
                for line in run("otool", "-l", path).decode().split("\n"):
                    if line.strip().startswith("minos "): minimum = max(minimum, tuple(int(n) for n in line.split()[1].split(".")[:2]))
        assert "D3DMetal" not in path, "One of Apple's files: " + path
        os.utime(path, (when, when), follow_symlinks=False)
        count += 1

# 4. One archive, unpacked again and compared.
archive = out + "/Engine.tar.xz"
slim.archive(stage, archive)
names = [n for n in run("/usr/bin/tar", "-tJf", archive).decode().split("\n") if n and not n.endswith("/")]
assert len(names) == count, "%d files packed of %d" % (len(names), count)
with open(out + "/Engine.txt", "w") as file:
    file.write("version=%s\nmacos=%d.%d\nfiles=%d\nsize=%d\nsha256=%s\n" % (version, *minimum, count, size, hashlib.sha256(read(archive)).hexdigest()))
shutil.rmtree(stage)
print(open(out + "/Engine.txt").read() + "archive", os.path.getsize(archive))
