// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/thought_translation.dart';
import 'package:dsh_app/ui/chat/offline_thought.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:dsh_app/ui/chat/step_detail_page.dart';
import 'package:dsh_app/ui/chat/step_speech.dart';
import 'package:dsh_app/ui/chat/trajectory_sheet.dart';
import 'package:dsh_app/ui/chat/widgets/assistant_message.dart';
import 'package:dsh_app/ui/settings/thought_translation_settings.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show nodes, activate;
import 'support/harness.dart';
import 'support/sample_chat.dart';

const first = 'I will check the files.';
const second = 'The project is ready.';
const ru = 'Я проверю файлы.';
const ru2 = 'Проект готов.';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ThoughtTranslator service;
  late List<String> methods;
  late List<String> requests;
  late bool installed;
  late bool interrupted;
  Completer<String>? pending;
  Completer<bool>? loading;

  setUp(() {
    AppLocale.use(AppLocale.ru);
    SharedPreferences.setMockInitialValues({});
    methods = [];
    requests = [];
    installed = false;
    interrupted = false;
    pending = null;
    loading = null;
    service = ThoughtTranslator();
    messenger.setMockMethodCallHandler(ThoughtTranslator.bridge, (call) async {
      methods.add(call.method);
      switch (call.method) {
        case 'status':
          return installed;
        case 'download':
          if (interrupted) throw PlatformException(code: 'storage');
          installed = await (loading?.future ?? Future.value(true));
          return installed;
        case 'delete':
          installed = false;
          return false;
        case 'release':
          return null;
        case 'translate':
          final text = call.arguments as String;
          requests.add(text);
          if (!installed) throw PlatformException(code: 'missing');
          if (pending != null) return pending!.future;
          return switch (text) {
            first => ru,
            second => ru2,
            _ => 'Перевод',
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
    installed = true;
    await service.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    expect(service.ready, isTrue);
  }

  test('default off, original without model, no implicit downloads; preference survives restart', () async {
    await service.restore();
    expect(await service.translate(first), first);
    expect(methods, isEmpty);
    await service.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    expect(service.status, ModelStatus.absent);
    expect(await service.translate(first), first);
    await service.download();
    expect(await service.translate(first), ru);
    service.dispose();
    service = ThoughtTranslator();
    await service.restore();
    expect(service.ready, isTrue);
    expect(await service.translate(first), ru);
    await service.remove();
    service.dispose();
    service = ThoughtTranslator();
    await service.restore();
    expect(service.status, ModelStatus.absent);
    expect(await service.translate(first), first);
    expect(methods.where((v) => v == 'download'), hasLength(1));
    expect((await SharedPreferences.getInstance()).getKeys(), {ThoughtTranslator.preference});
  });

  test('one in-flight call and one cache entry across identical formatted and plain lines', () async {
    await ready();
    pending = Completer<String>();
    final a = service.translate('**$first**');
    final b = service.translate(first);
    await Future<void>.delayed(Duration.zero);
    expect(requests, [first]);
    pending!.complete(ru);
    expect(await a, '**$ru**');
    expect(await b, ru);
    expect(await service.translate('$first\n$first'), '$ru\n$ru');
    expect(requests, [first]);
  });

  test(
    'code, command continuations, JSON, credential, URI, paths and non-English prose stay local and unchanged',
    () async {
      await ready();
      const protected = r'''```bash
I will check the files.
```
~~~sh
The project is ready.
~~~
curl -o example \
  hello world
    indented source
git status
echo "hello world"
{"prompt":"I will check the files."}
[
  "A sentence"
]
/root/build/app.apk
C:\Users\Desktop
https://example.invalid/item
Token: synthetic-private
Здесь уже русский текст.
const answer = 42;''';
      expect(await service.translate(protected), protected);
      expect(requests, isEmpty);
      const mixed = 'Checking `git status` and /root/build.apk now.';
      final translated = await service.translate(mixed);
      expect(translated, contains('`git status`'));
      expect(translated, contains('/root/build.apk'));
      expect(requests.any((t) => t.contains('git') || t.contains('root')), isFalse);
    },
  );

  test('old results cannot restore deleted model or disabled cache', () async {
    await ready();
    pending = Completer<String>();
    final result = service.translate(first);
    await Future<void>.delayed(Duration.zero);
    await service.remove();
    pending!.complete(ru);
    expect(await result, first);
    await service.download();
    pending = null;
    expect(await service.translate(first), ru);
    await service.setEnabled(false);
    expect(await service.translate(first), first);
    expect(requests, [first, first]);
  });

  test('low storage or interrupted download and loss after status always fall back to original', () async {
    interrupted = true;
    await service.download();
    expect(service.status, ModelStatus.failed);
    expect(await service.translate(first), first);
    interrupted = false;
    await ready();
    installed = false;
    expect(await service.translate(first), first);
    expect(service.status, ModelStatus.failed);
    expect(await service.translate(second), second);
    expect(requests, [first]);
  });

  testWidgets('separate switch, status and button survive download error, retry and removal', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: SingleChildScrollView(child: ThoughtTranslationSettings())),
        overrides: [thoughtTranslationProvider.overrideWithValue(service)],
      ),
    );
    await pumpFrames(tester);
    final toggle = nodes(tester).singleWhere((n) => n.label == appL10n.thoughtSwitch);
    final button = nodes(tester).singleWhere((n) => n.label == appL10n.thoughtDownload);
    expect(toggle.id, isNot(button.id));
    expect(button.flagsCollection.isButton, isTrue);
    expect(toggle.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(nodes(tester).singleWhere((n) => n.label == appL10n.thoughtAbsent).flagsCollection.isLiveRegion, isTrue);
    activate(toggle);
    await pumpFrames(tester);
    expect(service.enabled, isTrue);
    expect(methods, isNot(contains('download')));
    interrupted = true;
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.thoughtDownload));
    await pumpFrames(tester);
    expect(find.text(appL10n.thoughtFailed), findsOneWidget);
    interrupted = false;
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.thoughtRefresh));
    await pumpFrames(tester);
    loading = Completer<bool>();
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.thoughtDownload));
    await pumpFrames(tester);
    expect(find.text(appL10n.thoughtDownloading), findsOneWidget);
    loading!.complete(true);
    await pumpFrames(tester);
    final remove = nodes(tester).singleWhere((n) => n.label == appL10n.thoughtRemove);
    expect(remove.id, button.id);
    expect(find.text(appL10n.thoughtReady), findsOneWidget);
    activate(remove);
    await pumpFrames(tester);
    expect(nodes(tester).singleWhere((n) => n.label == appL10n.thoughtSwitch).id, toggle.id);
    expect(find.text(appL10n.thoughtAbsent), findsOneWidget);
    expect(methods.where((v) => v == 'download'), hasLength(2));
  });

  testWidgets('real chat: translated preview, expansion, original, reattachment, no replies or focus churn', (
    tester,
  ) async {
    usePhoneView(tester);
    installed = true;
    await service.setEnabled(true);
    pending = Completer<String>();
    final item = assistant(8, 'A normal reply.', reasoning: '**$first**\n\n$second');
    Widget app() => testApp(
      ThoughtScope(
        service: service,
        child: Scaffold(
          body: ChatReadingScope(active: true, child: AssistantMessage(item: item)),
        ),
      ),
    );
    await tester.pumpWidget(app());
    await pumpFrames(tester);
    final id = nodes(tester).singleWhere((n) => n.label.contains(first)).id;
    pending!.complete(ru);
    pending = null;
    await pumpFrames(tester, 20);
    final header = nodes(tester).singleWhere((n) => n.label.contains(ru));
    expect(header.id, id);
    expect(header.flagsCollection.isLiveRegion, isFalse);
    expect(nodes(tester).where((n) => n.label.contains(ru2)), hasLength(1));
    activate(header);
    await pumpFrames(tester, 24);
    expect(nodes(tester).singleWhere((n) => n.label == appL10n.chatThinking).id, id);
    expect(nodes(tester).where((n) => n.label.contains(ru2)), hasLength(1));
    expect(nodes(tester).where((n) => n.label == appL10n.thoughtCredit), isEmpty);
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.chatViewOriginal));
    await pumpFrames(tester, 20);
    expect(nodes(tester).where((n) => n.label.contains(second)), hasLength(1));
    expect(item.reasoning, '**$first**\n\n$second');
    expect(item.text, 'A normal reply.');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await pumpFrames(tester);
    expect(nodes(tester).where((n) => n.label.contains(ru)), hasLength(1));
    expect(requests, [first, second]);
  });

  testWidgets('stream translates complete lines once, drops obsolete responses on edits and flushes tail', (
    tester,
  ) async {
    installed = true;
    await service.setEnabled(true);
    Widget app(String text, bool streaming) => testApp(
      ThoughtScope(
        service: service,
        child: Scaffold(
          body: OfflineThought(text: text, streaming: streaming, builder: (text, _, _) => Text(text)),
        ),
      ),
    );
    await tester.pumpWidget(app('I will', true));
    await pumpFrames(tester);
    expect(requests, isEmpty);
    pending = Completer<String>();
    await tester.pumpWidget(app('$first\nThe', true));
    await pumpFrames(tester);
    await tester.pumpWidget(app('$first\nThe project', true));
    await pumpFrames(tester);
    expect(requests, [first]);
    await tester.pumpWidget(app('The', true));
    pending!.complete(ru);
    pending = null;
    await pumpFrames(tester);
    expect(find.text('The'), findsOneWidget);
    await tester.pumpWidget(app(second, false));
    await pumpFrames(tester);
    expect(find.text(ru2), findsOneWidget);
    expect(requests, [first, second]);
    await service.setEnabled(false);
    await pumpFrames(tester);
    expect(find.text(second), findsOneWidget);
  });

  testWidgets('timeline and real step details translate only visible reasoning, not reply or command', (tester) async {
    usePhoneView(tester);
    installed = true;
    await service.setEnabled(true);
    final time = DateTime.utc(2026, 1, 1);
    final end = time.add(const Duration(seconds: 3));
    final span = TraceSpan(
      kind: TraceKind.model,
      step: 1,
      seq: 101,
      start: time,
      end: end,
      hasReasoning: true,
      hasText: true,
    );
    final trace = TurnTrace(
      turn: 5,
      startSeq: 100,
      start: time,
      spans: [span],
      endSeq: 102,
      end: end,
      endReason: const TurnEndReason('completed'),
    );
    final reply = assistant(101, 'Answer stays intact.', reasoning: '$first\n`git status`', rowKey: 'm5.1');
    final harness = ChatHarness(
      session: 's1',
      states: {
        's1': ChatState(loading: false, items: [reply], turns: [trace]),
      },
    );
    Widget page(Widget child) => testApp(
      ThoughtScope(
        service: service,
        child: Scaffold(body: child),
      ),
      overrides: harness.overrides,
    );
    await tester.pumpWidget(
      page(
        SpanTile(
          span: span,
          trace: trace,
          total: trace.duration!,
          now: end,
          reply: StepReplies([reply]).forSpan(5, span),
          onTap: () {},
        ),
      ),
    );
    await pumpFrames(tester, 20);
    final row = nodes(tester).singleWhere((n) => n.label.contains(ru));
    expect(row.label, contains('Answer stays intact.'));
    expect(row.flagsCollection.isButton, isTrue);
    await tester.pumpWidget(page(const StepDetailPage(sessionId: 's1', turn: 5, step: 1, kind: TraceKind.model)));
    await pumpFrames(tester, 20);
    final text = find.byWidgetPredicate((w) => w is SelectableText && (w.data?.contains(ru) ?? false));
    expect(text, findsOneWidget);
    await tester.ensureVisible(text);
    await pumpFrames(tester);
    expect(
      nodes(tester).any((n) => n.label.contains(ru) || n.value.contains(ru)),
      isTrue,
      reason: nodes(tester).map((n) => (n.label, n.value)).join('; '),
    );
    expect(requests, [first]);
  });
}
