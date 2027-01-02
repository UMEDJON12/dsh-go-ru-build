// Real dialogs, notice actions and selection mode in the production drawer.
// In particular, a disappearing retry/delete command must not remain tappable.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_app_prompts.dart';
import 'package:dsh_app/ui/chat/widgets/notice_row.dart';
import 'package:dsh_app/ui/shell/drawer/selection_bars.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/notice_action_test.dart' show mount, notice;
import '../chat/support/harness.dart';
import '../shell/adaptive/support.dart';

SemanticsFinder _key(String name) => find.semantics.byPredicate(
  (node) => !node.isMergedIntoParent && node.label == name && node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
);

void _reader(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    accessibleNavigation: true,
  );
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

Future<void> _edit(WidgetTester tester, String label, String next) async {
  final field = find.semantics.byPredicate(
    (node) =>
        !node.isMergedIntoParent && node.label.contains(label) && node.getSemanticsData().flagsCollection.isTextField,
  );
  final editor = field.evaluate().single;
  expect(editor.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
  expect(editor.getSemanticsData().hasAction(ui.SemanticsAction.setText), isTrue);
  expect(editor.rect.height, greaterThan(8));
  tester.semantics.setText(field, next);
  await tester.pump();
  expect(tester.testTextInput.isVisible, isFalse);
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('the mini-app prompt edits without opening the keyboard or silently confirming', (tester) async {
    _reader(tester);
    final answers = <String?>[];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answers.add(await dshAppPrompt(context, 'Название', 'Как назвать?', 'Черновик'));
              },
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );
    for (final confirm in [false, true]) {
      await tester.tap(find.text('Открыть'));
      await pumpFrames(tester);
      await _edit(tester, appL10n.chatCustomAnswerHint, 'Те\nст');
      expect(answers.length, confirm ? 1 : 0);
      tester.semantics.tap(_key(confirm ? appL10n.viewAppOk : appL10n.commonCancel));
      await pumpFrames(tester);
    }
    expect(answers, [null, 'Тест']);
  });

  testWidgets('failed submission: editing is local until Send, preserves the attachment and accepts multiple lines', (
    tester,
  ) async {
    _reader(tester);
    final image = DraftAttachment.sniff('saved.png', tinyPng);
    final failed = PendingPrompt(
      requestId: 'failed-request',
      text: 'Исходный текст',
      time: DateTime(2026),
      attachments: [image],
      failureSeq: 10,
    );
    final harness = await mount(tester, ChatState(loading: false, items: [notice()], pending: [failed]));
    await pumpFrames(tester);
    await tester.tap(find.text(appL10n.chatEditFailedSubmission));
    await pumpFrames(tester);
    expect(find.byType(TextField), findsAtLeastNWidgets(1));
    await _edit(tester, appL10n.chatEditFailedSubmission, 'Первая\nВторая');
    expect(harness.controllers['s1']!.sent, isEmpty);
    tester.semantics.tap(_key(appL10n.commonSend));
    await pumpFrames(tester);
    expect(harness.controllers['s1']!.sent, ['Первая\nВторая']);
    expect(harness.controllers['s1']!.sentAttachments.single, [image]);
  });

  testWidgets('notice retry becomes unreachable immediately, even before its visual fade ends', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => NoticeRow(
              item: notice(),
              action: attempts != 0 ? null : (label: 'Повторить', onPressed: () => update(() => attempts++)),
            ),
          ),
        ),
      ),
    );
    tester.semantics.tap(_key('Повторить'));
    await tester.pump();
    expect(_key('Повторить'), findsNothing);
    expect(find.text('Повторить'), findsOneWidget, reason: 'the old key is still painting');
    await pumpFrames(tester);
    expect(attempts, 1);
  });

  testWidgets('entering and leaving selection in the open sessions drawer retires old top and bottom commands', (
    tester,
  ) async {
    freezeClocks();
    addTearDown(thawClocks);
    useWindow(tester, const Size(390, 844));
    mockClipboard(tester);
    await tester.pumpWidget(homeApp(chat: (_) => const ChatState(loading: false)));
    await pumpFrames(tester, 8);
    await tester.tap(find.byKey(const ValueKey('chat-menu')));
    await pumpFrames(tester, 8);
    final container = ProviderScope.containerOf(tester.element(find.byType(SessionsDrawer)));
    expect(_key(appL10n.commonNewChat), findsOne);
    container.read(drawerSelectionProvider.notifier).start('s2');
    await tester.pump();
    expect(_key(appL10n.commonNewChat), findsNothing);
    await pumpFrames(tester);
    expect(_key(appL10n.shellArchive), findsOne);
    tester.semantics.tap(_key(appL10n.commonDone));
    await tester.pump();
    expect(find.byType(SelectionActionBar), findsOneWidget, reason: 'outgoing actions still paint');
    expect(_key(appL10n.shellArchive), findsNothing);
    expect(_key(appL10n.commonDone), findsNothing);
    await pumpFrames(tester);
    expect(_key(appL10n.commonNewChat), findsOne);
  });
}
