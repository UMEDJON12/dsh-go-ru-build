// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/goal_dock_state.dart';
import 'package:dsh_app/state/run_activity.dart';
import 'package:dsh_app/state/session_modes.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/dock/dock_stack.dart';
import 'package:dsh_app/ui/chat/dock/goal_bar.dart';
import 'package:dsh_app/ui/chat/dock/todo_bar.dart';
import 'package:dsh_app/ui/chat/widgets/activity_strip.dart';
import 'package:dsh_app/ui/chat/widgets/live_clock.dart';
import 'package:dsh_app/ui/chat/widgets/permission_pill.dart';
import 'package:dsh_app/ui/chat/widgets/whale_tail.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dock/support/goal_fakes.dart';
import 'reader_regression_test.dart' show activate, globalBounds, hitAt, node, nodes;
import 'support/harness.dart';
import 'support/run_info_fixture.dart';
import 'support/sample_chat.dart';

const _task = 'Проверить разметку';
const _goal = 'Собрать приложение';
const _permission = 'Разрешения для этого чата: Полный доступ';

Future<FakeChatController> _open(WidgetTester tester, {bool auto = false}) async {
  usePhoneView(tester);
  final backend = FakeGoalBackend(canRead: false);
  addTearDown(backend.close);
  final harness = ChatHarness(
    session: 's1',
    states: {
      's1': ChatState(
        loading: false,
        running: true,
        autoApprove: auto,
        items: [user(1, 'Начать'), assistant(2, 'Готовлю ответ', streaming: true)],
        turns: runInfoState().turns,
        todos: const [
          TodoItem('А', 'completed'),
          TodoItem('Б', 'completed'),
          TodoItem('В', 'completed'),
          TodoItem(_task, 'in_progress'),
        ],
        goal: goalOf(objective: _goal),
      ),
    },
    extra: [
      goalBackendProvider.overrideWithValue(backend),
      sessionModesProvider.overrideWith((ref, id) => const SessionModes(preset: 'danger-full-access')),
    ],
  );
  await tester.pumpWidget(
    testApp(
      Builder(
        builder: (context) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(accessibleNavigation: true), child: const ChatScreen()),
      ),
      overrides: harness.overrides,
    ),
  );
  await pumpFrames(tester, 10);
  return harness.controllers['s1']!;
}

SemanticsNode _deck(WidgetTester tester) =>
    nodes(tester).singleWhere((n) => n.label.contains(appL10n.chatDockFolded(3)));

void _touch(WidgetTester tester, SemanticsNode expected, Offset painted) {
  final physical = painted * tester.view.devicePixelRatio;
  expect(globalBounds(expected).contains(physical), isTrue, reason: 'misses painted point $painted');
  expect(hitAt(expected.owner!.rootSemanticsNode!, physical)?.id, expected.id, reason: 'touch at $painted');
}

void _geometry(WidgetTester tester) {
  final deck = _deck(tester);
  final permission = node(tester, _permission);
  final strip = tester.getRect(find.byType(ActivityStrip));
  final peeks = tester.getRect(find.byType(DockStack));
  final chip = tester.getRect(find.byType(StripRiskChip));
  for (final n in [deck, permission]) {
    expect(n.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(n.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(n.getSemanticsData().flagsCollection.isLiveRegion, isFalse);
  }
  expect(globalBounds(deck).overlaps(globalBounds(permission)), isFalse);
  for (final x in [strip.left + 2, strip.center.dx, strip.right - 2]) {
    for (final y in [peeks.top + 2, strip.top + 2, strip.center.dy, strip.bottom - 2]) {
      _touch(tester, deck, Offset(x, y));
    }
  }
  _touch(tester, permission, chip.center);
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await WhaleSprites.load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
    runClock = () => runInfoTurnTwoStart.add(const Duration(seconds: 43));
  });
  tearDown(() {
    runClock = DateTime.now;
    AppLocale.use(AppLocale.zhCN);
  });

  testWidgets('2: real folded chat panel covers its painted area and reads task, stage, clock and progress', (
    tester,
  ) async {
    final chat = await _open(tester);
    final folded = _deck(tester);
    final id = folded.id;
    expect(folded.label, startsWith('Пишет ответ'));
    expect(folded.label, contains('В работе: $_task'));
    expect(folded.label, contains(_goal));
    expect(folded.label, contains('0:43'));
    expect(folded.label, contains('Прогресс 3/4'));
    expect(folded.label, isNot(contains(_permission)));
    expect(folded.getSemanticsData().flagsCollection.isExpanded, ui.Tristate.isFalse);
    _geometry(tester);

    // Advance the actual strip clock; let the chip collapse to an icon.
    runClock = () => runInfoTurnTwoStart.add(const Duration(seconds: 47));
    await tester.pump(StripRiskChip.wordsFor);
    await pumpFrames(tester);
    expect(find.text('0:47'), findsWidgets);
    expect(_deck(tester).label, contains('0:47'));
    expect(_deck(tester).id, id);
    _geometry(tester);
    chat.emit(
      ChatState(
        loading: false,
        running: true,
        items: chat.initial.items,
        turns: chat.initial.turns,
        goal: chat.initial.goal,
        todos: const [
          TodoItem('Новая задача', 'in_progress'),
          TodoItem('Б', 'pending'),
          TodoItem('В', 'pending'),
          TodoItem('Г', 'pending'),
        ],
      ),
    );
    await pumpFrames(tester);
    expect(_deck(tester).id, id);
    expect(_deck(tester).label, contains('Прогресс 0/4'));
    expect(_deck(tester).label, contains('Новая задача'));
    expect(_deck(tester).label, isNot(contains(_task)));

    // Expose the goal first with the same previous/next actions as swiping.
    final next = CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: appL10n.chatDockNext));
    expect(_deck(tester).getSemanticsData().customSemanticsActionIds, contains(next));
    folded.owner!.performAction(id, ui.SemanticsAction.customAction, next);
    await pumpFrames(tester);
    expect(_deck(tester).label, startsWith(appL10n.chatGoalSemantics(_goal)));
    activate(_deck(tester));
    await pumpFrames(tester);
    expect(nodes(tester).any((n) => n.label.contains(appL10n.chatDockFolded(3))), isFalse);
    for (final type in [TodoBar, GoalBar, ActivityStrip]) {
      final center = tester.getCenter(find.byType(type));
      final actual = hitAt(node(tester, _permission).owner!.rootSemanticsNode!, center * tester.view.devicePixelRatio);
      expect(actual?.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue, reason: '$type');
    }
    activate(node(tester, appL10n.chatDockFold));
    await pumpFrames(tester);
    _geometryAfterTurn(tester);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('2: the independent full-access warning opens permissions, never expands the deck', (tester) async {
    await _open(tester);
    activate(node(tester, _permission));
    await pumpFrames(tester);
    expect(find.text(appL10n.nearbyPermissionTitle), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getBool(DockFoldController.key), isNot(isFalse));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('2: the independent auto-approve warning can still be turned off by a reader', (tester) async {
    final chat = await _open(tester, auto: true);
    final warning = node(tester, appL10n.chatAutoApproveCommands);
    final chip = tester.getRect(find.byType(StripRiskChip));
    expect(chip.width, lessThanOrEqualTo(tester.getSize(find.byType(DockStack)).width / 2));
    expect(chip.height, StripRiskChip.height);
    expect(globalBounds(warning).overlaps(globalBounds(_deck(tester))), isFalse);
    _touch(tester, warning, chip.center);
    activate(warning);
    await pumpFrames(tester);
    expect(chat.autoApproveToggles, [false]);
    expect(_deck(tester).label, contains('Пишет ответ'));
    expect(node(tester, _permission).getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('2: narrow full strip keeps its decoration; half-slot still speaks the complete progress', (
    tester,
  ) async {
    usePhoneView(tester);
    var taps = 0;
    for (final (width, scale) in [(296.0, 1.3), (130.0, 1.6), (112.0, 2.0)]) {
      await tester.pumpWidget(
        testApp(
          Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true),
                  child: SizedBox(
                    width: width,
                    child: ActivityStrip(
                      activity: RunActivity(
                        kind: ActivityKind.writing,
                        title: 'Пишет ответ',
                        detail: _task,
                        since: runInfoTurnTwoStart,
                        todoDone: 3,
                        todoTotal: 4,
                      ),
                      onTap: () => taps++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      expect(tester.takeException(), isNull);
      final strip = find.byType(ActivityStrip);
      final entry = nodes(tester).singleWhere((n) => n.label.contains(_task));
      expect(entry.label, contains('Пишет ответ'));
      expect(entry.label, contains('0:43'));
      expect(entry.label, contains('Прогресс 3/4'));
      _touch(tester, entry, tester.getCenter(strip));
      if (width == 296) {
        expect(find.byType(WhaleTail), findsOneWidget);
        expect(find.text('Прогресс 3/4'), findsOneWidget);
      } else {
        expect(find.byType(WhaleTail), findsNothing);
      }
      activate(entry);
    }
    expect(taps, 3);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('2: enlarged Russian warning fits a narrow slot and keeps its full action after shrinking', (
    tester,
  ) async {
    usePhoneView(tester);
    var taps = 0;
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.6), disableAnimations: true),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: StripRiskChip.autoApprove(context, onDisable: () => taps++),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final chip = find.byType(StripRiskChip);
    final initial = node(tester, appL10n.chatAutoApproveCommands);
    final id = initial.id;
    final before = tester.getRect(chip);
    expect(before.width, lessThanOrEqualTo(130));
    expect(before.height, StripRiskChip.height);
    expect(find.text(appL10n.chatAutoApproving), findsOneWidget);
    for (final icon in find.descendant(of: chip, matching: find.byType(Icon)).evaluate()) {
      final center = tester.getCenter(find.byWidget(icon.widget));
      expect(before.contains(center), isTrue);
      _touch(tester, initial, center);
    }
    await tester.pump(StripRiskChip.wordsFor);
    await pumpFrames(tester);
    final after = node(tester, appL10n.chatAutoApproveCommands);
    expect(after.id, id);
    expect(find.text(appL10n.chatAutoApproving), findsNothing);
    expect(tester.getSize(chip).width, lessThan(before.width));
    _touch(tester, after, tester.getCenter(chip));
    activate(after);
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

void _geometryAfterTurn(WidgetTester tester) {
  _touch(tester, _deck(tester), tester.getCenter(find.byType(GoalBar)));
  _touch(tester, node(tester, _permission), tester.getCenter(find.byType(StripRiskChip)));
}
