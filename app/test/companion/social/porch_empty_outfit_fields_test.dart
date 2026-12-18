import 'dart:ui' as ui;

import 'package:dsh_app/companion/social/social_models.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/companion/social/outfit_card.dart';
import 'package:dsh_app/ui/companion/social/porch_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../chat/support/harness.dart';
import 'social_fakes.dart';

void main() {
  Future<void> openEditor(WidgetTester tester, String label) async {
    final field = find.text(label).first;
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> saveEdit(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, appL10n.porchEditDone).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('outfit tags are one named 48 dp action and noneditable in a neighbour card', (tester) async {
    final edits = <OutfitField>[];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: OutfitCard(card: sampleMyCard, onEdit: edits.add),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final purpose = appL10n.porchEditTags;
    target() => tester.semantics.simulatedAccessibilityTraversal().where((node) {
      final data = node.getSemanticsData();
      return !node.isMergedIntoParent && data.label.startsWith(purpose) && data.hasAction(ui.SemanticsAction.tap);
    });
    expect(target(), hasLength(1));
    final n = target().single;
    expect(n.getSemanticsData().label, contains(sampleMyCard.tags.first));
    expect(n.rect.height, greaterThanOrEqualTo(48));
    expect(n.rect.width, greaterThanOrEqualTo(48));
    n.owner!.performAction(n.id, ui.SemanticsAction.tap);
    expect(edits, [OutfitField.tags]);
    await tester.pumpWidget(testApp(Scaffold(body: OutfitCard(card: sampleMyCard))));
    await tester.pump(const Duration(milliseconds: 500));
    expect(target(), isEmpty);
  });

  for (final field in ['tags', 'greeting']) {
    testWidgets('an empty $field can be edited again from its placeholder', (tester) async {
      final tags = field == 'tags';
      final social = FakeSocialController(sampleSocialState());
      await tester.pumpWidget(
        testApp(
          const Scaffold(body: PorchPage(herName: '鲸鱼娘')),
          overrides: [
            companionSocialProvider.overrideWith(() => social),
            oceanPulseProvider.overrideWith((ref) => Stream.value(const OceanPulse(online: 3, today: 12))),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      await openEditor(tester, tags ? sampleMyCard.tags.first : '“${sampleMyCard.greetingLine}”');
      await tester.enterText(find.byType(TextField).last, '');
      await saveEdit(tester);
      expect(social.calls.where((call) => call == 'publish'), hasLength(1));
      if (tags) {
        expect(social.state.card!.tags, isEmpty);
      } else {
        expect(social.state.card!.greetingLine, isEmpty);
      }

      final placeholder = tags ? appL10n.porchEditTags : appL10n.porchEditGreeting;
      expect(find.text(placeholder), findsOneWidget);
      await openEditor(tester, placeholder);
      expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
      final replacement = tags ? '编织' : '欢迎来喝茶。';
      await tester.enterText(find.byType(TextField).last, replacement);
      await saveEdit(tester);
      expect(social.calls.where((call) => call == 'publish'), hasLength(2));
      if (tags) {
        expect(social.state.card!.tags, [replacement]);
      } else {
        expect(social.state.card!.greetingLine, replacement);
      }
    });
  }
}
