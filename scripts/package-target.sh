#!/usr/bin/env sh
set -eu

if [ "$#" -ne 5 ]; then
  echo "usage: package-target.sh <binary> <target-triple> <proxy-version> <cc-switch-version> <dist-dir>" >&2
  exit 2
fi

binary=$1
target_triple=$2
proxy_version=$3
cc_switch_version=$4
dist_dir=$5

if [ ! -f "$binary" ]; then
  echo "binary not found: $binary" >&2
  exit 2
fi

archive_base="cc-switch-proxy-${proxy_version}-${target_triple}"
work_dir="${dist_dir}/.package-${archive_base}"
archive_path="${dist_dir}/${archive_base}.tar.gz"
bin_dir="${work_dir}/bin"
share_dir="${work_dir}/lib/share/cc-switch"

rm -rf "$work_dir"
mkdir -p "$bin_dir" "$share_dir" "$dist_dir"

case "$target_triple" in
  *windows*) out_name="cc-switch-proxy.exe" ;;
  *) out_name="cc-switch-proxy" ;;
esac

cp "$binary" "${bin_dir}/${out_name}"
chmod 0755 "${bin_dir}/${out_name}" 2>/dev/null || true

cat > "${share_dir}/README.txt" <<EOF
cc-switch-proxy ${proxy_version}
Built from cc-switch ${cc_switch_version}
Target: ${target_triple}

Usage:
  cc-switch-proxy --version --json
  cc-switch-proxy -v --listen 127.0.0.1:0 --provider <provider-id>
EOF

cat > "${share_dir}/BUILDINFO.txt" <<EOF
proxy_version=${proxy_version}
cc_switch_version=${cc_switch_version}
target_triple=${target_triple}
built_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF

if [ -f cc-switch/LICENSE ]; then
  cp cc-switch/LICENSE "${share_dir}/CC-SWITCH-LICENSE"
fi

tar -C "$work_dir" -czf "$archive_path" bin lib
rm -rf "$work_dir"

echo "$archive_path"
