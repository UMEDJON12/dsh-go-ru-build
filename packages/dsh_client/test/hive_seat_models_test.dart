import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

void main() {
  test('stored Hive model override and last actual selection are separate and isolated by seat', () {
    final log = RoomLog();
    var clock = 0;
    void append(Map<String, Object?> value) {
      final at = ++clock;
      log.know(RoomRecord.fromJson({'id': '$at.node.$at', 'at': [at, 'node'], 'by': 'you', ...value})!);
    }

    append({
      'seat': {'id': 'old', 'node': 'device1', 'agent': 'dsh', 'mode': 'default'},
    });
    append({
      'seat': {
        'id': 'codex-1',
        'node': 'device1',
        'agent': 'codex',
        'modelChoice': {'model': 'one', 'reasoningEffort': 'medium'},
      },
    });
    append({
      'seat': {
        'id': 'codex-2',
        'node': 'device2',
        'agent': 'codex',
        'modelChoice': {'model': 'two', 'reasoningEffort': 'high'},
      },
    });
    append({
      'seatModelActual': {'seat': 'codex-1', 'model': 'one', 'reasoningEffort': 'medium', 'label': 'One'},
    });
    append({
      'seatModel': {'seat': 'codex-1', 'model': null, 'reasoningEffort': null},
    });
    final view = log.view();
    expect(view.modelChoice('old'), (model: null, reasoningEffort: null));
    expect(view.modelChoice('codex-1'), (model: null, reasoningEffort: null));
    expect(view.effectiveModelChoice('codex-1'), (model: 'one', reasoningEffort: 'medium'));
    expect(view.effectiveModelLabel('codex-1'), 'One');
    expect(view.effectiveModelChoice('codex-2'), (model: 'two', reasoningEffort: 'high'));
    expect(view.effectiveModelChoice('unknown'), (model: null, reasoningEffort: null));
  });
}
