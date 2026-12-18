// Russian presentation copy for DSH 0.3.0-rc.2 and earlier compatible hosts. Module keys come from the
// pinned ARM64 runtime's bundle manifests; keys must never be translated.
// This data does not change the loader, tool permissions, or saved settings.

const engineComponentCopyRu = <String, ({String title, String description})>{
  '@deepseek-ai/dsh-app-cast': (
    title: 'Трансляция окна приложения',
    description: 'Передаёт изображение окна с компьютера для просмотра во время работы агента.',
  ),
  '@deepseek-ai/dsh-computer-use': (
    title: 'Способы управления компьютером',
    description: 'Объединяет доступные средства управления компьютером в одном списке.',
  ),
  '@deepseek-ai/dsh-cua': (
    title: 'Управление компьютером',
    description: 'Добавляет панель управления компьютером для совместимых настольных систем.',
  ),
  '@deepseek-ai/dsh-cua-animations': (
    title: 'Анимация действий на компьютере',
    description: 'Наглядно показывает перемещения указателя и другие действия агента.',
  ),
  '@deepseek-ai/dsh-cua-macos': (
    title: 'Управление компьютером Mac',
    description: 'Подключает средства управления окнами и вводом в macOS.',
  ),
  '@deepseek-ai/dsh-cua-windows': (
    title: 'Управление компьютером Windows',
    description: 'Подключает средства управления окнами и вводом в Windows.',
  ),
  '@deepseek-ai/dsh-cua/runtime-group': (
    title: 'Службы управления компьютером',
    description: 'Загружает компоненты управления для текущей операционной системы.',
  ),
  '/opt/dsh-app/auth/index.mjs': (
    title: 'Вход через подписку',
    description: 'Подключает ChatGPT, Claude и Google Antigravity к локальному движку.',
  ),
  '/opt/dsh-app/phone/skills.mjs': (
    title: 'Навыки телефона',
    description: 'Предоставляет агенту сохранённые сценарии управления телефоном.',
  ),
  '/opt/dsh-app/phone/diagnostics-policy.mjs': (
    title: 'Разрешения диагностического сеанса',
    description: 'Запрещает использование инструментов в диагностическом сеансе.',
  ),
  '@deepseek-ai/cordis-plugin-timer': (
    title: 'Служба таймеров',
    description: 'Позволяет плагинам выполнять действия с задержкой и по расписанию.',
  ),
  '@deepseek-ai/dsh-acp': (
    title: 'Служба ACP',
    description: 'Подключает агента к средствам автоматизации по JSON-RPC через стандартные потоки ввода и вывода.',
  ),
  '@deepseek-ai/dsh-acp-app': (
    title: 'Профиль ACP',
    description: 'Добавляет к ядру DSH обмен данными по ACP и управление процессом для автоматизации.',
  ),
  '@deepseek-ai/dsh-action-cards': (
    title: 'Карточки действий',
    description: 'Добавляет под ответом кнопки экспериментальных функций и передаёт выбор пользователя в диалог.',
  ),
  '@deepseek-ai/dsh-agent': (
    title: 'Управление агентами',
    description: 'Управляет экземплярами агентов, их контекстом и событиями.',
  ),
  '@deepseek-ai/dsh-agent-default-model': (
    title: 'Модель по умолчанию',
    description: 'Задаёт модель для новых агентов.',
  ),
  '@deepseek-ai/dsh-agent-instructions': (
    title: 'Инструкции рабочего пространства',
    description: 'Читает AGENTS.md, CLAUDE.md и другие файлы с правилами для агента.',
  ),
  '@deepseek-ai/dsh-agent-loop': (
    title: 'Цикл работы агента',
    description: 'Согласует запросы к модели, вызовы инструментов и последующие шаги задачи.',
  ),
  '@deepseek-ai/dsh-agent-preset': (
    title: 'Определение пресета агента',
    description: 'Задаёт пресет агента и состав его плагинов.',
  ),
  '@deepseek-ai/dsh-agent-preset-registry': (
    title: 'Управление пресетами агентов',
    description: 'Хранит доступные пресеты и изменения состава плагинов.',
  ),
  '@deepseek-ai/dsh-api-account-controller': (
    title: 'Интерфейс управления аккаунтом',
    description: 'Предоставляет операции с аккаунтом клиентам, прошедшим проверку.',
  ),
  '@deepseek-ai/dsh-api-gateway': (
    title: 'Шлюз удалённых вызовов',
    description: 'Получает запросы клиентов и направляет их в нужные службы.',
  ),
  '@deepseek-ai/dsh-api-job-controller': (
    title: 'Интерфейс фоновых задач',
    description: 'Передаёт в клиент состояние и вывод фоновых задач.',
  ),
  '@deepseek-ai/dsh-api-remote-access': (
    title: 'Контроль удалённого доступа',
    description: 'Проверяет права на отдельные операции и ведёт снимок разрешений для каждого подключения.',
  ),
  '@deepseek-ai/dsh-api-remotes': (
    title: 'Набор интерфейсов клиента',
    description: 'Объединяет серверные возможности, доступные клиенту.',
  ),
  '@deepseek-ai/dsh-api-session-controller': (
    title: 'Интерфейс управления сеансами',
    description: 'Позволяет клиенту читать сеансы, управлять выполнением и получать обновления состояния.',
  ),
  '@deepseek-ai/dsh-api-settings-controller': (
    title: 'Интерфейс настроек',
    description: 'Позволяет клиенту читать и изменять настройки.',
  ),
  '@deepseek-ai/dsh-api-terminal-controller': (
    title: 'Интерфейс управления терминалом',
    description: 'Позволяет клиенту создавать, читать и восстанавливать терминалы сеансов и вводить в них текст.',
  ),
  '@deepseek-ai/dsh-api-workspace-controller': (
    title: 'Интерфейс управления рабочим пространством',
    description: 'Обрабатывает операции с рабочим пространством и восстанавливает состояние после переподключения.',
  ),
  '@deepseek-ai/dsh-api-workspace-files': (
    title: 'Файлы рабочего пространства',
    description: 'Читает файлы, перечисляет папки и передаёт сведения об изменениях файлов.',
  ),
  '@deepseek-ai/dsh-attachment-local': (
    title: 'Локальное хранилище вложений',
    description: 'Сохраняет вложения сеанса и открывает их по идентификатору содержимого.',
  ),
  '@deepseek-ai/dsh-authorization': (
    title: 'Служба авторизации',
    description: 'Управляет входом и подтверждениями, для которых требуется участие пользователя.',
  ),
  '@deepseek-ai/dsh-base': (
    title: 'Встроенные компоненты DSH',
    description: 'Базовый набор системных компонентов для профилей DSH.',
  ),
  '@deepseek-ai/dsh-bash-sandbox': (
    title: 'Bash в песочнице',
    description: 'Выполняет команды Bash в пределах действующих разрешений песочницы.',
  ),
  '@deepseek-ai/dsh-client-connection': (
    title: 'Подключение клиента',
    description: 'Устанавливает защищённое подключение после проверки учётных данных и управляет его состоянием.',
  ),
  '@deepseek-ai/dsh-client-file-upload': (
    title: 'Загрузка файлов',
    description: 'Добавляет файлы из браузера в текущий сеанс для сообщений и инструментов.',
  ),
  '@deepseek-ai/dsh-client-hmr': (
    title: 'Обновление веб-клиента на ходу',
    description: 'Синхронизирует плагины в браузере и обновляет интерфейс после пересборки.',
  ),
  '@deepseek-ai/dsh-client-locale': (
    title: 'Язык интерфейса',
    description: 'Хранит настройки языка и предоставляет переводы плагинов.',
  ),
  '@deepseek-ai/dsh-client-modules': (
    title: 'Загрузка модулей клиента',
    description: 'Загружает модули плагинов и их зависимости в браузере.',
  ),
  '@deepseek-ai/dsh-client-product-analytics': (
    title: 'Статистика использования настольного приложения',
    description: 'Собирает выбранные события взаимодействия и передаёт их в службу статистики.',
  ),
  '@deepseek-ai/dsh-client-resources': (
    title: 'Ресурсы клиента',
    description: 'Преобразует адреса файлов и других ресурсов в содержимое для интерфейса.',
  ),
  '@deepseek-ai/dsh-client-shortcuts': (
    title: 'Служба сочетаний клавиш',
    description: 'Регистрирует сочетания клавиш и направляет их соответствующим функциям.',
  ),
  '@deepseek-ai/dsh-client-ui-action-cards': (
    title: 'Отображение карточек действий',
    description: 'Показывает под ответами карточки, предоставленные экспериментальными функциями.',
  ),
  '@deepseek-ai/dsh-client-ui-agent-preset': (
    title: 'Выбор пресетов агентов',
    description: 'Позволяет выбрать пресет для текущего и новых сеансов и настроить его плагины.',
  ),
  '@deepseek-ai/dsh-client-ui-approval': (
    title: 'Подтверждение операций',
    description: 'Показывает операции, ожидающие подтверждения, и передаёт решение пользователя выполняемой задаче.',
  ),
  '@deepseek-ai/dsh-client-ui-attachment': (
    title: 'Отображение вложений',
    description: 'Показывает вложения и изображения при вводе сообщений, в диалоге и в журнале выполнения.',
  ),
  '@deepseek-ai/dsh-client-ui-brand-official': (
    title: 'Фирменное оформление DeepSeek',
    description: 'Показывает фирменные элементы DeepSeek в боковых панелях и других частях интерфейса.',
  ),
  '@deepseek-ai/dsh-client-ui-chat': (
    title: 'Отображение чата',
    description: 'Показывает сообщения, работу инструментов и связанные подробности.',
  ),
  '@deepseek-ai/dsh-client-ui-commands': (
    title: 'Меню команд',
    description: 'Показывает в поле ввода команды, начинающиеся с косой черты, и связанные действия.',
  ),
  '@deepseek-ai/dsh-client-ui-context-menu': (
    title: 'Контекстное меню',
    description: 'Предлагает действия для выбранного элемента.',
  ),
  '@deepseek-ai/dsh-client-ui-conversation': (
    title: 'Интерфейс диалога',
    description: 'Объединяет сообщения, поле ввода, очередь и навигацию по диалогу.',
  ),
  '@deepseek-ai/dsh-client-ui-cordis': (
    title: 'Карточки динамических плагинов',
    description: 'Показывает определения динамических плагинов и кнопки их запуска и остановки.',
  ),
  '@deepseek-ai/dsh-client-ui-creation-recommendations': (
    title: 'Карточки персональных страниц',
    description: 'Показывает предложения по созданию страниц, выбор места, ход создания и отмену.',
  ),
  '@deepseek-ai/dsh-client-ui-deliverables': (
    title: 'Изменённые и готовые файлы',
    description: 'Показывает изменения, сравнение версий и ссылки на готовые файлы.',
  ),
  '@deepseek-ai/dsh-client-ui-entry-customization': (
    title: 'Настройка расположения элементов',
    description: 'Позволяет выбрать, какие плагины видны в диалоге и боковых панелях, и быстро создать новый.',
  ),
  '@deepseek-ai/dsh-client-ui-file-actions': (
    title: 'Действия с файлами',
    description: 'Добавляет действия с файлами в интерфейс.',
  ),
  '@deepseek-ai/dsh-client-ui-file-drag': (
    title: 'Перетаскивание файлов',
    description: 'Позволяет переносить файлы в поле ввода или другое приложение и сообщает об ошибках переноса.',
  ),
  '@deepseek-ai/dsh-client-ui-goal': (
    title: 'Панель цели сеанса',
    description: 'Показывает текущую цель и её состояние над полем ввода.',
  ),
  '@deepseek-ai/dsh-client-ui-input-trigger': (
    title: 'Подсказки при вводе',
    description: 'Распознаёт символы / и @ и предлагает подходящие команды или ссылки.',
  ),
  '@deepseek-ai/dsh-client-ui-jobs': (
    title: 'Интерфейс фоновых задач',
    description: 'Показывает список, состояние и актуальный вывод фоновых задач в сеансе.',
  ),
  '@deepseek-ai/dsh-client-ui-layout': (
    title: 'Компоновка приложения',
    description: 'Организует навигацию, диалог и боковые панели и позволяет менять их размер.',
  ),
  '@deepseek-ai/dsh-client-ui-message-feedback': (
    title: 'Оценка сообщений',
    description: 'Добавляет к ответам кнопки оценки и окно отзыва о сеансе.',
  ),
  '@deepseek-ai/dsh-client-ui-model-selection': (
    title: 'Выбор модели',
    description: 'Показывает доступные модели и меняет модель текущего сеанса.',
  ),
  '@deepseek-ai/dsh-client-ui-open-in-app': (
    title: 'Открытие в другом приложении',
    description: 'Добавляет действие «Открыть в…» в диалог и предпросмотр документов.',
  ),
  '@deepseek-ai/dsh-client-ui-permission-presets': (
    title: 'Интерфейс режимов разрешений',
    description: 'Позволяет менять разрешения текущего сеанса и выбирать режим для новых сеансов.',
  ),
  '@deepseek-ai/dsh-client-ui-plan': (
    title: 'Проверка плана',
    description: 'Показывает элементы режима плана, карточку плана и предварительный просмотр Markdown.',
  ),
  '@deepseek-ai/dsh-client-ui-plugin-manager': (
    title: 'Интерфейс управления плагинами',
    description:
        'Показывает установленные плагины, позволяет устанавливать, включать, отключать их и повторять операции.',
  ),
  '@deepseek-ai/dsh-client-ui-plugin-market': (
    title: 'Интерфейс каталога плагинов',
    description: 'Позволяет просматривать настроенные каталоги и устанавливать плагины.',
  ),
  '@deepseek-ai/dsh-client-ui-plugin-recommendations': (
    title: 'Карточки рекомендаций плагинов',
    description: 'Показывает под ответом рекомендованный официальный плагин, его описание и доступные действия.',
  ),
  '@deepseek-ai/dsh-client-ui-reference': (
    title: 'Ссылки на файлы и сеансы',
    description: 'Позволяет сослаться на файл или другой сеанс в поле ввода с помощью @.',
  ),
  '@deepseek-ai/dsh-client-ui-renderer': (
    title: 'Отрисовка интерфейса',
    description: 'Собирает интерфейс приложения из элементов, предоставленных плагинами.',
  ),
  '@deepseek-ai/dsh-client-ui-schedule': (
    title: 'Интерфейс автоматизаций',
    description: 'Показывает страницу автоматизаций, карточки задач и напоминания.',
  ),
  '@deepseek-ai/dsh-client-ui-secret-mask': (
    title: 'Скрытие учётных данных',
    description: 'Маскирует распознанные ключи, токены и пароли в отправленных сообщениях.',
  ),
  '@deepseek-ai/dsh-client-ui-session': (
    title: 'Связь интерфейса с сеансом',
    description: 'Передаёт состояние сеанса и элементы управления компонентам React.',
  ),
  '@deepseek-ai/dsh-client-ui-settings': (
    title: 'Основа интерфейса настроек',
    description: 'Предоставляет формы настроек и места для расширений плагинов.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-account': (
    title: 'Настройки аккаунта',
    description: 'Позволяет войти в DeepSeek и открыть страницу оплаты.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-agent-loop': (
    title: 'Настройки выполнения агента',
    description: 'Позволяет задать предел одновременных вызовов инструментов.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-general': (
    title: 'Общие настройки веб-интерфейса',
    description: 'Предоставляет общие настройки, подсказки и приветствие при первом запуске.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-models': (
    title: 'Настройки моделей',
    description: 'Позволяет управлять подключениями к моделям и показывает подсказки по настройке.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-plugin-inventory': (
    title: 'Интерфейс списка компонентов',
    description: 'Показывает глобальные плагины и состав каждого пресета.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-plugins': (
    title: 'Раздел настроек плагинов',
    description: 'Добавляет в настройки встроенные плагины и их вкладки.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-session-log': (
    title: 'Настройки отправки журнала',
    description: 'Управляет отправкой журнала сеанса вместе с запросами к официальному API DeepSeek.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-shell': (
    title: 'Настройки выполнения команд',
    description: 'Позволяет настроить время ожидания команд и предел размера вывода.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-subagent': (
    title: 'Настройки субагентов',
    description: 'Позволяет настроить глубину делегирования, число одновременных субагентов и их модели.',
  ),
  '@deepseek-ai/dsh-client-ui-settings-web-search': (
    title: 'Настройки поиска в интернете',
    description: 'Управляет ключом, адресом службы и лимитами запросов поиска DeepSeek.',
  ),
  '@deepseek-ai/dsh-client-ui-shortcuts': (
    title: 'Настройка сочетаний клавиш',
    description: 'Позволяет просматривать, записывать и менять сочетания клавиш.',
  ),
  '@deepseek-ai/dsh-client-ui-sidebar': (
    title: 'Боковая панель сеансов',
    description: 'Показывает список сеансов, поиск, группировку и состояние.',
  ),
  '@deepseek-ai/dsh-client-ui-sidebar-browser': (
    title: 'Панель браузера',
    description: 'Открывает веб-страницы в правой панели.',
  ),
  '@deepseek-ai/dsh-client-ui-sidebar-documentpreview': (
    title: 'Панель предпросмотра документов',
    description: 'Показывает документы, таблицы, код, картинки и веб-страницы в правой панели.',
  ),
  '@deepseek-ai/dsh-client-ui-sidebar-files': (
    title: 'Панель файлов',
    description: 'Позволяет просматривать папки рабочего пространства и открывать файлы в правой панели.',
  ),
  '@deepseek-ai/dsh-client-ui-sidebar-right': (
    title: 'Правая панель',
    description: 'Управляет открытием, содержимым и навигацией правой панели.',
  ),
  '@deepseek-ai/dsh-client-ui-sidebar-terminal': (
    title: 'Панель терминала',
    description: 'Предоставляет интерактивный терминал в правой панели.',
  ),
  '@deepseek-ai/dsh-client-ui-skill': (
    title: 'Навыки в диалоге',
    description: 'Показывает ссылки на навыки и сведения об их использовании.',
  ),
  '@deepseek-ai/dsh-client-ui-subagent': (
    title: 'Диалоги субагентов',
    description: 'Позволяет просматривать, открывать, продолжать и упоминать сеансы субагентов с помощью @.',
  ),
  '@deepseek-ai/dsh-client-ui-theme': (
    title: 'Тема интерфейса',
    description: 'Предоставляет светлую и тёмную темы и режим по настройкам устройства.',
  ),
  '@deepseek-ai/dsh-client-ui-tool': (
    title: 'Отображение работы инструментов',
    description: 'Показывает ход вызовов инструментов, вложенность и результаты.',
  ),
  '@deepseek-ai/dsh-client-ui-trajectory': (
    title: 'Журнал выполнения',
    description: 'Показывает сообщения, вызовы инструментов, длительность и расход токенов по ходам диалога.',
  ),
  '@deepseek-ai/dsh-client-ui-user-questions': (
    title: 'Вопросы к пользователю',
    description: 'Показывает вопросы агента и запросы проверки плана и собирает ответы.',
  ),
  '@deepseek-ai/dsh-client-ui-workflow-run': (
    title: 'Отображение рабочих процессов',
    description: 'Показывает ход рабочих процессов в диалоге и подробности по участникам.',
  ),
  '@deepseek-ai/dsh-client-ui-workspace': (
    title: 'Выбор рабочего пространства',
    description: 'Позволяет выбрать рабочее пространство в боковой панели и при создании сеанса.',
  ),
  '@deepseek-ai/dsh-command-compact': (
    title: 'Команда сжатия контекста',
    description: 'Позволяет вручную сократить контекст текущего сеанса.',
  ),
  '@deepseek-ai/dsh-command-feedback': (
    title: 'Команда отзыва о сеансе',
    description: 'Принимает отзывы о сеансе, в том числе через команду /feedback.',
  ),
  '@deepseek-ai/dsh-command-goal': (
    title: 'Команда управления целью',
    description: 'Позволяет задавать и менять цель текущего сеанса.',
  ),
  '@deepseek-ai/dsh-commands': (
    title: 'Служба пользовательских команд',
    description: 'Регистрирует команды, предоставленные плагинами, и управляет ими.',
  ),
  '@deepseek-ai/dsh-compaction-basic': (
    title: 'Сжатие контекста',
    description: 'Просит модель кратко пересказать историю, когда контекст достигает заданного объёма.',
  ),
  '@deepseek-ai/dsh-compaction-image-offload': (
    title: 'Выгрузка старых изображений',
    description: 'Заменяет изображения сверх лимита модели ссылками на вложения и повторяет запрос.',
  ),
  '@deepseek-ai/dsh-compaction-tool-result-pruner': (
    title: 'Сокращение результатов инструментов',
    description: 'При нехватке места в контексте сокращает длинный вывод, оставляя его начало и конец.',
  ),
  '@deepseek-ai/dsh-config-editor': (
    title: 'Редактирование конфигурации плагинов',
    description: 'Сохраняет настройки плагинов и применяет изменения в работающем профиле.',
  ),
  '@deepseek-ai/dsh-cordis-client-runner': (
    title: 'Запуск динамических плагинов в браузере',
    description: 'Загружает и выполняет клиентскую часть временных плагинов.',
  ),
  '@deepseek-ai/dsh-cordis-host-runner': (
    title: 'Запуск динамических плагинов на сервере',
    description: 'Управляет определениями временных плагинов и выполняет их серверную часть.',
  ),
  '@deepseek-ai/dsh-creation-recommendations': (
    title: 'Персональные страницы',
    description: 'Предлагает создавать страницы и небольшие инструменты для повторного использования; при подтверждении создание идёт в фоне и расходует токены.',
  ),
  '@deepseek-ai/dsh-credentials-local': (
    title: 'Локальное хранилище учётных данных',
    description: 'Сохраняет ключи API и читает учётные данные из переменных среды и локальных файлов по приоритету.',
  ),
  '@deepseek-ai/dsh-deepseek-account-platform': (
    title: 'Вход в аккаунт DeepSeek',
    description: 'Позволяет авторизоваться в DeepSeek через браузер.',
  ),
  '@deepseek-ai/dsh-deepseek-llm-api-extensions': (
    title: 'Расширения API DeepSeek',
    description: 'Позволяет другим плагинам добавлять поля в запросы к моделям DeepSeek.',
  ),
  '@deepseek-ai/dsh-deliverable-file-references': (
    title: 'Ссылки на готовые файлы',
    description: 'Предоставляет общие правила выдачи ссылок и файлов для разных сред.',
  ),
  '@deepseek-ai/dsh-experimental-agent-team': (
    title: 'Совместная работа агентов',
    description: 'Управляет участниками команды, их сообщениями и общими задачами.',
  ),
  '@deepseek-ai/dsh-experimental-agent-team-profile': (
    title: 'Команды агентов',
    description:
        'Позволяет агенту делить работу между участниками, отслеживать задачи на общей доске и сводить результаты.',
  ),
  '@deepseek-ai/dsh-experimental-api-speech-to-text': (
    title: 'Интерфейс распознавания речи',
    description: 'Предоставляет веб-клиенту функцию преобразования записей в текст.',
  ),
  '@deepseek-ai/dsh-experimental-auto-review': (
    title: 'Автоматическая проверка разрешений',
    description:
        'Модель проверяет вызовы инструментов на соответствие запросу; отклонённые вызовы ждут вашего подтверждения.',
  ),
  '@deepseek-ai/dsh-experimental-badge-skill-bundle': (
    title: 'Навык «Значок DSH»',
    description: 'Добавляет отметку «powered by dsh» в документы и запросы на слияние.',
  ),
  '@deepseek-ai/dsh-experimental-client-ui-agent-team': (
    title: 'Панель команды',
    description: 'Показывает участников и общие задачи и позволяет перейти в сеанс участника.',
  ),
  '@deepseek-ai/dsh-experimental-client-ui-cot-translation': (
    title: 'Перевод рассуждений',
    description: 'Переводит текст раскрытого блока рассуждений.',
  ),
  '@deepseek-ai/dsh-experimental-client-ui-forge': (
    title: 'Панель запросов на слияние',
    description:
        'Показывает связанные с сеансом запросы на слияние и позволяет создать сеанс в отдельном рабочем дереве Git.',
  ),
  '@deepseek-ai/dsh-experimental-client-ui-stats': (
    title: 'Просмотр статистики',
    description: 'Показывает по ходам и шагам размер контекста, время, кэш и затраты инструментов.',
  ),
  '@deepseek-ai/dsh-experimental-client-ui-voice-input': (
    title: 'Запись голоса',
    description: 'Распознаёт речь и вставляет результат в черновик, который можно отредактировать перед отправкой.',
  ),
  '@deepseek-ai/dsh-experimental-cot-translation-bundle': (
    title: 'Машинный перевод рассуждений',
    description: 'Переводит раскрытые рассуждения на выбранный язык. Оригинал можно открыть отдельно.',
  ),
  '@deepseek-ai/dsh-experimental-forge': (
    title: 'Служба запросов на слияние',
    description: 'Подключает системы хранения кода через общий интерфейс и отслеживает статус запросов на слияние.',
  ),
  '@deepseek-ai/dsh-experimental-forge-bundle': (
    title: 'Запросы на слияние и рабочие деревья',
    description: 'Показывает проверки, замечания и изменения GitHub, а также локальные изменения. Для GitHub нужен вход в локальный GitHub CLI.',
  ),
  '@deepseek-ai/dsh-experimental-forge-github': (
    title: 'Запросы на слияние GitHub',
    description: 'Читает запросы на слияние через GitHub CLI, установленный на хосте.',
  ),
  '@deepseek-ai/dsh-experimental-forge-session': (
    title: 'Запросы на слияние в сеансе',
    description: 'Связывает запросы на слияние с сеансами и отслеживает изменения их состояния.',
  ),
  '@deepseek-ai/dsh-experimental-inspector': (
    title: 'Диагностика Node.js',
    description: 'Открывает Chrome DevTools для диагностики среды Node.js по сочетанию Ctrl/Cmd + Shift + точка.',
  ),
  '@deepseek-ai/dsh-experimental-inspector-profile': (
    title: 'Инструменты разработчика',
    description: 'Показывает данные сеанса, статистику по шагам и затратам и позволяет диагностировать сервер через Chrome DevTools.',
  ),
  '@deepseek-ai/dsh-experimental-liveshare': (
    title: 'Совместный сеанс LiveShare',
    description: 'Позволяет приглашённым работать с сеансом через браузер в пределах выданных прав, либо создать свой сеанс на основе истории.',
  ),
  '@deepseek-ai/dsh-experimental-liveshare/viewer-declarations': (
    title: 'Интерфейс просмотра LiveShare',
    description: 'Определяет возможности страницы приглашённого участника LiveShare.',
  ),
  '@deepseek-ai/dsh-experimental-plugin-market-bundle': (
    title: 'Пользовательские каталоги плагинов',
    description: 'Добавляет вкладку обнаружения для просмотра и установки плагинов из подключённых каталогов.',
  ),
  '@deepseek-ai/dsh-experimental-ralph-bundle': (
    title: 'Циклы Ralph',
    description:
        'Последовательно запускает агентов для одной цели до завершения, блокировки или достижения предела попыток.',
  ),
  '@deepseek-ai/dsh-experimental-session-inspector': (
    title: 'Диагностика сеанса',
    description: 'Показывает исходные данные текущего сеанса и анализ групп сообщений.',
  ),
  '@deepseek-ai/dsh-experimental-session-search': (
    title: 'Поиск сеанса',
    description: 'Ищет ответы о прежней работе в истории сеансов того же рабочего пространства.',
  ),
  '@deepseek-ai/dsh-experimental-session-titles-bundle': (
    title: 'Заголовки по ходу диалога',
    description: 'Формирует название по всем сообщениям пользователя и обновляет его при смене основной задачи.',
  ),
  '@deepseek-ai/dsh-experimental-speech-to-text': (
    title: 'Служба распознавания речи',
    description: 'Управляет поставщиками распознавания и выбирает службу для преобразования речи в текст.',
  ),
  '@deepseek-ai/dsh-experimental-speech-to-text-sensevoice': (
    title: 'Локальное распознавание SenseVoice',
    description: 'Преобразует запись в текст с помощью SenseVoice на устройстве.',
  ),
  '@deepseek-ai/dsh-experimental-terminal-bundle': (
    title: 'Постоянные терминалы',
    description: 'Поддерживает работу процессов между вызовами, чтобы агент мог вернуться к вводу и выводу позже.',
  ),
  '@deepseek-ai/dsh-experimental-tool-agent-team': (
    title: 'Инструменты команды',
    description: 'Позволяет агенту координировать участников, обмениваться сообщениями и управлять общими задачами.',
  ),
  '@deepseek-ai/dsh-experimental-tool-worktree': (
    title: 'Рабочие деревья Git',
    description: 'Создаёт отдельное рабочее дерево для новой ветки, не меняя текущее.',
  ),
  '@deepseek-ai/dsh-experimental-translator': (
    title: 'Служба перевода',
    description: 'Выполняет машинный перевод и переиспользует переводы, сохранённые в сеансе.',
  ),
  '@deepseek-ai/dsh-experimental-voice-input-bundle': (
    title: 'Голосовой ввод',
    description:
        'Распознаёт речь на устройстве через SenseVoice. При первом использовании нужны дополнительные компоненты.',
  ),
  '@deepseek-ai/dsh-experimental-worktree': (
    title: 'Служба рабочих деревьев Git',
    description: 'Создаёт именованные рабочие деревья Git и меняет рабочую папку сеанса.',
  ),
  '@deepseek-ai/dsh-file-reference-local': (
    title: 'Ссылки на локальные файлы',
    description: 'Предоставляет поиск локальных файлов и ссылки на них.',
  ),
  '@deepseek-ai/dsh-fs-local': (
    title: 'Локальная файловая система',
    description: 'Обеспечивает доступ к данным локальной файловой системы.',
  ),
  '@deepseek-ai/dsh-fs-observation-policy': (
    title: 'Защита при редактировании файлов',
    description: 'Требует прочитать файл перед правкой и перепроверить его содержимое, если оно изменилось.',
  ),
  '@deepseek-ai/dsh-fs-sandbox': (
    title: 'Доступ к файлам в песочнице',
    description: 'Ограничивает запись и правку файлов в соответствии с действующими разрешениями.',
  ),
  '@deepseek-ai/dsh-goal': (
    title: 'Служба целей сеанса',
    description: 'Хранит цели текущего сеанса и управляет их состоянием.',
  ),
  '@deepseek-ai/dsh-goal-round-driver': (
    title: 'Продолжение работы над целью',
    description: 'Продолжает работу над целью сеанса, если соблюдены условия и хватает доступного лимита.',
  ),
  '@deepseek-ai/dsh-harness-dev-context': (
    title: 'Контекст разработки Harness',
    description: 'Передаёт модели путь к исходникам Harness и адрес веб-интерфейса, не меняя системную инструкцию.',
  ),
  '@deepseek-ai/dsh-headless': (
    title: 'Профиль без интерфейса',
    description: 'Выполняет отдельную задачу силами ядра DSH без подключения браузера и HTTP-сервера.',
  ),
  '@deepseek-ai/dsh-headless/startup': (
    title: 'Запуск профиля без интерфейса',
    description: 'Запускает выполнение одиночной задачи в профиле без веб-интерфейса.',
  ),
  '@deepseek-ai/dsh-hmr': (
    title: 'Горячая перезагрузка плагинов',
    description: 'Перезагружает код и настройки плагинов без остановки приложения.',
  ),
  '@deepseek-ai/dsh-host-directory-picker-auto': (
    title: 'Выбор способа работы с папками',
    description: 'По среде запуска выбирает системное окно выбора папки или просмотр внутри приложения.',
  ),
  '@deepseek-ai/dsh-host-open-in-app': (
    title: 'Служба открытия во внешнем приложении',
    description: 'Находит доступные приложения и открывает файл или рабочее пространство в выбранном.',
  ),
  '@deepseek-ai/dsh-host-plugin-inventory': (
    title: 'Служба списка компонентов',
    description: 'Предоставляет список компонентов и их состояния без возможности изменить настройки.',
  ),
  '@deepseek-ai/dsh-host-product-telemetry-otel': (
    title: 'Отправка событий использования',
    description: 'Передаёт выбранные события использования приложения в настроенную службу через OpenTelemetry.',
  ),
  '@deepseek-ai/dsh-host-webserver': (title: 'Веб-сервер', description: 'Обслуживает веб-страницы и интерфейсы HTTP.'),
  '@deepseek-ai/dsh-jobs-local': (
    title: 'Локальные фоновые задачи',
    description: 'Управляет фоновыми задачами и их состоянием в текущем процессе.',
  ),
  '@deepseek-ai/dsh-llm': (
    title: 'Служба вызова моделей',
    description: 'Предоставляет единый интерфейс запросов к разным моделям.',
  ),
  '@deepseek-ai/dsh-llm-deepseek-account': (
    title: 'Подключение моделей через аккаунт DeepSeek',
    description: 'Использует подключённый аккаунт DeepSeek для обращений к моделям.',
  ),
  '@deepseek-ai/dsh-llm-deepseek-api-key': (
    title: 'Подключение моделей по ключу DeepSeek',
    description: 'Использует ключ API для обращений к моделям DeepSeek.',
  ),
  '@deepseek-ai/dsh-llm-pi-ai': (
    title: 'Адаптер моделей pi-ai',
    description: 'Подключает модели через библиотеку pi-ai для проверки реализации интерфейса DeepSeek Harness.',
  ),
  '@deepseek-ai/dsh-llm-retry': (
    title: 'Повтор запросов к модели',
    description: 'Повторяет неудачные запросы по правилам поставщика моделей.',
  ),
  '@deepseek-ai/dsh-mcp-client': (
    title: 'Клиент MCP',
    description: 'Подключает серверы MCP и делает их инструменты доступными агенту.',
  ),
  '@deepseek-ai/dsh-mcp-resources': (
    title: 'Доступ к ресурсам MCP',
    description: 'Позволяет агенту находить и читать ресурсы подключённых служб MCP.',
  ),
  '@deepseek-ai/dsh-message-feedback': (
    title: 'Хранение отзывов о сообщениях',
    description: 'Хранит оценки и комментарии пользователя к ответам.',
  ),
  '@deepseek-ai/dsh-message-quotes': (
    title: 'Цитаты в сообщениях',
    description: 'Вставляет выделенный текст в виде цитаты Markdown.',
  ),
  '@deepseek-ai/dsh-office-to-pdf': (
    title: 'Преобразование документов Office в PDF',
    description: 'Создаёт PDF для предпросмотра файлов Word, Excel и PowerPoint.',
  ),
  '@deepseek-ai/dsh-otel': (
    title: 'Служба отправки данных OpenTelemetry',
    description: 'Создаёт отдельные каналы передачи событий продукта и журналов сеансов.',
  ),
  '@deepseek-ai/dsh-permission-presets': (
    title: 'Служба режимов разрешений',
    description: 'Согласует выбранный режим с правилами песочницы и подтверждения операций.',
  ),
  '@deepseek-ai/dsh-persona': (
    title: 'Роль агента',
    description: 'Применяет роль и правила поведения из выбранного пресета.',
  ),
  '@deepseek-ai/dsh-personalized-recommendations': (
    title: 'Персональные рекомендации',
    description: 'Предлагает создать страницу или подключить официальный плагин по запросу пользователя.',
  ),
  '@deepseek-ai/dsh-plan-mode': (
    title: 'Режим плана',
    description: 'Позволяет агенту сначала подготовить план, а после его проверки перейти к выполнению.',
  ),
  '@deepseek-ai/dsh-plugin-manager': (
    title: 'Служба управления плагинами',
    description: 'Управляет установкой, удалением, включением и отключением плагинов текущего профиля.',
  ),
  '@deepseek-ai/dsh-plugin-manager/tools': (
    title: 'Инструменты управления плагинами',
    description: 'Предоставляют инструменты для работы с плагинами текущего профиля.',
  ),
  '@deepseek-ai/dsh-plugin-market': (
    title: 'Каталоги плагинов',
    description: 'Управляет подключёнными каталогами плагинов для страницы обнаружения и инструмента plugin_market.',
  ),
  '@deepseek-ai/dsh-plugin-market/tools': (
    title: 'Инструменты каталогов плагинов',
    description: 'Позволяют просматривать плагины из настроенных каталогов.',
  ),
  '@deepseek-ai/dsh-plugin-package-inventory-deepseek': (
    title: 'Отправка списка компонентов в DeepSeek',
    description: 'Прикладывает список активных пакетов к запросам к официальному API DeepSeek.',
  ),
  '@deepseek-ai/dsh-plugin-recommendations': (
    title: 'Рекомендации плагинов',
    description: 'Рекомендует встроенный плагин для задачи пользователя. Включение применяется ко всем сеансам.',
  ),
  '@deepseek-ai/dsh-ptc-runtime-node': (
    title: 'Среда PTC для Node.js',
    description: 'Выполняет код вызова инструментов в изолированном процессе Node.js.',
  ),
  '@deepseek-ai/dsh-pwsh-sandbox': (
    title: 'PowerShell в песочнице',
    description: 'Выполняет команды PowerShell в пределах действующих разрешений песочницы.',
  ),
  '@deepseek-ai/dsh-repeat-tool-reminder': (
    title: 'Напоминание о повторе инструментов',
    description: 'Предлагает агенту изменить подход, если повторяется один и тот же вызов.',
  ),
  '@deepseek-ai/dsh-sandbox-local': (
    title: 'Локальная песочница процессов',
    description: 'Использует изоляцию операционной системы, чтобы ограничивать доступ выполняемых процессов.',
  ),
  '@deepseek-ai/dsh-sandbox-policy': (
    title: 'Правила разрешений песочницы',
    description: 'Определяет ограничения операций по выбранному режиму и рабочему пространству.',
  ),
  '@deepseek-ai/dsh-schedule': (
    title: 'Планировщик задач',
    description: 'Сохраняет автоматизации и запускает их в исходном сеансе в заданное время.',
  ),
  '@deepseek-ai/dsh-sdk-app': (
    title: 'Профиль SDK',
    description: 'Добавляет к ядру DSH обмен по JSON-RPC через стандартные потоки и управление процессом.',
  ),
  '@deepseek-ai/dsh-sdk-jsonrpc-server': (
    title: 'Служба SDK',
    description: 'Предоставляет интерфейс JSON-RPC клиентам SDK в отдельных процессах.',
  ),
  '@deepseek-ai/dsh-sdk-minimal': (
    title: 'Минимальный профиль SDK',
    description: 'Предоставляет JSON-RPC, подключение DeepSeek, постоянную оболочку и хранение сеансов в JSONL.',
  ),
  '@deepseek-ai/dsh-session': (
    title: 'Журнал сеансов',
    description: 'Записывает сообщения, вызовы инструментов и события выполнения в сеансах.',
  ),
  '@deepseek-ai/dsh-session-checkpoint-policy': (
    title: 'Контрольные точки сеанса',
    description: 'Сохраняет журнал перед запросами к модели и операциями инструментов, имеющими внешние последствия.',
  ),
  '@deepseek-ai/dsh-session-log-deepseek': (
    title: 'Отправка журналов сеанса в DeepSeek',
    description: 'При включении прикладывает журнал сеанса к запросу к официальному API моделей DeepSeek.',
  ),
  '@deepseek-ai/dsh-session-log-export': (
    title: 'Экспорт журнала сеанса',
    description: 'Добавляет команду экспорта журнала и возможность его скачать.',
  ),
  '@deepseek-ai/dsh-session-persistence-jsonl': (
    title: 'Хранение журнала сеансов',
    description: 'Сохраняет журналы локально в JSONL для повторного открытия и восстановления.',
  ),
  '@deepseek-ai/dsh-session-projection': (
    title: 'Сводка состояния сеанса',
    description: 'Вычисляет заголовок, состояние и другие сведения по журналу сеанса.',
  ),
  '@deepseek-ai/dsh-session-projection-cache': (
    title: 'Кэш состояния сеанса',
    description: 'Кэширует вычисленное состояние для быстрого показа списка сеансов и других функций.',
  ),
  '@deepseek-ai/dsh-session-query-sqlite': (
    title: 'Запросы и поиск по сеансам',
    description: 'Читает журналы сеансов и при включении предоставляет полнотекстовый поиск SQLite.',
  ),
  '@deepseek-ai/dsh-session-reference': (
    title: 'Ссылки на другие сеансы',
    description: 'Предоставляет агенту снимки других сеансов только для чтения.',
  ),
  '@deepseek-ai/dsh-session-stats': (
    title: 'Статистика сеансов',
    description: 'Подсчитывает число действий, время и другие показатели сеанса.',
  ),
  '@deepseek-ai/dsh-session-telemetry-otel': (
    title: 'Отправка журнала с отзывом',
    description: 'Передаёт журналы по правилам согласия на отзыв через OpenTelemetry.',
  ),
  '@deepseek-ai/dsh-session-title': (
    title: 'Служба заголовков сеанса',
    description: 'Хранит и читает заголовки и управляет способом их создания.',
  ),
  '@deepseek-ai/dsh-session-title-all-prompts-llm': (
    title: 'Заголовок по всем сообщениям',
    description: 'Формирует заголовок по всем сообщениям пользователя в сеансе.',
  ),
  '@deepseek-ai/dsh-session-title-first-prompt-llm': (
    title: 'Заголовок по первому сообщению',
    description: 'Просит модель сформировать заголовок по первому сообщению пользователя.',
  ),
  '@deepseek-ai/dsh-session-turn-outline': (
    title: 'Оглавление диалога',
    description: 'Строит список ходов диалога для перехода по его истории.',
  ),
  '@deepseek-ai/dsh-settings': (
    title: 'Служба настроек',
    description: 'Предоставляет плагинам общий интерфейс пользовательских настроек.',
  ),
  '@deepseek-ai/dsh-shell-env': (
    title: 'Переменные среды для команд',
    description: 'Предоставляет общий набор переменных среды DSH инструментам выполнения команд.',
  ),
  '@deepseek-ai/dsh-skill': (
    title: 'Реестр навыков',
    description: 'Объединяет навыки из разных источников и предоставляет их агенту.',
  ),
  '@deepseek-ai/dsh-skill-badge': (
    title: 'Значок DSH',
    description: 'Предоставляет официальный навык добавления значка DSH.',
  ),
  '@deepseek-ai/dsh-skill-filesystem': (
    title: 'Загрузка локальных навыков',
    description: 'Находит и читает навыки в локальных папках.',
  ),
  '@deepseek-ai/dsh-skill-office': (
    title: 'Навыки для Office',
    description: 'Предоставляет готовые сценарии работы с Word, PowerPoint и Excel и операции LibreOffice Kit.',
  ),
  '@deepseek-ai/dsh-spill-local': (
    title: 'Локальное хранилище длинного вывода',
    description: 'Сохраняет слишком длинные результаты инструментов в отдельных файлах сеанса.',
  ),
  '@deepseek-ai/dsh-spill-policy': (
    title: 'Ограничение вывода инструментов',
    description: 'Ограничивает размер результатов в контексте и сохраняет путь к полному выводу.',
  ),
  '@deepseek-ai/dsh-storage': (
    title: 'Служба хранения данных',
    description: 'Управляет способами хранения и доступа к данным плагинов.',
  ),
  '@deepseek-ai/dsh-storage-domain': (
    title: 'Структурированное хранилище',
    description: 'Проверяет и сохраняет данные по схеме и сообщает плагинам об изменениях.',
  ),
  '@deepseek-ai/dsh-storage-json': (
    title: 'Хранение в JSON',
    description: 'Сохраняет пары «ключ — значение» в локальном файле JSON.',
  ),
  '@deepseek-ai/dsh-subagent': (
    title: 'Служба субагентов',
    description: 'Управляет средствами запуска субагентов и предоставляет единый интерфейс делегирования.',
  ),
  '@deepseek-ai/dsh-subagent-fork-in-process': (
    title: 'Субагенты с историей исходного сеанса',
    description: 'Создаёт субагента на основе части истории исходного сеанса.',
  ),
  '@deepseek-ai/dsh-subagent-spawn-in-process': (
    title: 'Запуск отдельных субагентов',
    description: 'Создаёт субагента в текущем процессе для выполнения самостоятельной задачи.',
  ),
  '@deepseek-ai/dsh-subprocess-local': (
    title: 'Локальные дочерние процессы',
    description: 'Предоставляет плагинам средства запуска и управления локальными процессами.',
  ),
  '@deepseek-ai/dsh-system-prompt': (
    title: 'Сборка системной инструкции',
    description: 'Объединяет части системной инструкции от разных плагинов.',
  ),
  '@deepseek-ai/dsh-terminal': (
    title: 'Служба постоянных терминалов',
    description: 'Управляет терминальными сеансами, их вводом, выводом и освобождением ресурсов.',
  ),
  '@deepseek-ai/dsh-terminal-bash': (
    title: 'Постоянная оболочка',
    description: 'Сохраняет состояние командной оболочки между вызовами.',
  ),
  '@deepseek-ai/dsh-time-context': (
    title: 'Время в контексте',
    description: 'Передаёт модели текущие дату и время, часовой пояс браузера и время с последнего сообщения.',
  ),
  '@deepseek-ai/dsh-token-meter': (
    title: 'Подсчёт токенов',
    description: 'Оценивает расход токенов в контексте для сжатия и других функций.',
  ),
  '@deepseek-ai/dsh-tool-ask-user': (
    title: 'Инструмент вопросов пользователю',
    description: 'Позволяет агенту запросить недостающие сведения или решение.',
  ),
  '@deepseek-ai/dsh-tool-bash': (
    title: 'Инструмент команд Bash',
    description: 'Позволяет агенту выполнять команды Bash с учётом заданных правил фона и разрешений.',
  ),
  '@deepseek-ai/dsh-tool-bash-persistent': (
    title: 'Инструмент постоянного Bash',
    description: 'Позволяет выполнять несколько команд в одном сеансе Bash с сохранением состояния.',
  ),
  '@deepseek-ai/dsh-tool-call-timeout-policy': (
    title: 'Лимиты времени инструментов',
    description: 'Отменяет вызовы инструментов по их лимиту времени и сообщает об истечении срока.',
  ),
  '@deepseek-ai/dsh-tool-cordis': (
    title: 'Инструмент справки об API плагинов',
    description: 'Позволяет агенту узнавать доступные интерфейсы клиента и сервера при разработке плагинов.',
  ),
  '@deepseek-ai/dsh-tool-cordis/host': (
    title: 'Служба справки об API плагинов',
    description: 'Предоставляет сведения о доступных интерфейсах на стороне сервера.',
  ),
  '@deepseek-ai/dsh-tool-executor-native': (
    title: 'Прямое выполнение инструментов',
    description: 'Выполняет вызовы инструментов, полученные от модели.',
  ),
  '@deepseek-ai/dsh-tool-executor-ptc': (
    title: 'Программное выполнение инструментов',
    description: 'Выполняет вызовы через run_code и создаёт привязки SDK.',
  ),
  '@deepseek-ai/dsh-tool-fs': (
    title: 'Инструменты чтения и записи файлов',
    description: 'Позволяют агенту читать, создавать и изменять файлы рабочего пространства.',
  ),
  '@deepseek-ai/dsh-tool-fs-search': (
    title: 'Инструмент поиска файлов',
    description: 'Находит локальные файлы по имени и текстовому содержимому.',
  ),
  '@deepseek-ai/dsh-tool-goal': (
    title: 'Инструмент управления целями',
    description: 'Позволяет агенту задавать, просматривать и обновлять цель сеанса.',
  ),
  '@deepseek-ai/dsh-tool-jobs': (
    title: 'Инструменты фоновых задач',
    description: 'Позволяют просматривать задачи, читать их вывод и останавливать выполнение.',
  ),
  '@deepseek-ai/dsh-tool-present': (
    title: 'Инструмент выдачи файлов',
    description: 'Позволяет явно указать, какие файлы нужно передать в результате работы.',
  ),
  '@deepseek-ai/dsh-tool-pwsh': (
    title: 'Инструмент команд PowerShell',
    description: 'Позволяет агенту выполнять команды PowerShell.',
  ),
  '@deepseek-ai/dsh-tool-pwsh-persistent': (
    title: 'Инструмент постоянного PowerShell',
    description: 'Позволяет выполнять несколько команд в одном сеансе PowerShell с сохранением состояния.',
  ),
  '@deepseek-ai/dsh-tool-ralph': (
    title: 'Инструмент циклов Ralph',
    description: 'Запускает субагентов для общей цели и передаёт каждому краткий результат прошлого круга.',
  ),
  '@deepseek-ai/dsh-tool-schedule': (
    title: 'Инструменты планирования задач',
    description: 'Позволяют создавать, просматривать, менять и удалять автоматизации.',
  ),
  '@deepseek-ai/dsh-tool-session-query': (
    title: 'Инструменты истории сеансов',
    description: 'Ищут сеансы, читают историю и события в пределах прав рабочего пространства.',
  ),
  '@deepseek-ai/dsh-tool-skill': (
    title: 'Инструмент загрузки навыков',
    description: 'Позволяет агенту читать инструкции навыков по необходимости.',
  ),
  '@deepseek-ai/dsh-tool-subagent': (
    title: 'Инструмент делегирования субагентам',
    description: 'Позволяет передавать задачи субагентам и получать результаты.',
  ),
  '@deepseek-ai/dsh-tool-subagent-control': (
    title: 'Инструмент управления субагентами',
    description: 'Позволяет направлять сообщения субагентам и прерывать их работу.',
  ),
  '@deepseek-ai/dsh-tool-subagent/model-selection-settings': (
    title: 'Выбор моделей для субагентов',
    description: 'Предоставляет настройки выбора доступных моделей для делегирования.',
  ),
  '@deepseek-ai/dsh-tool-terminal': (
    title: 'Инструменты постоянного терминала',
    description:
        'Предоставляют инструменты постоянных псевдотерминалов с раздельным доступом и поддержкой фоновых задач.',
  ),
  '@deepseek-ai/dsh-tool-todo': (
    title: 'Инструмент списка дел',
    description: 'Позволяет агенту создавать и обновлять список шагов задачи.',
  ),
  '@deepseek-ai/dsh-tool-web': (
    title: 'Инструменты поиска и чтения веб-страниц',
    description: 'Позволяют агенту искать в интернете и читать содержимое страниц.',
  ),
  '@deepseek-ai/dsh-tool-workflow': (
    title: 'Инструменты рабочих процессов',
    description: 'Позволяют организовать последовательность нескольких действий в виде сценария JavaScript.',
  ),
  '@deepseek-ai/dsh-tool-working-directory': (
    title: 'Инструмент рабочей папки',
    description: 'Читает и меняет рабочую папку текущего сеанса.',
  ),
  '@deepseek-ai/dsh-tool-workspace-dependencies': (
    title: 'Зависимости рабочего пространства',
    description: 'Предоставляет пути к встроенным Python, Node.js и pnpm.',
  ),
  '@deepseek-ai/dsh-tools': (
    title: 'Служба регистрации инструментов',
    description: 'Управляет списком доступных инструментов и их вызовами.',
  ),
  '@deepseek-ai/dsh-typert-loader': (
    title: 'Загрузка типов Typert',
    description: 'Загружает сведения о типах плагинов для обработки запросов и вызовов.',
  ),
  '@deepseek-ai/dsh-typert-registry': (
    title: 'Реестр типов Typert',
    description: 'Предоставляет плагинам сведения о типах и определения удалённых вызовов.',
  ),
  '@deepseek-ai/dsh-user-approval': (
    title: 'Служба подтверждения операций',
    description: 'Запрашивает у пользователя разрешение и сообщает результат проверки.',
  ),
  '@deepseek-ai/dsh-user-questions': (
    title: 'Служба вопросов пользователю',
    description: 'Позволяет агенту задавать вопросы и ожидать ответа пользователя.',
  ),
  '@deepseek-ai/dsh-web': (
    title: 'Служба доступа к веб-страницам',
    description: 'Объединяет поставщиков поиска и получения содержимого страниц.',
  ),
  '@deepseek-ai/dsh-web-app': (
    title: 'Поддержка веб-приложения',
    description: 'Предоставляет веб-ресурсы и подключает профиль запуска веб-приложения.',
  ),
  '@deepseek-ai/dsh-web-app/startup': (
    title: 'Запуск веб-приложения',
    description: 'Настраивает запуск веб-интерфейса и связанного сервера.',
  ),
  '@deepseek-ai/dsh-web-deepseek-api': (
    title: 'Веб-поиск и чтение страниц через API DeepSeek',
    description: 'Использует DeepSeek Search API для поиска и Fetch API для получения текста веб-страниц.',
  ),
  '@deepseek-ai/dsh-web-fetch-http': (
    title: 'Чтение общедоступных страниц',
    description: 'Получает содержимое общедоступных страниц по HTTP или HTTPS без входа в аккаунт.',
  ),
  '@deepseek-ai/dsh-web-search-deepseek': (
    title: 'Веб-поиск DeepSeek',
    description: 'Получает результаты веб-поиска от DeepSeek.',
  ),
  '@deepseek-ai/dsh-workflow-ptc': (
    title: 'Среда выполнения рабочих процессов',
    description: 'Выполняет сценарии рабочих процессов с помощью общей среды PTC.',
  ),
  '@deepseek-ai/dsh-working-directory': (
    title: 'Рабочая папка сеанса',
    description: 'Хранит рабочую папку и передаёт сведения о её изменениях модели.',
  ),
  '@deepseek-ai/dsh-workspace': (
    title: 'Управление рабочими пространствами',
    description: 'Хранит рабочие пространства и связи между ними и сеансами.',
  ),
  '@deepseek-ai/dsh-workspace-changes': (
    title: 'Журнал изменений рабочего пространства',
    description: 'Записывает изменения файлов за каждый ход для сравнения версий.',
  ),
  'cordis:group': (title: 'Группа компонентов Cordis', description: 'Объединяет связанные компоненты в профиле.'),
  '@deepseek-ai/dsh-cua-bundle': (
    title: 'Управление компьютером',
    description: 'Позволяет агенту управлять компьютером в режиме PTC на поддерживаемых хостах macOS.',
  ),
  '@deepseek-ai/dsh-subagent-codex': (
    title: 'Субагент Codex',
    description: 'Позволяет делегировать задачи через совместимый установленный Codex.',
  ),
  '@deepseek-ai/dsh-subagent-claude-code': (
    title: 'Субагент Claude Code',
    description: 'Позволяет делегировать задачи через совместимый установленный Claude Code.',
  ),
  'dsh-go-bridge': (
    title: 'Связь DSH с приложением',
    description: 'Связывает движок DSH с интерфейсом приложения и поддерживаемыми функциями телефона.',
  ),
  '/opt/dsh-go/dsh-go-bridge/lib/index.js': (
    title: 'Связь DSH с приложением',
    description: 'Связывает движок DSH с интерфейсом приложения и поддерживаемыми функциями телефона.',
  ),
  'dsh-go-bridge/companion/full-context': (
    title: 'Контекст расширенного режима спутника',
    description: 'Собирает контекст сеанса с ролью спутника.',
  ),
  '/opt/dsh-go/dsh-go-bridge/lib/companion/full-context.js': (
    title: 'Контекст расширенного режима спутника',
    description: 'Собирает контекст сеанса с ролью спутника.',
  ),
  'cordis:include': (
    title: 'Подключение компонентов Cordis',
    description: 'Подключает компоненты и наборы компонентов из профиля.',
  ),
  'cordis:loader': (
    title: 'Загрузчик Cordis',
    description: 'Загружает настроенные компоненты профиля и управляет их жизненным циклом.',
  ),
  '@deepseek-ai/dsh-agent-team': (
    title: 'Команда агентов',
    description: 'Ведёт общую доску задач и отслеживает изменения в работе агентов и их помощников.',
  ),
  '@deepseek-ai/dsh-cli-account': (
    title: 'Аккаунты консольных приложений',
    description: 'Добавляет на страницу плагинов управление аккаунтами консольных приложений и сообщает модели путь к каждой программе.',
  ),
  '@deepseek-ai/dsh-client-remote-connection': (
    title: 'Подключение другого браузера',
    description: 'Позволяет войти на другом устройстве по одноразовому QR-коду с коротким сроком действия.',
  ),
  '@deepseek-ai/dsh-client-script-realm': (
    title: 'Среды для сценариев',
    description: 'Регистрирует поставщиков сред для выполнения сценариев и обеспечивает прямой доступ к их объектам.',
  ),
  '@deepseek-ai/dsh-client-script-realm-iframe': (
    title: 'Сценарии во встроенном фрейме',
    description: 'Добавляет среду для запуска сценариев в отдельном фрейме страницы.',
  ),
  '@deepseek-ai/dsh-client-ui-account-notifications': (
    title: 'Уведомления аккаунта',
    description: 'Показывает уведомления аккаунта и обновляет их при смене языка.',
  ),
  '@deepseek-ai/dsh-client-ui-agent-team': (
    title: 'Доска команды',
    description: 'Показывает общие задачи ведущего агента и его помощников.',
  ),
  '@deepseek-ai/dsh-client-ui-connector-account': (
    title: 'Аккаунт интеграции',
    description:
        'Добавляет на страницу плагинов сведения об аккаунте интеграции, подсказки о подключении и уведомления.',
  ),
  '@deepseek-ai/dsh-client-ui-connectors': (
    title: 'Вкладка интеграций',
    description: 'Позволяет просматривать, устанавливать и открывать официальные интеграции в разделе плагинов.',
  ),
  '@deepseek-ai/dsh-client-ui-device-info': (
    title: 'Сведения об устройстве',
    description: 'По запросу получает из браузера информацию об устройстве.',
  ),
  '@deepseek-ai/dsh-client-ui-directory-picker-browse': (
    title: 'Выбор папки в приложении',
    description: 'Показывает содержимое папок хоста и позволяет создавать новые папки.',
  ),
  '@deepseek-ai/dsh-client-ui-directory-picker-native': (
    title: 'Системный выбор папки',
    description: 'Открывает окно выбора папки на компьютере или в операционной системе хоста.',
  ),
  '@deepseek-ai/dsh-client-ui-dockkit': (
    title: 'Расположение панелей',
    description: 'Управляет разделением и размещением панелей, позволяет отменить изменение раскладки.',
  ),
  '@deepseek-ai/dsh-client-ui-exec-host': (
    title: 'Выбор места выполнения',
    description:
        'Позволяет при создании сеанса выбрать зарегистрированный компьютер и рабочую папку для вызовов инструментов.',
  ),
  '@deepseek-ai/dsh-client-ui-office-frame-forwarding': (
    title: 'Просмотр офисных документов',
    description: 'Показывает на компьютере страницы документов Word, Excel и PowerPoint, подготовленные LibreOffice. Редактирование недоступно.',
  ),
  '@deepseek-ai/dsh-client-ui-primitives': (
    title: 'Базовые элементы веб-интерфейса',
    description: 'Предоставляет кнопки, значки и средства просмотра Markdown и JSON.',
  ),
  '@deepseek-ai/dsh-client-ui-react': (
    title: 'Библиотеки интерфейса React',
    description:
        'Обеспечивает браузерные плагины библиотеками React и React DOM и средствами отображения длинных списков.',
  ),
  '@deepseek-ai/dsh-client-ui-read-aloud': (
    title: 'Кнопка «Прочитать вслух»',
    description: 'Добавляет команду чтения вслух под ответами ассистента.',
  ),
  '@deepseek-ai/dsh-client-ui-responsive': (
    title: 'Адаптивная вёрстка',
    description: 'Позволяет интерфейсу подстраиваться под окно и различать компьютеры, планшеты и телефоны.',
  ),
  '@deepseek-ai/dsh-client-ui-session-panel': (
    title: 'Панель сведений о сеансе',
    description: 'Открывает из заголовка сеанса панель с рабочей папкой и другими сведениями.',
  ),
  '@deepseek-ai/dsh-client-ui-session-status': (
    title: 'Состояние сеансов',
    description: 'Согласует ход работы, ожидаемые действия и отметки о прочтении на устройствах одного хоста.',
  ),
  '@deepseek-ai/dsh-client-ui-slot-inspector': (
    title: 'Просмотр областей интерфейса',
    description: 'Показывает дерево областей и компонентов, их свойства и соответствующие элементы веб-страницы.',
  ),
  '@deepseek-ai/dsh-client-ui-slots': (
    title: 'Реестр областей интерфейса',
    description: 'Регистрирует места для элементов интерфейса, их свойства и способы отображения.',
  ),
  '@deepseek-ai/dsh-deepseek-account': (
    title: 'Аккаунт DeepSeek',
    description: 'Управляет входом в DeepSeek, данными для авторизации и уведомлениями.',
  ),
  '@deepseek-ai/dsh-deepseek-auth': (
    title: 'Авторизация в DeepSeek',
    description: 'Выбирает способ авторизации отдельного запроса к DeepSeek через API-ключ или аккаунт.',
  ),
  '@deepseek-ai/dsh-deepseek-chat-import': (
    title: 'Импорт чатов DeepSeek',
    description: 'Переносит историю из аккаунта DeepSeek или ZIP-архива. Для каждого чата создаётся отдельный сеанс.',
  ),
  '@deepseek-ai/dsh-device-hub': (
    title: 'Подключённые устройства',
    description: 'Регистрирует устройства и отслеживает состояние их подключения.',
  ),
  '@deepseek-ai/dsh-exec-host': (
    title: 'Место выполнения команд',
    description: 'Выполняет операции на подключённых компьютерах и возвращает результат в исходный сеанс DSH.',
  ),
  '@deepseek-ai/dsh-exec-host-ssh-config': (
    title: 'Компьютеры из настроек SSH',
    description: 'Добавляет в список доступных компьютеров записи Host из настроек OpenSSH.',
  ),
  '@deepseek-ai/dsh-forge-gitlab': (
    title: 'Запросы на слияние GitLab',
    description: 'Читает и изменяет запросы на слияние с помощью консольной программы GitLab на хосте.',
  ),
  '@deepseek-ai/dsh-frame-forwarding': (
    title: 'Передача кадров',
    description: 'Показывает в окне приложения на компьютере кадры от нативных процессов плагинов хоста без копирования пикселей.',
  ),
  '@deepseek-ai/dsh-host-authentication-token': (
    title: 'Вход в браузере',
    description: 'Обменивает токен запуска на доступ из браузера и подтверждает запросы подписанными файлами cookie.',
  ),
  '@deepseek-ai/dsh-latest-reminder': (
    title: 'Дата и язык',
    description:
        'С каждым сообщением передаёт модели текущую дату, день недели, платформу и язык в формате чата DeepSeek.',
  ),
  '@deepseek-ai/dsh-mcp-account': (
    title: 'Аккаунты MCP',
    description:
        'Позволяет подключать аккаунты интеграций, проверять их состояние и выходить из них на странице плагинов.',
  ),
  '@deepseek-ai/dsh-mcp-manager': (
    title: 'Управление MCP-серверами',
    description: 'Управляет MCP-серверами из настроек и плагинов и показывает состояние подключения.',
  ),
  '@deepseek-ai/dsh-office-kit': (
    title: 'Обработка офисных документов',
    description:
        'Готовит документы Word, Excel и PowerPoint для просмотра и преобразования, пересчитывает электронные таблицы.',
  ),
  '@deepseek-ai/dsh-read-aloud': (
    title: 'Чтение ответов вслух',
    description: 'Подготавливает ответ к озвучиванию и читает его по частям.',
  ),
  '@deepseek-ai/dsh-session-auto-resume': (
    title: 'Продолжение работы после перезапуска',
    description:
        'Возобновляет работу в прерванных сеансах. Каждый сеанс начинает новый ход и расходует запросы к модели.',
  ),
  '@deepseek-ai/dsh-session-data-persisted': (
    title: 'Сохранение данных сеанса',
    description: 'Передаёт журналы сеанса из памяти в подключённое хранилище.',
  ),
  '@deepseek-ai/dsh-session-store': (
    title: 'Хранилище сеансов',
    description: 'Сохраняет историю сеансов DSH в виде последовательности событий.',
  ),
  '@deepseek-ai/dsh-shared-texture': (
    title: 'Обмен графическими данными',
    description: 'Позволяет плагинам хоста выводить кадры графического процессора в окно приложения на компьютере.',
  ),
  '@deepseek-ai/dsh-speech-to-text-deepseek': (
    title: 'Распознавание речи DeepSeek',
    description: 'Расшифровывает записи в облачном сервисе DeepSeek через аккаунт или API-ключ.',
  ),
  '@deepseek-ai/dsh-terminal-panel': (
    title: 'Панель терминалов',
    description: 'Показывает постоянные терминалы агента во вкладках боковой панели, позволяет управлять ими и предоставлять агенту доступ к выводу ваших терминалов.',
  ),
  '@deepseek-ai/dsh-text-to-speech': (
    title: 'Синтез речи',
    description: 'Передаёт текст для чтения вслух выбранному синтезатору речи.',
  ),
  '@deepseek-ai/dsh-text-to-speech-deepseek': (
    title: 'Синтез речи DeepSeek',
    description: 'Озвучивает текст в облачном сервисе DeepSeek через аккаунт или API-ключ.',
  ),
  '@deepseek-ai/dsh-timeline': (
    title: 'Лента задач',
    description:
        'Вместо простого списка дел показывает дерево задач, ход работы и периодические отчёты в длительных сеансах.',
  ),
  '@deepseek-ai/dsh-tool-agent-team': (
    title: 'Управление задачами команды',
    description: 'Предоставляет агентам инструменты для работы с общей доской задач.',
  ),
  '@deepseek-ai/dsh-tool-document': (
    title: 'Работа с документами',
    description:
        'Позволяет агенту просматривать страницы как изображения, преобразовывать документы и пересчитывать таблицы.',
  ),
  '@deepseek-ai/dsh-tool-exec-host': (
    title: 'Файлы на другом компьютере',
    description: 'Позволяет модели работать с файлами на другом зарегистрированном компьютере.',
  ),
  '@deepseek-ai/dsh-tool-registry-native': (
    title: 'Прямой вызов инструментов',
    description: 'Выполняет вызовы инструментов, которые модель отправляет напрямую.',
  ),
  '@deepseek-ai/dsh-tool-registry-ptc': (
    title: 'Программный вызов инструментов',
    description: 'Запускает инструменты из программ run_code и готовит интерфейсы для SDK.',
  ),
  '@deepseek-ai/dsh-tool-session-control': (
    title: 'Связь между сеансами',
    description: 'Отправляет сообщения в другие сеансы и получает подтверждения приёма.',
  ),
  '@deepseek-ai/dsh-upstream-skills': (
    title: 'Навыки поставщиков',
    description: 'Загружает заданные плагинами версии навыков из репозиториев поставщиков на GitHub и подключает их к приложению.',
  ),
  '@deepseek-ai/dsh-working-directory-context': (
    title: 'Рабочая папка сеанса',
    description: 'Сообщает модели путь к текущей рабочей папке сеанса.',
  ),
};
