# DSH Go RU 2.4.0-ru.1

- **Официальная база:** `v2.4.0` (`89e66cfa3ea76d04e7e6995f0e6804e3b9d70a02`)
- **Предыдущая RU-версия:** `2.3.3-ru.8` (`cd675b2f01318c29ba1a02cc02bc20d08bf1c8b1`, `versionCode 12302353`)
- **Целевая версия:** `2.4.0-ru.1` (`versionCode 101021553`)
- **Пакет / ABI:** `com.umedjon.dshgo.ru` / `arm64-v8a`
- **Встроенный runtime:** `r17-dsh0.3.0-rc.2-node24.22.3-ubuntu24.04.5-2bc66a5cfd92` (из официального `dsh-go-2.4.0-arm64.apk`, SHA-256 `e1178796a061a30c69aba1cb09211007b8a363923f2c7433991903e493215bfc`) + патч 10 модулей `tooling/ru_bridge.py`

## Основные изменения
1. Полный 3-сторонний перенос всех доработок RU (включая `ru.7`/`ru.8`) на стабильную базу `v2.4.0`.
2. Официальная поддержка **ACP Form Elicitation (`elicitation/create`, `mode: "form"`)** для `/grill-me` и `ask_question` в Node.js-бридже, `packages/dsh_client` и доступной карточке `AcpElicitationCard` во Flutter UI (Jieshuo+ / TalkBack).
3. Интегрированы нововведения `v2.4.0`: матовые диалоги (`ConfirmDialog` / `ActionDialog` / `DiscardGuard` / `showTextSheet`), уведомления над полем ввода, широкие таблицы и предпросмотр файлов/результатов Hive, улучшенная стабильность движка и межхостовый Hive.
