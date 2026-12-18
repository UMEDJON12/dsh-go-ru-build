// Russian copy for known plugin settings. Machine keys and choices
// match the published schemas. Only visible labels and hints are translated.
import 'schema_fields.dart';

const pluginNamespaceTitlesRu = <String, String>{
  'dsh-context': 'Управление контекстом',
  'imagegen': 'Генерация изображений',
  'auto-review': 'Автоматическая проверка ИИ',
  'furongjun1999-dsh-memory': 'Память Lingshu',
  'agent-teams': 'Команды агентов',
  'mobile-access': 'Доступ с мобильных устройств',
  'anime-find': 'Поиск аниме',
  'dsh-media': 'Изображения и видео',
  'univer': 'Таблицы и документы',
  'speech-to-text-sensevoice': 'Локальное распознавание SenseVoice',
};

const pluginNamespaceCopyRu = <String, Map<String, FieldCopy>>{
  // dsh-context 0.78.2; bundle row: dsh-context.
  'dsh-context': {
    'maxRequestSteps': FieldCopy(label: 'Лимит сохранённых шагов запроса'),
    'maxKeptTurns': FieldCopy(label: 'Лимит сохранённых ходов диалога'),
    'maxEvents': FieldCopy(label: 'Лимит сохранённых событий'),
    'maxNodes': FieldCopy(label: 'Лимит сохранённых узлов'),
    'maxArchiveNodes': FieldCopy(label: 'Лимит архивных узлов'),
    'maxFileOps': FieldCopy(label: 'Лимит сохранённых операций с файлами'),
    'maxCommands': FieldCopy(label: 'Лимит сохранённых команд'),
    'maxCommandChars': FieldCopy(label: 'Максимум символов в команде'),
    'defaultPlacement': FieldCopy(
      label: 'Где показывать панель контекста',
      choices: {'all': 'Все', 'tab': 'Вкладка', 'sidebar': 'Боковая панель', 'hide': 'Скрыть'},
    ),
    'defaultGranularity': FieldCopy(label: 'График: детализация', choices: {'step': 'По шагам', 'turn': 'По ходам'}),
    'defaultTrendMode': FieldCopy(
      label: 'График: что показывать',
      choices: {'total': 'Общий объём', 'delta': 'Изменения'},
    ),
    'defaultDeltaBase': FieldCopy(
      label: 'Просмотр контекста: сравнивать по',
      choices: {'step': 'По шагам', 'turn': 'По ходам'},
    ),
    'defaultToolSort': FieldCopy(
      label: 'Сортировка определений инструментов',
      choices: {'size': 'По размеру', 'count': 'По количеству', 'name': 'По названию'},
    ),
    'defaultFileSort': FieldCopy(
      label: 'Сортировка операций с файлами',
      choices: {
        'count': 'По количеству',
        'lines': 'По числу строк',
        'latest': 'Сначала недавние',
        'path': 'По пути',
        'name': 'По имени файла',
      },
    ),
    'insightsEntry': FieldCopy(label: 'Анализ контекста', choices: {'show': 'Показывать', 'hide': 'Скрыть'}),
    'defaultDurationCurve': FieldCopy(label: 'График: длительность', choices: {'show': 'Показывать', 'hide': 'Скрыть'}),
    'overviewAutoSteps': FieldCopy(
      label: 'График: автоматический обзор',
      choices: {'100': '100 шагов', '200': '200 шагов', '300': '300 шагов', 'off': 'Выключено'},
    ),
    'defaultOverviewRange': FieldCopy(
      label: 'Анализ контекста: период по умолчанию',
      choices: {'today': 'Сегодня', '7d': 'Последние 7 дней', '30d': 'Последние 30 дней', 'all': 'Все'},
    ),
    'fleetTab': FieldCopy(label: 'Вкладка «Команда»', choices: {'show': 'Показывать', 'hide': 'Скрыть'}),
    'promptPrefix': FieldCopy(label: 'Префикс системной инструкции', hint: 'Добавляется перед системной инструкцией'),
    'promptSuffix': FieldCopy(label: 'Суффикс системной инструкции', hint: 'Добавляется после системной инструкции'),
  },
  // @dickpy/dsh-imagegen 1.10.0; bundle row: imagegen.
  'imagegen': {
    'enabled': FieldCopy(label: 'Включить плагин', hint: 'При выключении панель генерации изображений недоступна'),
    'announceToAgent': FieldCopy(
      label: 'Сообщать агенту о плагине',
      hint: 'Добавляет описание возможностей в системную инструкцию',
    ),
    'allowAgentImageGeneration': FieldCopy(
      label: 'Разрешить агенту генерировать изображения',
      hint: 'Настройка не влияет на панель генерации в боковом меню',
    ),
    'channels': FieldCopy(label: 'Подключения к сервисам', hint: 'Сервисы генерации изображений и их модели'),
    'defaultChannelId': FieldCopy(label: 'ID подключения по умолчанию'),
    'defaultModel': FieldCopy(label: 'Модель по умолчанию'),
    'promptApiUrl': FieldCopy(label: 'Адрес API чата'),
    'promptApiKey': FieldCopy(label: 'Ключ API чата (необязательно)'),
    'promptModel': FieldCopy(label: 'Модель для чата'),
    'localStoragePath': FieldCopy(label: 'Папка для изображений на устройстве'),
    'storageEnabled': FieldCopy(
      label: 'Синхронизировать с объектным хранилищем',
      hint: 'Загружать локальные изображения в хранилище в фоновом режиме',
    ),
    'storageEndpoint': FieldCopy(label: 'Адрес API с именем контейнера'),
  },
  // dsh-auto-review 0.15.0; bundle row: auto-review.
  'auto-review': {
    'enableByDefault': FieldCopy(label: 'Включать автоматическую проверку по умолчанию'),
    'toolsPolicy.default': FieldCopy(
      label: 'Как проверять вызовы инструментов по умолчанию',
      hint: 'Для инструментов без отдельного правила',
      choices: {
        'ai': 'Проверяет ИИ',
        'human': 'Запрашивать подтверждение пользователя',
        'never': 'Отклонять запросы на подтверждение',
      },
    ),
    'reviewerModel': FieldCopy(label: 'Модель для проверки'),
    'reviewerModelProvider': FieldCopy(label: 'Поставщик модели для проверки'),
    'reviewerTimeoutMs': FieldCopy(label: 'Время ожидания проверки'),
    'reviewerGuidance': FieldCopy(label: 'Инструкция для проверки'),
    'maxReviewsPerTurn': FieldCopy(label: 'Максимум проверок за ход'),
    'maxFailuresPerTurn': FieldCopy(label: 'Максимум сбоев за ход'),
    'contextBudget.turns': FieldCopy(label: 'Число ходов в контексте проверки'),
    'contextBudget.maxChars': FieldCopy(label: 'Максимум символов в контексте проверки'),
    'language': FieldCopy(label: 'Язык проверки', choices: {'en': 'Английский', 'zh': 'Китайский'}),
  },
  // @furongjun1999/dsh-memory 0.9.17; bundle row: furongjun1999-dsh-memory.
  'furongjun1999-dsh-memory': {
    'serverName': FieldCopy(label: 'Имя сервиса памяти'),
    'python': FieldCopy(label: 'Путь к исполняемому файлу Python'),
    'dbPath': FieldCopy(label: 'Путь к базе памяти'),
    'identity': FieldCopy(label: 'Имя профиля'),
    'toolAliases': FieldCopy(
      label: 'Совместимость с прежними именами инструментов',
      hint: 'Сохраняет доступ по прежним именам',
    ),
    'memory.userMessage': FieldCopy(label: 'Сохранять сообщения пользователя в память'),
    'memory.assistantMessage': FieldCopy(label: 'Сохранять ответы ассистента в память'),
    'memory.toolResult': FieldCopy(label: 'Сохранять результаты инструментов в память'),
    'memory.autoRecall': FieldCopy(label: 'Автоматически использовать записи из памяти'),
    'memory.autoRecallLimit': FieldCopy(label: 'Лимит автоматически добавляемых записей'),
    'memory.contextWindow.enabled': FieldCopy(
      label: 'Краткосрочный контекст диалога',
      hint: 'Управляет хранением недавних записей и их добавлением в контекст',
    ),
    'memory.contextWindow.turns': FieldCopy(
      label: 'Число недавних записей',
      hint: 'Считаются записи, а не ходы диалога',
    ),
    'toolCallTimeoutMs': FieldCopy(label: 'Время ожидания инструмента'),
  },
  // @nanmicoder/dsh-agent-teams 0.1.27; bundle row: agent-teams.
  'agent-teams': {
    'stateDir': FieldCopy(label: 'Папка состояния команды', hint: 'Хранит данные команды и состояние её сообщений'),
    'memberProvider': FieldCopy(label: 'Способ запуска участников'),
    'memberModel': FieldCopy(label: 'Модель участников'),
    'memberLlmProvider': FieldCopy(label: 'Поставщик модели участников'),
    'executionPrompt': FieldCopy(label: 'Инструкция для участников'),
    'maxMembers': FieldCopy(label: 'Максимум участников'),
    'memberMaxDepth': FieldCopy(
      label: 'Глубина вложенности субагентов',
      hint: '0: участники не могут создавать субагентов',
    ),
    'profiles': FieldCopy(label: 'Профили команды'),
    'slashCommand': FieldCopy(label: 'Доступ через команду со слешем'),
  },
  // dsh-mobile 0.7.0; bundle row: mobile-access.
  'mobile-access': {
    'listenHost': FieldCopy(label: 'Адрес прослушивания'),
    'listenPort': FieldCopy(label: 'Порт прослушивания'),
    'publicOrigin': FieldCopy(label: 'Публичный адрес'),
    'upstreamOrigin': FieldCopy(label: 'Адрес исходного сервиса'),
    'setupFile': FieldCopy(label: 'Файл настроек доступа'),
    'stateFile': FieldCopy(label: 'Файл состояния устройств'),
    'customCssFile': FieldCopy(label: 'Файл пользовательских стилей'),
    'customScriptFile': FieldCopy(label: 'Файл пользовательского скрипта'),
    'maxDevices': FieldCopy(label: 'Максимум устройств'),
    'maxSessions': FieldCopy(label: 'Максимум сеансов'),
    'maxConnections': FieldCopy(label: 'Максимум подключений'),
    'upstreamTimeoutMs': FieldCopy(label: 'Время ожидания исходного сервиса'),
  },
  // @cocofhu/anime-find 0.1.12; bundle row: anime-find.
  'anime-find': {
    'mikanHost': FieldCopy(label: 'Сайт Mikan'),
    'anibtHost': FieldCopy(label: 'Сайт AniBT'),
    'gardenHost': FieldCopy(label: 'AnimeGarden API'),
    'timeoutMs': FieldCopy(label: 'Время ожидания исходного сервиса'),
    'userAgent': FieldCopy(label: 'User-Agent запроса'),
    'maxResults': FieldCopy(label: 'Максимум результатов поиска'),
    'sources': FieldCopy(label: 'Активные источники поиска'),
    'streamEnabled': FieldCopy(label: 'Разрешить потоковое воспроизведение'),
    'streamRules': FieldCopy(
      label: 'Правила потокового воспроизведения',
      hint: 'CSS, XPath или скрипт определения адреса',
    ),
  },
  // @ccch1mneyyy/dsh-media 0.2.1; bundle row: dsh-media.
  'dsh-media': {
    'services': FieldCopy(label: 'Медиасервисы'),
    'defaults.serviceId': FieldCopy(
      label: 'ID сервиса по умолчанию',
      hint: 'Если оставить пустым, используется первый настроенный сервис',
    ),
    'defaults.modelId': FieldCopy(
      label: 'ID модели по умолчанию',
      hint: 'Если оставить пустым, используется первая модель выбранного сервиса',
    ),
    'limits.maxVideoBytes': FieldCopy(label: 'Максимальный размер исходного видео (в байтах)'),
    'limits.maxImages': FieldCopy(label: 'Максимум изображений за запрос'),
    'limits.maxImageBytes': FieldCopy(label: 'Максимальный размер исходного изображения (в байтах)'),
    'limits.maxResponseBytes': FieldCopy(label: 'Максимальный размер ответа сервиса (в байтах)'),
    'limits.maxTotalImageBytes': FieldCopy(label: 'Максимальный суммарный размер оригиналов (в байтах)'),
  },
  // dsh-univer-office 0.3.9; bundle row: univer.
  'univer': {
    'autoOpenLivePreview': FieldCopy(label: 'Автоматически открывать предпросмотр'),
    'conversationReviewCards': FieldCopy(label: 'Карточки проверки в диалоге'),
    'gatewayPort': FieldCopy(label: 'Порт шлюза совместной работы'),
    'autoStartGateway': FieldCopy(label: 'Автоматически запускать шлюз совместной работы'),
    'gatewayStartupTimeoutMs': FieldCopy(label: 'Время ожидания запуска шлюза'),
    'gatewayRequestTimeoutMs': FieldCopy(label: 'Время ожидания ответа шлюза'),
    'screenshotMaxPages': FieldCopy(label: 'Максимум страниц для снимка экрана'),
    'screenshotMaxPixels': FieldCopy(label: 'Максимум пикселей снимка'),
    'browserExecutablePath': FieldCopy(label: 'Путь к исполняемому файлу браузера'),
    'resourceCacheRoot': FieldCopy(label: 'Папка кэша ресурсов'),
  },
  // @deepseek-ai/dsh-experimental-speech-to-text-sensevoice 未知（所属bundle为0.2.1-rc.4）; bundle row: speech-to-text-sensevoice.
  'speech-to-text-sensevoice': {
    'providerId': FieldCopy(label: 'ID сервиса распознавания'),
    'dataRoot': FieldCopy(label: 'Папка данных сервиса распознавания'),
    'modelDirectory': FieldCopy(label: 'Папка модели'),
    'vadModelPath': FieldCopy(label: 'Путь к модели обнаружения речи'),
    'precision': FieldCopy(
      label: 'Точность модели',
      choices: {'int8': 'Квантование INT8', 'fp32': 'Числа с плавающей точкой FP32'},
    ),
    'threads': FieldCopy(label: 'Число потоков распознавания'),
    'maxAudioBytes': FieldCopy(label: 'Максимальный размер записи (в байтах)'),
    'inferenceTimeoutMs': FieldCopy(label: 'Время ожидания распознавания'),
  },
};
