#!/usr/bin/env bash
# Integrated, local-only regression for Android-facing RU 2.1 UI and mock hosts.
# Set DSH_TEST_FONT_DIR to a directory with the test Noto fonts before running.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/app"
# The test hosts are in-process/loopback. No requests to accounts, SSH peers or
# other real devices should leave the test machine.
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
unset GEMINI_API_KEY GOOGLE_API_KEY ANTHROPIC_API_KEY OPENAI_API_KEY DSH_HOME
# The six independent stock empty-chat screenshots are checked separately:
# the fork intentionally uses a different logo; behavioral checks run here.
flutter --no-version-check test --no-pub --concurrency=1 --reporter=expanded \
  --dart-define=DSH_UPDATE_CHANNEL=umedjonru \
  --dart-define=DSH_APP_VERSION=2.1.0-ru.1+12140046 \
  --name '^(?!.*goldens \().*$' \
  test/agents/agent_effort_existing_chat_test.dart \
  test/agents/agent_permissions_ui_test.dart \
  test/agents/agent_switch_test.dart \
  test/chat/acp_accessibility_audit_test.dart \
  test/chat/acp_thoughts_test.dart \
  test/chat/empty_actions_test.dart \
  test/common/ru202_active_transition_test.dart \
  test/companion/companion_mind_sheet_test.dart \
  test/desktop/paired_computer_test.dart \
  test/desktop/pairing_computer_test.dart \
  test/drawer/drawer_pin_owner_test.dart \
  test/drawer/unified_session_list_test.dart \
  test/hive/hive_ask_test.dart \
  test/hive/hive_key_test.dart \
  test/hive/hive_layout_test.dart \
  test/hive/hive_model_test.dart \
  test/hive/hive_page_test.dart \
  test/hive/hive_permissions_test.dart \
  test/hive/hive_permissions_ui_test.dart \
  test/hive/hive_recipient_test.dart \
  test/hive/hive_relay_keep_alive_test.dart \
  test/hive_access_semantics_test.dart \
  test/l10n/russian_release_smoke_test.dart \
  test/remote/pairing_scanner_test.dart \
  test/remote/pairing_system_scanner_test.dart \
  test/remote/pairing_test.dart \
  test/remote/relay_host_switch_ownership_test.dart \
  test/settings/dsh200_ru_mcp_hyperos_semantics_test.dart \
  test/shell/russian_journeys_test.dart \
  test/unified_chat_metadata_test.dart
