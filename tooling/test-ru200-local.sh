#!/usr/bin/env bash
# Локальные регрессии RU.5 + перенос на 2.0.0. Нужны Flutter и зависимости.
# Внешние прокси закрыты. Варианты с именем «golden:» требуют другой среды рендеринга.
set -eu
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
tests=(
  test/common/ru200_extra_controls_test.dart
  test/media/media_video_test.dart
  test/companion/social/porch_empty_outfit_fields_test.dart
  test/tavern/tavern_drafts_test.dart
  test/tavern/tavern_vn_test.dart
  test/ui/workshop/workshop_publish_test.dart
  test/replay/replay_timeline_test.dart
  test/replay/replay_page_test.dart
  test/common/notice_queue_test.dart
  test/common/brief_notice_test.dart
  test/remote/ssh_save_ack_test.dart
  test/remote/ssh_secret_load_errors_test.dart
  test/remote/remote_widgets_test.dart
  test/files/russian_file_labels_test.dart
  test/chat/acp_accessibility_audit_test.dart
  test/common/ru200_controls_test.dart
  test/agents/cot_translation_test.dart
  test/agents/team_messages_errors_test.dart
  test/agents/team_page_test.dart
  test/agents/thinking_translate_test.dart
  test/chat/acp_thoughts_test.dart
  test/chat/agy_failure_test.dart
  test/chat/attachment_file_budget_test.dart
  test/chat/attachment_gallery_test.dart
  test/chat/attachment_owner_test.dart
  test/chat/attachment_viewer_focus_test.dart
  test/chat/attachments_test.dart
  test/chat/compact_composer_test.dart
  test/chat/composer_voice_test.dart
  test/chat/dock/timeline_sheet_test.dart
  test/chat/dsh_ui/dsh_ui_app_test.dart
  test/chat/dsh_ui/dsh_ui_chart_readout_test.dart
  test/chat/dsh_ui/dsh_ui_fullscreen_test.dart
  test/chat/notice_action_test.dart
  test/chat/reader_controls_access_test.dart
  test/chat/reader_regression_test.dart
  test/chat/reader_retained_viewport_test.dart
  test/chat/reader_reveal_test.dart
  test/chat/ru190_accessibility_test.dart
  test/chat/ru190_thoughts_test.dart
  test/chat/ru4_composer_test.dart
  test/chat/ru4_dock_test.dart
  test/chat/ru4_scroll_test.dart
  test/chat/ru4_steps_test.dart
  test/chat/ru4_thinking_test.dart
  test/chat/ru4_urls_test.dart
  test/chat/ru4_usage_test.dart
  test/chat/ru5_translation_test.dart
  test/chat/run_info_test.dart
  test/chat/turn_failure_text_test.dart
  test/common/ru3_ui_semantics_actions_test.dart
  test/common/ru4_action_handoff_test.dart
  test/common/ru4_field_semantics_test.dart
  test/common/ru4_ui_semantics_test.dart
  test/diagnostics/runtime_log_fallback_test.dart
  test/drawer/ru4_drawer_test.dart
  test/engine/runtime_upgrade_error_test.dart
  test/l10n/ru4_localization_test.dart
  test/l10n/russian_numbers_test.dart
  test/l10n/russian_surface_copy_test.dart
  test/notify/live_activity_test.dart
  test/onboarding/runtime_setup_diagnostics_test.dart
  test/onboarding/runtime_setup_keep_test.dart
  test/plugin_config/engine_ru_copy_test.dart
  test/plugins/connectors_mcp_test.dart
  test/plugins/russian_market_semantics_test.dart
  test/plugins/view/plugin_tool_card_test.dart
  test/providers/antigravity_test.dart
  test/providers/model_context_test.dart
  test/providers/provider_form_test.dart
  test/providers/provider_input_policy_test.dart
  test/providers/provider_model_test.dart
  test/providers/providers_logic_test.dart
  test/remote/agent_host_package_test.dart
  test/remote/agent_host_state_test.dart
  test/remote/ru_agent_ssh_semantics_test.dart
  test/remote/ssh_attach_form_test.dart
  test/remote/ssh_secret_load_edits_test.dart
  test/runtime/runtime_bridge_parsing_test.dart
  test/runtime/runtime_bridge_subscription_test.dart
  test/runtime/runtime_controller_test.dart
  test/runtime/runtime_logs_test.dart
  test/runtime/runtime_recovery_test.dart
  test/runtime/runtime_reset_keep_test.dart
  test/session/exec_host_sheet_test.dart
  test/settings/chat_text_size_test.dart
  test/settings/direct_engine_settings_test.dart
  test/settings/dsh200_ru_mcp_hyperos_semantics_test.dart
  test/settings/notification_settings_harmony_test.dart
  test/settings/ru2_settings_semantics_test.dart
  test/settings/russian_settings_semantics_test.dart
  test/shell/talk_heatmap_test.dart
  test/state/phone_thought_test.dart
  test/state/run_pulse_background_test.dart
  test/state/run_pulse_sampling_test.dart
  test/state/run_pulse_test.dart
  test/terminal/terminal_reader_semantics_test.dart
)
flutter test --no-pub --reporter=expanded --concurrency="${TEST_CONCURRENCY:-2}" --name '^(?!.*(?:golden:|replay golden))' "${tests[@]}"

# Настоящий процесс Node и временный локальный профиль: не делит процессор
# с параллельными widget-тестами во время перезапуска тестовой службы.
flutter test --no-pub --reporter=expanded --concurrency=1 test/remote/agent_host_link_test.dart

# Эта проверка требует фактических флагов RU; общие тесты проверяют и другие языки.
flutter test --no-pub --reporter=expanded --concurrency=1 --dart-define=DSH_UPDATE_CHANNEL=umedjonru --dart-define=DSH_APP_VERSION=2.0.0-ru.3+12140045 test/l10n/russian_release_smoke_test.dart
