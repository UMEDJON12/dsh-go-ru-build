import 'dart:ui' show Tristate;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/performance/performance_state.dart';
import 'package:dsh_app/runtime/background_net.dart';
import 'package:dsh_app/runtime/background_protection.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/access_state.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/features_state.dart';
import 'package:dsh_app/state/header_schedule_state.dart';
import 'package:dsh_app/state/locale_state.dart';
import 'package:dsh_app/state/phone_state.dart';
import 'package:dsh_app/state/session_detail_state.dart';
import 'package:dsh_app/state/session_modes.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/access/access_text.dart';
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/engine/engine_screen.dart';
import 'package:dsh_app/ui/features/permission_page.dart';
import 'package:dsh_app/ui/plugins/config/plugin_config_page.dart';
import 'package:dsh_app/ui/session/conversation_overview.dart';
import 'package:dsh_app/ui/settings/background_guide_page.dart';
import 'package:dsh_app/ui/settings/interface_page.dart';
import 'package:dsh_app/ui/settings/performance_page.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:dsh_app/ui/settings/system_access_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart' show DshClient;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../access/support.dart' show FakeAccessDriver, offPhone, readingsWith;
import '../chat/support/harness.dart' show ChatHarness;
import '../engine_settings/support.dart' as engine;
import '../plugin_config/plugin_config_memory.dart';
import '../plugin_config/support.dart' as plugin;
import '../shell/golden_harness.dart' show FakeConnection, FakeRuntime, FakeSettings;

final ru = lookupL10n(AppLocale.ru);

class _FixedPhone extends PhoneController {
  @override
  PhoneState build() => const PhoneState(loaded: true, policies: PhonePolicies(confirmMode: PhoneConfirmMode.ask));
}

class _FixedPanels extends SessionPanelsController {
  _FixedPanels(super.sessionId);

  @override
  SessionPanels build() => SessionPanels.empty;
}

List<Override> get _quiet => [
  localConnectionProvider.overrideWith(FakeConnection.new),
  activeConnectionProvider.overrideWithValue(const AsyncData(null)),
];

Future<void> mountPage(
  WidgetTester tester,
  Widget page, {
  List<Override> overrides = const [],
  bool animations = false,
  double height = 4200,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(390, height);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [operatingSystemProvider.overrideWithValue('android'), ...overrides],
      child: MaterialApp(
        theme: buildLightTheme(),
        locale: AppLocale.ru,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: !animations),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await engine.flush(tester);
}

List<SemanticsNode> spoken(WidgetTester tester) => tester.semantics
    .simulatedAccessibilityTraversal()
    .where((node) => node.getSemanticsData().label.isNotEmpty)
    .toList();

Matcher node(
  String title, {
  String? includes,
  bool heading = false,
  bool toggle = false,
  bool? selected,
  bool tap = false,
  bool? expanded,
}) => predicate<SemanticsNode>((node) {
  final data = node.getSemanticsData();
  return (data.label == title || data.label.startsWith('$title\n')) &&
      (includes == null || '${data.label} ${data.value} ${data.hint}'.contains(includes)) &&
      (!heading || data.flagsCollection.isHeader) &&
      (!toggle || data.flagsCollection.isToggled != Tristate.none) &&
      (selected == null || data.flagsCollection.isSelected == (selected ? Tristate.isTrue : Tristate.isFalse)) &&
      (expanded == null || data.flagsCollection.isExpanded == (expanded ? Tristate.isTrue : Tristate.isFalse)) &&
      (!tap || data.hasAction(SemanticsAction.tap));
}, 'отдельный узел для «$title»');

Future<void> fixture(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: buildLightTheme(),
    home: Scaffold(body: ListView(children: [child])),
  ),
);

void main() {
  late AppLanguage previousLanguage;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    previousLanguage = AppLanguageController.initial;
    AppLanguageController.initial = AppLanguage.ru;
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() {
    AppLanguageController.initial = previousLanguage;
    AppLocale.use(AppLocale.zhCN);
  });

  testWidgets('одна карточка не склеивает заголовок, переключатель, действие и факты', (tester) async {
    await fixture(
      tester,
      SettingsSection(
        title: 'Информация',
        children: [
          SettingsSwitchTile(title: 'Режим плана', value: true, onChanged: (_) {}),
          SettingsTile(title: 'Что показывать', subtitle: 'Плагины', onTap: () {}),
          const InfoRow(label: 'Версия', value: 'DSH v0.2.2'),
        ],
      ),
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node('Информация', heading: true),
        node('Режим плана', toggle: true, tap: true),
        node('Что показывать', includes: 'Плагины', tap: true),
        node('Версия', includes: 'DSH v0.2.2'),
      ]),
    );
  });

  testWidgets('после действия информационные строки сохраняют отдельные узлы', (tester) async {
    await fixture(
      tester,
      ListPageCard(
        title: 'Информация',
        children: [
          ListPageRow(title: 'Разрешения', onTap: () {}),
          const ListPageRow(title: 'Пресеты агента', value: 'Помощник'),
          const ListPageRow(title: 'Хост', value: 'Этот телефон'),
          const ListPageRow(title: 'Версия', value: 'DSH v0.2.2'),
        ],
      ),
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node('Информация', heading: true),
        node('Разрешения', tap: true),
        node('Пресеты агента', includes: 'Помощник'),
        node('Хост', includes: 'Этот телефон'),
        node('Версия', includes: 'DSH v0.2.2'),
      ]),
    );
  });

  testWidgets('заголовок, четыре варианта размера и справка оглашаются по очереди', (tester) async {
    await fixture(
      tester,
      SettingsSection(
        children: [
          SettingsSegmentTile<int>(
            title: 'Размер текста в чате',
            segments: const [
              PillSegment(0, 'Маленький'),
              PillSegment(1, 'Стандартный'),
              PillSegment(2, 'Большой'),
              PillSegment(3, 'Очень большой'),
            ],
            selected: 1,
            subtitle: 'Настройка размера только для чата',
            onChanged: (_) {},
          ),
        ],
      ),
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node('Размер текста в чате', heading: true),
        node('Маленький', selected: false, tap: true),
        node('Стандартный', selected: true, tap: true),
        node('Большой', selected: false, tap: true),
        node('Очень большой', selected: false, tap: true),
        node('Настройка размера только для чата'),
      ]),
    );
  });

  testWidgets('длинное значение не вытесняет заголовок на узком экране', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(310, 650);
    addTearDown(tester.view.reset);
    const description = 'Длинное значение на русском языке не закрывает основное название настройки';
    await fixture(
      tester,
      SettingsSection(
        children: [
          SettingsTile(
            icon: Icons.settings,
            title: 'Подтверждение управления',
            value: const Text(description),
            onTap: () {},
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(spoken(tester), contains(node('Подтверждение управления', includes: description, tap: true)));
  });

  testWidgets('01 Информация: после режима плана идут пресет, хост и версия', (tester) async {
    final harness = ChatHarness(
      session: 's1',
      connected: false,
      runtime: () => FakeRuntime(
        const LocalRuntimeState(
          loaded: true,
          status: RuntimeStatus(phase: RuntimePhase.installed, dshVersion: '0.2.2'),
        ),
      ),
      extra: [
        sessionModesProvider.overrideWith((ref, id) => const SessionModes(plan: true, agentPreset: 'local-work')),
        sessionSchedulesProvider.overrideWith((ref, id) async => const []),
        sessionPanelsProvider.overrideWith2(_FixedPanels.new),
        jobsProvider.overrideWith((ref, id) => Stream.value(const [])),
      ],
    );
    await mountPage(
      tester,
      const Scaffold(body: ConversationOverview(sessionId: 's1')),
      overrides: harness.overrides,
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.hubSessionPlanMode, toggle: true, tap: true),
        node(ru.catalogAgentPresets, includes: 'local-work'),
        node(ru.shellPanelHost, includes: ru.commonThisPhone),
        node(ru.commonVersion, includes: 'DSH v0.2.2'),
      ]),
    );
  });

  testWidgets('02 Разрешения: подтверждение после переключателя доступа к файлам', (tester) async {
    await mountPage(
      tester,
      const PermissionPage(),
      overrides: [..._quiet, phoneProvider.overrideWith(_FixedPhone.new)],
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.hubSettingsPhoneFiles, toggle: true, tap: true),
        node(ru.hubPermissionPhoneConfirm, includes: ru.phoneConfirmAsk, tap: true),
      ]),
    );
  });

  for (final language in [false, true]) {
    testWidgets(language ? '06 Общие: заголовок Язык до его вариантов' : '03 Оформление: четыре размера текста', (
      tester,
    ) async {
      await mountPage(
        tester,
        const SettingsScreen(),
        overrides: [
          ..._quiet,
          localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true))),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
        height: 3400,
      );
      if (language) {
        expect(spoken(tester), containsAllInOrder([
          node(ru.hubSettingsInterface),
          node(Spots.language.title(ru), tap: true),
        ]));
        await tester.tap(find.byKey(const ValueKey('settings-language')));
        await engine.flush(tester);
        await tester.pumpAndSettle();
      }
      expect(
        spoken(tester),
        containsAllInOrder(
          language
              ? [
                  node(ru.localeTitle, heading: true),
                  node(ru.localeSystem, selected: false, tap: true),
                  node(ru.localeRu, selected: true, tap: true),
                ]
              : [
                  node(ru.hubSettingsChatTextSize, heading: true),
                  node(ru.stateSizeSmall, selected: false, tap: true),
                  node(ru.stateSizeStandard, selected: true, tap: true),
                  node(ru.stateSizeLarge, selected: false, tap: true),
                  node(ru.stateSizeExtraLarge, selected: false, tap: true),
                ],
        ),
      );
    });
  }

  testWidgets('04 Интерфейс: выбор быстрых действий следует после переключателя свайпа', (tester) async {
    await mountPage(tester, const InterfacePage(), overrides: _quiet);
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.hubQuickPanelSwipe, toggle: true),
        node(ru.hubQuickPanelItems, includes: ru.catalogPlugins, tap: true),
      ]),
    );
  });

  testWidgets('05 Интерфейс: отправка и отображение в веб-версии разбиты на узлы', (tester) async {
    final client = DshClient.withCarrier(engine.FakeSettingsHost());
    addTearDown(client.close);
    await mountPage(
      tester,
      const InterfacePage(),
      height: 6400,
      overrides: [localConnectionProvider.overrideWith(FakeConnection.new), ...engine.engineOverrides(client)],
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.engineGeneralWebDisplay, heading: true),
        node(ru.engineGeneralCollapseTiming, heading: true),
        node(ru.engineGeneralOnCompletion, selected: true, tap: true),
        node(ru.engineGeneralOnNewMessage, selected: false, tap: true),
        node(ru.engineGeneralWebOnlyHint),
        node(ru.engineGeneralWebSending, heading: true),
        node(ru.engineGeneralBusySend, heading: true),
        node(ru.engineGeneralQueueSend, selected: true, tap: true),
        node(ru.engineGeneralSteerSend, selected: false, tap: true),
        node(ru.engineGeneralWebOnlyHint),
      ]),
    );
  });

  testWidgets('05, 07 Производительность: частота, эффекты и раскрытие параметров анимаций', (tester) async {
    await mountPage(
      tester,
      const PerformancePage(),
      animations: true,
      overrides: [
        ..._quiet,
        localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true))),
        performanceDefaultsProvider.overrideWithValue(
          const PerformanceDefaults(
            lightweight: false,
            blur: true,
            reduceMotion: false,
            fluidMotion: true,
            progressiveBlur: true,
            textShimmer: true,
            dynamicToolbar: true,
            petEnabled: true,
            autoStartLocal: true,
            recommendRemote: false,
          ),
        ),
      ],
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.performanceRefresh, heading: true),
        node(ru.performanceAuto, selected: true, tap: true),
        node(ru.performanceRefreshMax, selected: false, tap: true),
        node(ru.performanceRefreshSystem, selected: false, tap: true),
        node(ru.performanceRefreshHint),
        node(ru.performanceEffects, heading: true),
        node(ru.performanceFluid, toggle: true),
        node(ru.performanceMotionDetails, includes: '3/4', expanded: false, tap: true),
      ]),
    );
    final disclosure = find.semantics.byLabel(RegExp('^${RegExp.escape(ru.performanceMotionDetails)}(\n|\$)'));
    tester.semantics.tap(disclosure);
    await engine.settle(tester);
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.performanceMotionDetails, expanded: true, tap: true),
        node(Spots.progressiveBlur.title(ru), toggle: true),
        node(Spots.textShimmer.title(ru), toggle: true),
        node(Spots.textScramble.title(ru), toggle: true),
        node(Spots.dynamicToolbar.title(ru), toggle: true),
      ]),
    );
  });

  testWidgets('08 Работа в фоне: состояние после защиты геолокацией', (tester) async {
    await mountPage(
      tester,
      const BackgroundGuidePage(),
      overrides: [
        ..._quiet,
        localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true))),
        backgroundProtectionProvider.overrideWith((ref) async => const BackgroundProtection(supported: true)),
        backgroundSettingsProvider.overrideWith((ref) async => const BackgroundSettingsInfo(vendor: 'xiaomi')),
      ],
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.androidBackgroundProtectionTitle, heading: true),
        node(ru.backgroundProtectionLocation, toggle: true),
        node(ru.backgroundProtectionStatus, includes: ru.backgroundProtectionOff),
      ]),
    );
  });

  testWidgets('09 Работа в фоне: марки и раскрытые инструкции разделены', (tester) async {
    await mountPage(
      tester,
      const BackgroundGuidePage(),
      overrides: [
        ..._quiet,
        backgroundProtectionProvider.overrideWith((ref) async => null),
        backgroundSettingsProvider.overrideWith(
          (ref) async => const BackgroundSettingsInfo(vendor: 'xiaomi', label: 'DSH Go RU'),
        ),
      ],
    );
    tester.semantics.tap(find.semantics.byLabel(ru.brandVivoOs));
    await engine.settle(tester);
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.pluginsOtherBrands, heading: true),
        node(ru.brandVivoOs, expanded: true, tap: true),
        node(ru.pluginsVivoBatteryPath('DSH Go RU')),
        node(ru.pluginsVivoBatteryStep),
        node(ru.brandHuaweiOs, expanded: false, tap: true),
        node(ru.brandOppoOs, expanded: false, tap: true),
        node(ru.brandSamsungOs, expanded: false, tap: true),
      ]),
    );
  });

  for (final (no, feature, count) in [(10, AccessFeature.phone, 3), (11, AccessFeature.background, 4)]) {
    testWidgets('$no Системные разрешения: ${feature.name}, $count самостоятельных строки', (tester) async {
      const vendor = 'xiaomi';
      final driver = FakeAccessDriver(readingsWith(offPhone, vendor: vendor));
      await mountPage(
        tester,
        const SystemAccessPage(),
        overrides: [..._quiet, accessDriverProvider.overrideWithValue(driver)],
      );
      final items = accessItemsFor(feature, vendor);
      expect(items, hasLength(count));
      expect(
        spoken(tester),
        containsAllInOrder([
          node(feature.title(ru), heading: true),
          for (final item in items) node(item.title(ru, vendor: vendor), tap: true),
        ]),
      );
    });
  }

  testWidgets('12 Локальный движок: файловый менеджер и карточки после режима обслуживания', (tester) async {
    await mountPage(
      tester,
      const EngineScreen(),
      overrides: [
        ..._quiet,
        localRuntimeProvider.overrideWith(
          () => FakeRuntime(
            const LocalRuntimeState(
              loaded: true,
              status: RuntimeStatus(phase: RuntimePhase.installed, dshVersion: '0.2.2', safShareAvailable: true),
            ),
          ),
        ),
        localRuntimeLogsProvider.overrideWithBuild((ref, notifier) => const []),
      ],
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node(ru.fileSharingRootMaintenanceTitle, toggle: true, tap: true),
        node(ru.fileSharingOpenFilesTitle, tap: true),
        node(ru.workspaceRecoveryTitle, heading: true),
        node(ru.workspaceRecoveryEnable, tap: true),
        node(ru.phoneEngineReset, tap: true),
      ]),
    );
  });

  testWidgets('13 Постоянные терминалы: размер доступен после фонового переключателя', (tester) async {
    const ns = 'optional-tool-terminal';
    const bundle = '@deepseek-ai/dsh-experimental-terminal-bundle';
    final host = engine.FakeSettingsHost()
      ..bundles = [
        {
          'name': bundle,
          'official': true,
          'availability': 'installation',
          'enabled': true,
          'optional': true,
          'rows': [
            {'rowId': ns, 'moduleName': '@deepseek-ai/dsh-tool-terminal'},
          ],
        },
      ];
    final api = MemoryPluginConfigApi([
      MemoryPluginEntry(
        ns: ns,
        owner: 'optional',
        bundle: bundle,
        schema: plugin.fields({
          'enableRunInBackground': plugin.boolean(def: true, zh: '后台运行', en: 'Enable run in background'),
          'maxResultBytes': plugin.natural(def: 262144, zh: '结果字节数上限', en: 'Max result bytes'),
        }),
        base: {'enableRunInBackground': true, 'maxResultBytes': 262144},
      ),
    ]);
    await mountPage(
      tester,
      const PluginConfigPage(ns: ns),
      overrides: [
        localConnectionProvider.overrideWith(FakeConnection.new),
        ...plugin.configOverrides(api, host: host),
      ],
    );
    expect(
      spoken(tester),
      containsAllInOrder([
        node('Разрешить выполнение в фоне', toggle: true, tap: true),
        node('Предельный размер результата', includes: '256', tap: true),
      ]),
    );
  });
}
