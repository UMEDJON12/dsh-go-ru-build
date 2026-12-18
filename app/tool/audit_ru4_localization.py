#!/usr/bin/env python3
"""Russian UI checks for the Flutter catalog, Android and DSH component list.

python3 -B app/tool/audit_ru4_localization.py [--rootfs path/to/rootfs-arm64-v8a.tar.xz] [--json out.json]
With --rootfs, reads manifests from the pinned archive without extracting or
executing any engine code. --refresh-stock regenerates the exact metadata
match table and representative inventory fixture; it never writes the rootfs.
"""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import tarfile
import unittest

import check_android_russian_resources as android
import l10n_merge

APP = Path(__file__).resolve().parents[1]
L10N = APP / "lib/l10n"
FIXTURES = APP / "test/plugin_config/fixtures"
ENGINE = "opt/dsh/node_modules/@deepseek-ai/"
ROOTFS_SHA = "0d3ed7e2be19bd87c964959706e6da1dbe222839b7747b7714219b6b8ff76072"
HAN = re.compile(r"[\u3400-\u9fff\uf900-\ufaff]")
RUSSIAN = re.compile(r"[А-Яа-яЁё]")
# Each of these plurals selects a unit or uses a preformatted argument
# (e.g. 1.2K). For them the ICU selector is deliberately not printed.
DISPLAY_ELSEWHERE = {
    "chatOutputHiddenLines", "chatOutputSummary", "remoteForumCompactReplies",
    "remoteForumCompactViews", "viewUiTimerDays", "visitDaysUnit", "talkHeatTurnsUnit",
}


def require(condition, detail):
    if not condition:
        raise SystemExit(str(detail))


def read_catalog():
    require(l10n_merge.main(["--check", "--locale", "ru"]) == 0, "Invalid ARB input")
    rows = {}
    stats = Counter()
    for path in sorted((L10N / "parts").glob("*_ru.arb")):
        stats["parts"] += 1
        en = l10n_merge.load(path.with_name(path.name[:-7] + "_en.arb"))
        ru = l10n_merge.load(path)
        numbers = {m.group(1): i for i, line in enumerate(path.read_text().splitlines(), 1)
                   if (m := re.match(r'^\s*"([a-z][a-zA-Z0-9]*)"\s*:', line))}
        for key, text in ru.items():
            if key.startswith("@"):
                continue
            require(not HAN.search(text) and "\ufffd" not in text, f"{key}: unexpected script or replacement character")
            args, _ = l10n_merge.parse_message(text)
            plurals = re.findall(r"\{(\w+),\s*plural,", text)
            singles = re.findall(r"\bone\s*\{((?:[^{}]|\{\w+\})*)\}", text)
            require(len(plurals) == len(singles), f"{key}: missing one branch")
            for selector, single in zip(plurals, singles):
                if key not in DISPLAY_ELSEWHERE:
                    require("{" + selector + "}" in single, f"{key}: one also covers 21 and 101; print {selector}")
            for case in ("few", "many", "other"):
                require(len(re.findall(r"\b" + case + r"\s*\{", text)) >= len(plurals), (key, case))
            stats["keys"] += 1
            stats["parameters"] += len(args)
            stats["parameterized_messages"] += int(bool(args))
            stats["plural_blocks"] += len(plurals)
            stats["english_equal"] += int(text == en[key])
            rows[key] = dict(file=path.name, line=numbers.get(key), placeholders=sorted(args),
                             same_as_english=text == en[key], text=text)
    return rows, dict(stats)


def read_android():
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(android.AndroidRussianResourcesTest)
    require(unittest.TextTestRunner().run(suite).wasSuccessful(), "Android argument mismatch")
    entries = android._resources("values-ru")
    for key, resource in entries.items():
        text = "".join(resource.itertext())
        require(text.strip() and not HAN.search(text) and "\ufffd" not in text, key)
    return dict(Counter(kind for kind, _ in entries))


def read_components():
    reviewed = (L10N / "engine_component_copy_ru.dart").read_text()
    rows = {
        module: (title, description) for module, title, description in re.findall(
            r"^  '([^']+)': \(\s*title: '([^']+)',\s*description:\s*'([^']+)',?\s*\),", reviewed, re.M)
    }
    require(len(rows) == len(re.findall(r"^  '.*?': \(", reviewed, re.M)), "Unparsed component record")
    for module, fields in rows.items():
        require(all(RUSSIAN.search(x) and not HAN.search(x) for x in fields), module)
    fixture = json.loads((FIXTURES / "engine_rc1_inventory.json").read_text())
    required = {entry["moduleName"] for entry in fixture["modules"]}
    require(not required - rows.keys(), sorted(required - rows.keys()))
    return rows


def engine_files(path):
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(chunk)
    require(sha.hexdigest() == ROOTFS_SHA, "Not the pinned ARM64 rootfs")
    files = {}
    with tarfile.open(path, "r|xz") as tar:
        for f in tar:
            if not f.isfile():
                continue
            if f.name == "etc/dsh-app/dsh-web.patch.yml" or (
                f.name.startswith(ENGINE) and re.fullmatch(
                    r"[^/]+/(?:package\.json|[a-z-]+\.patch\.yml|presets/\w+\.patch\.yml|"
                    r"locale/(?:[^/]+/)*(?:ru|en)\.json)", f.name[len(ENGINE):])
            ):
                files[f.name] = tar.extractfile(f).read().decode("utf-8")
    return files


def stock_meta(module, files):
    if not module.startswith("@deepseek-ai/"):
        return None
    name = module.removeprefix("@deepseek-ai/")
    package, _, sub = name.partition("/")
    root = ENGINE + package + "/"
    manifest = json.loads(files.get(root + "package.json", "{}"))
    key = "./" + (sub + "/" if sub else "") + "locale/*.json"
    resource = manifest.get("exports", {}).get(key)
    if not resource:
        return None
    pattern = root + resource.removeprefix("./")
    if pattern.replace("*", "en") not in files:
        return None
    meta = json.loads(files.get(pattern.replace("*", "ru"), "{}")).get("meta", {})
    if meta.get("title") or meta.get("description"):
        return meta.get("title"), meta.get("description")
    return None


def stock_table(stock):
    def quote(text):
        if not text:
            return "null"
        encoded = json.dumps(text, ensure_ascii=False)[1:-1].replace(r'\"', '"')
        return "'" + encoded.replace("'", "\\'").replace("$", "\\$") + "'"

    lines = [
        "// Generated by app/tool/audit_ru4_localization.py --rootfs ... --refresh-stock.",
        "// DSH 0.3.0-rc.2 (MIT): exact source strings for matching, never UI defaults.",
        "// Keeping the module and field separate protects translations from other hosts.",
        "// dart format off",
        "const engineStockRu = <String, ({String? title, String? description})>{",
    ]
    for module, (title, description) in sorted(stock.items()):
        lines.extend([f"  '{module}': (", f"    title: {quote(title)},",
                      f"    description: {quote(description)},", "  ),"])
    return "\n".join([*lines, "};", "// dart format on", ""])


def validate_engine(path, reviewed, refresh):
    files = engine_files(path)
    stock = {module: meta for module in reviewed if (meta := stock_meta(module, files))}
    manifests = {k: v for k, v in files.items() if k.endswith(".patch.yml")}
    declared = {
        name for text in manifests.values()
        for name in re.findall(r"""^\s*name: ['"]?((?:@deepseek-ai/|/opt/|cordis:)[^'" #\n]+)""", text, re.M)
    }
    require(not declared - reviewed.keys(), sorted(declared - reviewed.keys()))
    # Global rows for a reproducible, representative 255-item phone profile.
    # It is not a device capture: active options and third-party plugins vary.
    def rows(manifest):
        source = manifests[manifest]
        for row, module in re.findall(
            r"""^(?:    |        )- id: (\S+)\n\s*name: ['"]?((?:@deepseek-ai/|/opt/|cordis:)[^'" #\n]+)""",
            source, re.M,
        ):
            if module != "cordis:group":
                yield row, module

    web = ENGINE + "dsh-web-app/"
    web_patches = json.loads(files[web + "package.json"])["dsh"]["bundle"]["patch"]
    selected = [
        ENGINE + "dsh-base/cordis.patch.yml",
        *(web + name.removeprefix("./") for name in web_patches),
        "etc/dsh-app/dsh-web.patch.yml",
        *(ENGINE + "dsh-experimental-" + name + "/cordis.patch.yml"
          for name in ("voice-input-bundle", "terminal-bundle", "session-titles-bundle")),
    ]
    profile = [("include", "cordis:include")]
    for file in selected:
        profile.extend(rows(file))
    profile.extend([
        ("dsh-app-phone", "@deepseek-ai/dsh-mcp-client"),
        ("dsh-app-phone-skills", "/opt/dsh-app/phone/skills.mjs"),
        ("preset-dsh-go-diagnostics", "@deepseek-ai/dsh-agent-preset"),
        ("dsh-app-auth", "/opt/dsh-app/auth/index.mjs"),
    ])
    require(len(profile) == len(dict(profile)) == 255, f"Changed profile fixture composition: {len(profile)}, {len(dict(profile))}")
    for row, module in profile:
        require(module in reviewed, (row, module))
    fixture = dict(source="DSH 0.3.0-rc.2 manifest projection, not a phone capture",
                   rootfsSha256=ROOTFS_SHA, layers=selected, rows=dict(profile))
    fixture["allModules"] = sorted(declared)
    outputs = {
        L10N / "engine_stock_ru.dart": stock_table(stock),
        FIXTURES / "engine_030_rc2_ru_profile.json": json.dumps(fixture, indent=2) + "\n",
    }
    for target, contents in outputs.items():
        if refresh:
            target.write_text(contents, encoding="utf-8")
        require(target.read_text(encoding="utf-8") == contents, f"Stale: {target.name}")
    return dict(verified_manifests=len(manifests), manifest_module_ids=len(declared),
                fixture_rows=len(profile), distinct_fixture_modules=len(set(dict(profile).values())),
                stock_titles=sum(bool(v[0]) for v in stock.values()),
                stock_descriptions=sum(bool(v[1]) for v in stock.values()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rootfs", type=Path)
    parser.add_argument("--refresh-stock", action="store_true")
    parser.add_argument("--json", type=Path)
    args = parser.parse_args()
    require(not args.refresh_stock or args.rootfs, "Supply --rootfs when regenerating")
    rows, stats = read_catalog()
    android_stats = read_android()
    components = read_components()
    result = {"catalog": stats, "android": android_stats, "reviewed_module_ids": len(components)}
    if args.rootfs:
        result["engine"] = validate_engine(args.rootfs, components, args.refresh_stock)
    if args.json:
        args.json.write_text(json.dumps(dict(summary=result, messages=rows, modules=components),
                                       ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()

