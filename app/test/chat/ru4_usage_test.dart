// The real composer -> usage sheet, plus both non-chat callers of its cards.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/balance_state.dart';
import 'package:dsh_app/state/usage_state.dart';
import 'package:dsh_app/ui/chat/balance_widgets.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/usage_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show activate, globalBounds, hitAt, node, nodes;
import 'support/harness.dart';
import 'support/run_info_fixture.dart';

const _usage = SessionUsage(
  uncachedInput: 125,
  output: 42,
  cacheRead: 350,
  cacheWrite: 25,
  turns: 2,
  pressureTokens: 820,
  projectedTokens: 620,
  contextWindow: 1000,
  systemTokens: 120,
  toolsTokens: 180,
  messageTokens: 320,
);

SemanticsNode _readOnly(WidgetTester tester, String label, {String? value}) {
  final item = node(tester, label);
  final data = item.getSemanticsData();
  if (value != null) expect(data.value, value, reason: label);
  expect(data.hasAction(ui.SemanticsAction.tap), isFalse, reason: label);
  expect(data.flagsCollection.isButton, isFalse, reason: label);
  expect(data.flagsCollection.isHidden, isFalse, reason: label);
  final rect = globalBounds(item);
  expect(rect.isEmpty, isFalse, reason: label);
  expect(hitAt(item.owner!.rootSemanticsNode!, rect.center)?.id, item.id, reason: 'Explore by touch: $label');
  return item;
}

List<String> _launches(WidgetTester tester) {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final urls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') urls.add((call.arguments as Map)['url'] as String);
    return true;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return urls;
}

Future<void> _checkBalance(WidgetTester tester, List<String> urls) async {
  final l10n = appL10n;
  await tester.ensureVisible(find.text(l10n.viewBalanceAlert));
  await pumpFrames(tester);
  final amount = _readOnly(tester, '¥110,00');
  final paid = _readOnly(tester, l10n.viewBalancePaid('¥100,00'));
  final bonus = _readOnly(tester, l10n.viewBalanceGranted('¥10,00'));
  final topUp = node(tester, l10n.viewBalanceGoTopUp);
  expect(topUp.getSemanticsData().flagsCollection.isButton, isTrue);
  expect(topUp.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  final target = globalBounds(topUp);
  expect(hitAt(topUp.owner!.rootSemanticsNode!, target.center)?.id, topUp.id);
  for (final readOnly in [amount, paid, bonus]) {
    expect(globalBounds(readOnly).overlaps(target), isFalse);
  }
  expect(urls, isEmpty);
  activate(topUp);
  await pumpFrames(tester);
  expect(urls, [deepSeekTopUpUrl]);

  final alert = nodes(tester).singleWhere((n) => n.label.contains(l10n.viewBalanceAlert));
  expect(globalBounds(alert).top, greaterThanOrEqualTo(target.bottom));
  final threshold = nodes(tester).singleWhere(
    (n) => n.label.contains(l10n.viewBalanceBelow('¥5')) && n.getSemanticsData().hasAction(ui.SemanticsAction.tap),
  );
  activate(threshold);
  await pumpFrames(tester);
  expect(find.text(l10n.viewBalanceBelow('¥20')), findsOneWidget);
  for (final value in lowBalanceThresholds) {
    final label = value == 0 ? l10n.viewBalanceNoAlert : l10n.viewBalanceBelow(formatThreshold(value));
    // CheckedPopupMenuItem uses MergeSemantics. Check the combined Android
    // label and state, rather than the outer render object's raw label.
    final data = nodes(tester)
        .map((n) => n.getSemanticsData())
        .singleWhere((n) => n.label == label && n.flagsCollection.isChecked != ui.CheckedState.none);
    expect(data.flagsCollection.isChecked, value == 5 ? ui.CheckedState.isTrue : ui.CheckedState.isFalse);
    expect(data.hasAction(ui.SemanticsAction.tap), isTrue, reason: label);
  }
  await tester.tap(find.text(l10n.viewBalanceBelow('¥20')));
  await pumpFrames(tester);
  expect(nodes(tester).any((n) => n.label.contains(l10n.viewBalanceBelow('¥20'))), isTrue);
  expect(urls, [deepSeekTopUpUrl], reason: 'Changing the alert must not open top-up');
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('5: context ring opens separately reachable context, chat, balance and top-up controls', (tester) async {
    usePhoneView(tester);
    mockClipboard(tester);
    final urls = _launches(tester);
    final harness = ChatHarness(
      session: 's1',
      states: {'s1': runInfoState(finished: true)},
      usage: const {'s1': _usage},
    );
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester, 8);
    final l10n = appL10n;
    // In 2.0 the ring is part of the + button, not a separate visual control.
    final plus = node(tester, l10n.chatAddAttachment);
    expect(plus.value, l10n.chatKeyContextSemantics('62%'));
    expect(plus.getSemanticsData().customSemanticsActionIds, isNotEmpty);
    activate(plus);
    await pumpFrames(tester, 10);
    final contextAction = node(tester, l10n.activityUsageContextSemantics('62%'));
    expect(contextAction.value, '620 / 1K');
    activate(contextAction);
    await pumpFrames(tester, 8);
    expect(find.byType(UsageSheet), findsOneWidget);
    expect(find.text(l10n.activityUsage), findsOneWidget);

    final contextLabels = [
      l10n.activityUsageProjected,
      '62%',
      '620 / 1K',
      l10n.activityUsageSystemTokens('120'),
      l10n.activityUsageToolTokens('180'),
      l10n.activityUsageMessageTokens('320'),
      l10n.activityUsageBreakdownEstimate,
    ];
    final metrics = {
      l10n.activityUsageCumulativeInput: '500',
      l10n.activityOutput: '42',
      l10n.activityCacheHit: '70%',
      l10n.hubSessionTokenSpeed: '117',
    };
    final details = [
      l10n.activityUsageTurns(2),
      l10n.activityUsageCacheWriteTokens('25'),
      l10n.activityUsageInputIncludesCache,
    ];
    expect(
      nodes(tester).map((n) => n.label),
      containsAllInOrder([
        l10n.activityUsageContext,
        ...contextLabels,
        l10n.activityUsageChat,
        ...metrics.keys,
        ...details,
        l10n.activityUsageBalance,
      ]),
    );
    final items = [
      for (final label in contextLabels) _readOnly(tester, label),
      for (final item in metrics.entries) _readOnly(tester, item.key, value: item.value),
      for (final label in details) _readOnly(tester, label),
    ];
    for (final (i, item) in items.indexed) {
      for (final next in items.skip(i + 1)) {
        expect(globalBounds(item).overlaps(globalBounds(next)), isFalse, reason: '${item.label} / ${next.label}');
      }
    }
    await _checkBalance(tester, urls);
    expect(tester.takeException(), isNull);
  });

  testWidgets('5: session detail fallback, warning and missing speed are not fabricated or merged', (tester) async {
    usePhoneView(tester);
    Future<void> show(SessionUsage usage) async {
      await tester.pumpWidget(testApp(Scaffold(body: SessionUsageSections(usage: usage))));
      await pumpFrames(tester);
    }

    await show(const SessionUsage(pressureTokens: 910, contextWindow: 1000));
    _readOnly(tester, appL10n.activityUsageLastRequest);
    _readOnly(tester, '91%');
    _readOnly(tester, '910 / 1K');
    _readOnly(tester, appL10n.activityUsageContextFull);
    _readOnly(tester, appL10n.activityCacheHit, value: '—');
    expect(nodes(tester).any((n) => n.label == appL10n.hubSessionTokenSpeed), isFalse);
    await show(SessionUsage.empty);
    _readOnly(tester, appL10n.activityUsageWaiting);
    expect(nodes(tester).any((n) => n.label.contains('91%')), isFalse);
  });

  testWidgets('5: settings balance sheet keeps payment action separate from amount and alert', (tester) async {
    usePhoneView(tester);
    final urls = _launches(tester);
    await tester.pumpWidget(testApp(const Scaffold(body: BalanceSettingsLine()), overrides: ChatHarness().overrides));
    await pumpFrames(tester, 8);
    await tester.tap(find.byType(BalanceSettingsLine));
    await pumpFrames(tester, 8);
    expect(find.byType(BalanceCard), findsOneWidget);
    await _checkBalance(tester, urls);
    expect(tester.takeException(), isNull);
  });
}
