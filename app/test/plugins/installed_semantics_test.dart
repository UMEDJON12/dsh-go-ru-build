import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/plugins/native/native_state.dart' show nativeLocaleProvider;
import 'package:dsh_app/ui/plugins/installed_tab.dart';
import 'package:dsh_app/ui/plugins/plugin_detail_sheet.dart';
import 'package:dsh_app/ui/plugins/plugins_screen.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart';
import 'support/fake_plugin_host.dart';

void main() {
  late FakePluginCarrier carrier;
  late DshClient client;

  setUp(() {
    carrier = FakePluginCarrier();
    client = DshClient.withCarrier(carrier);
    carrier.handlers['pluginManager/listBundles'] = (_) => sampleBundles;
  });
  tearDown(() => client.close());

  Future<void> pumpScreen(WidgetTester tester, {bool russian = false}) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        const PluginsScreen(),
        overrides: [...pluginOverrides(fakeHost(client)), if (russian) nativeLocaleProvider.overrideWithValue('ru')],
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder toggleFor(String title) =>
      find.descendant(of: find.widgetWithText(BundleTile, title), matching: find.byType(Switch));

  SemanticsNode detailsFor(WidgetTester tester, String title) =>
      tester.semantics.simulatedAccessibilityTraversal().singleWhere((node) {
        final data = node.getSemanticsData();
        return data.label.contains(title) &&
            data.flagsCollection.isButton &&
            data.flagsCollection.isToggled == ui.Tristate.none &&
            data.hasAction(ui.SemanticsAction.tap);
      });

  for (final (title, enabled) in [('dsh-approval-gate', true), ('会话搜索', false)]) {
    testWidgets('installed switch is named $title and reports its state', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pumpScreen(tester);
        final data = tester.getSemantics(toggleFor(title)).getSemanticsData();
        expect(data.label, title);
        expect(data.flagsCollection.isToggled, enabled ? ui.Tristate.isTrue : ui.Tristate.isFalse);
        expect(data.flagsCollection.isEnabled, ui.Tristate.isTrue);
        expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('installed avatar initial is decorative while the row and switch stay readable', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpScreen(tester);
      const title = '会话搜索';
      final row = find.widgetWithText(BundleTile, title);
      expect(find.descendant(of: row, matching: find.text('会')), findsOneWidget);
      final rowNode = detailsFor(tester, title);
      final rowData = rowNode.getSemanticsData();
      expect(rowData.label, contains(title));
      expect(rowData.label, contains('官方'));
      expect(rowData.label, contains('0.2.1-rc.2'));
      expect(rowData.label, contains('为智能体提供搜索历史会话的工具。'));
      expect(rowData.flagsCollection.isButton, isTrue);
      expect(rowData.hasAction(ui.SemanticsAction.tap), isTrue);

      // Check spoken fragments whether Text merged into the row or stayed separate.
      final spokenLines = find.semantics
          .byPredicate((node) => !node.isMergedIntoParent)
          .evaluate()
          .expand((node) => node.getSemanticsData().label.split('\n'))
          .map((line) => line.trim());
      expect(spokenLines, isNot(contains('会')));

      final switchNode = tester.getSemantics(toggleFor(title));
      final switchData = switchNode.getSemanticsData();
      expect(switchNode.id, isNot(rowNode.id));
      expect(switchData.label, title);
      expect(switchData.flagsCollection.isToggled, ui.Tristate.isFalse);
      expect(switchData.flagsCollection.isEnabled, ui.Tristate.isTrue);
      expect(switchData.hasAction(ui.SemanticsAction.tap), isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('switch and details remain separate semantic actions', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      carrier.handlers['pluginManager/setBundleEnabled'] = (args) => {
        'stage': 'enable',
        'target': args['name'],
        'changed': true,
        'application': 'applied',
      };
      await pumpScreen(tester);
      final rowNode = detailsFor(tester, 'dsh-approval-gate');
      final switchNode = tester.getSemantics(toggleFor('dsh-approval-gate'));
      expect(switchNode.id, isNot(rowNode.id));
      expect(rowNode.getSemanticsData().label, contains('dsh-approval-gate'));
      expect(rowNode.getSemanticsData().flagsCollection.isButton, isTrue);
      switchNode.owner!.performAction(switchNode.id, ui.SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(carrier.argsOf('pluginManager/setBundleEnabled').single, {'name': 'dsh-approval-gate', 'enabled': false});
      expect(find.byType(BundleSheet), findsNothing);
      final detailsNode = detailsFor(tester, 'dsh-approval-gate');
      detailsNode.owner!.performAction(detailsNode.id, ui.SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(find.byType(BundleSheet), findsOneWidget);
      expect(carrier.argsOf('pluginManager/setBundleEnabled'), hasLength(1));
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Russian plugin details and switch are unique, ordered and independently actionable', (tester) async {
    final previous = AppLocale.current;
    AppLocale.use(AppLocale.ru);
    addTearDown(() => AppLocale.use(previous));
    const package = 'ru-install-test';
    const title = 'Проверочный плагин';
    const summary = 'Описание для проверки доступности';
    carrier.handlers['pluginManager/listBundles'] = (_) => [
      bundleJson(package, title: const {'ru': title}, description: const {'ru': summary}, official: true),
    ];
    carrier.handlers['pluginManager/setBundleEnabled'] = (args) => {
      'stage': 'enable',
      'target': args['name'],
      'changed': true,
      'application': 'applied',
    };
    await pumpScreen(tester, russian: true);

    final details = detailsFor(tester, title);
    final order = tester.semantics.simulatedAccessibilityTraversal().toList();
    final toggle = order.singleWhere(
      (node) => node.label == title && node.flagsCollection.isToggled == ui.Tristate.isTrue,
    );
    expect(details.label, contains(summary));
    expect(details.label, contains(appL10n.pluginsOfficial));
    expect(order.indexOf(details), lessThan(order.indexOf(toggle)));
    expect(toggle.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(order.where((node) => node.flagsCollection.isButton && node.label.contains(title)), [details]);

    toggle.owner!.performAction(toggle.id, ui.SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(carrier.argsOf('pluginManager/setBundleEnabled').single, {'name': package, 'enabled': false});
    expect(find.byType(BundleSheet), findsNothing);
    final detailsAfterToggle = detailsFor(tester, title);
    detailsAfterToggle.owner!.performAction(detailsAfterToggle.id, ui.SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.byType(BundleSheet), findsOneWidget);
    expect(carrier.argsOf('pluginManager/setBundleEnabled'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('read-only cached plugin keeps a named disabled switch', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final bundle = PluginBundle.fromJson(bundleJson('saved-plugin', title: {'zh': '保存的插件', 'en': 'Saved plugin'}));
      await tester.pumpWidget(
        testApp(
          Scaffold(body: BundleTile(bundle: bundle, readOnly: true, displaySnapshot: true)),
          overrides: pluginOverrides(fakeHost(client)),
        ),
      );
      await tester.pumpAndSettle();
      final data = tester.getSemantics(find.byType(Switch)).getSemanticsData();
      expect(data.label, contains('保存的插件'));
      expect('保存的插件'.allMatches(data.label), hasLength(1));
      expect(data.flagsCollection.isToggled, ui.Tristate.isTrue);
      expect(data.flagsCollection.isEnabled, ui.Tristate.isFalse);
      expect(data.hasAction(ui.SemanticsAction.tap), isFalse);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      expect(carrier.argsOf('pluginManager/setBundleEnabled'), isEmpty);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
