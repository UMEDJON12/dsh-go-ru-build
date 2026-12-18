// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_list.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, RenderParagraph, RenderViewport;
import 'package:flutter_test/flutter_test.dart';

import 'reader_regression_test.dart' show globalBounds, hitAt, nodes;
import 'support/harness.dart';
import 'support/sample_chat.dart';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));
  for (final mine in [false, true]) {
    testWidgets('edge reveal respects the chat anchor, insets and message identity (user: $mine)', (tester) async {
      usePhoneView(tester);
      mockClipboard(tester);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.semanticsEnabledTestValue = true;
      try {
        const address = 'https://t.me/c/1234567890/916';
        const marker = 'Отдельная ссылка';
        final text = [
          for (var i = 0; i < 32; i++) 'Абзац перед публикацией $i.',
          '$marker: $address',
          for (var i = 0; i < 32; i++) 'Абзац после публикации $i.',
        ].join('\n\n');
        final harness = ChatHarness(
          session: 's1',
          states: {
            's1': ChatState(
              loading: false,
              items: [user(1, mine ? text : 'Вопрос'), assistant(2, mine ? 'Ответ.' : text)],
            ),
          },
        );
        await tester.pumpWidget(
          testApp(
            const Scaffold(body: ChatList(sessionId: 's1', topInset: 48, bottomInset: 12)),
            overrides: harness.overrides,
          ),
        );
        await pumpFrames(tester, 12);
        final finder = find.byWidgetPredicate((w) => w is ReadingParagraph && w.span.toPlainText().contains(marker));
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        final viewport = RenderAbstractViewport.of(paragraph) as RenderViewport;
        final bounds = MatrixUtils.transformRect(viewport.getTransformTo(null), viewport.paintBounds);
        final chat = tester.getRect(find.byType(ChatList));
        expect(bounds.top, greaterThanOrEqualTo(chat.top + 48));
        expect(bounds.bottom, lessThanOrEqualTo(chat.bottom - 12 - 44));
        final position = viewport.offset as ScrollPosition;
        final start = paragraph.text.toPlainText(includeSemanticsLabels: false).indexOf(address);
        expect(start, isNonNegative);
        Rect glyph() {
          final box = paragraph
              .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + address.length))
              .firstWhere((b) => !b.toRect().isEmpty);
          return MatrixUtils.transformRect(paragraph.getTransformTo(null), box.toRect());
        }

        final dpr = tester.view.devicePixelRatio;
        for (final upper in [false, true]) {
          final line = glyph();
          final target = upper ? bounds.top - line.height / 2 : bounds.bottom - line.height / 2;
          position.jumpTo(position.pixels + line.top - target);
          await tester.pump();
          final link = nodes(tester)
              .singleWhere((n) => n.label == address && n.getSemanticsData().flagsCollection.isLink);
          final before = position.pixels;
          link.owner!.performAction(link.id, ui.SemanticsAction.showOnScreen);
          await pumpFrames(tester, 3);
          final current = nodes(tester).singleWhere((n) => n.id == link.id);
          final location = glyph();
          expect(location.top, greaterThanOrEqualTo(bounds.top - 0.5));
          expect(location.bottom, lessThanOrEqualTo(bounds.bottom + 0.5));
          expect((position.pixels - before).abs(), lessThan(bounds.height / 2));
          expect(globalBounds(current).contains(location.center * dpr), isTrue);
          expect(hitAt(link.owner!.rootSemanticsNode!, location.center * dpr)?.id, current.id);
          expect(tester.renderObject<RenderParagraph>(finder), same(paragraph));
          final visible = position.pixels;
          current.owner!.performAction(current.id, ui.SemanticsAction.showOnScreen);
          await tester.pump();
          expect(position.pixels, closeTo(visible, 0.5), reason: 'Already visible: no extra jump.');
        }
        expect(tester.takeException(), isNull);
      } finally {
        dispatcher.clearSemanticsEnabledTestValue();
      }
    }, variant: const TargetPlatformVariant({TargetPlatform.android}));
  }
}
