import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/hive_state.dart';
import 'package:dsh_app/ui/hive/hive_model_fields.dart';
import 'package:dsh_app/ui/hive/room_side.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart' show loadTestFonts, usePhoneView;
import 'hive_sample.dart';

class _Watch extends HiveWatch {
  _Watch() : super(AgentChannel(() => throw StateError('network not used')));

  final modelChanges = <(String, String, HiveModelChoice)>[];

  @override
  Future<void> setSeatModel(String room, String seat, HiveModelChoice choice) async {
    modelChanges.add((room, seat, choice));
  }
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('room sheet has one named dismiss action and returns focus to the opener', (tester) async {
    final sheet = GlobalKey<RoomSideSheetState>();
    final opener = FocusNode();
    addTearDown(opener.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RoomSideSheet(
          key: sheet,
          side: const Text('Участники'),
          child: TextButton(
            focusNode: opener,
            onPressed: () => sheet.currentState!.open(),
            child: const Text('Группа'),
          ),
        ),
      ),
    ));
    opener.requestFocus();
    await tester.pumpAndSettle();
    expect(opener.hasFocus, isTrue);
    sheet.currentState!.open();
    await tester.pumpAndSettle();
    // ExcludeSemantics keeps the button mounted. Inspect only the nodes
    // that are actually reachable from the accessibility tree.
    final traversal = tester.semantics.simulatedAccessibilityTraversal().toList();
    expect(traversal.map((node) => node.label), isNot(contains('Группа')));
    final close = traversal.singleWhere((node) => node.label == 'Закрыть');
    final data = close.getSemanticsData();
    expect(data.hasFlag(ui.SemanticsFlag.isButton), isTrue);
    expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
    tester.semantics.tap(find.semantics.byLabel('Закрыть'));
    await tester.pumpAndSettle();
    final restored = tester.semantics.simulatedAccessibilityTraversal().map((node) => node.label).toList();
    expect(restored, isNot(contains('Закрыть')));
    expect(restored.where((label) => label == 'Группа'), hasLength(1));
    expect(opener.hasFocus, isTrue);
  });

  testWidgets('room participants read their actual configuration; only supported idle seat can be edited', (
    tester,
  ) async {
    usePhoneView(tester);
    final watch = _Watch();
    final pc = hiveSampleAcross(watch: watch).last;
    final log = RoomLog();
    final records = [
      {
        'open': {'title': 'Группа', 'cwd': '/fixture'},
      },
      {
        'seat': {'id': 'codex', 'agent': 'codex', 'node': 'pc', 'label': 'Codex'},
      },
      {
        'seat': {'id': 'acp:agy', 'agent': 'acp:agy', 'node': 'pc', 'label': 'Antigravity'},
      },
      {
        'seatModelActual': {'seat': 'codex', 'model': 'opaque', 'label': 'GPT Fixture', 'reasoningEffort': 'high'},
      },
      {
        'seatModelActual': {
          'seat': 'acp:agy',
          'model': 'gem-test',
          'label': 'Gemini Fixture',
          'reasoningEffort': 'low',
        },
      },
    ];
    for (final (index, entry) in records.indexed) {
      log.know(
        RoomRecord.fromJson({
          'id': '$index.pc.1',
          'at': [index, 'pc'],
          'time': hiveNow + index,
          'by': 'you',
          ...entry,
        }, host: () => 'pc')!,
      );
    }
    final source = HiveSource(
      host: pc.host,
      name: pc.name,
      phone: pc.phone,
      view: HiveHostView(
        id: 'pc',
        name: 'PC',
        agents: const [(id: 'codex', label: 'Codex'), (id: 'acp:agy', label: 'Antigravity')],
        sessions: [
          hiveSession('codex/1', room: 'r'),
          hiveSession('acp:agy/1', room: 'r', busy: true),
        ],
        rooms: {'r': log},
        talk: const [],
        roomModelSettings: true,
      ),
      watch: watch,
    );
    final model = HiveModel.of([source]);
    final room = model.room('r')!;
    final requested = <HiveAgentModelTarget>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hiveAgentModelCatalogProvider.overrideWith((ref, target) {
            requested.add(target);
            return const HiveAgentModelCatalog(models: {'opaque': 'GPT Fixture', 'other': 'GPT Other'}, canEdit: true);
          }),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          theme: buildDarkTheme(),
          home: Scaffold(
            body: RoomSide(room: room, model: model, now: hiveNow, onEnter: (_) {}, onSayTo: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requested, isEmpty);

    Future<void> revealModel(String agent) async {
      final field = find.byWidgetPredicate((w) => w is HiveModelField && w.agent == agent && w.caption == 'Модель');
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
    }

    await revealModel('Antigravity');
    expect(room.view.effectiveModelLabel('acp:agy'), 'Gemini Fixture');
    expect(find.text('Модель: Gemini Fixture'), findsOneWidget);
    final busyNode = tester.getSemantics(find.bySemanticsLabel('Antigravity, Модель: Gemini Fixture'));
    expect(busyNode.getSemanticsData().hasAction(ui.SemanticsAction.tap), isFalse);

    await revealModel('Codex');
    tester.semantics.tap(find.semantics.byLabel('Codex, Модель: GPT Fixture'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPT Other'));
    await tester.pumpAndSettle();
    expect(requested.single.seat, 'codex');
    expect(requested.single.room, 'r');
    expect(watch.modelChanges, [('r', 'codex', (model: 'other', reasoningEffort: null))]);
  });
}
