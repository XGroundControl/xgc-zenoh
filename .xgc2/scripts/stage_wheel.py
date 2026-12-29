#!/usr/bin/env python3
"""Validate the native binding before writing it into a temporary directory."""
import os
from pathlib import Path
import stat
import sys
import zipfile


def check(value, message):
    if not value:
        raise SystemExit("Invalid Zenoh wheel: " + message)


def main():
    filename, target, arch, version = sys.argv[1:]
    destination = Path(target)
    check(not any(destination.iterdir()), "staging directory must be empty")
    metadata = "eclipse_zenoh-" + version + ".dist-info"
    cpu, machine = {"amd64": ("x86_64", 62), "arm64": ("aarch64", 183)}[arch]
    with zipfile.ZipFile(filename) as wheel:
        names = wheel.namelist()
        check(len(names) == len(set(names)), "duplicate entry")
        check("Tag: cp38-abi3-linux_" + cpu in
              wheel.read(metadata + "/WHEEL").decode().splitlines(), "platform")
        fields = wheel.read(metadata + "/METADATA").decode().splitlines()
        check("Version: " + version in fields and any(
            line.lower().replace("_", "-") == "name: eclipse-zenoh" for line in fields), "name or version")
        compiled = 0
        for item in wheel.infolist():
            path = item.filename
            check(path.partition("/")[0] in ("zenoh", metadata) and "/" in path, path)
            check(not set(path.rstrip("/").split("/")) & {"", ".", ".."} and "\\" not in path, path)
            mode = stat.S_IFMT(item.external_attr >> 16)
            check(mode in (0, stat.S_IFREG, stat.S_IFDIR), path)
            if item.is_dir():
                continue
            data = wheel.read(item)
            if path.endswith(".so"):
                check(path.startswith("zenoh/") and data.startswith(b"\x7fELF\x02\x01") and
                      int.from_bytes(data[18:20], "little") == machine, "extension architecture")
                compiled += 1
            out = destination / path
            out.parent.mkdir(parents=True, exist_ok=True)
            with out.open("xb") as output:
                output.write(data)
            os.chmod(str(out), 0o755 if path.endswith(".so") else 0o644)
        check(compiled == 1, "expected a single native module")


if __name__ == "__main__":
    main()
