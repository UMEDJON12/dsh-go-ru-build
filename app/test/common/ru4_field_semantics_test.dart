// Activate the real editors and the rising plugin strip by semantic action.
// No microphone, network, clipboard read or provider credentials are needed.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/tavern/tavern_interact.dart';
import 'package:dsh_app/tavern/tavern_preview.dart';
import 'package:dsh_app/tavern/tavern_provider.dart';
import 'package:dsh_app/tavern/tavern_settings.dart';
import 'package:dsh_app/ui/features/schedule_editor/schedule_draft.dart';
import 'package:dsh_app/ui/features/schedule_editor/schedule_editor_page.dart';
import 'package:dsh_app/ui/plugins/native/composer_strip.dart';
import 'package:dsh_app/ui/plugins/native/rise_reveal.dart';
import 'package:dsh_app/ui/tavern/tavern_interact_view.dart';
import 'package:dsh_app/ui/tavern/tavern_message_edit_page.dart';
import 'package:dsh_app/ui/tavern/tavern_settings_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ru = lookupL10n(AppLocale.ru);

Future<void> _mount(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: AppLocale.ru,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: buildLightTheme(),
        home: Scaffold(body: Center(child: child)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(accessibleNavigation: true, disableAnimations: false),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// A selectable prompt itself has the text-field flag, but is not the answer.
SemanticsFinder _editor(String label) => find.semantics.byPredicate(
  (node) =>
      !node.isMergedIntoParent && node.getSemanticsData().flagsCollection.isTextField && node.label.contains(label),
);

Future<void> _write(WidgetTester tester, String label, String value) async {
  final node = _editor(label).evaluate().single;
  expect(node.label, contains(label));
  expect(node.rect.height, greaterThan(8));
  expect(node.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
  expect(node.getSemanticsData().hasAction(ui.SemanticsAction.setText), isTrue);
  tester.semantics.setText(_editor(label), value);
  await tester.pump();
  expect(tester.testTextInput.isVisible, isFalse);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('unfocused schedule interval keeps the real numeric filter, limit and disabled state', (tester) async {
    final controller = TextEditingController(text: '3');
    addTearDown(controller.dispose);
    final values = <int>[];
    Widget row(bool enabled) => IntervalRow(
      controller: controller,
      unit: IntervalUnit.minute,
      enabled: enabled,
      onValue: values.add,
      onUnit: (_) {},
    );
    await _mount(tester, row(true));
    await _write(tester, _ru.featuresRepeatInterval, '1a23\n45');
    expect(controller.text, '1234');
    expect(values, [1234]);
    await _mount(tester, row(false));
    final data = _editor(_ru.featuresRepeatInterval).evaluate().single.getSemanticsData();
    expect(data.hasAction(ui.SemanticsAction.paste), isFalse);
    expect(data.hasAction(ui.SemanticsAction.setText), isFalse);
    expect(values, [1234]);
  });

  testWidgets('Tavern keeps compact painted size marks but speaks the full size, value and selection', (tester) async {
    final tavern = PreviewTavern(tick: Duration.zero);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [tavernProvider.overrideWith((ref) => tavern)],
        child: MaterialApp(
          locale: AppLocale.ru,
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: L10n.localizationsDelegates,
          theme: buildLightTheme(),
          home: const TavernSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('tavern-text-size'));
    await tester.scrollUntilVisible(row, 240, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    final labels = ['Маленький, 14', 'Стандартный, 15', 'Большой, 16', 'Очень большой, 18'];
    final marks = ['S', 'M', 'L', 'XL'];
    for (final (i, label) in labels.indexed) {
      expect(find.descendant(of: row, matching: find.text(marks[i])), findsOneWidget);
      final node = tester.semantics.simulatedAccessibilityTraversal().singleWhere(
        (n) => n.label == 'Размер текста, $label',
      );
      final data = node.getSemanticsData();
      expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isSelected, i == 1 ? ui.Tristate.isTrue : ui.Tristate.isFalse);
      expect(node.rect.height, greaterThan(12));
      if (i == 3) node.owner!.performAction(node.id, ui.SemanticsAction.tap);
    }
    await tester.pumpAndSettle();
    final selected = tester.semantics.simulatedAccessibilityTraversal().singleWhere(
      (n) => n.label == 'Размер текста, Очень большой, 18',
    );
    expect(selected.getSemanticsData().flagsCollection.isSelected, ui.Tristate.isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(TavernSettingsController.textSizeKey), 18);
  });

  testWidgets('a Tavern input dialog accepts a draft without answering until confirmed', (tester) async {
    TavernInteractAnswer? result;
    await _mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showTavernInteract(context, TavernInteractKind.input, {'text': 'Имя?', 'rows': 1});
          },
          child: const Text('Открыть'),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await _write(tester, _ru.chatCustomAnswerHint, 'Ан\nна');
    expect(result, isNull);
    tester.semantics.tap(find.semantics.byLabel(_ru.commonConfirm));
    await tester.pumpAndSettle();
    expect(result?.status, TavernInteractStatus.submitted);
    expect(result?.text, 'Анна');
  });

  testWidgets('the Tavern editor preserves multiline input and only returns it on Save', (tester) async {
    String? result;
    await _mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.of(context).push(TavernMessageEditPage.route(speaker: 'Мира', text: 'Текст'));
          },
          child: const Text('Открыть'),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await _write(tester, _ru.tavernEditMessage, 'Первая\nВторая');
    expect(result, isNull);
    tester.semantics.tap(find.semantics.byLabel(_ru.commonSave));
    await tester.pumpAndSettle();
    expect(result, 'Первая\nВторая');
  });

  testWidgets('the sinking plugin strip cannot be explored or reactivated beneath the composer', (tester) async {
    var open = true;
    var hits = 0;
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) => RiseReveal(
          open: open,
          child: ComposerStrip(
            package: 'test',
            title: 'Тест',
            text: 'Готово',
            onTap: () => update(() {
              hits++;
              open = false;
            }),
          ),
        ),
      ),
    );
    final strip = find.semantics.byLabel('Тест Готово');
    expect(strip.evaluate().single.rect.height, greaterThan(8));
    tester.semantics.tap(strip);
    await tester.pump();
    expect(strip, findsNothing);
    await tester.pumpAndSettle();
    expect(hits, 1);
  });
}
