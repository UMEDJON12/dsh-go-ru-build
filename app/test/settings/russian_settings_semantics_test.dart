import 'dart:ui' show SemanticsAction, Tristate;

import 'package:dsh_app/ui/common/sheet_title_bar.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:dsh_app/ui/providers/provider_widgets.dart' show FormFieldBlock;
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a settings switch announces one Russian label and keeps its toggle action', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      var current = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SettingsSwitchTile(
                title: 'Уведомления',
                subtitle: 'Сообщать о новых ответах',
                value: current,
                onChanged: (next) => setState(() => current = next),
              ),
            ),
          ),
        ),
      );
      final finder = find.bySemanticsLabel('Уведомления');
      expect(finder, findsOneWidget);
      final node = tester.getSemantics(finder);
      final data = node.getSemanticsData();
      expect(data.hint, 'Сообщать о новых ответах');
      expect(data.flagsCollection.isToggled, isNot(Tristate.none));
      expect(data.flagsCollection.isToggled, Tristate.isFalse);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(find.semantics.byLabel('Уведомления'));
      await tester.pumpAndSettle();
      expect(current, isTrue);
      expect(tester.getSemantics(finder).getSemanticsData().flagsCollection.isToggled, Tristate.isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a sheet icon has one Russian label and one actionable node', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          home: Scaffold(
            body: SheetIconButton(icon: Icons.close, tooltip: 'Закрыть', onPressed: () {}),
          ),
        ),
      );
      final finder = find.bySemanticsLabel('Закрыть');
      expect(finder, findsOneWidget);
      expect(tester.getSemantics(finder).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    } finally {
      handle.dispose();
    }
  });
  testWidgets('a provider text field retains its editing role when given a label', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          home: const Scaffold(
            body: FormFieldBlock(label: 'Имя поставщика', child: TextField()),
          ),
        ),
      );
      final finder = find.bySemanticsLabel('Имя поставщика');
      expect(finder, findsOneWidget);
      expect(tester.getSemantics(finder).getSemanticsData().flagsCollection.isTextField, isTrue);
    } finally {
      handle.dispose();
    }
  });
}
