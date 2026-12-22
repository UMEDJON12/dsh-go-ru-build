// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show globalBounds, nodes;
import 'support/harness.dart';
import 'support/sample_chat.dart';

final _field = find.descendant(of: find.byType(Composer), matching: find.byType(TextField));

Future<ChatHarness> _open(WidgetTester tester) async {
  usePhoneView(tester);
  final harness = ChatHarness(
    session: 's1',
    states: {
      's1': ChatState(loading: false, items: [user(1, 'История')]),
    },
  );
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => switch (call.method) {
      'Clipboard.getData' => {'text': 'Ёж'},
      'Clipboard.hasStrings' => {'value': true},
      _ => null,
    },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  await tester.pumpWidget(
    testApp(
      Builder(
        builder: (context) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(accessibleNavigation: true), child: const ChatScreen()),
      ),
      overrides: harness.overrides,
    ),
  );
  await pumpFrames(tester);
  expect(_field, findsOneWidget);
  return harness;
}

SemanticsNode _editor(WidgetTester tester) {
  final field = nodes(tester).singleWhere((n) => n.getSemanticsData().flagsCollection.isTextField);
  final data = field.getSemanticsData();
  expect(data.flagsCollection.isHidden, isFalse);
  expect(data.flagsCollection.isMultiline, isTrue);
  expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
  expect(data.hasAction(ui.SemanticsAction.setText), isTrue);
  final actual = globalBounds(field);
  final box = tester.getRect(_field);
  final dpr = tester.view.devicePixelRatio;
  expect(actual.center.dx, closeTo(box.center.dx * dpr, 1));
  expect(actual.center.dy, closeTo(box.center.dy * dpr, 1));
  expect(actual.width, closeTo(box.width * dpr, 1));
  expect(actual.height, closeTo(box.height * dpr, 1));
  return field;
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() {
    AppLocale.use(AppLocale.ru);
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('7: activate the visible DSH editor and keep its virtual ID through the IME, draft and footer changes', (
    tester,
  ) async {
    final harness = await _open(tester);
    final initial = _editor(tester);
    // Material merges the placeholder Text into the field's label; some
    // framework versions instead use the hint channel.
    expect('${initial.label} ${initial.hint}', contains(appL10n.chatComposerHint));
    expect(initial.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
    final id = initial.id;
    final textField = tester.widget<TextField>(_field);
    final focus = textField.focusNode!;
    final controller = textField.controller!;
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    // Start at the painted field, not a hard-coded ID or synthetic focus request.
    initial.owner!.performActionAt(tester.getCenter(_field) * tester.view.devicePixelRatio, ui.SemanticsAction.tap);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(_editor(tester).id, id);
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    final beforeIME = tester.testTextInput.log.length;

    void check() {
      final editor = _editor(tester);
      expect(editor.id, id);
      expect(editor.getSemanticsData().flagsCollection.isFocused, ui.Tristate.isTrue);
      expect(editor.getSemanticsData().hasAction(ui.SemanticsAction.setSelection), isTrue);
      expect(tester.widget<TextField>(_field).focusNode, same(focus));
      expect(tester.widget<TextField>(_field).controller, same(controller));
      expect(focus.hasFocus, isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);
    }

    for (final height in [160.0, 320.0, 576.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 60));
      check();
    }
    const edit = TextEditingValue(
      text: 'Привет',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 0, end: 6),
    );
    tester.testTextInput.updateEditingValue(edit);
    await pumpFrames(tester);
    check();
    expect(_editor(tester).value, edit.text);
    // The compact window removes the footer, then restores it.
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    for (final height in [900.0, 1688.0]) {
      tester.view.physicalSize = Size(780, height);
      await pumpFrames(tester);
      check();
      expect(controller.value, edit);
    }
    tester.view.viewInsets = FakeViewPadding.zero;
    await pumpFrames(tester);
    check();
    final calls = tester.testTextInput.log.skip(beforeIME).map((c) => c.method);
    expect(calls, isNot(contains('TextInput.hide')));
    expect(calls, isNot(contains('TextInput.clearClient')));
    expect(harness.controllers['s1']!.sent, isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('7: the same chat node accepts paste and setText before activation and again after focus leaves', (
    tester,
  ) async {
    final harness = await _open(tester);
    final node = _editor(tester);
    final id = node.id;
    final owner = node.owner!;
    final field = tester.widget<TextField>(_field);
    final focus = field.focusNode!;
    owner.performAction(id, ui.SemanticsAction.setText, 'До ');
    await pumpFrames(tester, 2);
    expect(_editor(tester).id, id);
    owner.performAction(id, ui.SemanticsAction.paste);
    await pumpFrames(tester, 2);
    expect(field.controller!.text, 'До Ёж');
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(_editor(tester).id, id);
    owner.performAction(id, ui.SemanticsAction.focus);
    await pumpFrames(tester);
    expect(focus.hasFocus, isTrue);
    expect(_editor(tester).id, id);
    owner.performAction(id, ui.SemanticsAction.setText, 'Новый текст');
    await pumpFrames(tester, 2);
    expect(field.controller!.text, 'Новый текст');
    focus.unfocus();
    await pumpFrames(tester);
    expect(_editor(tester).id, id);
    expect(_editor(tester).getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
    owner.performAction(id, ui.SemanticsAction.setText, '');
    await pumpFrames(tester, 2);
    expect(_editor(tester).id, id);
    expect(field.controller!.text, isEmpty);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(harness.controllers['s1']!.sent, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
