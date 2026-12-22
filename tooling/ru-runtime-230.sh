#!/usr/bin/env bash
set -euo pipefail
mkdir -p runtime/out/arm64-v8a/assets/runtime runtime/out/arm64-v8a/jniLibs/arm64-v8a
curl -fsSL --retry 3 https://github.com/ccch1mneyyy/dsh-Go/releases/download/v2.3.0/dsh-go-2.3.0-arm64.apk -o runtime/out/official-230.apk
echo 'b55547ec3db806b7e623a803ff11ecfd8720fc1e39680fe3c866b542638cb96e  runtime/out/official-230.apk' | sha256sum -c -
python3 - <<'PY'
import zipfile, shutil
from pathlib import Path
out = Path("runtime/out/arm64-v8a")
jni_names = {"libproot.so", "libproot-loader.so", "libtalloc.so", "libandroid-shmem.so"}
with zipfile.ZipFile("runtime/out/official-230.apk") as zf:
    for info in zf.infolist():
        if info.is_dir(): continue
        if info.filename.startswith("assets/runtime/"):
            rel = info.filename[len("assets/runtime/"):]
            dest = out / "assets" / "runtime" / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            with zf.open(info) as src, dest.open("wb") as dst:
                shutil.copyfileobj(src, dst)
        elif info.filename.startswith("lib/arm64-v8a/"):
            name = Path(info.filename).name
            if name in jni_names:
                dest = out / "jniLibs" / "arm64-v8a" / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                with zf.open(info) as src, dest.open("wb") as dst:
                    shutil.copyfileobj(src, dst)
PY
rm -f runtime/out/official-230.apk
python3 -I tooling/check_runtime_bundle.py arm64
python3 -I tooling/ru_bridge.py
python3 -I tooling/check_runtime_bundle.py arm64
