import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/locale_state.dart';
import 'package:dsh_app/ui/settings/language_tile.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  group('AppLocale.resolve', () {
    test('a fixed choice wins over the system', () {
      expect(AppLocale.resolve(AppLocale.en, const [Locale('zh', 'CN')]), AppLocale.en);
      expect(AppLocale.resolve(AppLocale.zhCN, const [Locale('en', 'US')]), AppLocale.zhCN);
      expect(AppLocale.resolve(AppLocale.ru, const [Locale('en', 'US')]), AppLocale.ru);
    });

    test('any Chinese system language is Chinese', () {
      for (final l in const [
        Locale('zh'),
        Locale('zh', 'TW'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ]) {
        expect(AppLocale.resolve(null, [l]), AppLocale.zhCN, reason: '$l');
      }
    });

    test('the first Chinese, Russian or English system language decides; others are English', () {
      expect(AppLocale.resolve(null, const [Locale('ja'), Locale('zh')]), AppLocale.zhCN);
      expect(AppLocale.resolve(null, const [Locale('fr'), Locale('en')]), AppLocale.en);
      expect(AppLocale.resolve(null, const [Locale('ja')]), AppLocale.en);
      expect(AppLocale.resolve(null, const []), AppLocale.zhCN);
      expect(AppLocale.resolve(null, const [Locale('ru', 'RU')]), AppLocale.ru);
      expect(AppLocale.resolve(null, const [Locale('en'), Locale('ru')]), AppLocale.en);
    });
  });

  test('the Russian edition starts in Russian but respects explicit language settings', () {
    expect(AppLanguage.parse(null, russianEdition: true), AppLanguage.ru);
    expect(AppLanguage.parse('old-value', russianEdition: true), AppLanguage.ru);
    expect(AppLanguage.parse('system', russianEdition: true), AppLanguage.system);
    expect(AppLanguage.parse('en', russianEdition: true), AppLanguage.en);
    expect(AppLanguage.parse(null, russianEdition: false), AppLanguage.system);
  });

  test('appL10n follows AppLocale.use', () {
    expect(appL10n.commonCancel, '取消');
    AppLocale.use(AppLocale.en);
    expect(appL10n.commonCancel, 'Cancel');
    expect(appL10n.commonItemCount(1), '1 item');
    expect(appL10n.commonItemCount(3), '3 items');
    expect(appL10n.monthDay(DateTime(2026, 3, 5)), 'Mar 5');
    AppLocale.use(AppLocale.ru);
    expect(AppLocale.current, AppLocale.ru);
    expect(AppLocale.isRussian, isTrue);
    expect(AppLocale.isChinese, isFalse);
    expect(appL10n.commonCancel, 'Отмена');
    // Russian plural categories: one, few, many.
    expect(appL10n.commonItemCount(1), '1 элемент');
    expect(appL10n.commonItemCount(3), '3 элемента');
    expect(appL10n.commonItemCount(5), '5 элементов');
    AppLocale.use(const Locale('zh'));
    expect(AppLocale.current, AppLocale.zhCN);
    expect(appL10n.monthDay(DateTime(2026, 3, 5)), '3月5日');
  });

  testWidgets('context.l10n falls back to appL10n without the delegate', (tester) async {
    late String text;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            text = context.l10n.commonCancel;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(text, '取消');
  });

  testWidgets('the language row stores the choice', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildLightTheme(),
          home: const Scaffold(body: LanguageSettingsTile()),
        ),
      ),
    );
    expect(find.text('语言'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppLanguageController.prefsKey), 'en');
  });

  testWidgets('the language row offers Russian and stores it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildLightTheme(),
          home: const Scaffold(body: LanguageSettingsTile()),
        ),
      ),
    );
    expect(find.text('Русский'), findsOneWidget);
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppLanguageController.prefsKey), 'ru');
    expect(AppLanguage.ru.locale, AppLocale.ru);
  });
}
