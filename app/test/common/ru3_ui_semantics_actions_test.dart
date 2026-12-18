import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/ui/agents/agent_widgets.dart';
import 'package:dsh_app/ui/common/overview_card.dart';
import 'package:dsh_app/ui/common/status_dot.dart';
import 'package:dsh_app/ui/features/schedule_editor/schedule_pickers.dart';
import 'package:dsh_app/ui/forum/forum_home_page.dart';
import 'package:dsh_app/ui/forum/forum_search_page.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:dsh_app/ui/shell/drawer/folder_sheets.dart';
import 'package:dsh_app/ui/shell/page_frame.dart';
import 'package:dsh_app/ui/tavern/tavern_lorebook_page.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/ui/wallpaper/wallpaper_preview_page.dart';
import 'package:dsh_app/ui/workspace/workspace_switcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../forum/support.dart' show FakeForumApi, forumOverrides;
import '../workspace/support.dart' show sampleWorkspaceHost, workspaceOverrides;

final _ru = lookupL10n(AppLocale.ru);

Future<void> _mount(WidgetTester tester, Widget home, {List<Override> overrides = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: AppLocale.ru,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: buildLightTheme(),
        home: home,
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump(const Duration(milliseconds: 450));
}

_SemanticsMatch _byTitle(String title, {bool tap = true, ui.Tristate? toggle}) =>
    _SemanticsMatch(title, tap: tap, toggle: toggle);

class _SemanticsMatch {
  const _SemanticsMatch(this.title, {required this.tap, this.toggle});

  final String title;
  final bool tap;
  final ui.Tristate? toggle;

  SemanticsFinder get finder => find.semantics.byPredicate((node) {
    final data = node.getSemanticsData();
    return !node.isMergedIntoParent &&
        (data.label == title || data.label.startsWith('$title\n')) &&
        data.hasAction(ui.SemanticsAction.tap) == tap &&
        (toggle == null || data.flagsCollection.isToggled == toggle);
  });

  void activate(WidgetTester tester) => tester.semantics.tap(finder);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('labeled card, independent footer, and glass icon all activate once', (tester) async {
    final events = <String>[];
    await _mount(
      tester,
      Scaffold(
        body: ListView(
          children: [
            OverviewCard(
              leading: const Icon(AppIcons.workspace),
              title: const Text('Обзор'),
              semanticLabel: 'Открыть обзор',
              onTap: () => events.add('card'),
              footer: const Text('Открыть историю'),
              onFooterTap: () => events.add('footer'),
            ),
            GlassIconButton(icon: AppIcons.settings, tooltip: 'Параметры', onPressed: () => events.add('settings')),
            const GlassIconButton(icon: AppIcons.close, tooltip: 'Недоступно', onPressed: null),
          ],
        ),
      ),
    );
    for (final title in ['Открыть обзор', 'Открыть историю', 'Параметры']) {
      _byTitle(title).activate(tester);
    }
    expect(events, ['card', 'footer', 'settings']);
    final disabled = _byTitle('Недоступно', tap: false).finder.evaluate().single;
    expect(disabled.getSemanticsData().flagsCollection.isEnabled, ui.Tristate.isFalse);
  });

  testWidgets('agent status and calendar selection retain their real actions', (tester) async {
    var actions = 0;
    await _mount(
      tester,
      Scaffold(
        body: ListView(
          children: [
            AgentRow(
              name: 'Агент',
              title: 'Помощник',
              subtitle: const Text('Задача'),
              tone: StatusTone.idle,
              stateLabel: 'Готов',
              onTap: () => actions++,
            ),
            DayKey(label: '1', semanticLabel: 'Понедельник', selected: true, onTap: () => actions++),
            const DayKey(label: '2', semanticLabel: 'Вторник', selected: false, onTap: null),
          ],
        ),
      ),
    );
    _byTitle(_ru.botsAgentSemantics('Помощник', 'Готов')).activate(tester);
    final day = _byTitle('Понедельник');
    expect(day.finder.evaluate().single.getSemanticsData().flagsCollection.isSelected, ui.Tristate.isTrue);
    day.activate(tester);
    final disabled = _byTitle('Вторник', tap: false).finder.evaluate().single.getSemanticsData();
    expect(disabled.flagsCollection.isSelected, ui.Tristate.isFalse);
    expect(disabled.flagsCollection.isEnabled, ui.Tristate.isFalse);
    expect(actions, 2);
  });

  testWidgets('the folder sheet announces both states and changes through the chosen row', (tester) async {
    FolderPick? result;
    await _mount(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showMoveToFolderSheet(
                context,
                folders: const [
                  DrawerFolder(id: 'a', name: 'Книги'),
                  DrawerFolder(id: 'b', name: 'Работа'),
                ],
                counts: const {},
                currentFolder: 'a',
              );
            },
            child: const Text('Открыть папки'),
          ),
        ),
      ),
    );
    _byTitle('Открыть папки').activate(tester);
    await _settle(tester);
    final heading = _byTitle(_ru.shellMoveToFolder, tap: false).finder.evaluate().single.getSemanticsData();
    expect(heading.flagsCollection.isHeader, isTrue);
    final current = _byTitle('Книги').finder.evaluate().single.getSemanticsData();
    final next = _byTitle('Работа');
    expect(current.flagsCollection.isSelected, ui.Tristate.isTrue);
    expect(next.finder.evaluate().single.getSemanticsData().flagsCollection.isSelected, ui.Tristate.isFalse);
    next.activate(tester);
    await _settle(tester);
    expect(result, isA<PickFolder>().having((value) => value.folderId, 'id', 'b'));
  });

  testWidgets('a row action and its switch remain separate in settings and the Tavern', (tester) async {
    final actions = <String>[];
    var on = false;
    await _mount(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(
            children: [
              SettingsSection(
                children: [
                  SettingsTile(
                    title: 'Профиль',
                    onTap: () => actions.add('open-profile'),
                    trailingSemanticLabel: 'Профиль',
                    trailing: Switch(
                      value: on,
                      onChanged: (v) => setState(() {
                        on = v;
                        actions.add('switch-profile');
                      }),
                    ),
                  ),
                  TavernBookEntryRow(
                    entry: {'comment': 'Атлас', 'enabled': true},
                    onOpen: () => actions.add('open-lore'),
                    onEnabled: (v) => actions.add('switch-lore-$v'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final genericProfile = find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return !node.isMergedIntoParent &&
          data.label.startsWith('Профиль') &&
          data.flagsCollection.isToggled == ui.Tristate.none &&
          data.hasAction(ui.SemanticsAction.tap);
    });
    tester.semantics.tap(genericProfile);
    _byTitle('Профиль', toggle: ui.Tristate.isFalse).activate(tester);
    await tester.pump();
    expect(_byTitle('Профиль', toggle: ui.Tristate.isTrue).finder, findsOne);
    final genericLore = find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return !node.isMergedIntoParent &&
          data.label.startsWith('Атлас') &&
          data.flagsCollection.isToggled == ui.Tristate.none &&
          data.hasAction(ui.SemanticsAction.tap);
    });
    tester.semantics.tap(genericLore);
    _byTitle('Атлас', toggle: ui.Tristate.isTrue).activate(tester);
    expect(actions, ['open-profile', 'switch-profile', 'open-lore', 'switch-lore-false']);
  });

  testWidgets('multiple choices announce checked and unchecked without a radio group', (tester) async {
    var checked = false;
    await _mount(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => SettingsSection(
            children: [
              SettingsTile(
                title: 'Персонаж',
                checked: checked,
                onTap: () => setState(() => checked = !checked),
                trailing: Icon(checked ? AppIcons.checkboxOn : AppIcons.checkboxOff),
              ),
            ],
          ),
        ),
      ),
    );
    final choice = _byTitle('Персонаж');
    expect(choice.finder.evaluate().single.getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isFalse);
    choice.activate(tester);
    await tester.pump();
    expect(choice.finder.evaluate().single.getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isTrue);
  });

  testWidgets('workspace switcher opens its real sheet from screen-reader activation', (tester) async {
    await _mount(
      tester,
      Scaffold(body: WorkspaceSwitcher(onManage: () {})),
      overrides: workspaceOverrides(sampleWorkspaceHost(), livePrefs: true),
    );
    _byTitle(_ru.remoteWorkspaceSwitcherSemantics(_ru.remoteWorkspaceAllChats)).activate(tester);
    await _settle(tester);
    expect(find.byType(WorkspaceSheet), findsOneWidget);
  });

  testWidgets('the forum search button opens the real search page', (tester) async {
    await _mount(tester, const ForumHomePage(), overrides: forumOverrides(FakeForumApi()));
    _byTitle(_ru.remoteForumSearch).activate(tester);
    await _settle(tester);
    expect(find.byType(ForumSearchPage), findsOneWidget);
  });

  testWidgets('wallpaper preview keeps sample text and has a named close action', (tester) async {
    await _mount(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) =>
              TextButton(onPressed: () => showWallpaperPreview(context), child: const Text('Открыть предпросмотр')),
        ),
      ),
    );
    _byTitle('Открыть предпросмотр').activate(tester);
    await _settle(tester);
    expect(find.byType(WallpaperPreviewPage), findsOneWidget);
    expect(_byTitle(_ru.wallpaperSampleQuestion, tap: false).finder, findsOne);
    _byTitle(_ru.commonClose).activate(tester);
    await _settle(tester);
    expect(find.byType(WallpaperPreviewPage), findsNothing);
  });
}
