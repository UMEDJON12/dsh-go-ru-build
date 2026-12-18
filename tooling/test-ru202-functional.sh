#!/usr/bin/env bash
# Run the original upstream tests using its CI bundler. Separate visual
# references, CPU-sensitive local service restart and the optional two long
# Companion stress jobs. None require importing the user's chat history.
set -euo pipefail
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
report=${1:-"$PWD/build/ru202-tests"}
threads=${TEST_CONCURRENCY:-3}
mkdir -p "$report"
# The parent CI recipes selected functional tests from some mixed, partially
# illustrated files. Retain their choices, don't update any image baseline.
python3 -B - "$report" > "$report/suites.list" <<'PY'
from pathlib import Path
import json,re,sys
sys.path.insert(0, 'tool')
import bundle_tests as b
report=Path(sys.argv[1])
known=set(re.findall(r'\btest/[\w/]+_test\.dart','\n'.join(p.read_text() for p in Path('../tooling').glob('test-ru200*.sh'))))
files={str(p) for p in Path('test').rglob('*_test.dart') if b.OUT not in p.parents}
separate={'test/companion/companion_agent_visit_test.dart','test/companion/companion_page_test.dart',
 'test/remote/agent_host_link_test.dart','test/l10n/russian_release_smoke_test.dart'}
golden=re.compile(r'matchesGoldenFile|\b(GoldenFile|matchesGolden|expectGolden|[a-zA-Z]*Golden)\(')
images={p for p in files if p not in known and (golden.search(Path(p).read_text()) or '_golden_test.dart' in p)}
excluded=images|separate
assert separate.issubset(files),separate-files
(report/'plan.json').write_text(json.dumps({'suiteFiles':sorted(files-excluded),'visual':sorted(images),'separate':sorted(separate)},ensure_ascii=False,indent=1)+'\n')
# Some runtime tests change HttpOverrides.global in initialization; each
# runtime library needs its own test isolate and fresh binding.
solo=sorted(q for q in files-excluded if q.startswith('test/runtime/'))
b.shard(0,1,excluded|set(solo))
for q in solo: print(q)
PY
mapfile -t tests < "$report/suites.list"
((${#tests[@]} > 0))
visual='golden|(?:ui_config_|cordis|engine_failed|engine_safe_mode|banner_safe_mode|reply_prefs_).* \((?:light|dark)\)|background_guide_vivo \(|settings_remote_only \(|diagnostics_export_(?:sheet|busy) \(|the toast \((?:light|dark)\)|welcome, in English \(light\)'
flutter test --no-pub --concurrency="$threads" --reporter=expanded --file-reporter="json:$report/report.jsonl" --name "^(?!.*(?:$visual))" "${tests[@]}"
