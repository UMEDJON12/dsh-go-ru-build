import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/chat/widgets/user_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Widget _screen(String text) => testApp(
  Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
        child: SingleChildScrollView(child: UserBubble(text: text)),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('adjacent raw Markdown blocks have an ordered traversal and copy only masked code', (tester) async {
    AppLocale.use(AppLocale.ru);
    const secret = 'sk-0123456789abcdef0123456789abcdef';
    const prompt =
        '# Первый заголовок\n## Второй заголовок\n- Альфа\n- Бета\n'
        '```text\nпервая строка кода\n\nвторая строка кода\n```\n'
        '~~~text\nсекрет = $secret\n~~~\nПосле блока.';
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(_screen(prompt));
    await pumpFrames(tester);
    final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
    int node(String text) {
      final found = [
        for (var i = 0; i < nodes.length; i++)
          if (nodes[i].label.contains(text)) i,
      ];
      expect(found, hasLength(1), reason: text);
      return found.single;
    }

    final codeIndex = node('первая строка кода');
    final order = [
      node('Первый заголовок'),
      node('Второй заголовок'),
      node('- Альфа'),
      node('- Бета'),
      codeIndex,
      node('После блока.'),
    ];
    expect(order, orderedEquals([...order]..sort()));
    expect(nodes[order[0]].flagsCollection.isHeader, isTrue);
    expect(nodes[order[1]].flagsCollection.isHeader, isTrue);
    expect(nodes[codeIndex].label, contains('первая строка кода\n\nвторая строка кода'));
    expect(nodes[order.last].getSemanticsData().hasAction(ui.SemanticsAction.longPress), isTrue);
    expect(nodes.any((node) => node.getSemanticsData().label.contains(secret)), isFalse);

    final copy = CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: appL10n.chatCopyCode));
    final copyRedacted = CustomSemanticsAction.getIdentifier(
      CustomSemanticsAction(label: '${appL10n.chatCopyCode} (${appL10n.viewShareRedacted})'),
    );
    final plain = nodes.singleWhere(
      (node) => node.getSemanticsData().customSemanticsActionIds?.contains(copy) ?? false,
    );
    final masked = nodes.singleWhere(
      (node) => node.getSemanticsData().customSemanticsActionIds?.contains(copyRedacted) ?? false,
    );
    expect(masked.getSemanticsData().customSemanticsActionIds, isNot(contains(copy)));
    plain.owner!.performAction(plain.id, ui.SemanticsAction.customAction, copy);
    await tester.pump();
    expect(copied, 'первая строка кода\n\nвторая строка кода');
    masked.owner!.performAction(masked.id, ui.SemanticsAction.customAction, copyRedacted);
    await tester.pump();
    expect(copied, startsWith('секрет = '));
    expect(copied, isNot(contains(secret)));
  });

  testWidgets('user quote and GFM table have separate focus, including without surrounding blank lines', (
    tester,
  ) async {
    AppLocale.use(AppLocale.ru);
    const body =
        'Начало.\n'
        '> Отдельная цитата.\n> Продолжение цитаты.\n'
        '| Категория | Итог |\n'
        '| --- | :---: |\n'
        '| Стол | Готово |\n'
        '| Стул | Ожидание |\n'
        'Текст после таблицы.';
    await tester.pumpWidget(_screen(body));
    await pumpFrames(tester);
    final labels = tester.semantics.simulatedAccessibilityTraversal().map((n) => n.label).toList();
    int at(String s) {
      final matches = [
        for (var i = 0; i < labels.length; ++i)
          if (labels[i].contains(s)) i,
      ];
      expect(matches, hasLength(1), reason: 'looking for $s among $labels');
      return matches.single;
    }

    final positions = [
      'Начало.',
      'Отдельная цитата.',
      'Категория',
      'Стол',
      'Стул',
      'Текст после таблицы.',
    ].map(at).toList();
    expect(positions, orderedEquals([...positions]..sort()));
    expect(positions.toSet(), hasLength(6));
    expect(at('Продолжение цитаты.'), at('Отдельная цитата.'));
    expect(labels.any((line) => line.contains(':---:')), isFalse);
    expect(find.text('| --- | :---: |', findRichText: true), findsOneWidget);
  });

  testWidgets('a user link is a separate action and requires browser confirmation', (tester) async {
    AppLocale.use(AppLocale.ru);
    const url = 'https://example.org/guide';
    await tester.pumpWidget(_screen('Начало: $url. Затем текст.'));
    await pumpFrames(tester);
    final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
    final link = nodes.singleWhere((node) => node.label == url);
    expect(link.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    link.owner!.performAction(link.id, ui.SemanticsAction.tap);
    await pumpFrames(tester, 20);
    expect(find.text(appL10n.pluginsOpenBrowserHost('example.org')), findsOneWidget);
    await tester.tap(find.text(appL10n.commonCancel));
    await pumpFrames(tester, 20);
    expect(find.text(appL10n.pluginsOpenBrowserHost('example.org')), findsNothing);
  });

  testWidgets('long user message exposes every paragraph without breaking a multiline credential', (tester) async {
    AppLocale.use(AppLocale.ru);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 2400);
    addTearDown(tester.view.reset);
    const privateBlock = '-----BEGIN RSA PRIVATE KEY-----\nMIIEowIBAAK\n\nCAQEAx\n-----END RSA PRIVATE KEY-----';
    final prompt = [
      for (var index = 1; index <= 31; index++) 'Абзац №$index.',
      privateBlock,
      'Последний абзац.',
    ].join('\n\n');
    await tester.pumpWidget(_screen(prompt));
    await pumpFrames(tester);
    final nodes = tester.semantics.simulatedAccessibilityTraversal();
    expect(nodes.where((node) => RegExp(r'^Абзац №\d+\.$').hasMatch(node.label)), hasLength(31));
    expect(nodes.where((node) => node.label == 'Последний абзац.'), hasLength(1));
    expect(nodes.any((node) => node.label.contains('MIIEowIBAAK') || node.label.contains('CAQEAx')), isFalse);
  });
}
