#!/usr/bin/env bash
# Extra non-network checks for file/image pickers, providers and DSH tool cards.
set -euo pipefail
cd "$(cd -- "$(dirname -- "$0")/.." && pwd)"
cd app
export NO_PROXY=localhost,127.0.0.1,::1 no_proxy=localhost,127.0.0.1,::1
export HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export http_proxy="$HTTP_PROXY" https_proxy="$HTTPS_PROXY"
unset ALL_PROXY all_proxy
tests=(test/chat/attachment_file_budget_test.dart test/chat/attachment_gallery_test.dart test/chat/attachment_owner_test.dart test/chat/attachment_viewer_focus_test.dart test/chat/attachments_test.dart test/providers/providers_logic_test.dart test/providers/provider_model_test.dart test/providers/model_context_test.dart test/providers/provider_input_policy_test.dart test/state/phone_thought_test.dart test/plugins/view/plugin_tool_card_test.dart)
for testFile in "${tests[@]}"; do
  test -f "$testFile"
  if grep -Eqs 'HttpClient\(|Socket\.connect\(|WebSocket\.connect\(|HttpServer\.bind\(|\br2049\.' "$testFile"; then
    echo "Check live dependencies: $testFile" >&2
    exit 2
  fi
done
flutter test --no-pub --concurrency=1 --reporter=expanded --name '^(?!.*golden:)' "${tests[@]}"

