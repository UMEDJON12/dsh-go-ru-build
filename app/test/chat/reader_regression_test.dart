import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_list.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:dsh_app/ui/chat/widgets/assistant_message.dart';
import 'package:dsh_app/ui/chat/widgets/notice_row.dart';
import 'package:dsh_app/ui/chat/widgets/user_bubble.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, RenderViewport;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/sample_chat.dart';

Widget screen(Widget child) => testApp(
  Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
        child: Material(child: SingleChildScrollView(child: child)),
      ),
    ),
  ),
);

List<SemanticsNode> nodes(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal().toList();
SemanticsNode node(WidgetTester tester, String label) => nodes(tester).singleWhere((node) => node.label == label);

void activate(SemanticsNode node) => node.owner!.performAction(node.id, ui.SemanticsAction.tap);

Rect globalBounds(SemanticsNode node) {
  final chain = <Matrix4>[];
  for (SemanticsNode? current = node; current != null; current = current.parent) {
    if (current.transform case final t?) chain.add(t);
  }
  final transform = Matrix4.identity();
  for (final t in chain.reversed) {
    transform.multiply(t);
  }
  return MatrixUtils.transformRect(transform, node.rect);
}

/// Mirror the Flutter Android bridge's rectangular hit test on a genuine
/// widget-test semantics tree. This does not substitute for a device test.
SemanticsNode? hitAt(SemanticsNode node, Offset point) {
  if (node.getSemanticsData().flagsCollection.isHidden) return null;
  final inverse = node.transform == null ? null : Matrix4.tryInvert(node.transform!);
  final local = inverse == null ? point : MatrixUtils.transformPoint(inverse, point);
  if (!node.rect.contains(local)) return null;
  // visitChildren is in paint order. Flutter sends the reversed list to
  // Android (_childrenIdInHitTestOrder): a sprite painted over a chat row
  // takes its own small target first, never the full screen behind it.
  final painted = node.debugListChildrenInOrder(DebugSemanticsDumpOrder.inverseHitTest);
  for (final child in painted.reversed) {
    final hit = hitAt(child, local);
    if (hit != null) return hit;
  }
  return node.label.isEmpty ? null : node;
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('14/16: a heading, a whole linked paragraph and eight items are separate in stream and replay', (
    tester,
  ) async {
    const lead = '''
## Отдельный заголовок
Прочитай [длинное **справочное название**](https://example.org/) и дочитай абзац.

- Раздел 01
- Раздел 02
- Раздел 03
- Раздел 04
- Раздел 05
- Раздел 06
- Раздел 07
- Раздел 08
''';
    Widget app(String tail, {bool streaming = true}) =>
        screen(AssistantMessage(item: assistant(2, '$lead\n$tail', streaming: streaming)));

    await tester.pumpWidget(app('Финальный абзац'));
    await pumpFrames(tester);
    const paragraph = 'Прочитай длинное справочное название и дочитай абзац.';
    const link = 'длинное справочное название';
    final expected = ['Отдельный заголовок', paragraph, link, for (var i = 1; i <= 8; i++) 'Раздел 0$i'];
    final first = nodes(tester).map((node) => node.label);
    expect(first, containsAllInOrder(expected));
    expect(node(tester, expected.first).getSemanticsData().flagsCollection.isHeader, isTrue);
    expect(node(tester, link).getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    final ids = [for (final label in expected) node(tester, label).id];
    expect(ids.toSet(), hasLength(expected.length));
    await tester.pumpWidget(app('Финальный абзац растёт еще на полстроки.'));
    // Read while the dependency would still have folded a growing section.
    await tester.pump();
    expect([for (final label in expected) node(tester, label).id], ids);
    await tester.pumpWidget(app('Финальный абзац растёт еще на полстроки.', streaming: false));
    await pumpFrames(tester);
    expect([for (final label in expected) node(tester, label).id], ids);
    expect(tester.takeException(), isNull);
  });

  testWidgets('15: error summary and expanded AGY_NOT_INSTALLED details have their own accessible nodes', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen(
        const NoticeRow(
          item: NoticeChatItem(
            seq: 1,
            kind: 'error',
            text: '',
            failure: LlmFailure(code: 'AGY_NOT_INSTALLED', message: 'Движок ещё не установлен.'),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    final summary = node(tester, appL10n.chatErrTurn);
    expect(summary.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(nodes(tester).any((node) => node.label.contains('AGY_NOT_INSTALLED')), isFalse);
    activate(summary);
    await pumpFrames(tester, 20);
    final detail = node(tester, 'AGY_NOT_INSTALLED\nДвижок ещё не установлен.');
    expect(detail.id, isNot(summary.id));
    expect(globalBounds(detail).top, greaterThan(globalBounds(summary).top));
    activate(node(tester, appL10n.chatErrTurn));
    await pumpFrames(tester, 20);
    expect(nodes(tester).any((node) => node.label.contains('AGY_NOT_INSTALLED')), isFalse);
  });

  testWidgets('17/18: nested ordinals and eight distinct Telegram links retain traversal, bounds, and targets', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final sections = [
      '### Каналы\n\nЧитай каждый пункт отдельно.\n',
      for (var i = 1; i <= 4; i++)
        '$i. Канал $i\n'
            '   1. Первая [Ссылка ${i * 2 - 1}](https://t.me/c/1234567890/${i * 2 - 1})\n'
            '   2. Вторая [Ссылка ${i * 2}](https://t.me/c/1234567890/${i * 2})\n',
    ].join('\n');
    tester.view.physicalSize = const Size(550, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(screen(AssistantMessage(item: assistant(2, sections))));
    await pumpFrames(tester);
    final expected = [
      'Каналы',
      'Читай каждый пункт отдельно.',
      for (var i = 1; i <= 4; i++) ...[
        '$i. Канал $i',
        '1. Первая Ссылка ${i * 2 - 1}',
        'Ссылка ${i * 2 - 1}',
        '2. Вторая Ссылка ${i * 2}',
        'Ссылка ${i * 2}',
      ],
    ];
    expect(nodes(tester).map((node) => node.label), containsAllInOrder(expected));
    final outer = globalBounds(node(tester, '1. Канал 1'));
    final nested = globalBounds(node(tester, '1. Первая Ссылка 1'));
    expect(outer.bottom, lessThanOrEqualTo(nested.top));
    expect(outer.left, lessThan(nested.left));
    expect(nodes(tester).where((node) => node.label.contains('Канал 1') && node.label.contains('Ссылка')), isEmpty);
    for (var i = 1; i <= 8; i++) {
      final link = node(tester, 'Ссылка $i');
      expect(link.getSemanticsData().flagsCollection.isLink, isTrue);
      final root = link.owner!.rootSemanticsNode!;
      expect(hitAt(root, globalBounds(link).center)?.id, link.id);
      activate(link);
    }
    await tester.pump();
    expect(launched, [for (var i = 1; i <= 8; i++) 'https://t.me/c/1234567890/$i']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('19: code heading, language, wrap, copy and source are bounded independent controls', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    const code = 'final example = 42;';
    const reply = '### 3. хориҷӣ#820\n\n```dart\n$code\n```\n\nПосле примера.';
    await tester.pumpWidget(screen(AssistantMessage(item: assistant(2, reply))));
    await pumpFrames(tester);
    final heading = node(tester, '3. хориҷӣ#820');
    final language = node(tester, '${appL10n.engineLanguageTitle}: dart');
    final wrap = node(tester, appL10n.chatWrapLines);
    final copy = node(tester, appL10n.chatCopyCode);
    final body = node(tester, code);
    expect({heading.id, language.id, wrap.id, copy.id, body.id}, hasLength(5));
    expect(globalBounds(heading).bottom, lessThanOrEqualTo(globalBounds(language).top));
    expect(globalBounds(language).bottom, lessThanOrEqualTo(globalBounds(body).top));
    expect(nodes(tester).any((node) => node.label.contains(heading.label) && node.label.contains(code)), isFalse);
    activate(wrap);
    await pumpFrames(tester);
    final unwrapped = node(tester, appL10n.chatUnwrapLines);
    expect(unwrapped.id, wrap.id);
    expect(unwrapped.getSemanticsData().flagsCollection.isToggled, ui.Tristate.isTrue);
    expect(node(tester, code).id, body.id);
    activate(node(tester, appL10n.chatCopyCode));
    await tester.pump(const Duration(seconds: 2));
    expect(copied, [code]);
  });

  testWidgets('20: a real chat viewport supports semantic touch on paragraphs and code near both ends', (tester) async {
    usePhoneView(tester);
    // Simulate the Android bridge requesting semantics before the first
    // accessibleNavigation flag update.
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.semanticsEnabledTestValue = true;
    try {
      const code = 'print(42);';
      final state = ChatState(
        loading: false,
        items: [
          user(1, 'Начало длинной беседы'),
          assistant(
            2,
            [
              'Первый абзац ответа.',
              for (var i = 1; i <= 40; i++) 'Длинный независимый абзац под номером $i.',
              '```dart\n$code\n```',
              'Последний абзац ответа.',
            ].join('\n\n'),
          ),
        ],
      );
      final harness = ChatHarness(session: 's1', states: {'s1': state});
      await tester.pumpWidget(
        testApp(
          const Scaffold(body: ChatList(sessionId: 's1', topInset: 0, bottomInset: 0)),
          overrides: harness.overrides,
        ),
      );
      await pumpFrames(tester, 20);
      final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.position;
      void verifyTouch(String label, {Offset? screenPoint}) {
        final matches = nodes(tester).where((node) => node.label == label).toList();
        expect(
          matches,
          hasLength(1),
          reason: 'exactly one navigable semantic node for «$label» at offset ${scroll.pixels}',
        );
        final expected = matches.single;
        final area = globalBounds(expected);
        expect(area.isEmpty, isFalse);
        final touch = screenPoint ?? area.center;
        expect(area.contains(touch), isTrue, reason: 'Touch $touch is within the semantics rect $area of «$label»');
        final hit = hitAt(expected.owner!.rootSemanticsNode!, touch);
        expect(
          hit?.id,
          expected.id,
          reason: 'Touch $touch in $area hits «${hit?.label}» instead of the exact «$label»',
        );
      }

      verifyTouch('Последний абзац ответа.');
      verifyTouch(code);

      const middle = 'Длинный независимый абзац под номером 20.';
      final exactParagraph = find.byWidgetPredicate(
        (widget) => widget is ReadingParagraph && widget.span.toPlainText().trim() == middle,
        description: 'the exact middle paragraph in the rendered answer',
      );
      expect(exactParagraph, findsOneWidget);

      // ChatList uses a centre-anchored viewport with a near-bottom anchor.
      // Scrollable.ensureVisible's reveal offset is relative to the centre
      // sliver; that can leave the exact paragraph outside the painted area.
      // Move by the physical distance from the actual current paint position.
      final paragraph = tester.renderObject<RenderBox>(exactParagraph);
      final viewport = RenderAbstractViewport.of(paragraph) as RenderViewport;
      expect(viewport.axisDirection, AxisDirection.down);
      expect(viewport.offset, same(scroll));
      final centerInViewport = MatrixUtils.transformPoint(
        paragraph.getTransformTo(viewport),
        paragraph.paintBounds.center,
      );
      final viewportCenter = viewport.paintBounds.center;
      final before = scroll.pixels;
      final requested = before + centerInViewport.dy - viewportCenter.dy;
      final to = requested.clamp(scroll.minScrollExtent, scroll.maxScrollExtent).toDouble();
      expect(
        to,
        inExclusiveRange(scroll.minScrollExtent, scroll.maxScrollExtent),
        reason:
            'The actual rendered mid-chat paragraph must lead to an interior scroll, start=$before, requested=$requested',
      );
      expect(to, isNot(before));
      scroll.jumpTo(to);
      await pumpFrames(tester, 12);
      final viewportOnScreen = MatrixUtils.transformRect(viewport.getTransformTo(null), viewport.paintBounds);
      final paragraphOnScreen = MatrixUtils.transformRect(paragraph.getTransformTo(null), paragraph.paintBounds);
      final touchPoint = paragraphOnScreen.center;
      expect(
        viewportOnScreen.contains(touchPoint),
        isTrue,
        reason:
            'Physical point $touchPoint inside displayed paragraph $paragraphOnScreen and viewport $viewportOnScreen; '
            'scroll before=$before, target=$to, actual=${scroll.pixels}',
      );
      // RenderBox positions are logical pixels. The root semantics
      // transform exported to Android is in device (physical) pixels.
      verifyTouch(middle, screenPoint: touchPoint * tester.view.devicePixelRatio);

      scroll.jumpTo(scroll.minScrollExtent);
      await pumpFrames(tester, 12);
      verifyTouch('Первый абзац ответа.');
      expect(tester.takeException(), isNull);
    } finally {
      // Dispose the platform's semantics handle before Flutter's invariant
      // check, which runs before the registered teardown callbacks.
      dispatcher.clearSemanticsEnabledTestValue();
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('14/18: a user link keeps the whole user paragraph and its own semantic tap action', (tester) async {
    await tester.pumpWidget(screen(const UserBubble(text: 'Прочитай https://example.org/ и напиши ответ.')));
    await pumpFrames(tester);
    final paragraph = node(tester, 'Прочитай https://example.org/ и напиши ответ.');
    final link = node(tester, 'https://example.org/');
    expect(paragraph.getSemanticsData().hasAction(ui.SemanticsAction.longPress), isTrue);
    expect(link.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(nodes(tester).any((node) => node.label == 'Прочитай ' || node.label == ' и напиши ответ.'), isFalse);
    expect(globalBounds(paragraph).overlaps(globalBounds(link)), isTrue);
  });
}
