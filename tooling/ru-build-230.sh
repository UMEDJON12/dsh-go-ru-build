#!/usr/bin/env bash
set -euo pipefail
test -s signing-private/DSH-Go-RU-release.p12
test -s signing-private/release-password.txt
export ANDROID_SDK_ROOT="$ANDROID_HOME" ANDROID_NDK_HOME="$ANDROID_HOME/ndk/28.2.13676358"
export ANDROID_NDK_ROOT="$ANDROID_NDK_HOME"
export DSH_MAVEN_MIRRORS=0
export GRADLE_OPTS="-Dorg.gradle.workers.max=2 -Dorg.gradle.vfs.watch=false -Dorg.gradle.caching=true"
python3 -I tooling/check_runtime_bundle.py arm64
(cd app && flutter pub get)
python3 app/tool/l10n_merge.py
bash tooling/build-apk.sh -f arm64 -n 12231626 --ru --no-companion --no-star -- --no-pub --android-skip-build-dependency-validation
