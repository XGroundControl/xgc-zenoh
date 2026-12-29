#!/usr/bin/env bash
# Package a prepared zenoh prefix as the xgc-zenoh Debian package.
# usage: build_deb.sh --prefix DIR [--arch amd64|arm64] [--output DIR]
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../.." && pwd)"

package_name="xgc-zenoh"
product_version() { sed -n 's/^version:[[:space:]]*//p' "${repo_root}/.xgc2/product.yml" | head -n 1; }

prefix=""
arch=""
output_dir="${ZENOH_DEB_OUTPUT_DIR:-${repo_root}/debs}"
base_version="${PACKAGE_BASE_VERSION:-$(product_version)}"
distribution="${PACKAGE_DISTRIBUTION:-focal}"
[[ "$base_version" == "$(product_version)" ]] || { echo "Version disagrees with the descriptor" >&2; exit 1; }
grep -Fqx "    $distribution: $base_version~$distribution" "${repo_root}/.xgc2/product.yml"
bash "$script_dir/check_source_pins.sh"
install_prefix="/opt/xgc/zenoh"
[[ "${ZENOH_INSTALL_PREFIX:-$install_prefix}" == "$install_prefix" ]] || exit 2

while (( $# )); do
  case "$1" in
    --prefix) prefix="${2:?}"; shift 2 ;;
    --arch) arch="${2:?}"; shift 2 ;;
    --output) output_dir="${2:?}"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[[ -n "${prefix}" ]] || { echo 'usage: build_deb.sh --prefix DIR [--arch amd64|arm64] [--output DIR]' >&2; exit 2; }
prefix="$(cd "${prefix}" && pwd -P)"
if [[ -z "${arch}" ]]; then
  case "$(readelf -h "${prefix}/lib/libzenohc.so" | sed -n 's/.*Machine:[[:space:]]*//p')" in
    AArch64*) arch=arm64 ;;
    *X86-64*) arch=amd64 ;;
    *) echo 'cannot determine prefix architecture' >&2; exit 1 ;;
  esac
fi

"${script_dir}/check_prefix.sh" "${prefix}" --arch "${arch}"

version="${base_version}~${distribution}"
case "${distribution}" in
  bionic) libgcc_dep="libgcc1" ;;
  focal|jammy|noble) libgcc_dep="libgcc-s1" ;;
  *) echo "unsupported distribution ${distribution}" >&2; exit 1 ;;
esac
work="$(mktemp -d "${TMPDIR:-/tmp}/xgc-zenoh-deb.XXXXXX")"
wheel_root=""
cleanup() { rm -rf -- "${work}" ${wheel_root:+"${wheel_root}"}; }
trap cleanup EXIT
pkg_root="${work}/${package_name}"
mkdir -p "${pkg_root}/DEBIAN" "${pkg_root}${install_prefix}"
cp -a "${prefix}/." "${pkg_root}${install_prefix}/"
rm -f "${pkg_root}${install_prefix}/SHA256SUMS"
# CMake packages are exposed at the product ownership paths too, so consumers
# can find_package(zenohc) without knowing the installation prefix. These are
# FORWARDING stubs, not copies: upstream's configs compute PACKAGE_PREFIX_DIR /
# _IMPORT_PREFIX relative to their own location (../../..), so a copied file
# under /usr/lib/cmake would point imported targets at /usr/lib and /usr/include
# where nothing exists. The stub include()s the real config, which then resolves
# its prefix correctly under ${install_prefix}.
mkdir -p "${pkg_root}/usr/lib/cmake"
for pkg in zenohc zenohcxx; do
  real_dir="${pkg_root}${install_prefix}/lib/cmake/${pkg}"
  if [[ -d "${real_dir}" ]]; then
    stub_dir="${pkg_root}/usr/lib/cmake/${pkg}"
    mkdir -p "${stub_dir}"
    for real in "${real_dir}"/*Config*.cmake; do
      name="$(basename "${real}")"
      printf '# The real %s package lives under the product prefix; include it so\n# its own relative-prefix resolution stays correct.\ninclude("%s/lib/cmake/%s/%s")\n' \
        "${pkg}" "${install_prefix}" "${pkg}" "${name}" > "${stub_dir}/${name}"
    done
  fi
done
if [[ -d "${pkg_root}${install_prefix}/lib/cmake/zenohc" ]]; then
  mkdir -p "${pkg_root}/usr/lib/cmake/xgc_zenoh"
  printf '# Product-level alias: pulls in the real package configs.\ninclude("%s/lib/cmake/zenohc/zenohcConfig.cmake")\n' \
    "${install_prefix}" > "${pkg_root}/usr/lib/cmake/xgc_zenoh/xgc_zenohConfig.cmake"
fi
mkdir -p "${pkg_root}/etc/ld.so.conf.d"
printf '%s\n' "${install_prefix}/lib" > "${pkg_root}/etc/ld.so.conf.d/xgc-zenoh.conf"
# Focal/Noble bind their system interpreter. Bionic carries the separately
# isolated runtime; Jammy retains its existing C SDK/daemon payload.
python_dep=""
case "${distribution}" in
  focal|noble)
    site="${pkg_root}/usr/lib/python3/dist-packages"
    python_dep=", python3"
    ;;
  bionic)
    runtime="${ZENOH_PYTHON_RUNTIME_DIR:?Bionic requires the isolated Python runtime prefix}"
    [[ -x "${runtime}/bin/python3" ]] || { echo "missing isolated Python interpreter: ${runtime}" >&2; exit 1; }
    cp -a "${runtime}" "${pkg_root}${install_prefix}/python"
    mkdir -p "${pkg_root}${install_prefix}/bin"
    ln -s ../python/bin/python3 "${pkg_root}${install_prefix}/bin/python"
    site="${pkg_root}${install_prefix}/python/lib/python3.12/site-packages"
    # The communications runtime needs no GUI or optional database backend.
    for extension in _dbm _tkinter _ctypes_test; do
      files=("$pkg_root$install_prefix/python/lib/python3.12/lib-dynload/$extension".*.so)
      [[ "${#files[@]}" -eq 1 && -f "${files[0]}" && ! -L "${files[0]}" ]] || exit 1
      rm -- "${files[0]}"
    done
    ;;
  jammy)
    [[ -z "${ZENOH_PYTHON_WHEEL_DIR:-}" && -z "${ZENOH_PYTHON_RUNTIME_DIR:-}" ]] || {
      echo 'Jammy has no declared Python binding; unexpected Python staging input' >&2; exit 1; }
    ;;
esac
if [[ "${distribution}" != jammy ]]; then
  wheel_dir="${ZENOH_PYTHON_WHEEL_DIR:?This suite requires its matching Python wheel}"
  shopt -s nullglob
  wheels=("${wheel_dir}"/*.whl)
  (( ${#wheels[@]} == 1 )) || { echo "expected one Python wheel in ${wheel_dir}" >&2; exit 1; }
  python_version="$(sed -n 's/^ZENOH_PYTHON_VERSION=//p' "${repo_root}/zenoh.lock")"
  mkdir -p "$site"
  wheel_root="$(mktemp -d)"
  python3 -B "$script_dir/stage_wheel.py" "${wheels[0]}" "$wheel_root" "$arch" "$python_version"
  cp -a "${wheel_root}/zenoh" "${site}/"
  for dist in "${wheel_root}"/*.dist-info; do [[ -d "${dist}" ]] && cp -a "${dist}" "${site}/"; done
fi
"$script_dir/install_licenses.sh" "$pkg_root" "$distribution"
cat > "${pkg_root}/DEBIAN/postinst" <<'POST'
#!/bin/sh
set -e
ldconfig
exit 0
POST
cat > "${pkg_root}/DEBIAN/postrm" <<'POST'
#!/bin/sh
set -e
ldconfig
exit 0
POST
chmod 0755 "${pkg_root}/DEBIAN" "${pkg_root}/DEBIAN/postinst" "${pkg_root}/DEBIAN/postrm"

depends="libc6, ${libgcc_dep}, libstdc++6${python_dep}"
cat > "${pkg_root}/DEBIAN/control" <<EOF
Package: ${package_name}
Version: ${version}
Architecture: ${arch}
Maintainer: XGroundControl Maintainers <apt@xgroundcontrol.com>
Section: libs
Priority: optional
Depends: ${depends}
Description: Zenoh 1.10.2 native SDK and router
 C and C++ interfaces and the zenohd router for ${distribution}.
 See /usr/share/doc/xgc-zenoh/copyright for the included components.
EOF

if find "${pkg_root}" -mindepth 1 -path "${pkg_root}/DEBIAN" -prune -o -iname '*xgc2*' -print | grep -q .; then
  echo "Refusing to pack legacy xgc2 path in payload." >&2
  exit 1
fi
mkdir -p "${output_dir}"
deb="${output_dir}/${package_name}_${version}_${arch}.deb"
dpkg-deb --root-owner-group -Zxz --build "${pkg_root}" "${deb}" >/dev/null
( cd "${output_dir}" && sha256sum "$(basename "${deb}")" > "$(basename "${deb}").sha256" )
echo "${deb}"
cat "${deb}.sha256"
