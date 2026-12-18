// Drive the production HomeShell, its chat header and both overlay panels.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/shell/quick_panel.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/reader_regression_test.dart' show activate, globalBounds, hitAt, node, nodes;
import '../chat/support/harness.dart';
import '../shell/adaptive/support.dart';

Future<void> _mount(WidgetTester tester) async {
  useWindow(tester, const Size(390, 844));
  mockClipboard(tester);
  await tester.pumpWidget(homeApp(chat: (_) => const ChatState(loading: false)));
  await pumpFrames(tester, 8);
  _chatVisible(tester, true);
}

void _chatVisible(WidgetTester tester, bool visible) {
  final tree = nodes(tester);
  // In 2.0 the context ring is integrated into the attachment button.
  expect(
    tree.any((n) => n.label == appL10n.chatAddAttachment && n.value == appL10n.chatKeyContextSemantics('2%')),
    visible,
  );
  expect(tree.any((n) => n.getSemanticsData().flagsCollection.isTextField), visible);
  if (visible) {
    expect(find.byType(SessionsDrawer), findsNothing);
    expect(find.byType(QuickPanel), findsNothing);
    expect(_closeButtons(tester), isEmpty);
  }
}

Iterable<SemanticsNode> _closeButtons(WidgetTester tester) =>
    nodes(tester)
        .where((n) => n.label == appL10n.commonClose && globalBounds(n).height > tester.view.physicalSize.height * .9);

Rect _physical(WidgetTester tester, Finder finder) {
  final bounds = tester.getRect(finder);
  return Rect.fromPoints(
    bounds.topLeft * tester.view.devicePixelRatio,
    bounds.bottomRight * tester.view.devicePixelRatio,
  );
}

SemanticsNode _checkOpen(WidgetTester tester, {bool right = false}) {
  _chatVisible(tester, false);
  final screen = _physical(tester, find.byType(HomeShell));
  final panel = _physical(tester, find.byType(right ? QuickPanel : SessionsDrawer));
  final close = _closeButtons(tester).single;
  final data = close.getSemanticsData();
  expect(data.flagsCollection.isButton, isTrue);
  expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
  final strip = globalBounds(close);
  expect(
    strip,
    right
        ? Rect.fromLTRB(screen.left, screen.top, panel.left, screen.bottom)
        : Rect.fromLTRB(panel.right, screen.top, screen.right, screen.bottom),
  );
  expect(strip.overlaps(panel), isFalse);
  expect(hitAt(close.owner!.rootSemanticsNode!, strip.center)?.id, close.id);
  for (final item in nodes(tester)) {
    final rect = globalBounds(item);
    expect(rect.width >= screen.width * .95 && rect.height >= screen.height * .95, isFalse, reason: item.toString());
  }
  if (!right) {
    final newChat = node(tester, appL10n.commonNewChat);
    expect(newChat.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    final center = globalBounds(newChat).center;
    expect(panel.contains(center), isTrue);
    expect(hitAt(close.owner!.rootSemanticsNode!, center)?.id, newChat.id);
    expect(
      nodes(tester).any((n) => n.label.contains('给设置页加深色模式') && n.getSemanticsData().hasAction(ui.SemanticsAction.tap)),
      isTrue,
    );
  }
  return close;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('chat-menu')));
  await pumpFrames(tester, 8);
  expect(find.byType(SessionsDrawer), findsOneWidget);
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
    freezeClocks();
  });
  tearDown(() {
    thawClocks();
    AppLocale.use(AppLocale.zhCN);
  });

  testWidgets('6: only the uncovered strip dismisses the sessions drawer; touch and reader restore chat', (
    tester,
  ) async {
    await _mount(tester);
    await _open(tester);
    activate(_checkOpen(tester));
    await pumpFrames(tester);
    _chatVisible(tester, true);
    await _open(tester);
    final strip = globalBounds(_checkOpen(tester));
    await tester.tapAt(strip.center / tester.view.devicePixelRatio);
    await pumpFrames(tester);
    _chatVisible(tester, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('6: Back first uncovers the drawer after a route, then restores the real chat', (tester) async {
    await _mount(tester);
    await _open(tester);
    _checkOpen(tester);
    final navigator = Navigator.of(tester.element(find.byType(SessionsDrawer)));
    final route = navigator.push<void>(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Поверх списка'))));
    await pumpFrames(tester);
    expect(nodes(tester).any((n) => n.label == 'Поверх списка'), isTrue);
    expect(_closeButtons(tester), isEmpty);
    expect(nodes(tester).any((n) => n.label == appL10n.commonNewChat), isFalse);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    await route;
    _checkOpen(tester);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    _chatVisible(tester, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('6: partial drag never exposes a full-screen close stop, including the mirrored quick panel', (
    tester,
  ) async {
    await _mount(tester);
    for (final right in [false, true]) {
      final finger = await tester.startGesture(const Offset(195, 420));
      for (var i = 0; i < 16; i++) {
        await finger.moveBy(Offset(right ? -16 : 16, 0));
        await tester.pump(const Duration(milliseconds: 16));
        if (i >= 2) {
          _chatVisible(tester, false);
          expect(globalBounds(_closeButtons(tester).single).width, lessThan(tester.view.physicalSize.width / 2));
        }
      }
      await tester.pump(const Duration(milliseconds: 400));
      await finger.up();
      await pumpFrames(tester, 8);
      activate(_checkOpen(tester, right: right));
      await pumpFrames(tester);
      _chatVisible(tester, true);
    }
    expect(tester.takeException(), isNull);
  });
}
