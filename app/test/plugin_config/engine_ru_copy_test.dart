import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:dsh_app/l10n/engine_display.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/engine_settings_state.dart';
import 'package:dsh_app/ui/engine_settings/namespace_copy.dart';
import 'package:dsh_app/ui/engine_settings/schema_fields.dart' show commonKeyLabels;
import 'package:dsh_app/ui/features/feature_format.dart';
import 'package:dsh_app/ui/plugins/config/plugin_config_page.dart';
import 'package:dsh_app/ui/plugins/plugin_inventory_page.dart';
import 'package:dsh_app/ui/theme/theme.dart' show buildLightTheme;
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../engine_settings/support.dart';
import 'plugin_config_memory.dart';
import 'support.dart';

const _terminals = '@deepseek-ai/dsh-experimental-terminal-bundle';
const _sessionSearch = '@deepseek-ai/dsh-experimental-session-search';
const _terminalNs = 'optional-tool-terminal';
const _searchNs = 'optional-tool-session-query';
const _background = 'Разрешить выполнение в фоне';
const _resultBytes = 'Предельный размер результата';
const _maxResults = 'Максимум результатов поиска';
const _searchTimeout = 'Время ожидания поиска';
final _russian = RegExp(r'[А-Яа-яЁё]');
final _han = RegExp(r'[\u3400-\u9fff]');

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('every module in the pinned 0.2.2-rc.1 manifests has Russian inventory copy', () {
    final fixture = jsonDecode(
      File('test/plugin_config/fixtures/engine_rc1_inventory.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final modules = (fixture['modules'] as List).cast<Map<String, dynamic>>();
    expect(fixture['engineVersion'], '0.2.2-rc.1');
    expect(modules, hasLength(261));
    final inventory = PluginInventory.fromJson({
      'entries': [
        for (final (i, m) in modules.indexed) {...m, 'entryId': 'include:inventory-$i', 'enabled': true},
      ],
      'agentPresets': [
        {
          'id': 'dsh-go-companion-full',
          'name': '伙伴·完整',
          'rows': [
            for (final (i, m) in modules.indexed) {...m, 'entryId': 'inventory-$i', 'enabled': true},
          ],
        },
      ],
    });
    final shown = inventoryItems(inventory, const []);
    for (final list in [shown.global, shown.presets['dsh-go-companion-full']!]) {
      expect(list, hasLength(modules.length));
      for (final (i, item) in list.indexed) {
        expect(item.title, matches(_russian), reason: item.moduleName);
        expect(item.description, matches(_russian), reason: item.moduleName);
        expect(item.title, isNot(matches(_han)), reason: item.moduleName);
        expect(item.description, isNot(matches(_han)), reason: item.moduleName);
        expect(item.moduleName, modules[i]['moduleName']);
      }
    }
    final pluginManagerTools = shown.global.firstWhere((i) => i.moduleName == '@deepseek-ai/dsh-plugin-manager/tools');
    expect(pluginManagerTools.title, 'Инструменты управления плагинами');
    expect(pluginManagerTools.matches(['управления', 'плагинами']), isTrue);
  });

  test('official bundles preserve package IDs and plugin-provided RU; third party copy is unmodified', () {
    const bundle = PluginBundle(
      name: _terminals,
      meta: PluginDisplayMeta(title: LocalizedText({'zh': '持久终端', 'en': 'Persistent terminals'})),
    );
    expect(bundle.presentedTitle(), 'Постоянные терминалы');
    expect(bundle.presentedSummary(), startsWith('Поддерживает работу процессов'));
    expect(bundle.presentedTitle('en'), 'Persistent terminals');
    expect(bundle.presentedTitle('zh-CN'), '持久终端');
    expect(bundle.name, _terminals);
    const explicit = LocalizedText({'ru-RU': 'Официальный русский перевод'});
    expect(engineModuleTitle(bundle.name, explicit, 'ru'), 'Официальный русский перевод');
    expect(engineModuleTitle('@community/dsh-tool-terminal', const LocalizedText({'zh': '我的插件'}), 'ru'), '我的插件');
    expect(engineModuleTitle('@community/dsh-tool-terminal', null, 'ru'), isNull);
  });

  test('real runtime terminal metadata cannot erase the Bash and PowerShell distinction', () {
    const module = '@deepseek-ai/dsh-terminal-bash';
    const title = LocalizedText({'ru': 'Серверная часть Persistent Shell', 'en': 'Persistent Shell backend'});
    expect(engineModuleTitle(module, title, 'ru', rowId: 'optional-terminal-bash'), 'Терминал Bash');
    expect(engineModuleTitle(module, title, 'ru', rowId: 'optional-terminal-pwsh'), 'Терминал PowerShell');
    expect(engineModuleTitle(module, title, 'en', rowId: 'optional-terminal-pwsh'), 'Persistent Shell backend');
  });

  test('an exact Russian plugin variant wins; the schema fallback is translated without changing keys', () {
    const variant = LocalizedText({'ru': 'Погода', 'RU_ru': 'Прогноз погоды', 'en': 'Weather'});
    expect(engineModuleTitle('@community/weather', variant, 'ru-RU'), 'Прогноз погоды');
    expect(engineModuleTitle('@community/weather', variant, 'ru'), 'Погода');
    expect(engineModuleTitle('@community/weather', variant, 'en'), 'Weather');
    expect(commonKeyLabels['apiKey'], 'API-ключ');
    AppLocale.use(AppLocale.en);
    expect(commonKeyLabels['apiKey'], 'API Key');
  });

  test('companion and diagnostics names agree in settings and the preset inventory', () {
    const cases = [
      ('dsh-go-companion', '伙伴', 'Спутник'),
      ('dsh-go-companion-full', '伙伴·完整', 'Спутник: полный режим'),
      ('dsh-go-diagnostics', 'Diagnostics', 'Диагностика'),
    ];
    for (final (id, original, title) in cases) {
      final info = AgentPresetInfo(id: id, name: original);
      expect(agentPresetName(info), title);
      expect(agentPresetDescription(info), matches(_russian));
      expect(presetLabel(PresetPlugins(id: id, name: original)), title);
      expect(
        presetLabel(PresetPlugins(id: id, name: original, isDefault: true)),
        appL10n.pluginsDefaultPresetName(title),
      );
    }
    const custom = AgentPresetInfo(id: 'my-team', name: '伙伴', description: 'Personal preset');
    expect(agentPresetName(custom), '伙伴');
    expect(agentPresetDescription(custom), 'Personal preset');
  });

  test('official field labels attach without rewriting schemas, defaults or machine choices', () {
    final exact = jsonDecode(
      File('test/plugin_config/fixtures/engine_rc1_schema_keys.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final MapEntry(:key, :value) in exact.entries) {
      final translated = namespaceCopy[key]!;
      for (final name in value as List) {
        final field = translated[name]!;
        expect(field.label, matches(_russian), reason: '$key.$name');
        expect(field.label, isNot(matches(_han)), reason: '$key.$name');
      }
    }
    expect(copyOf(_terminalNs, ['enableRunInBackground']).label, _background);
    expect(copyOf(_terminalNs, ['maxResultBytes']).label, _resultBytes);
    expect(copyOf(_searchNs, ['maxSearchResults']).label, _maxResults);
    expect(copyOf(_searchNs, ['searchTimeoutMs']).label, _searchTimeout);
    expect(copyOf('optional-session-query-sqlite', ['openAt']).choices.keys, ['startup', 'first-search', 'never']);
    expect(copyOf('vendor-unrelated', ['enableRunInBackground']).label, isNull);
    AppLocale.use(AppLocale.en);
    expect(copyOf(_terminalNs, ['enableRunInBackground']).label, isNull);
  });

  testWidgets('production inventory row presents a Russian title and reachable details', (tester) async {
    const module = '@deepseek-ai/dsh-tool-fs';
    final inventory = PluginInventory(
      entries: [const PluginInventoryEntry(entryId: 'include:tool-fs', moduleName: module, enabled: true)],
    );
    final item = inventoryItems(inventory, const []).global.single;
    await tester.pumpWidget(
      ProviderScope(
        overrides: engineOverrides(DshClient.withCarrier(FakeSettingsHost())),
        child: MaterialApp(
          theme: buildLightTheme(),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: AppLocale.supported,
          locale: AppLocale.ru,
          home: Scaffold(
            body: ListView(children: [InventoryRow(item: item)]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final data = tester.getSemantics(find.byType(InventoryRow)).getSemanticsData();
    expect(data.label, contains('Инструменты чтения и записи файлов'));
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hint, item.description);
    expect(find.text(item.description!), findsOneWidget);
    await tester.tap(find.byType(InventoryRow));
    await flush(tester);
    expect(find.byType(InventorySheet), findsOneWidget);
    expect(find.descendant(of: find.byType(InventorySheet), matching: find.text(item.description!)), findsOneWidget);
  });

  for (final (ns, owner, module, schema, names) in [
    (
      _terminalNs,
      _terminals,
      '@deepseek-ai/dsh-tool-terminal',
      fields({'enableRunInBackground': boolean(def: true), 'maxResultBytes': natural(def: 262144, min: 64)}),
      [_background, _resultBytes],
    ),
    (
      _searchNs,
      _sessionSearch,
      '@deepseek-ai/dsh-tool-session-query',
      fields({'maxSearchResults': natural(def: 100, min: 1), 'searchTimeoutMs': natural(def: 30000, min: 1)}),
      [_maxResults, _searchTimeout],
    ),
  ]) {
    testWidgets('production $ns form uses Russian labels, with the engine keys untouched', (tester) async {
      final host = FakeSettingsHost()
        ..bundles = [
          {
            'name': owner,
            'official': true,
            'availability': 'installation',
            'enabled': true,
            'optional': true,
            'rows': [
              {'rowId': ns, 'moduleName': module},
            ],
          },
        ];
      final api = MemoryPluginConfigApi([MemoryPluginEntry(ns: ns, schema: schema, owner: 'optional', bundle: owner)]);
      await pumpConfigPage(tester, PluginConfigPage(ns: ns), api, host: host, height: 1100);
      for (final label in names) {
        expect(find.text(label), findsOneWidget);
      }
      expect(api.entries[ns]!.user, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
