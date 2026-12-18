#!/usr/bin/env bash
# Verify actual signed ARM64 APK and post-R8 entry points without accessing signing files.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
if (( $# != 5 )); then
  echo 'Usage: verify-release-ru212.sh PREVIOUS_APK RELEASE_APK ANDROID_BUILD_TOOLS R8_OUTPUT AUDIT_OUTPUT' >&2
  exit 2
fi
old=$1 new=$2 bt=$3 r8=$4 out=$5
mkdir -p "$out"
cert=6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2
export PYTHONDONTWRITEBYTECODE=1
"$bt/aapt2" dump badging "$new" > "$out/ru212-apk-badging.txt"
"$bt/apksigner" verify --verbose --print-certs "$new" > "$out/ru212-apk-signature.txt"
python3 tooling/verify-ru-apk.py "$new" "$bt" "$cert"
python3 -I tooling/verify-ru212-aot.py "$new"
python3 tooling/verify-ru212-upgrade.py "$old" "$new" "$bt"
python3 -I tooling/check_apk_jni.py "$new"
python3 -I tooling/verify-ru200-manifest.py "$new" "$bt" "$out/ru212-manifest.json"
python3 -I tooling/verify-ru200-resources.py "$new" "$bt" "$out/ru212-resource-table.json"
python3 -I tooling/verify-ru200-r8.py "$out/ru212-manifest.json" "$r8" "$out/ru212-r8.json"
sha256sum "$new"
stat -c 'APK: %s bytes' "$new"
