#!/usr/bin/env bash
# Ещё один проход по смешанным файлам upstream, включая тесты поведения
# чата, выбора модели и сообщений. Не записывает/не подменяет PNG-эталоны.
set -euo pipefail
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
output=${1:-"$PWD/build/ru202-mixed"}
mkdir -p "$output"
plan="../docs/ru-fork/ru202-mixed-plan.json"
python3 -B - "$plan" "$output" <<'PY'
from pathlib import Path
import json,re,sys
plan=json.loads(Path(sys.argv[1]).read_text())
out=Path(sys.argv[2]); names=set()
for path, cases in plan.items():
 assert re.fullmatch(r'test/[\w/]+_test[.]dart',path) and Path(path).is_file()
 names.update(cases)
def dart_pattern(s):
 return re.sub(r'([\^\$.*+?{}()\[\]|\\])', r'\\\1', s)
(out/'files.list').write_text('\n'.join(sorted(plan))+'\n')
(out/'pattern').write_text('^(?!.*golden)(?:.* )?(?:'+'|'.join(sorted(map(dart_pattern,names)))+r')(?: \(variant: [^)]*\))?$')
PY
mapfile -t files < "$output/files.list"
((${#files[@]} > 0))
flutter test --no-pub --concurrency="${TEST_CONCURRENCY:-2}" --reporter=expanded --file-reporter="json:$output/report.jsonl" --name "$(cat "$output/pattern")" "${files[@]}"

