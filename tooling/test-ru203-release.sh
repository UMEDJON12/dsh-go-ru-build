#!/usr/bin/env bash
# Доступность и маршрутизация через Flutter-виджеты, регрессии хоста и плагина.
# Only loopback fixtures, no external agent credentials, no app publication.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"
export BOT=false FLUTTER_HOST=dsh-local-regression FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
unset ALL_PROXY all_proxy GEMINI_API_KEY OPENAI_API_KEY ANTHROPIC_API_KEY DSH_HOME
node --test --test-concurrency=2 tooling/agent-effort-resume.test.mjs \
  tooling/antigravity{,-android-alias,-link,-transport}.test.mjs \
  runtime/tests/{agent-host-handoff,agent-host-metadata,agent-host-session-controls,agent-host-session-ops,agent-host-acp-queue,agent-host-backends,agent-host-limits}.test.mjs
(
 cd tooling
 python3 -B -m unittest test_build_apk_runtime test_build_number
)
(
 cd app
 tests=(
   test/agents/agent_effort_existing_chat_test.dart
   test/unified_chat_metadata_test.dart
   test/agents/agent_switch_test.dart
   test/drawer/unified_session_list_test.dart
   test/workspace/workspaces_state_test.dart
   test/session/conversation_panel_test.dart
   test/state/{drawer_archive,drawer_delete,read_list_identity,read_list_pages,session_title*,session_control_stream}_test.dart
   test/remote/{hosts_state,relay_host_switch_ownership,ssh_cancellation,agent_host_state}_test.dart
   test/chat/{model_sheet,acp_accessibility_audit,acp_thoughts,chat_semantics}_test.dart
   test/agents/{cot_translation,thinking_translate}_test.dart
   test/drawer/*_test.dart
 )
 shopt -s nullglob
 added=(test/agents/*switch*test.dart test/chat/*agent_switch*test.dart test/chat/agent/*switch*test.dart test/state/*unified*test.dart)
 actual=()
 for f in "${tests[@]}" "${added[@]}"; do
   if [[ ! -f "$f" ]]; then printf 'Ошибка: отсутствует %s\n' "$f" >&2; exit 2; fi
   case "
 ${actual[*]} 
" in
     *" $f "*) ;;
     *) actual+=("$f");;
   esac
 done
 flutter --no-version-check test --no-pub --reporter=expanded --concurrency="${TEST_CONCURRENCY:-1}" \
   --dart-define=DSH_RU_TRACE_SEMANTICS=true --dart-define=DSH_UPDATE_CHANNEL=umedjonru \
   --dart-define=DSH_APP_VERSION=2.0.0-ru.3+12140045 --name '^(?!.*golden)' "${actual[@]}"
)
