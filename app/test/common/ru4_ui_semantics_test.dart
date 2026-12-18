// Exercise the production controls with real semantic actions while both
// pages still paint. This is not a substitute for an Android reader run.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/bots/bot_chat_kit.dart';
import 'package:dsh_app/ui/bots/new_room_sheet.dart';
import 'package:dsh_app/ui/common/app_sheet.dart';
import 'package:dsh_app/ui/common/expand_reveal.dart';
import 'package:dsh_app/ui/common/expandable_toolbar.dart';
import 'package:dsh_app/ui/common/sheet_navigator.dart';
import 'package:dsh_app/ui/companion/companion_log.dart';
import 'package:dsh_app/ui/notify/background_net_host.dart';
import 'package:dsh_app/ui/settings/appearance/hue_slider.dart';
import 'package:dsh_app/ui/speech/call/call_parts.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../bots/support.dart' show FakeDsBotTransport, dsBotOverrides;
import '../chat/reader_regression_test.dart' show globalBounds, hitAt;

final _ru = lookupL10n(AppLocale.ru);

Future<void> _mount(WidgetTester tester, Widget body, {List<Override> overrides = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: AppLocale.ru,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: buildLightTheme(),
        home: Scaffold(body: body),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(accessibleNavigation: true, disableAnimations: false),
          child: AppMotionScope(fluid: false, dynamicToolbar: true, child: child!),
        ),
      ),
    ),
  );
  await _frames(tester);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

SemanticsFinder _named(String name) => find.semantics.byPredicate(
  (node) => !node.isMergedIntoParent && (node.label == name || node.label.startsWith('$name\n')),
);

SemanticsNode _action(String name) {
  final node = _named(name).evaluate().single;
  final data = node.getSemanticsData();
  expect(data.flagsCollection.isHidden, isFalse, reason: name);
  expect(data.hasAction(ui.SemanticsAction.tap), isTrue, reason: name);
  final bounds = globalBounds(node);
  expect(bounds.height, greaterThan(8), reason: name);
  expect(bounds.width, greaterThan(8), reason: name);
  expect(hitAt(node.owner!.rootSemanticsNode!, bounds.center)?.id, node.id, reason: 'Explore by touch: $name');
  return node;
}

void _tap(WidgetTester tester, String name) {
  _action(name);
  tester.semantics.tap(_named(name));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('nested sheet: the page sliding away neither speaks nor keeps an action on push and pop', (tester) async {
    await _mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showAppSheet<void>(
            context,
            glass: false,
            builder: (_) => SheetNavigator(
              root: (context) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SheetHeader('Уровень один'),
                  TextButton(
                    onPressed: () => SheetNavigator.of(context).push((_) => const SheetHeader('Уровень два')),
                    child: const Text('Следующая страница'),
                  ),
                ],
              ),
            ),
          ),
          child: const Text('Открыть меню'),
        ),
      ),
    );
    _tap(tester, 'Открыть меню');
    await _frames(tester);
    _tap(tester, 'Следующая страница');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(find.text('Следующая страница'), findsOneWidget, reason: 'still painting');
    expect(_named('Следующая страница'), findsNothing);
    expect(_named('Уровень один'), findsNothing);
    expect(_named('Уровень два'), findsOne);
    await _frames(tester);
    _tap(tester, _ru.commonBack);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_named('Уровень два'), findsNothing);
    expect(_named(_ru.commonBack), findsNothing);
    await _frames(tester);
    _action('Следующая страница');
    _tap(tester, _ru.commonClose);
    await _frames(tester);
    expect(find.byType(SheetNavigator), findsNothing);
  });

  testWidgets('a folded row cannot retain a cropped or active child during a rapid reversal', (tester) async {
    var open = true;
    var count = 0;
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) => Column(
          children: [
            TextButton(onPressed: () => update(() => open = !open), child: const Text('Показать или скрыть')),
            ExpandReveal(
              open: open,
              child: TextButton(onPressed: () => count++, child: const Text('Внутри')),
            ),
          ],
        ),
      ),
    );
    _tap(tester, 'Внутри');
    _tap(tester, 'Показать или скрыть');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Внутри'), findsOneWidget);
    expect(_named('Внутри'), findsNothing);
    _tap(tester, 'Показать или скрыть');
    await tester.pump();
    await _frames(tester);
    _tap(tester, 'Внутри');
    expect(count, 2);
    _tap(tester, 'Показать или скрыть');
    await _frames(tester);
    expect(_named('Внутри'), findsNothing);
    _tap(tester, 'Показать или скрыть');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    expect(_named('Внутри'), findsNothing);
    await _frames(tester);
    _action('Внутри');
  });

  testWidgets('changing and dismissing a toolbar makes only its current panel actionable', (tester) async {
    late StateSetter redraw;
    var open = true;
    var title = 'Первая панель';
    final events = <String>[];
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) {
          redraw = update;
          final name = title;
          return ExpandableToolbar(
            expanded: open,
            decoratePanel: false,
            panelKey: ValueKey(name),
            panel: open ? TextButton(onPressed: () => events.add(name), child: Text(name)) : null,
          );
        },
      ),
    );
    _tap(tester, title);
    redraw(() => title = 'Вторая панель');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('Первая панель'), findsOneWidget);
    expect(_named('Первая панель'), findsNothing);
    _tap(tester, title);
    redraw(() => open = false);
    await tester.pump();
    expect(_named('Вторая панель'), findsNothing);
    await _frames(tester);
    expect(events, ['Первая панель', 'Вторая панель']);
  });

  testWidgets('background line: dismiss and settings are independent, and disappear before the fade ends', (
    tester,
  ) async {
    var open = true;
    final events = <String>[];
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) => Stack(
          children: [
            BackgroundLineSlot(
              child: !open
                  ? null
                  : BackgroundLinePill(
                      icon: AppIcons.offline,
                      text: 'Сеть ограничена',
                      action: 'Изменить',
                      onAction: () => events.add('open'),
                      onDismiss: () => update(() {
                        open = false;
                        events.add('close');
                      }),
                    ),
            ),
          ],
        ),
      ),
    );
    final label = _action('Сеть ограничена');
    final action = _action('Изменить');
    expect(globalBounds(label).overlaps(globalBounds(action)), isFalse);
    expect(label.getSemanticsData().hasAction(ui.SemanticsAction.dismiss), isTrue);
    _tap(tester, 'Изменить');
    expect(events, ['open']);
    tester.semantics.dismiss(_named('Сеть ограничена'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));
    expect(find.text('Изменить'), findsOneWidget);
    expect(_named('Изменить'), findsNothing);
    expect(_named('Сеть ограничена'), findsNothing);
    expect(events, ['open', 'close']);
    await _frames(tester);
  });

  testWidgets('companion half drawer: semantic expand and dismiss, no focus on the fading log', (tester) async {
    var shown = true;
    final events = <String>[];
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) => CompanionLogTransition(
          child: shown
              ? CompanionLog(
                  name: 'Мира',
                  entries: const [CompanionLogEntry.her('Привет')],
                  layout: CompanionLogLayout.half,
                  onExpand: () => events.add('expand'),
                  onClose: () => update(() {
                    shown = false;
                    events.add('close');
                  }),
                )
              : null,
        ),
      ),
    );
    final handle = _action(_ru.companionLogExpand);
    expect(handle.getSemanticsData().hasAction(ui.SemanticsAction.dismiss), isTrue);
    expect(handle.getSemanticsData().hasAction(ui.SemanticsAction.scrollUp), isFalse);
    _tap(tester, _ru.companionLogExpand);
    tester.semantics.dismiss(_named(_ru.companionLogExpand));
    await tester.pump();
    expect(_named(_ru.companionLogExpand), findsNothing);
    expect(events, ['expand', 'close']);
    await _frames(tester);
  });

  testWidgets('a standalone half log opens and contracts its actual contents rather than dismissing on expand', (
    tester,
  ) async {
    var closed = 0;
    await _mount(
      tester,
      CompanionLog(
        name: 'Мира',
        entries: const [CompanionLogEntry.her('Привет')],
        layout: CompanionLogLayout.half,
        onClose: () => closed++,
      ),
    );
    _tap(tester, _ru.companionLogExpand);
    await _frames(tester);
    expect(_named(_ru.companionLogExpand), findsNothing);
    _tap(tester, _ru.companionLogHalf);
    await _frames(tester);
    expect(closed, 0);
    _action(_ru.companionLogExpand);
    tester.semantics.dismiss(_named(_ru.companionLogExpand));
    expect(closed, 1);
  });

  testWidgets('real group creation: member checkbox states toggle independently; name remains editable without IME', (
    tester,
  ) async {
    final fake = FakeDsBotTransport();
    await _mount(
      tester,
      Builder(
        builder: (context) => TextButton(onPressed: () => showNewRoomSheet(context), child: const Text('Новая группа')),
      ),
      overrides: dsBotOverrides(fake),
    );
    _tap(tester, 'Новая группа');
    await _frames(tester);
    final member = _action('Writer');
    expect(member.getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isFalse);
    _tap(tester, 'Writer');
    await tester.pump();
    expect(_action('Writer').getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isTrue);
    expect(_action('Coder').getSemanticsData().flagsCollection.isChecked, ui.CheckedState.isFalse);
    final field = find.semantics.byPredicate(
      (node) => !node.isMergedIntoParent && node.getSemanticsData().flagsCollection.isTextField,
    );
    expect(field.evaluate().single.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
    tester.semantics.setText(field, 'Первая\nгруппа');
    await tester.pump();
    final input = tester.widget<TextField>(find.byKey(const ValueKey('room-name')));
    expect(input.controller!.text, 'Перваягруппа');
    expect(input.focusNode!.hasFocus, isFalse);
    expect(fake.calls.where((call) => call.$1 == 'create-room'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a group avatar opens the private chat, not the text or the read-more action', (tester) async {
    final events = <String>[];
    await _mount(
      tester,
      GroupMessage(
        item: const DsBotItem(kind: DsBotItemKind.bot, botId: 'b2', text: 'Текст сообщения'),
        bot: const DsBot(id: 'b2', name: 'Мира'),
        continued: false,
        onOpenBot: () => events.add('bot'),
        onShowAll: () => events.add('full'),
      ),
    );
    _tap(tester, '${_ru.botsPrivateChat}: Мира');
    expect(events, ['bot']);
    _tap(tester, _ru.botsShowAll);
    expect(events, ['bot', 'full']);
  });

  testWidgets('call controls stop advertising taps when disabled; the status is read once during a change', (
    tester,
  ) async {
    var active = true;
    var muted = false;
    final events = <String>[];
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) => Column(
          children: [
            CallStatus(text: muted ? 'Микрофон выключен' : 'Идёт разговор'),
            CallKey(
              icon: AppIcons.voice,
              label: 'Микрофон',
              on: muted,
              blur: false,
              onTap: !active
                  ? null
                  : () => update(() {
                      muted = !muted;
                      events.add('mute');
                    }),
            ),
            HangUpKey(
              icon: AppIcons.hangUp,
              label: 'Завершить звонок',
              onTap: !active
                  ? null
                  : () => update(() {
                      active = false;
                      events.add('end');
                    }),
            ),
          ],
        ),
      ),
    );
    _tap(tester, 'Микрофон');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 25));
    expect(_named('Идёт разговор'), findsNothing);
    expect(_named('Микрофон выключен'), findsOne);
    expect(_action('Микрофон').getSemanticsData().flagsCollection.isToggled, ui.Tristate.isTrue);
    _tap(tester, 'Завершить звонок');
    await tester.pump();
    for (final name in ['Микрофон', 'Завершить звонок']) {
      final data = _named(name).evaluate().single.getSemanticsData();
      expect(data.flagsCollection.isEnabled, ui.Tristate.isFalse);
      expect(data.hasAction(ui.SemanticsAction.tap), isFalse);
    }
    expect(events, ['mute', 'end']);
    await _frames(tester);
  });

  testWidgets('hue exposes precise steps without an accidental synthetic tap at 180 degrees', (tester) async {
    var hue = 350.0;
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, update) =>
            HueSlider(hue: hue, brightness: Brightness.light, onChanged: (value) => update(() => hue = value)),
      ),
    );
    final finder = _named(_ru.pluginsHue);
    final data = finder.evaluate().single.getSemanticsData();
    expect(data.hasAction(ui.SemanticsAction.tap), isFalse);
    expect(data.hasAction(ui.SemanticsAction.scrollLeft), isFalse);
    tester.semantics.increase(finder);
    await tester.pump();
    expect(hue, 5);
    tester.semantics.decrease(finder);
    await tester.pump();
    expect(hue, 350);
  });
}
