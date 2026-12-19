#!/usr/bin/env bash
# UI entry point and real protocol adapter with isolated fixture backends.
set -euo pipefail
cd "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export BOT=false FLUTTER_HOST=dsh-local-regression FLUTTER_SUPPRESS_ANALYTICS=true
export DART_SUPPRESS_ANALYTICS=true
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
unset GEMINI_API_KEY DSH_HOME
node --test tooling/agent-effort-resume.test.mjs
(cd app; flutter --no-version-check test --no-pub --concurrency=1 --reporter=expanded \
  test/agents/agent_effort_existing_chat_test.dart test/chat/acp_accessibility_audit_test.dart)
