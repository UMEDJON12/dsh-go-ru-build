#!/usr/bin/env bash
# Реальные маршруты Flutter через SemanticsAction и функциональные регрессии.
# Чаты и сервисы в памяти. Ни одного запроса к внешнему провайдеру.
set -euo pipefail
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)/app"
export DART_SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
flutter test --no-pub --concurrency="${TEST_CONCURRENCY:-1}" --reporter=expanded \
  --dart-define=DSH_RU_TRACE_SEMANTICS=true \
  --dart-define=DSH_UPDATE_CHANNEL=umedjonru \
  --dart-define=DSH_APP_VERSION=2.0.0-ru.3+12140045 --name '^(?!.*golden)' \
  test/common/ru202_active_transition_test.dart \
  test/shell/russian_journeys_test.dart \
  test/web/web_view_page_test.dart \
  test/l10n/{host_text_test,russian_numbers_test,russian_release_smoke_test}.dart \
  test/plugins/market_detail_category_locale_test.dart \
  test/companion/companion_elapsed_clock_test.dart \
  test/settings/ru200_named_controls_test.dart \
  test/settings/ru2_settings_semantics_test.dart \
  test/settings/dsh200_ru_mcp_hyperos_semantics_test.dart \
  test/remote/ru_agent_ssh_semantics_test.dart \
  test/engine_settings/numeric_editor_test.dart \
  test/engine_settings/sequence_field_test.dart \
  test/engine_settings/schema_fields_test.dart \
  test/access/access_flow_test.dart \
  test/agents/team_messages_errors_test.dart \
  test/phone/phone_trace_self_check_panel_test.dart \
  test/chat/{attachment_gallery_test,attachment_viewer_focus_test,attachments_test,chat_semantics_test,message_flow_test,model_sheet_test,artifact_card_test,acp_accessibility_audit_test,reader_controls_access_test,reader_regression_test,reader_retained_viewport_test,acp_thoughts_test,chat_header_geometry_test,composer_geometry_test,header_schedule_geometry_test,long_output_test}.dart \
  test/chat/{stream_geometry_test,stream_motion_test,turn_settle_test,tool_image_preview_test,accessible_reply_test}.dart \
  test/remote/ssh_key_callback_lifetime_test.dart \
  test/companion/social/porch_neighbor_list_test.dart \
  test/phone/phone_unlock_test.dart \
  test/drawer/identity_network_test.dart \
  test/chat/dsh_ui/dsh_ui_live_test.dart \
  test/tavern/{tavern_report_test,tavern_regex_try_test,tavern_drafts_test}.dart
