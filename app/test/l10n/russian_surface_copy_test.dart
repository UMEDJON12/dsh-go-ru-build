import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/themes/theme_pack.dart';
import 'package:dsh_app/ui/settings/appearance/theme_studio_colors.dart';
import 'package:dsh_app/ui/settings/appearance/theme_studio_controls.dart';
import 'package:dsh_app/ui/settings/appearance/theme_studio_problems.dart';
import 'package:dsh_app/ui/workshop/workshop_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('Russian editor labels, errors and workshop kinds do not fall back to English', () {
    AppLocale.use(AppLocale.ru);
    expect(studioText('恢复默认', 'Reset', 'Сбросить'), 'Сбросить');
    expect(studioColorName('backdropTop'), 'Верх фона');
    expect(
      studioProblemText('theme.json shapes.cornerScale must be between 0.0 and 1.6'),
      '«Общее скругление»: введите значение от 0 до 1.6.',
    );
    expect(studioProblemText('Unknown theme.json field: example'), 'Поля «example» нет.');
    expect(ThemePack.paper.displayName('ru'), 'Бумага и чернила');
    expect(workshopKindText(appL10n, 'theme'), 'Темы');
    expect(appL10n.botsTerminalReadOutput, 'Прочитать вывод терминала');
    expect(appL10n.botsTerminalOutputEmpty, 'Вывода пока нет');
    expect(appL10n.botsTerminalOutputRefresh, 'Обновить вывод');
  });

  test('English and Chinese editor string selection still works', () {
    AppLocale.use(AppLocale.en);
    expect(studioColorName('backdropTop'), 'Backdrop top');
    expect(workshopKindText(appL10n, 'theme'), 'Themes');
    expect(ThemePack.paper.displayName('en'), 'Paper & Ink');

    AppLocale.use(AppLocale.zhCN);
    expect(studioColorName('backdropTop'), '背景上端');
    expect(workshopKindText(appL10n, 'theme'), '主题包');
  });
}
