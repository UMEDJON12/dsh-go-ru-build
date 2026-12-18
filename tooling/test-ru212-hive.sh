#!/usr/bin/env bash
# Reproducible, local targeted checks. This does not contact any real provider.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 ALL_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY" all_proxy="$ALL_PROXY"
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1 NODE_USE_ENV_PROXY=1
unset GEMINI_API_KEY GOOGLE_API_KEY ANTHROPIC_API_KEY OPENAI_API_KEY DSH_HOME
python3 app/tool/l10n_merge.py --check --locale ru
node --test --test-concurrency=2 runtime/tests/agent-host-*.test.mjs \
  runtime/tests/agent-neighbours.test.mjs runtime/tests/agent-peer-hub.test.mjs \
  runtime/tests/agent-peers.test.mjs runtime/tests/agent-permissions-hive.test.mjs \
  runtime/tests/agent-rooms.test.mjs runtime/tests/hive-*.test.mjs runtime/tests/room-*.test.mjs \
  tooling/antigravity*.test.mjs tooling/agent-effort-resume.test.mjs
# The Web-language smoke needs two exact source files from the pinned guest.
web_root=$(mktemp -d)
trap 'rm -rf -- "$web_root"' EXIT
tar -xJf runtime/out/arm64-v8a/assets/runtime/rootfs-arm64-v8a.tar.xz -C "$web_root" \
  opt/dsh/node_modules/@deepseek-ai/dsh-client-locale/src/client/bootstrap.ts \
  opt/dsh/node_modules/@deepseek-ai/dsh-client-locale/src/client/index.ts
node tooling/test-ru202-web.mjs "$web_root/opt/dsh"
(
  cd app
  flutter --no-version-check test --no-pub --concurrency=1 --reporter=expanded \
    --dart-define=DSH_UPDATE_CHANNEL=umedjonru --dart-define=DSH_APP_VERSION=2.1.0-ru.2+12140047 \
    test/hive test/hive_access_semantics_test.dart test/agents/agent_switch_test.dart \
    test/agents/agent_effort_existing_chat_test.dart test/agents/logical_conversation_test.dart \
    test/chat/acp_accessibility_audit_test.dart \
    test/chat/acp_thoughts_test.dart test/drawer/unified_session_list_test.dart test/unified_chat_metadata_test.dart
)
