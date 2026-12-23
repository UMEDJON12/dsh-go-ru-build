// These are real screens and routes. Only the engine, catalog, OS and network
// are fixtures. Dispatch actions on Flutter's accessibility tree, never by
// tapping coordinates. Run with and without the Russian release defines.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/locale_state.dart';
import 'package:dsh_app/state/quick_panel_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart';
import 'adaptive/support.dart';

const _trace = bool.fromEnvironment('DSH_RU_TRACE_SEMANTICS');
List<SemanticsNode> _read(WidgetTester tester, String when) {
  final nodes = tester.semantics.simulatedAccessibilityTraversal().toList();
  // MergeSemantics collects title and value only in getSemanticsData();
  // the bare parent label before platform serialization can be empty.
  for (final n in nodes) {
    final data = n.getSemanticsData();
    final interactive = data.hasAction(SemanticsAction.tap) || data.hasAction(SemanticsAction.longPress);
    if (_trace) {
      debugPrint(
        [
          when,
          n.id,
          if (interactive) 'tap',
          if (data.flagsCollection.isButton) 'button',
          data.label,
          if (data.hint.isNotEmpty) data.hint,
        ].join(' | '),
      );
    }
    if ((interactive || data.flagsCollection.isButton) && !data.flagsCollection.isTextField) {
      expect(data.label.trim(), isNotEmpty, reason: 'Безымянная кнопка: $when, $n');
      // Saved titles in this upstream fixture are authored by the user in
      // Chinese. They must stay intact; scan only the app's own surrounding UI.
      var caption = data.label;
      for (final session in sampleSessions()) {
        final title = session.title;
        if (title != null && title.isNotEmpty) caption = caption.replaceAll(title, '');
      }
      expect(caption.contains(RegExp(r'[\u4e00-\u9fff]')), isFalse, reason: 'Не локализовано: ${data.label}');
    }
  }
  return nodes;
}

Future<void> _activate(WidgetTester tester, List<SemanticsNode> nodes, String label) async {
  final named = nodes
      .where((e) => e.getSemanticsData().label == label && e.getSemanticsData().hasAction(SemanticsAction.tap))
      .toList();
  expect(named, hasLength(1), reason: '$label ← ${nodes.map((n) => n.getSemanticsData().label).join(' | ')}');
  final n = named.single;
  n.owner!.performAction(n.id, SemanticsAction.tap);
  await pumpFrames(tester, 10);
}

Future<void> _home(
  WidgetTester tester, {
  String? session,
  bool enabled = true,
  bool reader = true,
  double width = 390,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({QuickPanelController.swipeKey: enabled});
  useWindow(tester, Size(width, 844));
  mockClipboard(tester);
  final prior = AppLocale.current;
  AppLocale.use(AppLocale.ru);
  addTearDown(() => AppLocale.use(prior));
  await tester.pumpWidget(
    ProviderScope(
      overrides: homeOverrides(session: session, chat: (_) => const ChatState(loading: false)),
      child: MaterialApp(
        locale: AppLocale.ru,
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        theme: buildLightTheme(),
        builder: (ctx, w) => MediaQuery(
          data: MediaQuery.of(ctx)
              .copyWith(accessibleNavigation: reader, disableAnimations: true, textScaler: TextScaler.linear(scale)),
          child: w!,
        ),
        home: HomeShell(chatBuilder: (openDrawer) => ChatScreen(onOpenDrawer: openDrawer, backdrop: false)),
      ),
    ),
  );
  await pumpFrames(tester, 8);
}

void main() {
  setUp(freezeClocks);
  tearDown(thawClocks);
  testWidgets('Чат → Быстрый доступ → Настройки: только семантическими действиями', (t) async {
    await _home(t);
    final home = _read(t, 'Главная');
    final quick = home.singleWhere((n) => n.getSemanticsData().label == 'Быстрый доступ');
    expect(quick.flagsCollection.isButton, isTrue);
    await _activate(t, home, 'Быстрый доступ');
    final panel = _read(t, 'Быстрый доступ');
    expect(panel.where((n) => n.getSemanticsData().label == 'Чаты'), isEmpty);
    await _activate(t, panel, 'Настройки');
    expect(find.byType(SettingsScreen), findsOneWidget);
    _read(t, 'Настройки');
    await t.binding.handlePopRoute();
    await pumpFrames(t, 10);
    _read(t, 'Возврат');
  });
  testWidgets('Настройки: все страницы можно пройти прокруткой скринридера, выбор языка озвучен', (t) async {
    final saved = AppLanguageController.initial;
    AppLanguageController.initial = AppLanguage.ru;
    addTearDown(() => AppLanguageController.initial = saved);
    await _home(t, width: 320, scale: 1.5);
    await _activate(t, _read(t, 'Чат'), 'Быстрый доступ');
    await _activate(t, _read(t, 'Быстрый доступ'), 'Настройки');
    expect(find.byType(SettingsScreen), findsOneWidget);

    final switches = <String>{};
    final ru = appL10n;
    final languages = {ru.localeRu, ru.localeEn, ru.localeZh, ru.localeSystem,
                       ru.localeJa, ru.localeEs, ru.localeKo};
    var exactSizeReached = false;
    var reachedEnd = false;
    var scrolled = false;
    for (var page = 0; page < 18; page++) {
      final nodes = _read(t, 'Страница настроек №$page');
      final scrollable = <SemanticsNode>[];
      // Platform traversal omits containers which are not individual focus
      // stops. The screen reader dispatches scroll on that stop's viewport.
      for (final item in nodes) {
        SemanticsNode? parent = item;
        while (parent != null) {
          if (parent.getSemanticsData().hasAction(SemanticsAction.scrollUp)) {
            if (!scrollable.contains(parent)) scrollable.add(parent);
            break;
          }
          parent = parent.parent;
        }
        final data = item.getSemanticsData();
        if (data.label == 'Точный размер текста\n16') {
          expect(data.flagsCollection.isButton, isTrue);
          expect(data.hasAction(SemanticsAction.tap), isTrue);
          exactSizeReached = true;
        }
        if (switches.isEmpty && data.label.split('\n').first == ru.localeTitle &&
            data.hasAction(SemanticsAction.tap)) {
          item.owner!.performAction(item.id, SemanticsAction.tap);
          await pumpFrames(t, 12);
          // The sheet now includes endonyms such as English and 한국어.
          final options = t.semantics.simulatedAccessibilityTraversal().toList();
          for (final option in options) {
            final entry = option.getSemanticsData();
            if (!languages.contains(entry.label) || !entry.hasAction(SemanticsAction.tap)) continue;
            expect(entry.flagsCollection.isButton, isTrue);
            expect(entry.flagsCollection.isSelected,
                entry.label == ru.localeRu ? ui.Tristate.isTrue : ui.Tristate.isFalse);
            expect(switches.add(entry.label), isTrue);
          }
          await _activate(t, options, ru.localeRu);
          expect(_read(t, 'Возврат к настройкам').any((n) =>
              n.getSemanticsData().label.split('\n').first == ru.localeTitle), isTrue);
        }
      }
      if (scrollable.isEmpty) {
        reachedEnd = true;
        break;
      }
      scrollable.sort((a, b) => b.rect.height.compareTo(a.rect.height));
      final list = scrollable.first;
      list.owner!.performAction(list.id, SemanticsAction.scrollUp);
      scrolled = true;
      await pumpFrames(t, 7);
    }
    expect(scrolled, isTrue, reason: 'Тест прошёл дальше первой страницы');
    expect(reachedEnd, isTrue, reason: 'Прокрутка не зациклилась');
    expect(switches, equals(languages));
    expect(exactSizeReached, isTrue, reason: 'Роль, название, значение и нажатие на одном узле');
    expect(t.takeException(), isNull);
  });

  testWidgets('Панели чата: можно открыть и закрыть, фон не перехватывает навигацию', (t) async {
    await _home(t, session: 's1', width: 360);
    final dialog = _read(t, 'Диалог');
    expect(dialog.any((n) => n.getSemanticsData().label.contains(sampleSessions().first.title!)), isTrue);
    await _activate(t, dialog, 'Быстрый доступ');
    final pane = _read(t, 'Панель чата');
    expect(pane.where((n) => n.getSemanticsData().label == 'Плагины'), hasLength(1));
    expect(pane.any((n) => n.getSemanticsData().label.contains('Нет данных')), isTrue);
    await _activate(t, pane, 'Плагины этого чата');
    final plugins = _read(t, 'Плагины беседы');
    expect(plugins.where((n) => n.getSemanticsData().label == 'Плагины'), hasLength(1));
    expect(plugins.any((n) => n.getSemanticsData().label.contains('пока нет панелей')), isTrue);
    await _activate(t, plugins, 'Информация о чате');
    await _activate(t, _read(t, 'Снова сведения'), 'Закрыть');
    await _activate(t, _read(t, 'Снова чат'), 'Чаты');
    final menu = _read(t, 'История чатов');
    expect(menu.where((n) => n.getSemanticsData().label == 'Быстрый доступ'), isEmpty);
    await _activate(t, menu, 'Закрыть');
    expect(_read(t, 'Снова диалог').where((n) => n.getSemanticsData().label == 'Быстрый доступ'), hasLength(1));
  });
  testWidgets('Компактный экран и крупный текст: новая кнопка доступна', (t) async {
    await _home(t, width: 320, scale: 1.5);
    await _activate(t, _read(t, 'Узкий экран'), 'Быстрый доступ');
    await _activate(t, _read(t, 'Узкая панель'), 'Закрыть');
  });
  testWidgets('Отключённая панель не имеет активного узла', (t) async {
    await _home(t, enabled: false);
    expect(_read(t, 'Отключено').where((n) => n.getSemanticsData().label == 'Быстрый доступ'), isEmpty);
  });
  testWidgets('Обычный режим не теряет место на панели чата', (t) async {
    await _home(t, reader: false);
    expect(find.byKey(const ValueKey('chat-quick-panel-key')), findsNothing);
  });
}
