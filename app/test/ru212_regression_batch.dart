// Explicit constrained-run entry point; not discovered by normal flutter test.
import 'package:flutter_test/flutter_test.dart';

import 'agents/agent_switch_test.dart' as agent_switch;
import 'agents/logical_conversation_test.dart' as logical_chat;
import 'hive/hive_model_field_test.dart' as model_field;
import 'hive/hive_model_room_panel_test.dart' as room_model;
import 'hive/hive_model_routing_test.dart' as model_routing;
import 'hive/hive_open_files_test.dart' as open_files;
import 'hive/hive_permissions_ui_test.dart' as permission_ui;
import 'hive/new_room_model_settings_test.dart' as new_model;
import 'hive_access_semantics_test.dart' as hive_semantics;

void main() {
  group('Model selector', model_field.main);
  group('New Group settings', new_model.main);
  group('Room model settings', room_model.main);
  group('Model routing', model_routing.main);
  group('First task attachments', open_files.main);
  group('Hive permissions', permission_ui.main);
  group('Hive semantics', hive_semantics.main);
  group('Cross-agent switch', agent_switch.main);
  group('Logical chat', logical_chat.main);
}
