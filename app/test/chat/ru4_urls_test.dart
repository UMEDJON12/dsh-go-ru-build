// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/render/markdown_body.dart';
import 'package:dsh_app/ui/chat/render/web_links.dart';
import 'package:dsh_app/ui/chat/widgets/assistant_message.dart';
import 'package:dsh_app/ui/chat/widgets/user_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_regression_test.dart' show activate, globalBounds, hitAt, nodes;
import 'support/harness.dart';
import 'support/sample_chat.dart';

const _ip = 'http://127.0.0.1:13080/?token=example#part';
const _local = 'http://localhost:8080/path?q=a+b&q=%2f#two';
const _site = 'http://example.org:8081/read?x=1&y=2#part';

List<String> _stubBrowser(WidgetTester tester) {
  final launched = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    expect(call.method, 'launch', reason: 'No probing before a tap');
    launched.add((call.arguments as Map)['url'] as String);
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return launched;
}

// Measure the actual glyphs. A wrapped link's semantic bounding box can
// include other words, so its centre is not a reliable physical tap.
Offset _glyph(WidgetTester tester, String label) {
  final finder = find.byWidgetPredicate(
    (widget) => widget is RichText && widget.text.toPlainText(includeSemanticsLabels: false).contains(label),
    description: 'paragraph containing $label',
  );
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final start = paragraph.text.toPlainText(includeSemanticsLabels: false).indexOf(label);
  final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + label.length));
  final line = boxes.firstWhere((box) => !box.toRect().isEmpty);
  return paragraph.localToGlobal(line.toRect().center);
}

SemanticsNode _link(WidgetTester tester, String label) {
  final link = nodes(tester).singleWhere((n) => n.label == label && n.getSemanticsData().flagsCollection.isLink);
  final physical = _glyph(tester, label) * tester.view.devicePixelRatio;
  expect(link.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  expect(globalBounds(link).contains(physical), isTrue);
  expect(hitAt(link.owner!.rootSemanticsNode!, physical)?.id, link.id);
  return link;
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('accept web authorities and preserve only prose links, not code or Markdown link targets', () {
    for (final address in [
      _ip,
      _local,
      _site,
      'http://localhost',
      'http://localhost:80/?token=...',
      'http://[::1]:8080/a',
      'https://example.org:8443/img(a)?v=1#pos',
    ]) {
      expect(chatWebLinks('Открой ($address).').single.text, address);
      expect(autolinkChatWebText('Открой ($address).'), 'Открой (<$address>).');
      expect(autolinkChatWebText('**$address**'), '**<$address>**');
    }
    const unchanged = [
      'https://example.org/docs',
      '<$_ip>',
      '[$_ip](https://example.org)',
      '[Пуск]($_ip)',
      '![]($_ip)',
      '[Читать][id]\n\n[id]: $_ip',
      '`$_ip`',
      '```text\n$_ip\n```',
    ];
    for (final text in unchanged) {
      expect(autolinkChatWebText(text), text);
    }
    expect(autolinkChatWebText('$_ip и [тут]($_ip)'), '<$_ip> и [тут]($_ip)');
    for (final invalid in [
      'javascript:alert(1)',
      'intent://pay',
      'file:///etc/passwd',
      'http:///path',
      'http://localhost:65536',
      'http://localhost:bad',
      'http://user:pass@localhost:9000',
    ]) {
      expect(chatWebLinks(invalid), isEmpty, reason: invalid);
      expect(MarkdownBody.linkToOpen(invalid), isNull, reason: invalid);
    }
  });

  testWidgets('Android chat: first reader tap, wrapped link gesture, Markdown and unchanged HTTPS', (tester) async {
    usePhoneView(tester);
    mockClipboard(tester);
    final launched = _stubBrowser(tester);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.semanticsEnabledTestValue = true;
    try {
      const secure = 'https://example.org/guide';
      const source = '1. Сервер: $_ip.\n2. Сайт: [Открыть страницу]($_site).\n3. Справка: $secure';
      final harness = ChatHarness(
        session: 's1',
        states: {
          's1': ChatState(loading: false, items: [user(1, 'Как открыть?'), assistant(2, source)]),
        },
      );
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
      await pumpFrames(tester, 12);
      final ip = _link(tester, _ip);
      ip.owner!.performAction(ip.id, ui.SemanticsAction.showOnScreen);
      await tester.pump();
      expect(launched, isEmpty);
      activate(_link(tester, _ip));
      await tester.pump();
      await tester.tapAt(_glyph(tester, _ip));
      await tester.pump();
      activate(_link(tester, 'Открыть страницу'));
      activate(_link(tester, secure));
      await tester.pump();
      expect(launched, [_ip, _ip, _site, secure]);
      expect(tester.takeException(), isNull);
    } finally {
      dispatcher.clearSemanticsEnabledTestValue();
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('Android chat: user bubble requires confirmation; localhost survives stream and commit', (tester) async {
    usePhoneView(tester);
    mockClipboard(tester);
    final launched = _stubBrowser(tester);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.semanticsEnabledTestValue = true;
    try {
      ChatState state(bool live) => ChatState(
        loading: false,
        running: live,
        items: [
          user(1, 'Открой $_ip.'),
          assistant(2, 'Адрес: $_local', streaming: live, rowKey: 'm1.1'),
        ],
      );
      final harness = ChatHarness(session: 's1', states: {'s1': state(true)});
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
      await pumpFrames(tester, 12);
      final local = _link(tester, _local);
      activate(local);
      await tester.pump();
      expect(launched, [_local]);
      harness.controllers['s1']!.emit(state(false));
      await pumpFrames(tester);
      final committed = _link(tester, _local);
      expect(committed.id, local.id);
      activate(committed);
      await tester.pump();
      activate(_link(tester, _ip));
      await pumpFrames(tester);
      expect(find.text(appL10n.pluginsOpenBrowserHost('127.0.0.1:13080')), findsOneWidget);
      await tester.tap(find.text(appL10n.commonCancel));
      await pumpFrames(tester);
      expect(launched, [_local, _local]);
      await tester.tapAt(_glyph(tester, _ip));
      await pumpFrames(tester);
      await tester.tap(find.text(appL10n.commonOpen));
      await pumpFrames(tester);
      expect(launched, [_local, _local, _ip]);
      expect(tester.takeException(), isNull);
    } finally {
      dispatcher.clearSemanticsEnabledTestValue();
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('ordinary touch paths use the same validated URLs without a reader', (tester) async {
    usePhoneView(tester);
    mockClipboard(tester);
    final launched = _stubBrowser(tester);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                const UserBubble(text: 'Открой $_ip.'),
                AssistantMessage(item: assistant(2, 'Адрес: $_local.')),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(launched, isEmpty);
    await tester.tapAt(_glyph(tester, _local));
    await tester.pump();
    expect(launched, [_local]);
    await tester.tapAt(_glyph(tester, _ip));
    await pumpFrames(tester);
    await tester.tap(find.text(appL10n.commonOpen));
    await pumpFrames(tester);
    expect(launched, [_local, _ip]);
  });
}
