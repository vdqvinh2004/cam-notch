#!/usr/bin/env python3
"""Compare the sizes of two CamNotch release ZIP archives, offline.

Usage:
  python3 -I probes/compare-release-size.py BEFORE.zip AFTER.zip
  python3 -I probes/compare-release-size.py --self-test

Reads ZIP metadata only, plus a bounded read of CamNotch.app/Contents/Info.plist.
Nothing is extracted or executed. App bytes are the uncompressed sizes of regular
files under CamNotch.app/, each counted once; directories, symlinks and entries
outside the app (for example __MACOSX/) are excluded. Exit status 2 on invalid input.
"""
import os
import plistlib
import stat
import sys
import tempfile
import warnings
import zipfile

APP = "CamNotch.app/"
PLIST = APP + "Contents/Info.plist"
PLIST_LIMIT = 64 * 1024
ITEMS = [  # (label, path under the app); "{exe}" comes from CFBundleExecutable
    ("Executable", "Contents/MacOS/{exe}"),
    ("Assets.car", "Contents/Resources/Assets.car"),
    ("AppIcon.icns", "Contents/Resources/AppIcon.icns"),
    ("MediaRemoteAdapter", "Contents/Frameworks/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter"),
]


class ProbeError(Exception):
    pass


def kind(info):
    mode = info.external_attr >> 16
    if info.is_dir() or stat.S_ISDIR(mode):
        return "dir"
    if stat.S_ISLNK(mode):
        return "link"
    if mode == 0 or stat.S_ISREG(mode):  # no Unix mode recorded: plain file entry
        return "file"
    return "other"


def inventory(path):
    if not os.path.isfile(path):
        raise ProbeError(f"{path}: not a file")
    try:
        zf = zipfile.ZipFile(path)
    except (zipfile.BadZipFile, OSError) as e:
        raise ProbeError(f"{path}: not a valid ZIP ({e})")
    with zf:
        entries, seen = {}, set()
        for info in zf.infolist():
            name = info.filename
            if not name.startswith(APP):
                continue  # outside metadata such as __MACOSX/
            parts = name[len(APP):].rstrip("/").split("/")
            if name.startswith("/") or ".." in parts or "" in parts[:-1] or "\\" in name:
                raise ProbeError(f"{path}: unsafe entry name {name!r}")
            key = name.rstrip("/").casefold()  # APFS default is case-insensitive
            if key in seen:
                raise ProbeError(f"{path}: ambiguous duplicate entry {name!r}")
            seen.add(key)
            entries[name] = info

        def regular(rel):
            info = entries.get(APP + rel)
            if info is None:
                raise ProbeError(f"{path}: missing required entry {APP + rel}")
            if kind(info) != "file":
                raise ProbeError(f"{path}: required entry {APP + rel} is a {kind(info)}, not a regular file")
            return info

        plist_info = regular(PLIST[len(APP):])
        if plist_info.file_size > PLIST_LIMIT:
            raise ProbeError(f"{path}: Info.plist larger than {PLIST_LIMIT} bytes")
        try:
            with zf.open(plist_info) as f:
                data = f.read(PLIST_LIMIT + 1)
            if len(data) > PLIST_LIMIT:
                raise ProbeError(f"{path}: Info.plist larger than {PLIST_LIMIT} bytes")
            plist = plistlib.loads(data)
        except (zipfile.BadZipFile, plistlib.InvalidFileException, ValueError, OSError, NotImplementedError) as e:
            raise ProbeError(f"{path}: unreadable Info.plist ({e})")
        exe = plist.get("CFBundleExecutable") if isinstance(plist, dict) else None
        if not isinstance(exe, str) or not exe or "/" in exe or exe in (".", ".."):
            raise ProbeError(f"{path}: Info.plist has no valid CFBundleExecutable")
        version = f"{plist.get('CFBundleShortVersionString', '?')} ({plist.get('CFBundleVersion', '?')})"

        sizes = {
            "ZIP archive": (os.path.getsize(path), None),
            "App (regular files)": (sum(i.file_size for i in entries.values() if kind(i) == "file"),
                                    sum(i.compress_size for i in entries.values() if kind(i) == "file")),
        }
        for label, rel in ITEMS:
            info = regular(rel.format(exe=exe))
            sizes[label] = (info.file_size, info.compress_size)
        return version, sizes


def change(before, after):
    pct = "n/a" if before == 0 else f"{(after - before) * 100 / before:+.2f}%"
    return [str(before), str(after), f"{after - before:+d}", pct]


def report(before_path, after_path):
    (v0, s0), (v1, s1) = inventory(before_path), inventory(after_path)
    lines = [f"Before: {before_path} version {v0}", f"After:  {after_path} version {v1}", "",
             "| Item | Measure | Before | After | Delta | Change |", "| --- | --- | ---: | ---: | ---: | ---: |"]
    for label in s0:
        (b0, c0), (b1, c1) = s0[label], s1[label]
        lines.append("| " + " | ".join([label, "bytes"] + change(b0, b1)) + " |")
        if c0 is not None:
            lines.append("| " + " | ".join([label, "compressed in ZIP"] + change(c0, c1)) + " |")
    return "\n".join(lines)


def self_test():
    warnings.simplefilter("ignore", UserWarning)  # zipfile warns on the deliberate duplicate

    def make(path, files, links=(), extra=()):
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr(zipfile.ZipInfo(APP), b"")  # directory entry
            for name, data in files.items():
                info = zipfile.ZipInfo(APP + name)
                info.external_attr = (stat.S_IFREG | 0o644) << 16
                zf.writestr(info, data, zipfile.ZIP_DEFLATED)
            for name, target in links:
                info = zipfile.ZipInfo(APP + name)
                info.external_attr = (stat.S_IFLNK | 0o755) << 16
                zf.writestr(info, target)
            for name, data in extra:
                zf.writestr(name, data)
        return path

    plist = plistlib.dumps({"CFBundleExecutable": "CamNotch", "CFBundleShortVersionString": "9.0",
                            "CFBundleVersion": "1"})
    base = {"Contents/Info.plist": plist, "Contents/MacOS/CamNotch": b"x" * 1000,
            "Contents/Resources/Assets.car": b"a" * 500, "Contents/Resources/AppIcon.icns": b"i" * 200,
            ITEMS[3][1]: b"m" * 300}
    links = [("Contents/Frameworks/MediaRemoteAdapter.framework/MediaRemoteAdapter",
              "Versions/Current/MediaRemoteAdapter")]
    outside = [("__MACOSX/CamNotch.app/._Info.plist", b"z" * 4096)]

    def rejects(path, text):
        try:
            inventory(path)
        except ProbeError as e:
            assert text in str(e), (text, str(e))
            return
        raise AssertionError(f"accepted {path}")

    with tempfile.TemporaryDirectory() as tmp:
        p = lambda n: os.path.join(tmp, n)
        a = make(p("a.zip"), base, links, outside)
        version, sizes = inventory(a)
        assert version == "9.0 (1)", version
        assert sizes["App (regular files)"][0] == len(plist) + 2000, sizes  # link and __MACOSX excluded
        assert sizes["Executable"][0] == 1000 and sizes["MediaRemoteAdapter"][0] == 300
        assert sizes["ZIP archive"][0] == os.path.getsize(a)

        same = make(p("same.zip"), base, links, outside)
        rows = [r for r in report(a, same).splitlines() if r.startswith("| ") and "Item" not in r and "---" not in r]
        assert rows and all("| +0 | +0.00% |" in r for r in rows), rows

        bigger = make(p("b.zip"), dict(base, **{"Contents/Resources/Assets.car": b"a" * 400}), links)
        out = report(a, bigger)
        assert "| Assets.car | bytes | 500 | 400 | -100 | -20.00% |" in out, out
        assert "| Executable | bytes | 1000 | 1000 | +0 | +0.00% |" in out, out

        missing = {k: v for k, v in base.items() if k != "Contents/Resources/Assets.car"}
        rejects(make(p("missing.zip"), missing), "missing required entry")
        no_exe = {k: v for k, v in base.items() if k != "Contents/MacOS/CamNotch"}
        rejects(make(p("linked.zip"), no_exe, [("Contents/MacOS/CamNotch", "../x")]), "is a link")
        rejects(make(p("dup.zip"), base, extra=[(APP + "Contents/Resources/Assets.car", b"q")]), "ambiguous")
        rejects(make(p("case.zip"), base, extra=[(APP + "Contents/Resources/assets.car", b"q")]), "ambiguous")
        rejects(make(p("unsafe.zip"), base, extra=[(APP + "../evil", b"q")]), "unsafe")
        rejects(make(p("plist.zip"), dict(base, **{"Contents/Info.plist": b"x" * (PLIST_LIMIT + 1)})), "larger")
        rejects(make(p("badplist.zip"), dict(base, **{"Contents/Info.plist": b"not a plist"})), "Info.plist")
        with open(p("junk.zip"), "wb") as f:
            f.write(b"not a zip")
        rejects(p("junk.zip"), "not a valid ZIP")
        rejects(p("absent.zip"), "not a file")
    print("self-test passed")


def main(argv):
    if argv == ["--self-test"]:
        self_test()
        return 0
    if len(argv) != 2 or any(a.startswith("-") for a in argv):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    try:
        print(report(*argv))
    except ProbeError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
