#!/usr/bin/env bash
# Carry all upstream notices with the matching installed SDK.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
stage="${1:?package root}"
prefix="$stage/opt/xgc2/zenoh"
docs="$stage/usr/share/doc/xgc-zenoh"
suite="${2:?distribution}"
cd "$root"
sha256sum --quiet --strict --check redistribution/SHA256SUMS
install -d "$docs" "$prefix/share/licenses/registry"
install -m 0644 redistribution/Cargo-components.tsv redistribution/Cargo-notices.txt "$prefix/share/licenses/registry/"
{
  echo 'XGC Zenoh SDK'
  echo
  echo 'This packaging license applies only to original XGC packaging materials.'
  cat LICENSE
  echo
  echo 'The products installed from the third-party sources listed below retain their own terms.'
  echo 'The Rust source index and third-party texts are in /opt/xgc2/zenoh/share/licenses/registry/.'
  echo 'The exact archive identities are in /opt/xgc2/zenoh/share/xgc2/zenoh.lock.'
  echo
  while read -r name commit tag digest license_sha notice_sha; do
    if [[ "$name" == zenoh-python ]];then
      if [[ "$suite" == jammy ]];then continue;fi
      if [[ "$suite" == bionic ]];then
        dir="$prefix/python/lib/python3.12/site-packages"
      else
        dir="$stage/usr/lib/python3/dist-packages"
      fi
      where="$dir/eclipse_zenoh-1.10.2.dist-info/licenses"
    else
      where="$prefix/share/licenses/$name"
    fi
    for path in "$where/LICENSE" "$where/NOTICE.md";do [[ -f "$path" && ! -L "$path" ]];done
    printf '%s  %s\n' "$license_sha" "$where/LICENSE" "$notice_sha" "$where/NOTICE.md" |sha256sum --quiet --strict --check
    printf 'Source: https://github.com/eclipse-zenoh/%s/tree/%s\n' "$name" "$commit"
    printf 'Archive SHA256: %s\n' "$digest"
    cat "$where/NOTICE.md"
    printf '\n'
  done < redistribution/zenoh-sources.txt
  cat "$prefix/share/licenses/zenoh/LICENSE"
  printf '\nC++: CMake target visibility updated for CMake 3.16.\n'
  if [[ "$suite" != jammy ]]; then
    echo 'Python: use the Python 3.8 stable ABI, a fixed Zenoh revision and maturin 1.12.6.'
  fi
  if [[ "$suite" == bionic ]]; then
    echo 'The isolated CPython notices and build metadata are under /opt/xgc2/zenoh/python/share/licenses/python-build-standalone/.'
    echo 'Optional database, Tk and ctypes test extensions have been omitted from this installation.'
  fi
} > "$docs/copyright"
chmod 0644 "$docs/copyright"
