#!/usr/bin/env bash
# Personal release, always arm64. No remote publish, signing-secret upload or debug key fallback.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
export DSH_MAVEN_MIRRORS=${DSH_MAVEN_MIRRORS:-0} DSH_BETA_TOKEN_FILE= FLUTTER_SUPPRESS_ANALYTICS=true
if [[ ${1:-} == --help ]]; then printf 'Usage: bash tooling/build-ru-arm64.sh\n'; exit 0; fi
(( $# == 0 )) || { echo 'Unexpected argument' >&2; exit 2; }
if ! command -v flutter >/dev/null && [[ -f tooling/env.sh ]]; then source tooling/env.sh; fi
command -v flutter >/dev/null || { echo 'Нужен Flutter 3.47.7 в PATH. См. README-RU.md.' >&2; exit 1; }
SDKROOT=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
[[ -d $SDKROOT/platforms/android-36 ]] || { echo 'Нужен Android SDK 36 (ANDROID_HOME).' >&2; exit 1; }
BT="$SDKROOT/build-tools/36.0.0"
[[ -x "$BT/apksigner" && -x "$BT/aapt2" && -x "$BT/zipalign" ]] || { echo 'Не найдены Android Build Tools 36.0.0.' >&2; exit 1; }
for required in DSH-Go-RU-release.p12 release-password.txt certificate.sha256; do
  [[ -s "signing-private/$required" ]] || { echo "Нет нужного файла signing-private/$required. Релиз без ключа не собирается." >&2; exit 1; }
done
[[ -f runtime/out/arm64-v8a/assets/runtime/manifest.json ]] || { echo "Нет включённой проверенной среды ARM64. См. docs/ru-fork/RUNTIME-RU212.md." >&2; exit 1; }
bridge_patch_args=()
if [[ -n ${DSH_HIVE_RU1_ROOTFS:-} ]]; then bridge_patch_args+=(--base "$DSH_HIVE_RU1_ROOTFS"); fi
python3 -I tooling/patch-ru212-bridge.py "${bridge_patch_args[@]}"
python3 -I tooling/check_runtime_bundle.py arm64
(
  cd app
  if [[ ${DSH_OFFLINE_PUB:-0} == 1 ]]; then flutter pub get --offline --enforce-lockfile
  else flutter pub get --enforce-lockfile; fi
  python3 tool/l10n_merge.py --locale ru
)
python3 -I tooling/prepare-ru-sqlite.py
bash tooling/build-apk.sh -f arm64 --ru --build-number 12140047 --no-companion --no-star -- --no-pub
apk=app/build/app/outputs/flutter-apk/app-arm64-release.apk
python3 tooling/verify-ru-apk.py "$apk" "$BT" "$(cat signing-private/certificate.sha256)"
python3 -I tooling/verify-ru212-aot.py "$apk"
mkdir -p dist
cp -- "$apk" "dist/DSH-Go-RU-2.1.0-ru.2-arm64.apk"
sha256sum "dist/DSH-Go-RU-2.1.0-ru.2-arm64.apk"
