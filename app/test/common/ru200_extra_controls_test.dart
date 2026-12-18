import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/engine_settings/field_sheets.dart';
import 'package:dsh_app/ui/engine_settings/schema_fields.dart';
import 'package:dsh_app/ui/fx/bot_avatar/bot_avatar.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart' show SchemaMeta;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _open(WidgetTester tester, Widget body) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: AppLocale.ru,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        theme: buildLightTheme(),
        home: Scaffold(body: Center(child: body)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Iterable<SemanticsNode> _reader(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal();

void main() {
  setUp(() {
    final old = AppLocale.current;
    AppLocale.use(AppLocale.ru);
    addTearDown(() => AppLocale.use(old));
  });
  testWidgets('Числовой параметр движка: шкала названа и меняет значение, а не процент диапазона', (tester) async {
    await _open(
      tester,
      NumberFieldSheet(
        title: 'Число шагов',
        meta: const SchemaMeta(min: 0, max: 8, step: 1),
        unit: FieldUnit.plain,
        current: 3,
        inherited: 2,
        modified: true,
        onSubmit: (_) async => true,
        onReset: () async => true,
      ),
    );
    SemanticsNode slider() =>
        _reader(tester).singleWhere((n) => n.getSemanticsData().hasAction(SemanticsAction.increase));
    final node = slider();
    expect(node.label, 'Число шагов');
    expect(node.getSemanticsData().value, '3');
    expect(node.getSemanticsData().hasAction(SemanticsAction.decrease), isTrue);
    // Target the one merged node exposed in traversal, not both it and its internal Slider.
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(slider().getSemanticsData().value, '4');
  });
  testWidgets('Действие аватара доступно, а декоративная копия не перехватывает фокус', (tester) async {
    await _open(
      tester,
      const Row(
        children: [
          BotAvatar(type: BotAvatarType.star, shading: BotAvatarShading.crisp),
          BotAvatar(type: BotAvatarType.ghost, shading: BotAvatarShading.crisp, excludeFromSemantics: true),
        ],
      ),
    );
    final button = _reader(tester).singleWhere((n) => n.label.contains('Аватар бота:'));
    expect(button.label, 'Аватар бота: звезда, ожидает');
    expect(button.flagsCollection.isButton, isTrue);
    expect(button.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(find.semantics.byLabel(button.label));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    BotAvatar.clearStillCache();
  });
  testWidgets('Меню выделенного текста: есть ровно один доступный обработчик', (tester) async {
    var count = 0;
    await _open(
      tester,
      Builder(
        builder: (context) =>
            glassSelectionControls.buildHandle(context, TextSelectionHandleType.collapsed, 16, () => count++),
      ),
    );
    const label = 'Меню выделенного текста';
    final handle = _reader(tester).singleWhere((n) => n.label == label);
    expect(handle.flagsCollection.isButton, isTrue);
    tester.semantics.tap(find.semantics.byLabel(label));
    await tester.pump();
    expect(count, 1);
  });
}
