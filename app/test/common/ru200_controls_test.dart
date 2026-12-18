import 'dart:ui' show Tristate;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/common/brief_notice.dart';
import 'package:dsh_app/ui/common/empty_view.dart';
import 'package:dsh_app/ui/common/reader_icon_button.dart';
import 'package:dsh_app/ui/replay/replay_page.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: AppLocale.ru,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: buildLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true, accessibleNavigation: true),
          child: child!,
        ),
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<SemanticsNode> _read(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal().toList();
SemanticsNode _one(WidgetTester tester, String label) => _read(tester).singleWhere((v) => v.label == label);

void main() {
  testWidgets('Русское меню: переход, флажок и отключённая кнопка доступны отдельно и не дублируются', (tester) async {
    var opened = 0;
    var switched = false;
    await _show(
      tester,
      Column(
        children: [
          SettingsTile(
            title: 'Триггеры',
            onTap: () => opened++,
            trailingSemanticLabel: 'Включить триггеры',
            trailing: Switch(value: false, onChanged: (x) => switched = x),
          ),
          readerIconButton(tooltip: 'Обновить', icon: const Icon(Icons.refresh), onPressed: null),
        ],
      ),
    );
    final a = _one(tester, 'Триггеры').getSemanticsData();
    final b = _one(tester, 'Включить триггеры').getSemanticsData();
    final c = _one(tester, 'Обновить').getSemanticsData();
    expect(a.flagsCollection.isButton, isTrue);
    expect(a.hasAction(SemanticsAction.tap), isTrue);
    expect(b.flagsCollection.isToggled, Tristate.isFalse);
    expect(c.flagsCollection.isEnabled, Tristate.isFalse);
    expect(c.hasAction(SemanticsAction.tap), isFalse);
    tester.semantics.tap(find.semantics.byLabel('Включить триггеры'));
    await tester.pump();
    expect(switched, isTrue);
    expect(opened, 0);
    tester.semantics.tap(find.semantics.byLabel('Триггеры'));
    await tester.pump();
    expect(opened, 1);
  });
  testWidgets('Пустой список: заголовок объявлен, декоративный слой пропущен, действие остаётся', (tester) async {
    var retried = 0;
    await _show(
      tester,
      EmptyView(
        title: 'Список пуст',
        message: 'Проверьте соединение',
        art: Semantics(label: 'Декоративная рамка', child: SizedBox.square(dimension: 32)),
        actionLabel: 'Повторить',
        onAction: () => retried++,
      ),
    );
    final title = _one(tester, 'Список пуст').getSemanticsData();
    expect(title.flagsCollection.isHeader, isTrue);
    expect(title.flagsCollection.isLiveRegion, isTrue);
    expect(_read(tester).where((n) => n.label.contains('Декоративная')), isEmpty);
    expect(_one(tester, 'Проверьте соединение').label, isNotEmpty);
    tester.semantics.tap(find.semantics.byLabel('Повторить'));
    await tester.pump();
    expect(retried, 1);
  });
  testWidgets('Шкала истории озвучивает время, сохраняет шаг и не имеет второй остановки на таймере', (tester) async {
    final pos = ValueNotifier<double>(15000);
    addTearDown(pos.dispose);
    await _show(
      tester,
      ReplayHeader(
        title: 'Диалог',
        subtitle: 'Вчера',
        position: pos,
        duration: 60000,
        playing: false,
        speed: 1,
        onBack: () {},
        onToggle: () {},
        onSpeed: () {},
        onShowAll: () {},
        onSeekStart: () {},
        onSeek: (v) => pos.value = v,
        onSeekEnd: () {},
      ),
    );
    final slider = _one(tester, 'Позиция воспроизведения');
    final data = slider.getSemanticsData();
    expect(data.value, '0:15 / 1:00');
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    expect(_read(tester).where((n) => n.label.contains('0:15 / 1:00')), isEmpty);
    tester.semantics.increase(find.semantics.byLabel('Позиция воспроизведения'));
    await tester.pump();
    expect(pos.value, greaterThan(15000));
    expect(_one(tester, 'Позиция воспроизведения').getSemanticsData().value, isNot(data.value));
  });
  testWidgets('Быстрое подтверждение сохраняется для диктора и имеет только одну область объявления', (tester) async {
    await _show(
      tester,
      Builder(
        builder: (context) => readerIconButton(
          tooltip: 'Копировать',
          onPressed: () => showBriefNotice(context, 'Скопировано'),
          icon: const Icon(Icons.copy),
        ),
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Копировать'));
    await tester.pumpAndSettle();
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.duration, greaterThanOrEqualTo(const Duration(seconds: 5)));
    expect(_read(tester).where((n) => n.label.contains('Скопировано')), hasLength(1));
    expect(_read(tester).where((n) => n.flagsCollection.isLiveRegion), hasLength(1));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
