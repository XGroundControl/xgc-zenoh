#!/usr/bin/env python3
"""Check the four release identities, optional runtime and dependency notices."""
import csv
import hashlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def require(ok, what):
    if not ok:
        raise SystemExit("Invalid SDK input: " + what)


def read_lock(path):
    lock = {}
    for line in path.read_text().splitlines():
        if line.startswith("#") or not line.strip():
            continue
        key, sep, value = line.partition("=")
        require(sep and key not in lock and re.fullmatch(r"[A-Z][A-Z0-9_]*", key)
                and re.fullmatch(r"[a-zA-Z0-9/.+%:_,~-]+", value), str(path))
        lock[key] = value
    return lock


def verify(path, expected):
    require(path.is_file() and not path.is_symlink() and
            hashlib.sha256(path.read_bytes()).hexdigest() == expected, str(path))


def main():
    source_lock = read_lock(ROOT / "zenoh.lock")
    for name in ("zenoh.lock", "LICENSE", "NOTICE", "redistribution/zenoh-sources.txt",
                 "redistribution/maturin-wheels.txt", "redistribution/tomli-wheel.txt",
                 "redistribution/Cargo-components.tsv",
                 "redistribution/Cargo-notices.txt"):
        digest, = [row.split("  ")[0] for row in
                   (ROOT / "redistribution/SHA256SUMS").read_text().splitlines()
                   if row.endswith("  " + name)]
        verify(ROOT / name, digest)
    lines = (ROOT / "redistribution/zenoh-sources.txt").read_text().splitlines()
    projects = {"zenoh": "RUST", "zenoh-c": "C", "zenoh-cpp": "CPP", "zenoh-python": "PYTHON"}
    require(len(lines) == len(projects), "source count")
    for line in lines:
        name, rev, tag, checksum, license_sha, notice_sha = line.split()
        require(name in projects and re.fullmatch("[a-f0-9]{40}", rev)
                and re.fullmatch("[a-f0-9]{40}", tag), name)
        require(all(re.fullmatch("[a-f0-9]{64}", d) for d in
                    (checksum, license_sha, notice_sha)), "source checksum")
        prefix = "ZENOH_" + projects.pop(name) + "_"
        for attr, value in (("VERSION", "1.10.2"), ("SHA", rev), ("TAG_OBJECT", tag),
                            ("REPOSITORY", "https://github.com/eclipse-zenoh/" + name + ".git"),
                            ("ARCHIVE_SHA256", checksum)):
            require(source_lock.get(prefix + attr) == value, prefix + attr)
    require(not projects and source_lock["RUST_TOOLCHAIN"] == "1.93.0", "version")
    py = ROOT / ".xgc2/zenoh-python-1.10.2"
    for path, key in (("py38-abi3-and-pins.patch", "ZENOH_PYTHON_PATCH_SHA256"),
                      ("Cargo.lock", "ZENOH_PYTHON_CARGO_LOCK_SHA256"),
                      ("bionic-runtime.lock", "ZENOH_BIONIC_PYTHON_RUNTIME_LOCK_SHA256")):
        verify(py / path, source_lock[key])
    verify(ROOT / ".xgc2/zenoh-c-1.10.2/opaque-Cargo.lock", source_lock["OPAQUE_CARGO_LOCK_SHA256"])
    runtime = read_lock(py / "bionic-runtime.lock")
    require(runtime.get("XGC_ZENOH_BIONIC_PYTHON_PREFIX") == "/opt/xgc/zenoh/python", "bionic runtime prefix")
    for arch in ("amd64", "arm64"):
        verify(py / ("bionic-runtime-metadata-" + arch + ".json"),
               runtime["XGC_ZENOH_BIONIC_PYTHON_" + arch.upper() + "_METADATA_SHA256"])
    targets = set()
    for line in (ROOT / "redistribution/maturin-wheels.txt").read_text().splitlines():
        arch, digest, url = line.split()
        require(arch not in targets and re.fullmatch("[a-f0-9]{64}", digest) and
                url.startswith("https://files.pythonhosted.org/packages/") and
                "/maturin-1.12.6-py3-" in url and url.endswith(".whl"), "maturin")
        targets.add(arch)
    require(targets == {"amd64", "arm64"}, "wheel architectures")
    digest, url = (ROOT / "redistribution/tomli-wheel.txt").read_text().split()
    require(re.fullmatch("[a-f0-9]{64}", digest) and
            url.startswith("https://files.pythonhosted.org/packages/") and
            url.endswith("/tomli-2.2.1-py3-none-any.whl"), "Python 3.8 build dependency")
    text = (ROOT / "redistribution/Cargo-notices.txt").read_text()
    notices = set(re.findall(r"^===== ([a-f0-9]{64}) =====$", text, re.M))
    with (ROOT / "redistribution/Cargo-components.tsv").open() as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    require(len(rows) == len({r["SHA-256"] for r in rows}) and rows, "duplicate crate or empty index")
    for item in rows:
        name, version = item["Name"], item["Version"]
        expected = "https://static.crates.io/crates/{0}/{0}-{1}.crate".format(name, version)
        require(item["Source"] == expected and re.fullmatch("[a-f0-9]{64}", item["SHA-256"])
                and item["Declared license"] and set(item["Notice text IDs"].split(",")) <= notices, name)
    print("Verified four Zenoh archives, three build wheels and", len(rows), "registry source entries")


if __name__ == "__main__":
    main()
