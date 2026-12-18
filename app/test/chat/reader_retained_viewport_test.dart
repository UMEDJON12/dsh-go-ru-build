// SPDX-License-Identifier: AGPL-3.0-only
//
// Distinguish the painted glyph positions from what the Android bridge sees:
// use the former as touch input, not the centre of a possibly stale node.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_list.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, RenderParagraph, RenderViewport;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_regression_test.dart' show activate, globalBounds, hitAt, nodes;
import 'support/harness.dart';
import 'support/sample_chat.dart';

const _post = 'https://t.me/c/1234567890/820';
const _first = 'Three (2016)';
const _title = 'Открыть публикацию';
const _firstLabel = '1. $_first $_title';
const _nested = 'https://t.me/c/1234567890/821';

String _reply({bool single = false}) {
  final separator = single ? '  \n' : '\n\n';
  return [
    if (!single) '### Фильмы',
    for (var i = 0; i < 48; i++) 'Длинная строка перед ссылками номер $i.',
    if (single)
      '$_first [$_title]($_post)'
    else
      '1. $_first [$_title]($_post)\n'
          '   1. Подробнее $_nested\n'
          '   2. Вторая [ссылка](https://t.me/c/1234567890/822)\n'
          '2. Другой фильм с `кодом` и текстом.',
    for (var i = 0; i < 48; i++) 'Длинная строка после ссылок номер $i.',
    if (!single) '```dart\nprint(42);\n```',
  ].join(separator);
}

Rect _paintedLink(RenderParagraph paragraph, String label) {
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final start = text.indexOf(label);
  expect(start, isNonNegative);
  final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + label.length));
  expect(boxes, isNotEmpty);
  final first = boxes.firstWhere((box) => !box.toRect().isEmpty);
  return MatrixUtils.transformRect(paragraph.getTransformTo(null), first.toRect());
}

RenderParagraph _paragraph(WidgetTester tester, String part) {
  final target = find.byWidgetPredicate(
    (widget) => widget is ReadingParagraph && widget.span.toPlainText().contains(part),
    description: 'retained reading paragraph containing $part',
  );
  expect(target, findsOneWidget);
  return tester.renderObject<RenderParagraph>(target);
}

Future<void> _place(WidgetTester tester, RenderParagraph paragraph, String label, double targetY) async {
  final viewport = RenderAbstractViewport.of(paragraph) as RenderViewport;
  final position = viewport.offset as ScrollPosition;
  final y = _paintedLink(paragraph, label).top;
  final top = viewport.localToGlobal(Offset.zero).dy;
  final target = position.pixels + y - top - targetY;
  expect(target, inExclusiveRange(position.minScrollExtent, position.maxScrollExtent));
  position.jumpTo(target);
  await tester.pump();
  expect(_paintedLink(paragraph, label).top, closeTo(top + targetY, 0.5));
}

SemanticsNode _assertReadable(WidgetTester tester, RenderParagraph paragraph, String label) {
  final glyph = _paintedLink(paragraph, label);
  final dpr = tester.view.devicePixelRatio;
  final physical = glyph.center * dpr;
  final traversal = nodes(tester);
  final matches = traversal.where((n) => n.label == label && n.getSemanticsData().flagsCollection.isLink).toList();
  final trace = 'retained link $label, painted=$glyph, physical=$physical, dpr=$dpr';
  expect(matches, hasLength(1), reason: 'Swipe must find a single visible link: $trace');
  final link = matches.single;
  expect(link.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  for (SemanticsNode? node = link; node != null; node = node.parent) {
    final area = globalBounds(node);
    expect(node.getSemanticsData().flagsCollection.isHidden, isFalse, reason: 'Hidden ancestor in $trace');
    expect(area.contains(physical), isTrue, reason: 'Stale ancestor rect $area clips $trace');
  }
  expect(globalBounds(link).height, greaterThanOrEqualTo(glyph.height * dpr - 1), reason: 'Thin link: $trace');
  expect(hitAt(link.owner!.rootSemanticsNode!, physical)?.id, link.id, reason: 'Explore by Touch misses $trace');
  return link;
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  for (final mode in ['history', 'stream', 'single']) {
    testWidgets('retained viewport: $mode, first pass, thin edge to full link without recycling', (tester) async {
      usePhoneView(tester);
      mockClipboard(tester);
      final launched = <String>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'launch') launched.add((call.arguments as Map)['url'] as String);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.semanticsEnabledTestValue = true;
      try {
        final stream = mode == 'stream';
        final single = mode == 'single';
        final source = _reply(single: single);
        final prompt = user(1, 'Список фильмов');
        ChatState state(String tail, {bool live = false}) => ChatState(
          loading: false,
          running: live,
          items: [
            prompt,
            assistant(2, source + tail, rowKey: 'retained', streaming: live),
          ],
        );
        final harness = ChatHarness(
          session: 's1',
          states: {'s1': state('', live: stream)},
        );
        await tester.pumpWidget(
          testApp(
            mode == 'history'
                ? const ChatScreen()
                : const Scaffold(body: ChatList(sessionId: 's1', topInset: 48, bottomInset: 12)),
            overrides: harness.overrides,
          ),
        );
        await pumpFrames(tester, 12);
        final first = _paragraph(tester, _first);
        final viewport = RenderAbstractViewport.of(first) as RenderViewport;
        final position = viewport.offset as ScrollPosition;
        final height = viewport.size.height;
        // A single connected row spans far above and below both positions.
        // This is the exact case missed by tests jumping from the tail to the
        // centre or using a scroll view tall enough to show the entire reply.
        await _place(tester, first, _title, height - 1);
        await _place(tester, first, _title, height * 0.4);
        expect(_paragraph(tester, _first), same(first));
        final link = _assertReadable(tester, first, _title);
        final savedId = link.id;
        if (!single) {
          final labels = nodes(tester).map((n) => n.label);
          expect(labels, containsAllInOrder([_firstLabel, _title, _nested]));
          final item = nodes(tester).singleWhere((n) => n.label == _firstLabel);
          expect(
            globalBounds(item).height,
            closeTo(first.size.height * tester.view.devicePixelRatio, 1),
            reason: 'The full numbered paragraph, not the one-pixel edge strip, must be exported.',
          );
          final nested = _paragraph(tester, _nested);
          final bare = _assertReadable(tester, nested, _nested);
          activate(bare);
        }
        activate(link);
        await tester.pump();
        expect(launched, [if (!single) _nested, _post]);
        await _place(tester, first, _title, height * 0.6);
        expect(_assertReadable(tester, first, _title).id, savedId);
        if (stream) {
          final offset = position.pixels;
          final controller = harness.controllers['s1']!;
          for (final live in [true, false]) {
            controller.emit(state('\n\nЕщё один абзац.', live: live));
            await pumpFrames(tester, 4);
            expect(position.pixels, closeTo(offset, 0.5), reason: 'No passive jump while reading.');
            expect(_paragraph(tester, _first), same(first));
            expect(_assertReadable(tester, first, _title).id, savedId);
          }
        }
        expect(tester.takeException(), isNull);
      } finally {
        dispatcher.clearSemanticsEnabledTestValue();
      }
    }, variant: const TargetPlatformVariant({TargetPlatform.android}));
  }
}
