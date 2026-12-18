#!/usr/bin/env python3
"""Audit the *packaged* ARM64 Flutter AOT and the intended visible RU release strings."""
import hashlib
import json
import pathlib
import struct
import sys
import zipfile

MARKERS = (
    "2.1.0-ru.2",
    "Глубина рассуждений",
    "Прикрепить фото или файл",
    "Отправить вложения в группу?",
    "Выбранная модель или глубина рассуждений недоступна для этого участника.",
    "Не удалось восстановить настройки участника.",
    "Продолжить в этом чате",
    "Предыдущие сообщения",
)
required = "lib/arm64-v8a/libapp.so"
apk = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(apk) as artifact:
    app_modules = [name for name in artifact.namelist() if name.startswith("lib/") and name.endswith("/libapp.so")]
    assert app_modules == [required], app_modules
    payload = artifact.read(required)
assert payload[:4] == b"\x7fELF" and payload[4:6] == b"\x02\x01"
assert struct.unpack_from("<H", payload, 18)[0] == 183, "libapp.so is not ARM64"
checked = {}
for sample in MARKERS:
    forms = [encoding for encoding in ("utf-8", "utf-16le") if sample.encode(encoding) in payload]
    assert forms, "Missing release string: " + sample
    checked[sample] = forms
print(json.dumps({
    "aot": required, "bytes": len(payload), "sha256": hashlib.sha256(payload).hexdigest(),
    "markers": checked, "architecture": "AArch64 ELF64",
}, indent=2, ensure_ascii=False))
