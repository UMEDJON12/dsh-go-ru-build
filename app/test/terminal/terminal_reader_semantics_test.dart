import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/terminal/terminal_reader.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));
  testWidgets('22: real terminal screen exposes changing PTY lines, draft and explicit send; read-only revokes input', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final backend = FakeTerminalBackend()..createdScreen = 'Первая строка\r\nВторая строка\r\n';
    await pumpTerminalPage(tester, backend);
    expect(find.byType(TerminalReader), findsOneWidget);
    final id = backend.created.single['id']! as String;
    final host = backend.attachOf(id);
    SemanticsNode named(String s) =>
        tester.semantics.simulatedAccessibilityTraversal().singleWhere((n) => n.label == s);
    final first = named('Первая строка').id;
    expect(named('Вторая строка').rect.isEmpty, isFalse);
    host.output('Новый вывод\r\n');
    await settleTerminal(tester);
    await tester.pump(const Duration(milliseconds: 220));
    expect(named('Новый вывод').rect.isEmpty, isFalse);
    expect(named('Первая строка').id, first);
    SemanticsNode commandField() =>
        tester.semantics.simulatedAccessibilityTraversal().singleWhere((n) => n.flagsCollection.isTextField);
    final messenger = tester.binding.defaultBinaryMessenger;
    var clipboardReads = 0;
    var clipboardText = 'pwd';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      clipboardReads++;
      return {'text': clipboardText};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final editor = commandField();
    expect(editor.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
    expect(editor.getSemanticsData().hasAction(ui.SemanticsAction.setText), isTrue);
    expect(clipboardReads, 0);
    editor.owner!.performAction(editor.id, ui.SemanticsAction.paste);
    await settleTerminal(tester);
    var field = commandField();
    expect(field.value, 'pwd');
    expect(clipboardReads, 1);

    clipboardText = 'one\ntwo';
    field.owner!.performAction(field.id, ui.SemanticsAction.paste);
    await settleTerminal(tester);
    field = commandField();
    expect(field.value, 'pwd');
    expect(clipboardReads, 2);
    field.owner!.performAction(field.id, ui.SemanticsAction.setText, 'echo привет');
    await tester.pump();
    expect(commandField().value, 'echo привет');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(host.written, isEmpty);
    final send = find.byTooltip(appL10n.terminalReaderSend);
    await tester.tap(send);
    await settleTerminal(tester);
    expect(host.written, 'echo привет\r');
    host.state(backend.host[id]!, writable: false);
    await settleTerminal(tester);
    expect(find.byType(TerminalReader), findsOneWidget);
    expect(find.byTooltip(appL10n.terminalReaderSend), findsNothing);
    expect(tester.semantics.simulatedAccessibilityTraversal().where((n) => n.flagsCollection.isTextField), isEmpty);
    expect(named('Первая строка').id, first);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
