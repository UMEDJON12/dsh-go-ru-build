import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:dsh_app/l10n/engine_component_copy_ru.dart';
import 'package:dsh_app/l10n/engine_display.dart';
import 'package:dsh_app/l10n/engine_stock_ru.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/engine_settings_state.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_reply.dart';
import 'package:dsh_app/ui/chat/widgets/turn_footnote.dart';
import 'package:dsh_app/ui/common/usage_privacy_notice.dart';
import 'package:dsh_app/ui/plugins/plugin_inventory_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/usage/usage_net.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/run_info_fixture.dart';
import '../engine_settings/support.dart';

// A projection of concrete package and Android overlay manifests, not a
// snapshot of an individual user's enabled plugins or Loader state.
Map<String, Object?> _profile({bool current = false}) {
  final raw = jsonDecode(
    File(
      current
          ? 'test/plugin_config/fixtures/engine_030_rc2_ru_profile.json'
          : 'test/plugin_config/fixtures/engine_rc1_ru_profile.json',
    ).readAsStringSync(),
  ) as Map<String, dynamic>;
  final rows = (raw['rows'] as Map).cast<String, String>();
  return {
    'entries': [
      for (final MapEntry(key: id, value: module) in rows.entries)
        {
          'entryId': id == 'include' ? id : 'include:$id',
          'moduleName': module,
          'enabled': id != 'session-log-deepseek',
          if (id != 'session-log-deepseek') 'fiberPhase': 'active',
          'meta': {
            'title': {'en': module, 'ru': ?engineStockRu[module]?.title},
            'description': {'en': 'English fallback', 'ru': ?engineStockRu[module]?.description},
          },
        },
    ],
  };
}

Widget _app(Widget page) => MaterialApp(
  theme: buildLightTheme(),
  locale: AppLocale.ru,
  localizationsDelegates: L10n.localizationsDelegates,
  supportedLocales: AppLocale.supported,
  home: page,
);

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('all stock module titles and descriptions resolve to the reviewed Russian copy', () {
    expect(engineComponentCopyRu, hasLength(335));
    expect(engineStockRu, hasLength(296));
    for (final MapEntry(key: module, value: copy) in engineComponentCopyRu.entries) {
      final stock = engineStockRu[module];
      final title = LocalizedText({'en': 'English title', 'ru': ?stock?.title});
      final description = LocalizedText({'en': 'English description', 'ru': ?stock?.description});
      expect(engineModuleTitle(module, title, 'ru-RU'), copy.title, reason: module);
      expect(engineModuleDescription(module, description, 'ru'), copy.description, reason: module);
      expect(engineModuleTitle(module, title, 'en'), 'English title');
      expect(engineModuleDescription(module, description, 'en'), 'English description');
    }
    const module = '@deepseek-ai/dsh-client-ui-input-trigger';
    const revised = LocalizedText({'ru': 'Свой перевод', 'ru-RU': 'Свой перевод для региона'});
    expect(engineModuleTitle(module, revised, 'ru'), 'Свой перевод');
    expect(engineModuleDescription(module, revised, 'ru-RU'), 'Свой перевод для региона');
    final original = LocalizedText({'ru': engineStockRu[module]!.title!});
    expect(engineModuleTitle('@community/example', original, 'ru'), original.values['ru']);
    expect(engineModuleTitle('@community/example', null, 'ru'), isNull);
  });

  test('0.3.0-rc.2 stock profile: 255 localized entries, eight distinct presets and stable wire IDs', () {
    final inventory = PluginInventory.fromJson(_profile(current: true));
    final items = inventoryItems(inventory, const []).global;
    expect(items, hasLength(255));
    expect(items.map((item) => item.moduleName).toSet(), hasLength(247));
    for (final (i, item) in items.indexed) {
      expect(item.moduleName, inventory.entries[i].moduleName);
      expect(item.entryId, inventory.entries[i].entryId);
      for (final field in [item.title, item.description]) {
        expect(field, matches(RegExp(r'[А-Яа-яЁё]')), reason: item.moduleName);
        expect(field, isNot(matches(RegExp(r'[\u3400-\u9fff]'))), reason: item.moduleName);
      }
    }
    final presets = items.where((item) => item.moduleName == '@deepseek-ai/dsh-agent-preset');
    expect(presets.map((item) => item.title).toSet(), hasLength(8));
    expect(presets.map((item) => item.description).toSet(), hasLength(8));
    expect(items.singleWhere((item) => item.rowId == 'preset-chat').title, 'Чат');
    expect(items.singleWhere((item) => item.rowId == 'session-log-deepseek').status, InventoryStatus.off);
  });

  test('all 213 rows retain identity; all seven preset rows and both terminal backends are distinct', () {
    final inventory = PluginInventory.fromJson(_profile());
    final items = inventoryItems(inventory, const []).global;
    expect(items, hasLength(213));
    expect(items.map((item) => item.moduleName).toSet(), hasLength(205));
    for (final (i, item) in items.indexed) {
      expect(item.moduleName, inventory.entries[i].moduleName);
      expect(item.entryId, inventory.entries[i].entryId);
      expect(item.system, isFalse, reason: item.rowId);
      for (final field in [item.title, item.description]) {
        expect(field, matches(RegExp(r'[А-Яа-яЁё]')), reason: item.moduleName);
        expect(field, isNot(matches(RegExp(r'[\u3400-\u9fff]'))), reason: item.moduleName);
      }
    }
    final presets = items.where((item) => item.moduleName == '@deepseek-ai/dsh-agent-preset');
    expect(presets.map((item) => item.title).toSet(), hasLength(7));
    expect(presets.map((item) => item.description).toSet(), hasLength(7));
    final byId = {for (final item in items) item.rowId: item};
    expect(byId['optional-terminal-bash']!.title, 'Терминал Bash');
    expect(byId['optional-terminal-pwsh']!.title, 'Терминал PowerShell');
    expect(byId['dsh-app-phone-skills']!.title, 'Навыки телефона');
    expect(byId['dsh-app-auth']!.title, 'Вход через подписку');
    expect(byId['session-log-deepseek']!.status, InventoryStatus.off);
    expect(byId['otel']!.title, contains('OpenTelemetry'));
    expect(byId['ui-trajectory']!.title, 'Журнал выполнения');
  });

  testWidgets('plugin inventory: Russian search, full semantic copy, accessible details and raw identifier', (
    tester,
  ) async {
    final fake = FakeSettingsHost()
      ..inventory = _profile()
      ..bundles = [];
    await tester.pumpWidget(
      ProviderScope(overrides: engineOverrides(DshClient.withCarrier(fake)), child: _app(const PluginInventoryPage())),
    );
    await flush(tester);
    expect(find.textContaining('213 компонентов'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'подсказки при вводе');
    await settle(tester);
    const module = '@deepseek-ai/dsh-client-ui-input-trigger';
    final copy = engineComponentCopyRu[module]!;
    final row = find.byType(InventoryRow);
    expect(row, findsOneWidget);
    expect(find.text(copy.title), findsOneWidget);
    expect(find.text(engineStockRu[module]!.title!), findsNothing);
    final node = tester.getSemantics(row);
    final data = node.getSemanticsData();
    expect(data.label, contains(copy.title));
    expect(data.hint, copy.description);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await flush(tester);
    final sheet = find.byType(InventorySheet);
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text(copy.description)), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text(module)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Russian button, free-text and form replies survive restoring a chat under a different locale', () {
    final cases = [
      DshUiReply.choice(['Первый', 'Второй'], title: 'Выбор', freetext: 'Свой ответ'),
      DshUiReply.choice([], freetext: 'Только текст'),
      DshUiReply.confirm(true),
      DshUiReply.confirm(false),
      DshUiReply.confirm(true, label: 'Продолжить'),
      DshUiReply.confirm(false, label: 'Не сейчас'),
      DshUiReply.form([('Название', 'Мой проект'), ('Цена', '5,00')]),
    ];
    final texts = [for (final item in cases) item.text];
    for (final locale in AppLocale.supported) {
      AppLocale.use(locale);
      for (final (i, text) in texts.indexed) {
        expect(parseDshUiReply(text), cases[i], reason: text);
      }
    }
    expect(parseDshUiReply('Выбор: Обычное сообщение'), isNull);
    expect(parseDshUiReply('$dshUiReplyMarker\nОтмена не нужна')!.kind, DshUiReplyKind.other);
    expect(parseDshUiReply('$dshUiReplyMarker\nSelect: B')!.value, 'B');
    expect(parseDshUiReply('$dshUiReplyMarker\n确认')!.kind, DshUiReplyKind.confirm);
  });

  test('Russian intervals, confirmations, dates, token footnotes and setup names retain their meaning', () {
    final ru = appL10n;
    for (final n in [1, 2, 5, 11, 21, 31, 101, 111]) {
      for (final text in [
        ru.featuresCronEveryMinutes(n),
        ru.featuresCronHoursEveryMinutes('10', n),
        ru.featuresCronEveryHours(n),
        ru.featuresRuleIntervalMinutes(n),
        ru.featuresRuleIntervalHours(n),
        ru.featuresRuleIntervalSeconds(n),
        ru.botsTruncatedItems(n),
        ru.tavernDeleteFromTitle(n),
        ru.remoteForumNotificationLikes('Автор', n),
        ru.remoteForumNotificationLikedPosts('Автор', n),
        ru.pluginsEnabledCount(n),
      ]) {
        expect(text, contains('$n'), reason: text);
      }
    }
    expect(ru.featuresRuleIntervalMinutes(21), 'Каждую 21 минуту');
    expect(ru.tavernDeleteFromTitle(21), 'Удалить 21 сообщение?');
    expect(ru.commonMonthDay('5', 24), '24 мая');
    expect(ru.accessRestrictedTap, contains('DSH Управление телефоном'));
    expect(ru.accessRestrictedBack, contains('DSH Управление телефоном'));
    expect(ru.companionAssistantChooseHint, contains('DSH Go Компаньон'));
    expect(ru.remoteSshPasswordRequired, contains('приватный ключ'));
    expect(ru.stateProviderUrlRequired, contains(ru.engineFieldBaseUrl));
    expect(ru.readerTokenTotal('1K'), 'Токенов: 1K');
    final footnote = TurnFootnote.variants(runInfoState(finished: true).turns.single).first;
    expect(footnote, contains('Токенов: 80.1K'));
    expect(footnote, isNot(contains(' tokens')));
  });

  testWidgets('Android privacy notice does not claim analytics are sent when reporting is disabled', (tester) async {
    final prior = UsageBuild.reportsAllowed;
    addTearDown(() => UsageBuild.reportsAllowed = prior);
    UsageBuild.reportsAllowed = false;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showUsagePrivacyNotice(context, platform: 'android'),
              child: Text(appL10n.shellUsagePrivacyNotice),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('usage-privacy-notice'));
    final notice = find.text(appL10n.shellUsagePrivacyAndroidNoReports);
    await tester.scrollUntilVisible(
      notice,
      180,
      scrollable: find.descendant(of: panel, matching: find.byType(Scrollable)).first,
    );
    expect(notice, findsOneWidget);
    expect(appL10n.shellUsagePrivacyAndroidNoReports, contains('Google ML Kit'));
    expect(find.text(appL10n.shellUsagePrivacyStats), findsNothing);
    expect(find.text(appL10n.shellUsagePrivacyAndroid), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
