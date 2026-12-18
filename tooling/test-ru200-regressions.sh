#!/usr/bin/env bash
# Ещё один проход: доработки RU и новые сценарии 2.0.0, включая локальные HTTP/WS-фикстуры. Нужны Flutter и зависимости.
# Визуальные сверки с оригинальными изображениями не входят в дистрибутив.
# Эталонные изображения проверяются отдельно. Нет операций на настоящем SSH-сервере.
set -eu
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
tests=(
  test/chat/accessible_reply_test.dart
  test/chat/chat_error_text_test.dart
  test/chat/chat_features_test.dart
  test/chat/chat_semantics_test.dart
  test/chat/composer_geometry_test.dart
  test/chat/composer_unfocused_edit_test.dart
  test/chat/context_ring_test.dart
  test/chat/direct_send_diagnostics_test.dart
  test/chat/dsh_ui/dsh_ui_actions_test.dart
  test/chat/dsh_ui/dsh_ui_timer_notify_test.dart
  test/chat/error_banner_test.dart
  test/chat/native_extended_semantics_test.dart
  test/chat/new_chat_options_test.dart
  test/chat/plus_panel_semantics_action_test.dart
  test/chat/session_creation_scope_test.dart
  test/chat/session_quote_scope_test.dart
  test/chat/session_sync_draft_test.dart
  test/chat/usage_commands_test.dart
  test/chat/user_structured_accessibility_test.dart
  test/clipboard/paste_reader_test.dart
  test/common/motion_primitives_test.dart
  test/common/search_capsule_geometry_test.dart
  test/common/sliding_number_test.dart
  test/companion/companion_float_session_test.dart
  test/companion/companion_memory_idle_cache_test.dart
  test/companion/companion_recall_room_test.dart
  test/companion/companion_screen_pace_test.dart
  test/companion/companion_signal_room_test.dart
  test/companion/companion_stream_state_test.dart
  test/companion/social/social_room_sync_test.dart
  test/features/feature_logic_test.dart
  test/features/issue26_permission_defaults_test.dart
  test/features/preset_creation_owner_test.dart
  test/features/preset_editor_test.dart
  test/features/schedule_editor_test.dart
  test/feel/feel_test.dart
  test/files/file_preview_test.dart
  test/files/files_page_test.dart
  test/fx/gooey/liquid_widget_test.dart
  test/launch/whale_motion_test.dart
  test/media/media_catalog_test.dart
  test/notify/alert_host_test.dart
  test/notify/notify_state_test.dart
  test/onboarding/setup_figure_test.dart
  test/performance/refresh_rate_test.dart
  test/pets/overlay/pet_actions_test.dart
  test/pets/overlay/pet_overlay_touch_test.dart
  test/pets/pet_mood_test.dart
  test/pets/pet_pack_test.dart
  test/pets/pet_parts_test.dart
  test/pets/pet_prefs_test.dart
  test/pets/pet_stage_pause_gate_test.dart
  test/pets/pet_stage_test.dart
  test/phone/phone_settings_observing_test.dart
  test/phone/phone_task_interruption_test.dart
  test/plugin_config/plugin_namespace_copy_test.dart
  test/plugins/inventory_accessibility_test.dart
  test/plugins/islands/island_runtime_idle_and_pause_test.dart
  test/plugins/seams/slot_catalog_test.dart
  test/plugins/seats/seat_links_test.dart
  test/providers/form_field_geometry_test.dart
  test/remote/exec_host_bridge_test.dart
  test/remote/relay_backend_test.dart
  test/runtime/remote_background_test.dart
  test/safe_mode/recovery_actions_accessibility_test.dart
  test/safe_mode/safe_mode_logic_test.dart
  test/safe_mode/safe_mode_widgets_test.dart
  test/search/session_search_widget_test.dart
  test/settings/index/index_sync_test.dart
  test/settings/search/settings_search_geometry_test.dart
  test/settings/third_party_licenses_test.dart
  test/state/android_features_test.dart
  test/state/local_session_log_consent_test.dart
  test/state/market_stats_test.dart
  test/system_entry/launcher_icon_geometry_test.dart
  test/tavern/tavern_bookmarks_test.dart
  test/tavern/tavern_branches_test.dart
  test/tavern/tavern_lorebook_test.dart
  test/tavern/tavern_webview_pause_and_stream_perf_test.dart
  test/terminal/terminal_hold_lifecycle_test.dart
  test/terminal/terminal_page_test.dart
  test/themes/theme_pack_test.dart
  test/update/mirror_config_test.dart
  test/update/update_state_test.dart
  test/usage/ohos_device_contract_test.dart
  test/usage/usage_e2e_test.dart
  test/usage/usage_stats_test.dart
  test/usage/usage_ui_test.dart
  test/usage/usage_upgrade_notice_test.dart
  test/wallpaper/wallpaper_render_test.dart
  test/wallpaper/wallpaper_video_test.dart
  test/web/web_accessibility_test.dart
  test/web/web_open_bridge_test.dart
  test/web/web_open_plugins_test.dart
  test/web/web_open_settings_test.dart
  test/web/web_view_page_test.dart
  test/whale_island/whale_island_poster_test.dart
  test/whale_island/whale_island_stage_sheet_test.dart
  test/workshop/workshop_ru_accessibility_test.dart
  test/workspace/workspaces_state_test.dart
)
flutter test --no-pub --reporter=expanded --concurrency="${TEST_CONCURRENCY:-2}" --name '^(?!.*(?:golden|the toast \((?:light|dark)\)|welcome, in English \(light\)))' "${tests[@]}"

# A separate, much longer upstream stress matrix (can take tens of minutes).
# Run independently to distinguish an interrupted stress run from real regressions.
if [[ "${DSH_FULL_COMPANION_MATRIX:-0}" == 1 ]]; then
  flutter test --no-pub --reporter=expanded --concurrency=1 test/companion/companion_page_test.dart
fi
