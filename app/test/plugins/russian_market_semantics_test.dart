import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/plugins_state.dart';
import 'package:dsh_app/ui/plugins/plugin_widgets.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a Russian market button names its plugin and avatar does not introduce a focus stop', (tester) async {
    final semantics = tester.ensureSemantics();
    AppLocale.use(AppLocale.ru);
    try {
      var invoked = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          home: Scaffold(
            body: Column(
              children: [
                const PluginAvatar(name: 'review', title: 'Проверка'),
                PluginInstallButton(
                  status: MarketInstallStatus.notInstalled,
                  pluginName: 'Проверка',
                  onPressed: () => invoked++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('П'), findsNothing);
      const label = 'Установить: Проверка';
      final button = find.bySemanticsLabel(label);
      expect(button, findsOneWidget);
      expect(tester.getSemantics(button).getSemanticsData().flagsCollection.isButton, isTrue);
      tester.semantics.tap(find.semantics.byLabel(label));
      await tester.pump();
      expect(invoked, 1);
    } finally {
      AppLocale.use(AppLocale.zhCN);
      semantics.dispose();
    }
  });
}
