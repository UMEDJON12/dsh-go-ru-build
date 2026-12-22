import 'dart:ui' as ui;

import 'package:dsh_app/desktop/platform.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart' show agentNewChatCwdProvider;
import 'package:dsh_app/state/hive_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/hive/new_room_sheet.dart';
import 'package:dsh_app/ui/hive/hive_model_fields.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart' show loadTestFonts, usePhoneView;
import 'hive_sample.dart';

class _Settings extends SettingsController {
  @override
  AppSettings build() => const AppSettings(loaded: true, hiveAcross: true);
}

class _Watch extends HiveWatch {
  _Watch() : super(AgentChannel(() => throw StateError('Network is not used in this test')));

  Map<String, HiveModelChoice>? sentModels;
  List<String>? sentAgents;

  @override
  Future<String> openRoom({
    required String text,
    List<String> agents = const [],
    List<RoomMemberSpec>? members,
    String? title,
    String? cwd,
    Map<String, String> folders = const {},
    Map<String, String> modes = const {},
    Map<String, HiveModelChoice> memberModels = const {},
    List<HiveAttachment> attachments = const [],
    bool each = false,
    List<String> first = const [],
  }) async {
    sentModels = members == null ? memberModels : {
      for (final member in members)
        if (member.modelChoice case final choice?) member.agent: choice,
    };
    sentAgents = members?.map((member) => member.agent).toList() ?? agents;
    return 'fixture-room';
  }
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() {
    AppLocale.use(AppLocale.ru);
    debugDesktop = false;
  });
  tearDown(() {
    AppLocale.use(AppLocale.zhCN);
    debugDesktop = null;
  });

  testWidgets('New Group forwards independent model and reasoning and leaves untouched defaults omitted', (
    tester,
  ) async {
    usePhoneView(tester);
    final watch = _Watch();
    final pc = hiveSampleAcross(watch: watch).last;
    final source = HiveSource(
      host: pc.host,
      name: pc.name,
      phone: pc.phone,
      view: HiveHostView(
        id: 'pc',
        name: 'PC',
        sessions: const [],
        rooms: const {},
        talk: const [],
        roomModelSettings: true,
        agents: const [(id: 'codex', label: 'Codex'), (id: 'acp:agy', label: 'Antigravity'), (id: 'dsh', label: 'DSH')],
      ),
      watch: watch,
    );
    final requested = <HiveAgentModelTarget>[];
    final effortRequests = <String>[];
    final catalogs = {
      'codex': const HiveAgentModelCatalog(
        models: {'gpt-fixture': 'GPT Fixture'},
        reasoningByModel: {
          'gpt-fixture': {'medium': 'Medium'},
        },
        canEdit: true,
      ),
      'acp:agy': const HiveAgentModelCatalog(models: {'gemini-fixture': 'Gemini Fixture'}, canEdit: true),
    };

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hiveSourcesProvider.overrideWithValue([source]),
          settingsProvider.overrideWith(_Settings.new),
          agentNewChatCwdProvider.overrideWithValue('/fixture'),
          hiveAgentModelEffortProvider.overrideWith((ref, query) {
            effortRequests.add('${query.target.agent}/${query.model}');
            return const HiveAgentModelCatalog(
              reasoningByModel: {
                'gemini-fixture': {'low': 'Low'},
              },
              canEdit: true,
            );
          }),
          hiveAgentModelCatalogProvider.overrideWith((ref, target) {
            requested.add(target);
            return catalogs[target.agent]!;
          }),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          theme: buildDarkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => showNewRoomSheet(context), child: const Text('Open test form')),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open test form'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Составьте список фруктов');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(requested, isEmpty);

    Future<void> choose(String label, String value) async {
      final field = find.byWidgetPredicate((w) => w is HiveModelField && label.startsWith('${w.agent}, ${w.caption}:'));
      await tester.ensureVisible(field);
      final node = find.bySemanticsLabel(label);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(node).getSemanticsData().hasFlag(ui.SemanticsFlag.isButton), isTrue);
      tester.semantics.tap(find.semantics.byLabel(label));
      await tester.pumpAndSettle();
      if (label.startsWith('Antigravity, Глубина')) {
        expect(effortRequests, ['acp:agy/gemini-fixture']);
      }
      expect(find.text(value), findsOneWidget, reason: '$label must open its own provider options');
      await tester.tap(find.text(value));
      await tester.pumpAndSettle();
    }

    await choose('Codex, Модель: По умолчанию', 'GPT Fixture');
    await choose('Codex, Глубина рассуждений: По умолчанию', 'Средний');
    await choose('Antigravity, Модель: По умолчанию', 'Gemini Fixture');
    expect(find.bySemanticsLabel('Antigravity, Модель: Gemini Fixture'), findsOneWidget);
    expect(effortRequests, isEmpty);
    await choose('Antigravity, Глубина рассуждений: По умолчанию', 'Низкий');

    final start = find.text('Начать');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(requested.map((target) => target.agent), ['codex', 'acp:agy']);
    expect(requested.every((target) => identical(target.watch, watch) && target.cwd == '/fixture'), isTrue);
    expect(watch.sentAgents, ['codex', 'acp:agy', 'dsh']);
    expect(watch.sentModels, {
      'codex': (model: 'gpt-fixture', reasoningEffort: 'medium'),
      'acp:agy': (model: 'gemini-fixture', reasoningEffort: 'low'),
    });
  });
}
