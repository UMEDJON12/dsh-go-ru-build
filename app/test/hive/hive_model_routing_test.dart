import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_app/state/hive_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:flutter_test/flutter_test.dart';

class _Watch extends HiveWatch {
  _Watch() : super(AgentChannel(() async => throw StateError('fixture does not connect')));
  final changesToSeats = <(String, String, HiveModelChoice)>[];

  @override
  Future<void> setSeatModel(String room, String seat, HiveModelChoice choice) async {
    changesToSeats.add((room, seat, choice));
  }
}

void main() {
  test('model editing is routed to the exact seat’s authenticated host and never to a mesh copy', () async {
    final local = _Watch(), paired = _Watch();
    HiveSource source(String id, HostRef host, HiveWatch watch, {bool direct = true, bool ready = true}) => HiveSource(
      host: host,
      name: id,
      phone: host == HostRef.local,
      watch: watch,
      direct: direct,
      view: HiveHostView(
        id: id,
        name: id,
        agents: const [],
        sessions: const [],
        rooms: {'room-id': RoomLog()},
        talk: const [],
        roomModelSettings: ready,
      ),
    );
    final log = RoomLog();
    for (final (index, node) in ['local', 'pc'].indexed) {
      log.know(RoomRecord.fromJson({
        'id': '${index + 1}.local.r',
        'at': [index + 1, 'local'],
        'by': 'you',
        'seat': {'id': 'codex-$index', 'node': node, 'agent': 'codex'},
      })!);
    }
    final view = log.view();
    final here = source('local', HostRef.local, local);
    final there = source('pc', const HostRef.computer('paired-id'), paired);
    HiveRoom roomWith(HiveSource second) => HiveRoom(
      id: 'room-id',
      source: here,
      log: log,
      view: view,
      cells: const {'codex-0': 'first', 'codex-1': 'second'},
      memberSources: {'codex-0': here, 'codex-1': second},
    );
    const choice = (model: 'fixture-model', reasoningEffort: 'high');
    expect(hiveSeatModelSource(roomWith(there), view.seats['codex-1']!), same(there));
    await setHiveSeatModel(roomWith(there), 'codex-1', choice);
    expect(paired.changesToSeats, [('room-id', 'codex-1', choice)]);
    expect(local.changesToSeats, isEmpty);

    for (final refused in [
      source('pc', const HostRef.computer('mesh'), paired, direct: false),
      source('pc', const HostRef.computer('old-device'), paired, ready: false),
      source('wrong-node', const HostRef.computer('a-room-copy'), paired),
    ]) {
      await expectLater(setHiveSeatModel(roomWith(refused), 'codex-1', choice), throwsA(isA<DshClosedException>()));
    }
    expect(paired.changesToSeats, hasLength(1));
    expect(local.changesToSeats, isEmpty);
  });
}
