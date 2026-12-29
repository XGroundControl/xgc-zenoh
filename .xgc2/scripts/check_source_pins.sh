#!/usr/bin/env bash
# The build consumes four checksum-verified archives and no submodules.
set -euo pipefail
cd "$(dirname "$0")/../.."
test ! -e .gitmodules
if [[ -d .git || -f .git ]]; then
  links="$(git ls-files --stage | awk '$1 == "160000" { print $4 }')"
  test -z "$links" || { echo "Unexpected source pointer" >&2; exit 1; }
fi
sha256sum --quiet --strict --check redistribution/SHA256SUMS
python3 -B .xgc2/scripts/check_inputs.py
(cd .xgc2/zenoh-python-1.10.2/bionic-runtime-licenses && sha256sum --quiet --strict --check SHA256SUMS)
