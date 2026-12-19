#!/usr/bin/env bash
# Расширенная проверка задействованных экранов и сохранности данных. Нужны Flutter и зависимости.
# Визуальные сверки с оригинальными изображениями не входят в дистрибутив.
# При отдельно подготовленных файлах DSH_UPSTREAM_GOLDENS=1 включает этот отдельный проход.
set -eu
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
tests=(
  test/settings/theme_studio_test.dart
  test/settings/app_icon_picker_test.dart
  test/settings/launch_screen_section_test.dart
  test/settings/wallpaper_section_test.dart
  test/settings/background_guide_test.dart
  test/settings/background_protection_page_test.dart
  test/settings/credential_recovery_test.dart
  test/settings/about_page_test.dart
  test/settings/quick_panel_settings_test.dart
  test/settings/reply_prefs_entry_test.dart
  test/settings/settings_overview_remote_test.dart
  test/settings/voice_settings_test.dart
  test/phone/phone_skills_page_test.dart
  test/phone/system_actions_page_test.dart
  test/phone/a11y_restore_test.dart
  test/tavern/tavern_personas_test.dart
  test/tavern/tavern_chat_stream_test.dart
  test/tavern/tavern_channels_test.dart
  test/companion/companion_host_tasks_page_test.dart
  test/companion/companion_log_test.dart
  test/companion/companion_memory_page_test.dart
  test/companion/companion_host_model_route_recovery_test.dart
  test/ui/workshop/workshop_browse_test.dart
  test/ui/workshop/workshop_installed_test.dart
  test/ui/workshop/workshop_preview_view_test.dart
  test/workshop/workshop_theme_preview_test.dart
  test/plugins/installed_semantics_test.dart
  test/plugins/installed_search_test.dart
  test/plugins/plugin_operation_notice_l10n_test.dart
  test/plugins/native/native_geometry_test.dart
  test/plugins/native/composer_bar_test.dart
  test/plugins/native/native_locale_test.dart
  test/plugins/native/native_panel_test.dart
  test/plugins/native/native_controls_gesture_test.dart
  test/plugins/native/native_settings_test.dart
  test/plugin_config/plugin_config_geometry_test.dart
  test/engine_settings/numeric_editor_test.dart
  test/engine_settings/schema_roles_test.dart
  test/engine_settings/engine_settings_pages_test.dart
  test/fx/bot_avatar/bot_avatar_widget_test.dart
  test/diagnostics/diagnostics_export_ui_test.dart
  test/theme/selection_chrome_test.dart
  test/shell/auto_resume_banner_test.dart
  test/session/conversation_panel_test.dart
  test/session/pull_request_panel_test.dart
  test/session/session_detail_test.dart
  test/session/session_detail_rebuild_test.dart
  test/session/workspace_upload_test.dart
  test/forum/forum_notifications_errors_test.dart
  test/forum/forum_pages_test.dart
  test/forum/forum_image_gallery_test.dart
  test/system_entry/current_session_restore_test.dart
  test/system_entry/current_session_host_restore_test.dart
  test/runtime/local_paths_test.dart
  test/runtime/phone_session_lifecycle_test.dart
  test/runtime/android_background_turns_test.dart
  test/launch/launch_cold_test.dart
  test/launch/launch_preview_test.dart
  test/notify/notify_action_test.dart
  test/notify/background_pause_test.dart
  test/notify/live_focus_title_test.dart
  test/notify/chat_alerts_test.dart
  test/notify/live_resume_test.dart
  test/notify/turn_end_race_test.dart
  test/state/host_label_l10n_test.dart
  test/l10n/app_locale_test.dart
  test/l10n/host_text_test.dart
  test/l10n/language_switch_test.dart
  test/media/media_card_test.dart
  test/media/media_image_retry_test.dart
  test/media/media_grid_test.dart
  test/media/gallery_test.dart
  test/onboarding/official_channels_test.dart
  test/chat/draft_restore_failure_test.dart
  test/remote/ssh_host_load_recovery_test.dart
  test/remote/ssh_host_read_recovery_test.dart
  test/remote/ssh_start_completion_test.dart
  test/remote/pairing_scanner_test.dart
  test/remote/session_backup_page_test.dart
  test/remote/session_backup_store_test.dart
  test/remote/relay_account_storage_scope_test.dart
  test/remote/relay_host_switch_ownership_test.dart
  test/remote/remote_panels_test.dart
  test/remote/remote_startup_widget_test.dart
  test/providers/subscription_ack_edit_test.dart
  test/providers/subscription_error_test.dart
  test/providers/subscription_copy_retry_test.dart
  test/providers/providers_pages_test.dart
  test/providers/provider_headers_backend_test.dart
  test/secrets/secure_storage_test.dart
  test/secrets/hosted_storage_recovery_test.dart
  test/agents/agents_state_test.dart
)
visual='golden:|replay golden|goldens (?:default|custom|\()|background_guide_vivo \(|settings_remote_only \(|diagnostics_export_(?:sheet|busy) \('
pattern="^(?!.*(?:$visual))"
if [[ "${DSH_UPSTREAM_GOLDENS:-0}" == 1 ]]; then pattern="$visual"; fi
flutter test --no-pub --reporter=expanded --concurrency="${TEST_CONCURRENCY:-2}" --name "$pattern" "${tests[@]}"
