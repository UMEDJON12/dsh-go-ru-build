// Optional serial regression entry point for memory-constrained build hosts.
// Run unified_chat_metadata_test.dart as a separate isolate. Its real
// process-wide preference queue must not inherit a WidgetTester FakeAsync zone.
// Run hive/hive_model_test.dart separately too: its real localhost WebSocket
// must not inherit WidgetTester's mock HTTP client from the previous groups.
import 'package:flutter_test/flutter_test.dart';

import 'agents/agent_effort_existing_chat_test.dart' as suite0;
import 'chat/acp_accessibility_audit_test.dart' as suite1;
import 'chat/acp_thoughts_test.dart' as suite2;
import 'chat/ru190_thoughts_test.dart' as suite3;
import 'chat/agy_failure_test.dart' as suite4;
import 'providers/antigravity_test.dart' as suite5;
import 'drawer/unified_session_list_test.dart' as suite6;
import 'hive/hive_ask_test.dart' as suite8;
import 'hive/hive_key_test.dart' as suite9;
import 'hive/hive_layout_test.dart' as suite10;
import 'hive/hive_page_test.dart' as suite12;
import 'hive/hive_permissions_test.dart' as suite13;
import 'hive/hive_recipient_test.dart' as suite14;
import 'hive/hive_relay_keep_alive_test.dart' as suite15;
import 'common/ru202_active_transition_test.dart' as suite16;
import 'settings/dsh200_ru_mcp_hyperos_semantics_test.dart' as suite17;

void main() {
  group('Existing chat effort', suite0.main);
  group('ACP screen reader', suite1.main);
  group('ACP and offline thought translation', suite2.main);
  group('RU offline thought translation', suite3.main);
  group('Safe Antigravity diagnostics', suite4.main);
  group('Antigravity integration UI', suite5.main);
  group('Unified chat routing', suite6.main);
  group('Hive ask history', suite8.main);
  group('Hive deep links', suite9.main);
  group('Hive compact layout', suite10.main);
  group('Hive navigation', suite12.main);
  group('Hive permission defaults', suite13.main);
  group('Hive recipient routing', suite14.main);
  group('Hive relay resume', suite15.main);
  group('RU streaming focus', suite16.main);
  group('RU keys and prompts', suite17.main);
}
