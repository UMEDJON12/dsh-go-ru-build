// SPDX-License-Identifier: AGPL-3.0-only
// All examples are invented. Fake platform methods only; no device,
// Internet, account, service credentials or actual model files are used.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/thought_segments.dart';
import 'package:dsh_app/state/thought_translation.dart';
import 'package:dsh_app/ui/chat/offline_thought.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:dsh_app/ui/chat/widgets/thinking_pill.dart';
import 'package:dsh_app/ui/settings/thought_translation_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show activate, globalBounds, hitAt, nodes;
import 'support/harness.dart';

const _marker = '[后台通知 · system] [Notice]';
const _en = 'Background work has paused.';
const _en2 = 'Check the policy for tokens and secret storage.';
const _zh = '重新核对文件。';
const _ru = 'Это уже русский текст.';
const _first = 'Фоновая задача приостановлена.';
const _second = 'Проверьте правила хранения токенов и секретов.';
const _third = 'Повторная проверка файлов.';
const _mixed = '$_marker $_en $_en2\n\n$_ru';
const _expected = 'Системное уведомление: $_first $_second\n\n$_ru';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ThoughtTranslator service;
  late bool russian, chinese;
  late List<String> calls, sent;
  Completer<bool>? downloading;
  setUp(() {
    AppLocale.use(AppLocale.ru);
    SharedPreferences.setMockInitialValues({});
    service = ThoughtTranslator();
    russian = true;
    chinese = false;
    calls = [];
    sent = [];
    downloading = null;
    messenger.setMockMethodCallHandler(ThoughtTranslator.bridge, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'status':
          return russian;
        case 'statusZh':
          return chinese;
        case 'downloadZh':
          chinese = await (downloading?.future ?? Future.value(true));
          return chinese;
        case 'deleteZh':
          chinese = false;
          return false;
        case 'delete':
          russian = false;
          return false;
        case 'release':
          return null;
        case 'translate':
        case 'translateZh':
          final v = call.arguments as String;
          sent.add(v);
          if (!russian || (call.method == 'translateZh' && !chinese)) throw PlatformException(code: 'missing');
          return switch (v) {
            _en => _first,
            _en2 => _second,
            _zh => _third,
            _ => 'Локальная фраза',
          };
        default:
          throw MissingPluginException();
      }
    });
  });
  tearDown(() {
    service.dispose();
    messenger.setMockMethodCallHandler(ThoughtTranslator.bridge, null);
    AppLocale.use(AppLocale.zhCN);
  });
  Future<void> ready() async {
    await service.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    expect(service.ready, isTrue);
  }

  testWidgets('disposal on a pending model callback cancels the timeout and ignores late callbacks', (tester) async {
    final deferred = Completer<bool>();
    messenger.setMockMethodCallHandler(ThoughtTranslator.bridge, (call) async => deferred.future);
    final transient = ThoughtTranslator();
    final pending = transient.refresh();
    await tester.pump();
    expect(transient.status, ModelStatus.checking);
    transient.dispose();
    await tester.pump();
    await pending;
    deferred.complete(true);
    await tester.pump();
    expect(transient.ready, isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a missing native bridge does not schedule a second language probe', (tester) async {
    messenger.setMockMethodCallHandler(ThoughtTranslator.bridge, (call) async {
      calls.add(call.method);
      throw MissingPluginException();
    });
    final status = service.refresh();
    await tester.pump();
    await status;
    expect(calls, ['status']);
    expect(service.status, ModelStatus.failed);
    expect(service.chineseStatus, ModelStatus.failed);
    expect(await service.translate(_mixed), 'Системное уведомление: $_en $_en2\n\n$_ru');
  });
  test('mixed notice, two English sentences and Russian prose use exact spans and cached calls', () async {
    await ready();
    expect(await service.translate(_mixed), _expected);
    expect(sent, [_en, _en2]);
    expect(service.cached(_mixed), _expected);
    expect(await service.translate(_mixed), _expected);
    expect(sent, [_en, _en2]);
    expect(calls.where((s) => s.contains('download')), isEmpty);
  });
  test('heading localization is independent of translation and leaves code samples alone', () async {
    russian = false;
    await service.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    expect(await service.translate(_mixed), 'Системное уведомление: $_en $_en2\n\n$_ru');
    const sample = '```text\n$_mixed\n```';
    expect(localizeThoughtNotice(sample), sample);
    expect(sent, isEmpty);
  });
  test('Chinese requires consent; unavailable/loading/removal leaves Chinese intact and English usable', () async {
    await ready();
    const input = '$_ru $_en $_zh $_en2';
    const partial = '$_ru $_first $_zh $_second';
    const full = '$_ru $_first $_third $_second';
    expect(await service.translate(_zh), _zh);
    expect(await service.translate(input), partial);
    expect(calls, isNot(contains('translateZh')));
    downloading = Completer<bool>();
    final load = service.downloadChinese();
    expect(service.chineseBusy, isTrue);
    expect(await service.translate(input), partial);
    downloading!.complete(true);
    await load;
    expect(service.cached(input), isNull);
    expect(await service.translate(input), full);
    expect(await service.translate(_zh), _third);
    expect(sent, [_en, _en2, _zh]);
    await service.removeChinese();
    expect(await service.translate(input), partial);
    expect(service.ready, isTrue);
    expect(calls.where((s) => s == 'downloadZh'), hasLength(1));
  });
  test('installed Chinese is detected on restart; no implicit fetch, no service after switch off', () async {
    chinese = true;
    await ready();
    expect(await service.translate(_zh), _third);
    expect(await service.translate(_en), _first);
    await service.setEnabled(false);
    expect(await service.translate(_en), _en);
    expect(service.cached(_en), isNull);
    expect(calls.where((s) => s.startsWith('download')), isEmpty);
  });
  test('long sentence and 8192+ character line reach the end in bounded requests, without dropped gaps', () async {
    await ready();
    final body = List.filled(1000, 'Review the text').join(' ');
    final input = '$body. $_en $_ru';
    final segments = thoughtSegments(input).toList();
    expect(segments.length, greaterThan(10));
    for (final (a, b, zh) in segments) {
      expect(zh, isFalse);
      expect(b - a, lessThanOrEqualTo(1024));
      expect(input.substring(a, b).contains('русский'), isFalse);
    }
    expect((await service.translate(input)).endsWith('$_first $_ru'), isTrue);
    expect(sent.every((s) => s.length <= 1024), isTrue);
  });
  test('technical and Russian fragments are not sent, synthesized Markdown is rejected', () async {
    await ready();
    const line = '$_en `git status` /root/example.json https://example.invalid/view API $_ru';
    expect(
      await service.translate(line),
      '$_first `git status` /root/example.json https://example.invalid/view API $_ru',
    );
    const protected = '```bash\n$_en\n```\n{"comment":"$_en"}\ntoken: fixture-only\nbash run.sh';
    expect(await service.translate(protected), protected);
    expect(sent, [_en]);
    const inline = '$_en `bash ./task.sh --option=42` $_en2';
    expect(await service.translate(inline), '$_first `bash ./task.sh --option=42` $_second');
    expect(sent, [_en, _en2]);
    expect(safeThoughtResult('Текст [переход](url)'), isFalse);
    expect(safeThoughtResult('Текст https://example.invalid'), isFalse);
    expect(safeThoughtResult('Текст без опасной разметки'), isTrue);
  });
  Widget pill(String text, {bool active = false, bool grow = false}) => testApp(
    ThoughtScope(
      service: service,
      child: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            child: ChatReadingScope(
              active: true,
              child: ThinkingPill(reasoning: text, active: active, streaming: active, growIn: grow),
            ),
          ),
        ),
      ),
    ),
    brightness: Brightness.dark,
  );
  testWidgets('long collapsed summary is one hit target, including updates below the same preview and after collapse', (
    tester,
  ) async {
    usePhoneView(tester);
    final body = List.filled(510, 'Один абзац.').join(' ');
    await tester.pumpWidget(pill('Заголовок\n\n$body\nПоследняя фраза.'));
    await pumpFrames(tester);
    final header = nodes(tester).singleWhere((n) => n.label.contains('Заголовок'));
    expect(header.label, endsWith('Последняя фраза.'));
    expect(header.label.length, greaterThan(5000));
    expect(header.rect.height, greaterThanOrEqualTo(48));
    expect(hitAt(header.owner!.rootSemanticsNode!, globalBounds(header).center)?.id, header.id);
    await tester.pumpWidget(pill('Заголовок\n\n$body\nДругой конец.'));
    await pumpFrames(tester);
    final updated = nodes(tester).singleWhere((n) => n.label.contains('Другой конец.'));
    expect(updated.id, header.id);
    expect(updated.flagsCollection.isLiveRegion, isFalse);
    activate(updated);
    await pumpFrames(tester, 10);
    expect(nodes(tester).singleWhere((n) => n.label == appL10n.chatThinking).id, header.id);
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.chatThinking));
    await pumpFrames(tester, 10);
    expect(nodes(tester).singleWhere((n) => n.label.contains('Другой конец.')).id, header.id);
    expect(tester.takeException(), isNull);
  });
  testWidgets('active visible summary is immediately reachable by swipe and at both edges; tokens preserve node', (
    tester,
  ) async {
    usePhoneView(tester);
    await tester.pumpWidget(pill('Самый первый фрагмент', active: true, grow: true));
    final node = nodes(tester).singleWhere((n) => n.label.contains('Самый первый'));
    final head = nodes(tester).singleWhere((n) => n.label == appL10n.chatThinkingActive);
    expect(node.id, isNot(head.id));
    expect(node.rect.height, greaterThanOrEqualTo(48));
    expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isFalse);
    final bounds = globalBounds(node);
    for (final x in [bounds.left + 4, bounds.center.dx, bounds.right - 4]) {
      expect(hitAt(node.owner!.rootSemanticsNode!, Offset(x, bounds.center.dy))?.id, node.id);
    }
    for (int i = 0; i < 8; i++) {
      await tester.pumpWidget(pill('Самый первый фрагмент. Уже готово $i частей.', active: true, grow: true));
      final next = nodes(tester).singleWhere((n) => n.label.contains('Уже готово $i'));
      expect(next.id, node.id);
      expect(next.flagsCollection.isLiveRegion, isFalse);
    }
    await tester.pumpWidget(pill('Самый первый фрагмент.\nТеперь готово.'));
    await pumpFrames(tester);
    final end = nodes(tester).singleWhere((n) => n.label.contains('Теперь готово.'));
    expect(end.id, head.id);
    expect(end.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(tester.takeException(), isNull);
  });
  testWidgets('translated header, preserved original, no attribution action or duplicate focus', (tester) async {
    usePhoneView(tester);
    await service.setEnabled(true);
    await tester.pumpWidget(pill(_mixed));
    await pumpFrames(tester, 10);
    final header = nodes(tester).singleWhere((n) => n.label.contains(_second));
    expect(header.label, contains(_first));
    expect(header.label, contains(_ru));
    expect(header.label, contains(appL10n.thoughtNoticeHeader));
    expect(nodes(tester).where((n) => n.label.contains('Google Translate')), isEmpty);
    expect(find.byType(ThoughtAttribution), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    activate(header);
    await pumpFrames(tester, 12);
    final original = nodes(tester).singleWhere((n) => n.label == appL10n.chatViewOriginal);
    expect(original.id, isNot(header.id));
    activate(original);
    await pumpFrames(tester);
    expect(nodes(tester).where((n) => n.label.contains(_marker)), hasLength(1));
    expect(find.byType(ThoughtAttribution), findsNothing);
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.chatViewTranslation));
    await pumpFrames(tester);
    expect(nodes(tester).where((n) => n.label.contains(_first)), hasLength(1));
    expect(sent, [_en, _en2]);
  });
  testWidgets('stream commits complete sentences before newline and announces neither tokens nor credits', (
    tester,
  ) async {
    usePhoneView(tester);
    await service.setEnabled(true);
    await tester.pumpWidget(pill('$_en Check', active: true));
    await pumpFrames(tester);
    final first = nodes(tester).singleWhere((n) => n.label.contains(_first));
    expect(first.label, endsWith('Check'));
    await tester.pumpWidget(pill('$_en $_en2 Next', active: true));
    await pumpFrames(tester);
    final second = nodes(tester).singleWhere((n) => n.label.contains(_second));
    expect(second.id, first.id);
    expect(second.flagsCollection.isLiveRegion, isFalse);
    expect(sent, [_en, _en2]);
  });
  testWidgets('Chinese package uses its own named, reachable install and remove button and no unsolicited traffic', (
    tester,
  ) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: SingleChildScrollView(child: ThoughtTranslationSettings())),
        overrides: [thoughtTranslationProvider.overrideWithValue(service)],
      ),
    );
    await pumpFrames(tester);
    expect(calls.where((s) => s.startsWith('download')), isEmpty);
    final zh = nodes(tester).singleWhere((n) => n.label == appL10n.thoughtZhDownload);
    final en = nodes(tester).singleWhere((n) => n.label == appL10n.thoughtRemove);
    expect(zh.id, isNot(en.id));
    expect(zh.flagsCollection.isButton, isTrue);
    expect(zh.rect.height, greaterThanOrEqualTo(48));
    activate(zh);
    await pumpFrames(tester);
    final remove = nodes(tester).singleWhere((n) => n.label == appL10n.thoughtZhRemove);
    expect(remove.id, zh.id);
    expect(chinese, isTrue);
    activate(remove);
    await pumpFrames(tester);
    expect(chinese, isFalse);
    expect(russian, isTrue);
  });
}
