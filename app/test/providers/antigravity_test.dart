import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/links/launcher_entries.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/models_state.dart';
import 'package:dsh_app/ui/providers/antigravity_controller.dart';
import 'package:dsh_app/ui/providers/antigravity_page.dart';
import 'package:dsh_app/ui/providers/providers_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const channel = MethodChannel('dsh/antigravity');
const _codec = StandardMethodCodec();

class _Host extends ActiveHostController {
  _Host(this.local);
  final bool local;
  @override
  HostRef build() => local ? HostRef.local : const HostRef.ssh('elsewhere');
}

class _Probe {
  final calls = <String>[];
  Map<String, Object> status = {'state': 'off'};
  Object? id;
  final pending = Completer<Map<String, Object>>();
  Completer<Map<String, Object>>? quotaPending;
  bool badInput = false;
  String? submitted;
  Future<Object?> call(MethodCall c) async {
    final args = c.arguments as Map;
    if (c.method == 'run') {
      id = args['id'];
      final action = args['action'] as String;
      calls.add(action);
      switch (action) {
        case 'status':
          return status;
        case 'disconnect':
          return {'state': 'off', 'notice': 'disconnected'};
        case 'quota':
          if (quotaPending != null) return quotaPending!.future;
          return {
            'state': 'connected',
            'rows': [
              {
                'window': 'five',
                'remaining': 25,
                'reset': DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch,
              },
              {'window': 'weekly', 'remaining': 0.5},
            ],
          };
        default:
          return pending.future;
      }
    }
    calls.add(c.method);
    if (c.method == 'cancel') {
      final quota = quotaPending;
      if (calls.contains('quota') && quota != null && !quota.isCompleted) {
        quota.complete({'error': 'cancelled'});
      } else if (!pending.isCompleted) {
        pending.complete({'error': 'cancelled'});
      }
    }
    if (c.method == 'answer') {
      submitted = args['value'] as String;
      if (!badInput) pending.complete({'state': 'connected', 'notice': 'ready'});
    }
    if (c.method == 'shortcut') return 'installed';
    return true;
  }

  Future<void> phase(String value, {int? override}) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      _codec.encodeMethodCall(MethodCall('phase', {'phase': value, 'id': override ?? id})),
      (_) {},
    );
  }
}

Future<_Probe> _pump(
  WidgetTester t, {
  Widget home = const ProvidersPage(),
  bool local = true,
  bool dark = false,
  int width = 390,
  double zoom = 1,
  Map<String, Object>? status,
  Future<ModelCatalog?> Function()? catalog,
}) async {
  final probe = _Probe();
  if (status != null) probe.status = status;
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  bus.setMockMethodCallHandler(channel, probe.call);
  addTearDown(() => bus.setMockMethodCallHandler(channel, null));
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width.toDouble(), 1800);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        ...providerOverrides(sampleBackend(isLocal: local)),
        operatingSystemProvider.overrideWithValue('android'),
        activeHostProvider.overrideWith(() => _Host(local)),
        modelCatalogProvider.overrideWith((_) async => catalog == null ? null : await catalog()),
      ],
      child: MaterialApp(
        locale: AppLocale.ru,
        supportedLocales: AppLocale.supported,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: dark ? buildDarkTheme() : buildLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(accessibleNavigation: true, disableAnimations: true, textScaler: TextScaler.linear(zoom)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await settle(t);
  return probe;
}

SemanticsFinder node(String label, {bool tap = false}) => find.semantics.byPredicate((s) {
  final data = s.getSemanticsData();
  return !s.isMergedIntoParent && data.label.contains(label) && (!tap || data.hasAction(ui.SemanticsAction.tap));
});
Future<void> activate(WidgetTester t, String label) async {
  final target = node(label, tap: true);
  expect(target, findsOne, reason: label);
  final n = target.evaluate().single;
  expect(n.rect.height, greaterThanOrEqualTo(48), reason: label);
  expect(n.rect.width, greaterThanOrEqualTo(48), reason: label);
  n.owner!.performAction(n.id, ui.SemanticsAction.tap);
  await settle(t);
}

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('real account catalog exposes separate named model nodes and no default alias', (t) async {
    var reads = 0;
    final p = await _pump(
      t,
      home: const AntigravityPage(),
      status: {'state': 'connected'},
      catalog: () async {
        reads++;
        return ModelCatalog(
          defaultSelection: null,
          routableProviders: const ['google-antigravity-ru'],
          groups: [
            ProviderGroup('google-antigravity-ru', 'Google Antigravity', [
              const ModelInfo(provider: 'google-antigravity-ru', id: 'default', name: 'Основная модель'),
              const ModelInfo(
                provider: 'google-antigravity-ru',
                id: 'gemini-4-hydrogen',
                name: 'Gemini 4 Hydrogen',
                efforts: [
                  ReasoningEffort('low', 'Low', null),
                  ReasoningEffort('medium', 'Medium', null),
                  ReasoningEffort('high', 'High', null),
                  ReasoningEffort('xhigh', 'XHigh', null),
                ],
              ),
              ModelInfo(provider: 'google-antigravity-ru', id: 'test', name: reads > 1 ? 'Орион' : 'Меркурий'),
              const ModelInfo(provider: 'google-antigravity-ru', id: 'bad', name: 'access_token=PRIVATE_SENTINEL'),
              const ModelInfo(provider: 'google-antigravity-ru', id: 'bad2', name: 'code=SECOND_SENTINEL'),
              const ModelInfo(provider: 'google-antigravity-ru', id: 'bad3', name: 'name@example.com'),
              ModelInfo(provider: 'google-antigravity-ru', id: 'other', name: reads > 1 ? 'Орион' : 'Меркурий'),
            ]),
            const ProviderGroup('antigravity', 'Google', [
              ModelInfo(provider: 'antigravity', id: 'gemini-4-hydrogen', name: 'Повтор модели'),
            ]),
          ],
          failures: const [],
        );
      },
    );
    expect(p.calls, ['status']);
    expect(node('Подключено'), findsOne);
    expect(node('Модели аккаунта'), findsOne);
    expect(node('Gemini 4 Hydrogen. Уровни размышления: низкий, средний, высокий, очень высокий'), findsOne);
    expect(node('Меркурий'), findsOne);
    expect(node('Основная модель'), findsNothing);
    expect(node('Повтор модели'), findsNothing);
    expect(node('PRIVATE_SENTINEL'), findsNothing);
    expect(node('SECOND_SENTINEL'), findsNothing);
    expect(node('name@example.com'), findsNothing);
    await activate(t, 'Обновить список моделей');
    expect(node('Орион'), findsOne);
    expect(node('Меркурий'), findsNothing);
    expect(p.calls, ['status']);
    expect(node('Проверить лимит', tap: true), findsOne);
  });

  testWidgets('catalog follows interactive sign-in, errors stay private and refresh avoids a second login', (t) async {
    var reads = 0;
    final p = await _pump(
      t,
      home: const AntigravityPage(),
      catalog: () async {
        if (++reads == 1) throw StateError('client_secret=PRIVATE_SENTINEL');
        return const ModelCatalog(
          defaultSelection: null,
          routableProviders: ['google-antigravity-ru'],
          groups: [
            ProviderGroup('google-antigravity-ru', 'Google', [
              ModelInfo(provider: 'google-antigravity-ru', id: 'test', name: 'Каталог обновлён'),
            ]),
          ],
          failures: [],
        );
      },
    );
    expect(reads, 0);
    await activate(t, 'Подключить Google Antigravity');
    p.pending.complete({'state': 'connected', 'notice': 'ready'});
    await settle(t);
    expect(node('Список моделей пока недоступен'), findsOne);
    expect(node('PRIVATE_SENTINEL'), findsNothing);
    await activate(t, 'Обновить список моделей');
    expect(node('Каталог обновлён'), findsOne);
    expect(p.calls, ['status', 'connect']);
  });

  testWidgets(
    'through Models: one accessible target, signed-in account preserved, separate quotas and logout confirmation',
    (t) async {
      final p = await _pump(t, status: {'state': 'connected'});
      expect(p.calls, ['status']);
      expect(node('Google Antigravity. Подключено', tap: true), findsOne);
      await activate(t, 'Google Antigravity. Подключено');
      expect(find.byType(AntigravityPage), findsOneWidget);
      expect(node('Подключено'), findsOne);
      expect(node('Переподключить аккаунт', tap: true), findsOne);
      await activate(t, 'Проверить лимит');
      expect(node('Лимит на 5 часов. Осталось 25 %'), findsOne);
      expect(node('Недельный лимит. Осталось 0,5 %'), findsOne);
      expect(node('по местному времени'), findsOne);
      await activate(t, 'Отключить Antigravity');
      expect(p.calls, ['status', 'quota']);
      await t.tap(find.text('Отмена'));
      await settle(t);
      expect(p.calls, ['status', 'quota']);
      await activate(t, 'Отключить Antigravity');
      await t.tap(find.text('Отключить'));
      await settle(t);
      expect(p.calls, ['status', 'quota', 'disconnect']);
      expect(find.text('Не подключено'), findsOneWidget);
    },
  );
  testWidgets('navigating back cancels a pending login and ignores later events', (t) async {
    final p = await _pump(t);
    await activate(t, 'Google Antigravity. Не подключено');
    await activate(t, 'Подключить Google Antigravity');
    await p.phase('install');
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(p.calls, ['status', 'connect', 'cancel']);
    await p.phase('manual');
    await settle(t);
    expect(find.byType(AntigravityPage), findsNothing);
    expect(node('Google Antigravity. Не подключено', tap: true), findsOne);
  });
  testWidgets('through Models: stage announcements; pending stale status and duplicate start ignored', (t) async {
    final p = await _pump(t);
    await activate(t, 'Google Antigravity. Не подключено');
    await activate(t, 'Подключить Google Antigravity');
    expect(node('Подготовка компонентов'), findsOne);
    await p.phase('install');
    await settle(t);
    expect(node('проверяем клиент Google'), findsOne);
    await p.phase('manual', override: -1);
    await settle(t);
    expect(find.byType(TextField), findsNothing);
    await p.phase('browser');
    await settle(t);
    expect(node('Ожидание входа в браузере'), findsOne);
    expect(node('Снова открыть браузер', tap: true), findsOne);
    await activate(t, 'Отмена');
    expect(find.text('Действие отменено.'), findsOneWidget);
    expect(p.calls, ['status', 'connect', 'cancel']);
  });
  testWidgets(
    'manual session takes text only after explicit entry; field is obscured, separate action nodes, no leaked value',
    (t) async {
      final p = await _pump(t, home: const AntigravityPage());
      expect(find.byType(TextField), findsNothing);
      await activate(t, 'Войти по коду');
      await p.phase('manual');
      await settle(t);
      final field = find.byType(TextField);
      expect(t.widget<TextField>(field).obscureText, isTrue);
      expect(node('Вставьте ссылку или код из браузера'), findsOne);
      expect(node('Вставить из буфера', tap: true), findsOne);
      await activate(t, 'Авторизоваться');
      expect(node('именно от этого входа'), findsOne);
      expect(p.calls, ['status', 'manual']);
      await t.enterText(field, 'EXAMPLE_SYNTHETIC_CODE');
      await settle(t);
      expect(node('EXAMPLE_SYNTHETIC_CODE'), findsNothing);
      await activate(t, 'Авторизоваться');
      expect(p.submitted, 'EXAMPLE_SYNTHETIC_CODE');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Подключено'), findsOneWidget);
    },
  );
  testWidgets('verification keeps one code field in place and restores input after a rejected code', (t) async {
    final p = await _pump(t, home: const AntigravityPage());
    p.badInput = true;
    await activate(t, 'Войти по коду');
    await p.phase('manual');
    await settle(t);
    final field = find.byType(TextField);
    final target = t.element(field);
    await t.enterText(field, 'SYNTHETIC_REJECTED_CODE');
    await activate(t, 'Авторизоваться');
    expect(t.element(field), same(target));
    expect(t.widget<TextField>(field).readOnly, isTrue);
    expect(node('Авторизоваться', tap: true), findsNothing);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    await p.phase('invalid');
    await settle(t);
    expect(t.element(field), same(target));
    expect(t.widget<TextField>(field).readOnly, isFalse);
    expect(node('именно от этого входа'), findsOne);
    expect(node('Авторизоваться', tap: true), findsOne);
    await activate(t, 'Отмена');
    expect(field, findsNothing);
  });

  testWidgets('unknown platform error is never reflected; timed-out login has retry and alternative', (t) async {
    final p = await _pump(t, home: const AntigravityPage(), status: {'error': 'private diagnostic SENTINEL_ABC'});
    expect(node('SENTINEL_ABC'), findsNothing);
    expect(node('Повторить', tap: true), findsOne);
    expect(node('Подключить Google Antigravity', tap: true), findsOne);
    expect(node('Проверить подключение', tap: true), findsNothing);
    p.status = {'error': 'timeout'};
    await activate(t, 'Повторить');
    expect(node('Время ожидания истекло'), findsOne);
    expect(node('Войти по коду', tap: true), findsOne);
  });
  testWidgets('expired status and reconnect: an unverified state cannot enable quota', (t) async {
    final p = await _pump(t, home: const AntigravityPage(), status: {'state': 'expired'});
    expect(node('Требуется повторный вход'), findsOne);
    expect(find.text('Проверить лимит'), findsNothing);
    await activate(t, 'Подключить Google Antigravity');
    await p.phase('browser');
    await settle(t);
    p.pending.complete({'state': 'connected'});
    await settle(t);
    expect(node('Проверить лимит', tap: true), findsOne);
  });
  testWidgets('remote host does not expose local session or start a CLI', (t) async {
    final p = await _pump(t, local: false);
    expect(node('Google Antigravity'), findsNothing);
    expect(p.calls, isEmpty);
  });
  testWidgets('explicit reader shortcut does not start any command until user asks and then exposes only two rows', (
    t,
  ) async {
    final p = await _pump(t, home: const AntigravityPage(quotaOnly: true));
    expect(p.calls, isEmpty);
    expect(node('Проверить лимит', tap: true), findsOne);
    await activate(t, 'Проверить лимит');
    expect(p.calls, ['quota']);
    expect(node('Недельный лимит'), findsOne);
    expect(node('Лимит на 5 часов'), findsOne);
    expect(node('Отключить Antigravity', tap: true), findsNothing);
    expect(node('Войти по коду', tap: true), findsNothing);
  });
  testWidgets('quota preserves action slot, announces the result and shows each documented bucket once', (t) async {
    final p = await _pump(t, home: const AntigravityPage(quotaOnly: true));
    p.quotaPending = Completer<Map<String, Object>>();
    const key = ValueKey('ag-quota-control');
    final before = t.element(find.byKey(key));
    await activate(t, 'Проверить лимит');
    expect(t.element(find.byKey(key)), same(before));
    expect(node('Проверить лимит', tap: true), findsNothing);
    expect(node('Проверяем лимиты Gemini').evaluate().single.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    p.quotaPending!.complete({
      'state': 'connected',
      'rows': [
        {'window': 'five', 'remaining': 25},
        {'window': 'five', 'remaining': 70},
        {'window': 'weekly', 'remaining': 50},
      ],
    });
    await settle(t);
    expect(t.element(find.byKey(key)), same(before));
    expect(
      node('Результаты проверки лимитов').evaluate().single.getSemanticsData().flagsCollection.isLiveRegion,
      isTrue,
    );
    expect(node('Лимит на 5 часов. Осталось 25 %'), findsOne);
    expect(node('Недельный лимит. Осталось 50 %'), findsOne);
    expect(node('Осталось 70 %'), findsNothing);
  });

  testWidgets('quota timeout has one contextual retry, no duplicate or incorrect manual-login recovery', (t) async {
    final p = await _pump(t, home: const AntigravityPage(), status: {'state': 'connected'});
    p.quotaPending = Completer<Map<String, Object>>();
    await activate(t, 'Проверить лимит');
    p.quotaPending!.complete({'error': 'timeout'});
    await settle(t);
    expect(node('Не удалось получить лимиты вовремя'), findsOne);
    expect(node('Повторить проверку лимита', tap: true), findsOne);
    expect(node('Проверить лимит', tap: true), findsNothing);
    expect(node('Войти по коду', tap: true), findsNothing);
  });

  testWidgets('an asynchronous clipboard read cannot replace input typed meanwhile', (t) async {
    final p = await _pump(t, home: const AntigravityPage());
    final response = Completer<Map<String, String>>();
    final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return response.future;
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(SystemChannels.platform, null));
    await activate(t, 'Войти по коду');
    await p.phase('manual');
    await settle(t);
    await activate(t, 'Вставить из буфера');
    await t.enterText(find.byType(TextField), 'NEW_TYPED_CODE');
    response.complete({'text': 'OLD_CLIPBOARD_CODE'});
    await settle(t);
    expect(node('NEW_TYPED_CODE'), findsNothing);
    expect(node('OLD_CLIPBOARD_CODE'), findsNothing);
    await activate(t, 'Авторизоваться');
    expect(p.submitted, 'NEW_TYPED_CODE');
  });

  testWidgets('SAF shortcut needs explicit confirmation; cancel does not touch files', (t) async {
    final p = await _pump(t, home: const AntigravityPage(), status: {'state': 'connected'});
    await activate(t, 'Установить ярлык лимитов для Jieshuo+');
    await t.tap(find.text('Отмена'));
    await settle(t);
    expect(p.calls, ['status']);
    await activate(t, 'Установить ярлык лимитов для Jieshuo+');
    await t.tap(find.text('Выбрать папку'));
    await settle(t);
    expect(p.calls, ['status', 'shortcut']);
    expect(node('Обновите список плагинов'), findsOne);
  });
  testWidgets('narrow 320 dp, dark mode, 165% text size: no overflow, action remains reachable', (t) async {
    final p = await _pump(t, home: const AntigravityPage(), dark: true, width: 320, zoom: 1.65);
    await activate(t, 'Войти по коду');
    await p.phase('manual');
    await settle(t);
    expect(find.byType(TextField), findsOneWidget);
    expect(t.takeException(), isNull);
    await activate(t, 'Отмена');
  });
  test('navigation-only launcher ignores unexpected payloads', () {
    expect(LauncherEntry.parse({'kind': 'antigravityQuota'}), isA<AntigravityQuotaEntry>());
    expect(LauncherEntry.parse({'kind': 'antigravityQuota', 'command': 'run'}), isNull);
  });
  test('quota time calculations and sanitization accept zero, 100%, local rollover, no fake times', () {
    final now = DateTime(2026, 12, 13, 23, 30);
    expect(
      GeminiWindow(false, 100, now.add(const Duration(minutes: 57))).describe(now),
      'Лимит на 5 часов. Осталось 100 %. Сброс через 57 мин., 14.12 в 00:27 по местному времени.',
    );
    expect(const GeminiWindow(true, 0, null).describe(now), contains('Осталось 0 %. Время сброса не указано.'));
    expect(GeminiWindow(true, 0.2, now).describe(now), contains('уже наступило'));
    expect(GeminiWindow(true, 0.2, now.add(const Duration(milliseconds: 100))).describe(now), contains('через 1 мин.'));
    expect(GeminiWindow.read({'window': 'other', 'remaining': 53}), isNull);
    expect(GeminiWindow.read({'window': 'five', 'remaining': 101}), isNull);
    expect(GeminiWindow.read({'window': 'weekly', 'remaining': double.nan}), isNull);
  });
}
