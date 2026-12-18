import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/app_info.dart';
import 'package:dsh_app/state/locale_state.dart';
import 'package:dsh_app/ui/settings/about_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('новая установка русской сборки: без настроек открывается русский экран с атрибуцией', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prior = AppLanguageController.initial;
    final semantics = tester.ensureSemantics();
    try {
      await AppLanguageController.load();
      final language = AppLanguageController.initial;
      expect(AppInfo.name, 'DSH Go RU');
      expect(language, AppLanguage.ru);
      expect(AppLocale.resolve(language.locale, const [Locale('en', 'US')]), AppLocale.ru);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: language.locale,
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            theme: buildLightTheme(),
            home: const AboutPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The page draws both expanded and collapsed titles; only one is spoken.
      expect(find.semantics.byLabel('О DSH Go RU'), findsOne);
      expect(find.textContaining('Независимая русскоязычная сборка'), findsOneWidget);
      expect(find.byKey(const ValueKey('about-original-project')), findsOneWidget);
    } finally {
      semantics.dispose();
      AppLanguageController.initial = prior;
    }
  }, skip: !AppInfo.isRussianEdition);
}
