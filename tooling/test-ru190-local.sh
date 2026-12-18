#!/usr/bin/env bash
# 1.9.0-ru.5, проверенные локальные группы тестов. Без устройств и реальных серверов.
# Без сетевых интеграций. Проверяет в т. ч. восемь снимков экрана команды на основе 1.9.0-ru.1.
set -euo pipefail
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
tests=(
  test/providers/antigravity_test.dart
  test/chat/ru190_accessibility_test.dart
  test/chat/ru190_thoughts_test.dart
  test/chat/ru4_thinking_test.dart
  test/chat/ru5_translation_test.dart
  test/chat/dock/timeline_sheet_test.dart
  test/chat/dsh_ui/dsh_ui_app_test.dart
  test/chat/dsh_ui/dsh_ui_chart_readout_test.dart
  test/chat/dsh_ui/dsh_ui_fullscreen_test.dart
  test/agents/team_page_test.dart
  test/agents/team_messages_errors_test.dart
  test/shell/talk_heatmap_test.dart
  test/terminal/terminal_reader_semantics_test.dart
  test/chat/reader_controls_access_test.dart
  test/chat/reader_reveal_test.dart
  test/chat/reader_regression_test.dart
  test/chat/reader_retained_viewport_test.dart
  test/chat/ru4_composer_test.dart
  test/chat/ru4_dock_test.dart
  test/chat/ru4_steps_test.dart
  test/chat/ru4_scroll_test.dart
  test/chat/ru4_usage_test.dart
  test/chat/ru4_urls_test.dart
  test/chat/composer_voice_test.dart
  test/chat/compact_composer_test.dart
  test/settings/chat_text_size_test.dart
  test/settings/ru2_settings_semantics_test.dart
  test/plugin_config/engine_ru_copy_test.dart
  test/l10n/ru4_localization_test.dart
  test/session/exec_host_sheet_test.dart
)
for testFile in "${tests[@]}"; do
  [[ -f "$testFile" ]] || { echo "Нет файла: $testFile" >&2; exit 2; }
  if grep -Eqs 'HttpClient\(|Socket\.connect\(|WebSocket\.connect\(|HttpServer\.bind\(|\br2049\.' "$testFile"; then
    echo "Проверьте зависимость от сети в $testFile" >&2
    exit 2
  fi
done
flutter test --no-pub --concurrency=1 --reporter=expanded --name '^(?!.*golden:)' "${tests[@]}"

