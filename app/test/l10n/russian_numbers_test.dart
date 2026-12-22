import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/balance_state.dart';
import 'package:dsh_app/ui/chat/balance_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Russian balance and threshold use a decimal comma without changing other locales', () {
    final original = AppLocale.current;
    addTearDown(() => AppLocale.use(original));
    const funds = DeepSeekBalance(currency: 'CNY', total: 110.04);
    AppLocale.use(AppLocale.ru);
    expect(formatMoney(funds), '¥110,04');
    expect(formatThreshold(0.5), '¥0,5');
    AppLocale.use(AppLocale.en);
    expect(formatMoney(funds), '¥110.04');
    expect(formatThreshold(0.5), '¥0.5');
  });

  test('Russian singular category keeps the actual count, including compound time', () {
    final ru = lookupL10n(AppLocale.ru);
    expect(ru.engineFieldItemCount(1), '1 элемент');
    expect(ru.engineFieldItemCount(21), '21 элемент');
    expect(ru.engineFieldItemCount(22), '22 элемента');
    expect(ru.engineFieldItemCount(25), '25 элементов');
    expect(ru.engineFieldByteCount(101), '101 байт');
    expect(ru.engineProviderAddModels(21), 'Добавить 21 модель');
    expect(ru.companionNoticesToday(0, 21), 'Сегодня пришло 0 · она отозвалась 21 раз');
    expect(ru.chatHeaderJobs(31), '31 фоновая задача');
    expect(ru.viewReplayHoursMinutes(21, 31), '21 ч 31 мин');
    expect(ru.hubGroupAi, 'ИИ');
    expect(ru.tavernDraftAiTitle, 'ИИ');
  });
}
