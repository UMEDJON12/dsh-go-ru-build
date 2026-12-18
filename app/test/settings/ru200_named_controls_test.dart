import 'dart:ui' show CheckedState, SemanticsAction, Tristate;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/ui/access/access_widgets.dart';
import 'package:dsh_app/ui/bots/bot_details_page.dart';
import 'package:dsh_app/ui/bots/bot_mention.dart';
import 'package:dsh_app/ui/features/schedule_editor/schedule_pickers.dart';
import 'package:dsh_app/ui/phone/phone_widgets.dart' hide CheckRow;
import 'package:dsh_app/ui/providers/provider_widgets.dart';
import 'package:dsh_app/ui/settings/appearance/theme_studio_problems.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/ui/engine/engine_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  Widget app(Widget child) => MaterialApp(
    locale: AppLocale.ru,
    theme: buildLightTheme(),
    supportedLocales: L10n.supportedLocales,
    localizationsDelegates: L10n.localizationsDelegates,
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('engine status includes a direct screen-reader tap', (tester) async {
    var pressed = 0;
    const state = LocalRuntimeState(loaded: true);
    await tester.pumpWidget(app(EngineStatusChip(state: state, onTap: () => pressed++)));
    final label = appL10n.phoneEngineStatusSemantics(appL10n.commonThisPhone, EngineStatusView.of(state).label);
    final found = find.bySemanticsLabel(label);
    expect(found, findsOneWidget);
    final node = tester.getSemantics(found);
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(pressed, 1);
  });

  testWidgets('bot swatches are localized, selected and directly actionable', (tester) async {
    String? picked;
    await tester.pumpWidget(app(BotColorPicker(selected: 'cyan', onPick: (color) => picked = color)));
    expect(find.bySemanticsLabel('cyan'), findsNothing);
    final selected = tester.getSemantics(find.bySemanticsLabel('Бирюзовый'));
    expect(selected.getSemanticsData().flagsCollection.isSelected, Tristate.isTrue);
    final red = tester.getSemantics(find.bySemanticsLabel('Красный'));
    expect(red.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    red.owner!.performAction(red.id, SemanticsAction.tap);
    expect(picked, 'red');
  });

  testWidgets('mention shortcut is a single named activation', (tester) async {
    var count = 0;
    await tester.pumpWidget(app(MentionKey(onPressed: () => count++)));
    final control = find.bySemanticsLabel(appL10n.botsMentionMember);
    expect(control, findsOneWidget);
    final node = tester.getSemantics(control);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    expect(count, 1);
  });

  testWidgets('phone disclosure exposes state and no closed actions', (tester) async {
    await tester.pumpWidget(
      app(
        PhoneOptionsFold(
          title: 'Дополнительные параметры',
          children: [TextButton(onPressed: () {}, child: const Text('Действие'))],
        ),
      ),
    );
    final control = find.bySemanticsLabel('Дополнительные параметры');
    final node = tester.getSemantics(control);
    expect(node.getSemanticsData().flagsCollection.isExpanded, Tristate.isFalse);
    expect(find.bySemanticsLabel('Действие'), findsNothing);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(control).getSemanticsData().flagsCollection.isExpanded, Tristate.isTrue);
    expect(find.bySemanticsLabel('Действие'), findsOneWidget);
  });

  test('Russian theme validation keeps field name without raw English rules', () {
    final text = studioProblemText('theme.json palette.seed must use an unavailable format');
    expect(text, contains('Акцентный цвет'));
    expect(text, isNot(contains('unavailable format')));
  });

  testWidgets('permission choice combines explanation and checked state without duplicate stops', (tester) async {
    var presses = 0;
    await tester.pumpWidget(
      app(
        CheckRow(
          icon: Icons.notifications,
          title: 'Уведомления',
          lines: const [(text: 'Для сообщений', color: null)],
          selected: true,
          onTap: () => presses++,
        ),
      ),
    );
    final row = tester.getSemantics(find.bySemanticsLabel('Уведомления'));
    final data = row.getSemanticsData();
    expect(data.hint, 'Для сообщений');
    expect(data.flagsCollection.isChecked, CheckedState.isTrue);
    expect(find.bySemanticsLabel('Для сообщений'), findsNothing);
    row.owner!.performAction(row.id, SemanticsAction.tap);
    expect(presses, 1);
  });

  testWidgets('schedule choice speaks selected state and activates another option', (tester) async {
    int? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showChoiceSheet(
                context,
                title: 'Период',
                choices: const [Choice(1, 'День'), Choice(2, 'Неделя')],
                selected: 1,
              );
            },
            child: const Text('Открыть'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    final morning = tester.getSemantics(find.bySemanticsLabel('День'));
    final evening = tester.getSemantics(find.bySemanticsLabel('Неделя'));
    expect(morning.getSemanticsData().flagsCollection.isSelected, Tristate.isTrue);
    expect(evening.getSemanticsData().flagsCollection.isSelected, Tristate.isFalse);
    evening.owner!.performAction(evening.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(result, 2);
  });

  testWidgets('the previous error is not an accessibility stop while the next error fades in', (tester) async {
    Widget field(String error) => app(FormFieldBlock(label: 'Адрес сервера', error: error, child: const TextField()));
    await tester.pumpWidget(field('Первая ошибка'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Первая ошибка'), findsOneWidget);
    await tester.pumpWidget(field('Новая ошибка'));
    await tester.pump(const Duration(milliseconds: 20));
    // The old widget still paints but can no longer be focused.
    expect(find.text('Первая ошибка'), findsOneWidget);
    final spoken = tester.semantics.simulatedAccessibilityTraversal().map((node) => node.label).join('\n');
    expect(spoken, isNot(contains('Первая ошибка')));
    expect(spoken, contains('Новая ошибка'));
  });
}
