import 'dart:ui' as ui;

import 'package:dsh_app/l10n/gen/app_localizations.dart';
import 'package:dsh_app/ui/hive/hive_model_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('model chooser names its participant, exposes selection, and separates default from cancel', (
    tester,
  ) async {
    final calls = <String?>[];
    String? codex;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => Column(
              children: [
                HiveModelField(
                  agent: 'Codex',
                  caption: 'Модель',
                  current: codex,
                  options: const {'gpt-test': 'GPT Test'},
                  onSelected: (next) => setState(() {
                    codex = next;
                    calls.add(next);
                  }),
                ),
                const HiveModelField(
                  agent: 'Antigravity',
                  caption: 'Модель',
                  current: 'gemini-test',
                  currentLabel: 'Gemini Test',
                  options: {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    const initial = 'Codex, Модель: По умолчанию', chosen = 'Codex, Модель: GPT Test';
    final initialData = tester.getSemantics(find.bySemanticsLabel(initial)).getSemanticsData();
    expect(initialData.hasAction(ui.SemanticsAction.tap), isTrue);
    expect(initialData.hasFlag(ui.SemanticsFlag.isButton), isTrue);
    final unavailable = tester
        .getSemantics(find.bySemanticsLabel('Antigravity, Модель: Gemini Test'))
        .getSemanticsData();
    expect(unavailable.hasAction(ui.SemanticsAction.tap), isFalse);

    tester.semantics.tap(find.semantics.byLabel(initial));
    await tester.pumpAndSettle();
    final selectedDefault = tester.getSemantics(find.bySemanticsLabel('По умолчанию')).getSemanticsData();
    expect(selectedDefault.hasFlag(ui.SemanticsFlag.isSelected), isTrue);
    await tester.tap(find.text('GPT Test'));
    await tester.pumpAndSettle();
    expect(calls, ['gpt-test']);
    expect(find.bySemanticsLabel(chosen), findsOneWidget);

    tester.semantics.tap(find.semantics.byLabel(chosen));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(calls, ['gpt-test']);

    tester.semantics.tap(find.semantics.byLabel(chosen));
    await tester.pumpAndSettle();
    await tester.tap(find.text('По умолчанию'));
    await tester.pumpAndSettle();
    expect(calls, ['gpt-test', null]);
    expect(find.bySemanticsLabel(initial), findsOneWidget);
  });
}
