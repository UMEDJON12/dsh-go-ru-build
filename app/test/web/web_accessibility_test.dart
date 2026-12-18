import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/web/web_handle.dart';
import 'package:dsh_app/ui/web/web_view_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';

void main() {
  testWidgets('the web handle exposes one named, actionable button', (tester) async {
    var taps = 0;
    const label = 'Нативные функции';
    const tooltip = 'Вернуться к нативным функциям';
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        testApp(
          Scaffold(
            body: Center(
              child: WebMarkButton(size: 44, tooltip: tooltip, label: label, onTap: () => taps++),
            ),
          ),
        ),
      );

      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
      expect(find.bySemanticsLabel(tooltip), findsNothing);
      node.owner!.performAction(node.id, ui.SemanticsAction.tap);
      expect(taps, 1);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('renderer recovery announces the failure without reading a separator', (tester) async {
    const label = 'Страница закрылась';
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        testApp(
          Scaffold(
            body: RendererGone(label: label, onReopen: () {}),
          ),
        ),
      );

      final status = tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();
      expect(status.flagsCollection.isLiveRegion, isTrue);
      expect(status.flagsCollection.isHeader, isTrue);
      expect(find.bySemanticsLabel(' · '), findsNothing);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(appL10n.webReopen))
            .getSemanticsData()
            .hasAction(ui.SemanticsAction.tap),
        isTrue,
      );
    } finally {
      semantics.dispose();
    }
  });
}
