// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/media_generation.dart';
import 'package:dsh_app/ui/chat/dock/todo_bar.dart';
import 'package:dsh_app/ui/chat/media/generate_mode.dart';
import 'package:dsh_app/ui/chat/media/media_viewer.dart';
import 'package:dsh_app/ui/chat/mention/mention_chip.dart';
import 'package:dsh_app/ui/chat/mention/mention_controller.dart';
import 'package:dsh_app/ui/chat/mention/mention_picker.dart';
import 'package:dsh_app/ui/chat/mention/mention_syntax.dart';
import 'package:dsh_app/ui/chat/render/markdown_image.dart';
import 'package:dsh_app/ui/chat/widgets/permission_pill.dart';
import 'package:dsh_app/ui/common/page_hero.dart';
import 'package:dsh_app/ui/common/sheet_title_bar.dart';
import 'package:dsh_app/ui/features/feature_format.dart' show permissionName;
import 'package:dsh_client/dsh_client.dart' show TodoItem;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../media/support.dart' show FakeMediaReader, mediaMeta, picturesFor;
import 'reader_regression_test.dart' show activate, globalBounds, node, nodes;
import 'support/harness.dart';

SemanticsNode _button(WidgetTester tester, String label) {
  final n = node(tester, label);
  final data = n.getSemanticsData();
  expect(data.flagsCollection.isButton, isTrue, reason: label);
  expect(data.hasAction(ui.SemanticsAction.tap), isTrue, reason: label);
  expect(globalBounds(n).isEmpty, isFalse);
  return n;
}

class _Picker extends Fake implements MentionPickerController {
  final events = <String>[];
  static const folder = MentionItem(
    key: 'f:books/',
    kind: MentionKind.folder,
    label: 'Книги/',
    path: 'books/',
    mention: '@books/',
  );

  @override
  List<MentionSection> get sections => const [
    MentionSection('Папки', [folder]),
  ];

  @override
  int get highlighted => 0;

  @override
  MentionQuery? get query => null;

  @override
  void pick(MentionItem item) => events.add('pick:${item.key}');

  @override
  void drill(MentionItem item) => events.add('drill:${item.key}');
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('reader activation of both generate keys and compact permission is independent', (tester) async {
    usePhoneView(tester);
    final events = <String>[];
    const params = GenerateParams(aspect: '3:4');
    const preset = 'danger-full-access';
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Center(
            child: Row(
              children: [
                PermissionPill(compact: true, preset: preset, onTap: () => events.add('access')),
                Expanded(
                  child: GenerateCapsule(
                    params: params,
                    onTap: () => events.add('options'),
                    onExit: () => events.add('exit'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    final labels = [
      appL10n.nearbyPermissionPill(permissionName(preset)),
      appL10n.mediaModeLabel(generateSummary(params)),
      appL10n.mediaModeExit,
    ];
    expect(nodes(tester).map((n) => n.label), containsAllInOrder(labels));
    for (final label in labels) {
      activate(_button(tester, label));
      await tester.pump();
    }
    expect(events, ['access', 'options', 'exit']);
  });

  testWidgets('the todo bar really expands and collapses via semantics', (tester) async {
    usePhoneView(tester);
    final summary = TodoDockSummary.of(const [
      TodoItem('Сверить результаты', 'in_progress'),
      TodoItem('Собрать приложение', 'pending'),
    ], running: true)!;
    final label = appL10n.chatTodoSemantics(summary.count, summary.label);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Center(child: TodoBar(summary: summary)),
        ),
      ),
    );
    await pumpFrames(tester);
    for (final (i, expanded) in [false, true, false].indexed) {
      final header = _button(tester, label);
      expect(header.getSemanticsData().flagsCollection.isExpanded, expanded ? ui.Tristate.isTrue : ui.Tristate.isFalse);
      expect(nodes(tester).any((n) => n.label.contains('Собрать приложение')), expanded);
      if (expanded) {
        final first = node(tester, appL10n.chatTodoItemSemantics('Сверить результаты', appL10n.commonInProgress));
        final second = node(tester, appL10n.chatTodoItemSemantics('Собрать приложение', appL10n.chatTodoNotStarted));
        expect(first.id, isNot(second.id));
      }
      if (i == 2) break;
      activate(header);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
  });

  testWidgets('mention headers, insert folder and open folder are independent targets', (tester) async {
    usePhoneView(tester);
    final picker = _Picker();
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Center(child: MentionPicker(controller: picker)),
        ),
      ),
    );
    await pumpFrames(tester);
    const item = _Picker.folder;
    final label = appL10n.chatMentionSemantics(MentionChip.semanticKind(item.kind), item.label);
    final drillLabel = '${appL10n.chatOpenFolder}: ${item.label}';
    final enter = _button(tester, label);
    final drill = _button(tester, drillLabel);
    expect(node(tester, 'Папки').getSemanticsData().flagsCollection.isHeader, isTrue);
    expect(enter.getSemanticsData().flagsCollection.isSelected, ui.Tristate.isTrue);
    expect(globalBounds(enter).overlaps(globalBounds(drill)), isFalse);
    expect(nodes(tester).map((n) => n.label), containsAllInOrder(['Папки', label, drillLabel]));
    activate(drill);
    activate(enter);
    expect(picker.events, ['drill:f:books/', 'pick:f:books/']);
  });

  testWidgets('page summary figures and sheet titles are not merged with adjacent text', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const Scaffold(
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHero(title: 'Сводка', subtitle: Text('Активно'), stats: [('12', 'Чатов'), ('3', 'Папок')]),
                SheetTitleBar('Параметры'),
                SheetSectionLabel('Список'),
                Text('Ниже заголовка'),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    for (final title in ['Сводка', 'Параметры', 'Список']) {
      expect(node(tester, title).getSemanticsData().flagsCollection.isHeader, isTrue);
    }
    expect(globalBounds(node(tester, 'Чатов 12')).overlaps(globalBounds(node(tester, 'Папок 3'))), isFalse);
    expect(
      nodes(tester).map((n) => n.label),
      containsAllInOrder(['Сводка', 'Чатов 12', 'Папок 3', 'Параметры', 'Список']),
    );
  });

  testWidgets('the viewer capsule exposes real copies and opens the image detail sheet', (tester) async {
    usePhoneView(tester);
    mockClipboard(tester);
    final meta = mediaMeta(width: 240, height: 240, prompt: 'Горы на рассвете');
    final pictures = (await tester.runAsync(() => picturesFor([meta])))!;
    await tester.pumpWidget(
      testApp(
        MediaViewerPage(sessionId: 's1', meta: meta),
        overrides: [workspaceImageReaderProvider.overrideWithValue(CachedImageReader(FakeMediaReader(pictures)))],
      ),
    );
    await pumpFrames(tester);
    _button(tester, appL10n.mediaCopyPrompt);
    activate(_button(tester, appL10n.commonDetails));
    await pumpFrames(tester);
    expect(find.text('Seedream 5.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
