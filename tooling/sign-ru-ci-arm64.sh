#!/usr/bin/env bash
# Sign a trusted, checksum-pinned build for this fork; never transfer or echo passwords.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if (( $# != 3 )); then echo 'Usage: sign-ru-ci-arm64.sh UNSIGNED.apk EXPECTED_INPUT_SHA256 NEW_DEST.apk' >&2; exit 2; fi
input=$(realpath -- "$1"); expected=$2; output=$(realpath -m -- "$3")
[[ $expected =~ ^[0-9a-f]{64}$ && -f $input && ! -e $output && $output != "$input" ]] || { echo 'Некорректный APK, контрольная сумма или адрес вывода уже занят.' >&2; exit 1; }
read -r observed _ < <(sha256sum -- "$input"); [[ $observed == "$expected" ]] || { echo 'Ошибка SHA-256 неподписанной сборки.' >&2; exit 1; }
bt="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?}}/build-tools/36.0.0"; keydir="$ROOT/signing-private"
[[ -x $bt/apksigner && -s $keydir/release-password.txt && -s $keydir/DSH-Go-RU-release.p12 ]] || { echo 'Не найден SDK или личный ключ.' >&2; exit 1; }
if "$bt/apksigner" verify --verbose "$input" >/dev/null 2>&1; then
  echo 'Ожидался неподписанный APK, а этот файл уже подписан. Подписание остановлено.' >&2; exit 1
fi
badge=$("$bt/aapt2" dump badging "$input"); [[ $badge == *"package: name='com.umedjon.dshgo.ru'"* && $badge == *"application-label:'DSH Go RU'"* ]] || { echo 'Пакет или название не совпали.' >&2; exit 1; }
umask 077; dir=$(dirname -- "$output"); mkdir -p -- "$dir"; tmp=$(mktemp -d "$dir/.sign-XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
aligned="$input"
if ! "$bt/zipalign" -c -P 16 4 "$aligned"; then
    aligned="$tmp/aligned.apk"
    "$bt/zipalign" -P 16 -f 4 "$input" "$aligned"
fi
"$bt/apksigner" sign --ks "$keydir/DSH-Go-RU-release.p12" --ks-type PKCS12 --ks-key-alias dshgo-ru-release \
    --ks-pass "file:$keydir/release-password.txt" \
    --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true --v4-signing-enabled false \
    --out "$tmp/release.apk" "$aligned"
"$bt/zipalign" -c -P 16 4 "$tmp/release.apk"
"$ROOT/tooling/verify-ru-apk.py" "$tmp/release.apk" "$bt" "$(cat "$keydir/certificate.sha256")"
python3 -I "$ROOT/tooling/check_apk_jni.py" "$tmp/release.apk"
mv -- "$tmp/release.apk" "$output"
sha256sum "$output"
