# Фикстуры ACP

* upstream-acp.mjs: файл test/fixtures/mock-acp-hardening.mjs из
  [amlyczz/dsh-agy-link, v0.6.167](https://github.com/amlyczz/dsh-agy-link/blob/v0.6.167/test/fixtures/mock-acp-hardening.mjs),
  без изменений, MIT, см. ../vendor/agy-link-0.6.167/LICENSE.
  SHA-256: 1a685c8e59fea92314fb8edf701c3780fb5147976ed98af3d36a7c399663335e.
* transport.mjs: локальный воспроизводитель ACP с дроблением UTF-8, ошибками,
  вложенными статусами, альтернативными схемами конфигурации, неполным и нормальным завершением.
* cli.mjs: имитация общения с клиентом для проверок инструментов и вложений.

Фикстуры не используют данные аккаунта или внутренние адреса Google.
Это не записи бесед с реальным сервером. Настоящий клиент агентов отдельно проверяется
скриптом ../antigravity-probe.mjs с заведомо новым пустым профилем, до session/new включительно.

## Регрессии ru.5

Формат обычного ответа — JSON-RPC 2.0, по одному сообщению в строке.
В session/update поле params.update.sessionUpdate различает блоки
agent_thought_chunk и agent_message_chunk, видимый текст — content.text при
content.type=text. Уведомления tool_call/tool_call_update описывают работу и
не дают права на выполнение. Рабочий вызов инструмента идёт отдельно через
MCP tools/call и проверку DSH. Клиент не читает внутренний HTTP-поток Google.

Режимы recover и post-tool в transport.mjs имитируют завершение хода только
с размышлениями и успешный ответ на одно продолжение. late и batch-blocks —
защитные сценарии задержки и массива блоков, не утверждение о наблюдении
такого ответа Google. thought проверяет исчерпание попытки без видимого
ответа. Отдельно проверяются явные ошибки, опасные имена, чужие сеансы,
отмена и отсутствие повторной отправки инструмента. В cli.mjs проверено
сохранение контекста и ограничение продолжения после действий.
Сравнение с upstream: [разбор](https://github.com/amlyczz/dsh-agy-link/blob/e8ba327d91add02b3f72d64567935a9aec623b35/src/features/acp/protocol.ts),
[условия продолжения](https://github.com/amlyczz/dsh-agy-link/blob/e8ba327d91add02b3f72d64567935a9aec623b35/src/features/acp/settle.ts),
[исходные тесты](https://github.com/amlyczz/dsh-agy-link/blob/e8ba327d91add02b3f72d64567935a9aec623b35/test/features/acp/acp-thinking-only-post-tool.test.ts).
