#!/usr/bin/env bash
# Requires the opt/dsh directory of the exact packaged runtime. No live user,
# phone, login, token or third-party host; test backends are local fixtures.
set -euo pipefail
test "$#" -eq 1 || { echo "Usage: bash tooling/test-ru200-engine.sh /path/to/opt/dsh" >&2; exit 2; }
DSH=$(cd -- "$1" && pwd)
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
node_bin=$(command -v node)
umask 077
isolated=$(mktemp -d)
trap 'test -n "$isolated" && rm -rf -- "$isolated"' EXIT
run() {
  env -i HOME="$isolated" PATH="$(dirname "$node_bin"):/usr/bin:/bin" \
   DSH_TELEMETRY_DISABLED=true LANG=C.UTF-8 HTTP_PROXY=http://127.0.0.1:9 \
   HTTPS_PROXY=http://127.0.0.1:9 NO_PROXY=localhost,127.0.0.1,::1 \
   "$node_bin" "$@"
}
run tooling/vendor-agy-link.mjs tooling/vendor/agy-link-0.6.167 --check
run tooling/agy-words.mjs --check
run --test --test-concurrency=2 --test-reporter=tap tooling/antigravity*.test.mjs
run tooling/antigravity-host.mjs "$DSH"
run tooling/antigravity-runtime.mjs "$DSH"
run --test --test-concurrency=2 --test-reporter=tap runtime/tests/agent-host-*.test.mjs

