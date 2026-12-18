import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/workshop/workshop_widgets.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/workshop/workshop_models.dart';
import 'package:dsh_app/workshop/workshop_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  testWidgets('a Russian workshop card has one named button and still opens details', (tester) async {
    final semantic = tester.ensureSemantics();
    try {
      final meta = workshopMeta(kind: 'theme')..['title'] = {'zh': '纸面', 'en': 'Paper'};
      final item = WorkshopItemState(entry: WorkshopEntry.fromJson(workshopEntryJson(metadata: meta)));
      var opened = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: AppLocale.ru,
            theme: buildLightTheme(),
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: L10n.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(
                height: 255,
                width: 260,
                child: WorkshopGridCard(item: item, previewHeight: 120, onTap: () => opened++),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final finder = find.bySemanticsLabel(RegExp('^Paper.*Темы'));
      expect(finder, findsOneWidget);
      final node = tester.getSemantics(finder);
      expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
      node.owner!.performAction(node.id, ui.SemanticsAction.tap);
      expect(opened, 1);
      expect(find.bySemanticsLabel('Paper'), findsNothing);
    } finally {
      semantic.dispose();
    }
  });
}
