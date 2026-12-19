// Turns the pack parser's messages ("shapes.cornerScale must be between 0.0 and 1.6") into the Theme Studio's
// own words: the field by the name its control carries, the rule in a short sentence.

import '../../../l10n/l10n.dart';
import 'theme_studio_colors.dart' show studioColorName;

/// A field's path in theme.json → the name on its control, Chinese then English.
const _fieldNames = <String, (String, String, String)>{
  'schema': ('格式版本', 'Format version', 'Версия формата'),
  'extends': ('基础主题', 'Base theme', 'Базовая тема'),
  'id': ('主题 ID', 'Theme ID', 'Идентификатор темы'),
  'name': ('主题名称', 'Theme name', 'Название темы'),
  'description': ('一句话简介', 'Summary', 'Описание'),
  'title': ('名称', 'Name', 'Название'),
  'title.zh': ('中文名称', 'Chinese name', 'Название на китайском'),
  'title.en': ('英文名称', 'English name', 'Название на английском'),
  'tags': ('标签', 'Tags', 'Теги'),
  'tag': ('标签', 'Tag', 'Тег'),
  'author': ('作者', 'Author', 'Автор'),
  'license': ('许可协议', 'License', 'Лицензия'),
  'source': ('来源链接', 'Source link', 'Ссылка на источник'),
  'palette.seed': ('主色', 'Accent', 'Акцентный цвет'),
  'palette.seedDark': ('深色模式的主色', 'Accent in dark mode', 'Акцент для тёмной темы'),
  'palette.tintHue': ('背景和文字偏向的色调', 'Tint of backgrounds and text', 'Оттенок фона и текста'),
  'palette.tintChroma': ('色调的浓淡', 'Tint strength', 'Насыщенность оттенка'),
  'palette.glowOpacity': ('光晕强度', 'Glow strength', 'Интенсивность свечения'),
  'surfaces.preset': ('材质', 'Material', 'Материал'),
  'surfaces.chromeBlur': ('顶栏模糊', 'Top bar blur', 'Размытие верхней панели'),
  'surfaces.sheetBlur': ('面板模糊', 'Sheet blur', 'Размытие панели'),
  'surfaces.cardOpacity': ('卡片不透明度', 'Card opacity', 'Непрозрачность карточек'),
  'surfaces.pillOpacity': ('胶囊不透明度', 'Pill opacity', 'Непрозрачность плашек'),
  'surfaces.hairlineWidth': ('材质的描边粗细', 'Edge width', 'Толщина контура'),
  'surfaces.rimOpacity': ('边缘高光', 'Edge highlight', 'Подсветка краёв'),
  'surfaces.shadowOpacity': ('阴影', 'Shadow', 'Тень'),
  'surfaces.backdropImage': ('背景图', 'Backdrop', 'Фон'),
  'surfaces.backdropOpacity': ('背景图不透明度', 'Backdrop opacity', 'Непрозрачность фона'),
  'surfaces.backdropRepeat': ('小图平铺', 'Tile the image', 'Заполнить фон повторяющимся изображением'),
  'surfaces.backdropAnimate': ('动图保持播放', 'Keep animated images playing', 'Не останавливать анимацию изображений'),
  'surfaces.backdropBlur': ('背景图模糊', 'Backdrop blur', 'Размытие фона'),
  'surfaces.backdropAlign': ('背景图对齐', 'Backdrop alignment', 'Выравнивание фона'),
  'surfaces.pattern': ('背景纹理', 'Backdrop pattern', 'Узор фона'),
  'surfaces.patternOpacity': ('纹理深浅', 'Pattern strength', 'Интенсивность узора'),
  'surfaces.patternScale': ('纹理疏密', 'Pattern spacing', 'Расстояние между элементами узора'),
  'surfaces.glowLayout': ('光晕位置', 'Glow position', 'Положение свечения'),
  'surfaces.backdropGradient': ('背景渐变方向', 'Backdrop gradient', 'Градиент фона'),
  'typography.uiFont': ('界面字体', 'Interface font', 'Шрифт интерфейса'),
  'typography.readingFont': ('回复字体', 'Reply font', 'Шрифт ответов'),
  'typography.headingFont': ('标题字体', 'Heading font', 'Шрифт заголовков'),
  'typography.codeFont': ('代码字体', 'Code font', 'Шрифт кода'),
  'typography.readingScale': ('回复字号', 'Reply size', 'Размер текста ответов'),
  'typography.readingLineHeight': ('回复行距', 'Reply line spacing', 'Межстрочный интервал ответов'),
  'typography.readingLetterSpacing': ('回复字距', 'Reply letter spacing', 'Межбуквенный интервал ответов'),
  'typography.headingScale': ('标题字号', 'Heading size', 'Размер заголовков'),
  'typography.headingLetterSpacing': ('标题字距', 'Heading letter spacing', 'Межбуквенный интервал заголовков'),
  'typography.headingWeight': ('标题粗细', 'Heading weight', 'Толщина шрифта заголовков'),
  'typography.codeScale': ('代码字号', 'Code size', 'Размер текста кода'),
  'shapes.cornerScale': ('整体圆角', 'Overall roundness', 'Общее скругление'),
  'shapes.cornerStyle': ('角型', 'Corner style', 'Форма углов'),
  'shapes.bubbleCorners': ('气泡四角', 'Bubble corners', 'Углы сообщений'),
  'shapes.bubbleRadius': ('气泡圆角', 'Bubble radius', 'Скругление сообщений'),
  'shapes.cardRadius': ('卡片圆角', 'Card radius', 'Скругление карточек'),
  'shapes.codeRadius': ('代码块圆角', 'Code block radius', 'Скругление блоков кода'),
  'shapes.composerRadius': ('输入框圆角', 'Composer radius', 'Скругление поля ввода'),
  'shapes.bubblePadH': ('气泡左右留白', 'Bubble side padding', 'Боковые отступы в сообщениях'),
  'shapes.bubblePadV': ('气泡上下留白', 'Bubble top and bottom padding', 'Верхний и нижний отступы в сообщениях'),
  'shapes.bubbleMaxWidth': ('气泡最大宽度', 'Bubble max width', 'Максимальная ширина сообщения'),
  'shapes.borderWidth': ('描边粗细', 'Border width', 'Толщина рамки'),
  'shapes.turnGap': ('两轮对话之间', 'Between turns', 'Между репликами'),
  'shapes.inTurnGap': ('同一轮里的消息之间', 'Within a turn', 'Внутри реплики'),
  'shapes.gutter': ('左右页边距', 'Side margin', 'Боковые поля'),
  'components.headerStyle': ('顶栏', 'Top bar', 'Верхняя панель'),
  'components.composerStyle': ('输入框', 'Composer', 'Поле ввода'),
  'components.sendButtonStyle': ('发送键', 'Send button', 'Кнопка отправки'),
  'components.sendButtonShape': ('发送键形状', 'Send button shape', 'Форма кнопки отправки'),
  'components.userBubbleStyle': ('我的消息', 'My messages', 'Мои сообщения'),
  'components.assistantStyle': ('助手回复', 'Replies', 'Ответы'),
  'components.codeBlockStyle': ('代码块', 'Code blocks', 'Блоки кода'),
  'components.codeHeaderStyle': ('代码块标题条', 'Code block header', 'Заголовок блока кода'),
  'components.turnDivider': ('两轮对话之间的分隔', 'Divider between turns', 'Разделитель реплик'),
  'components.headingStyle': ('回复里的标题', 'Headings in replies', 'Заголовки в ответах'),
  'components.bulletStyle': ('列表符号', 'List bullets', 'Маркеры списков'),
  'components.headerTitleFont': ('顶栏标题用哪种字体', 'Top bar title font', 'Шрифт заголовка верхней панели'),
  'components.suggestionCardStyle': ('建议卡样式', 'Suggestion card style', 'Стиль карточек подсказок'),
  'components.useReadingFontForReply': (
    '回复正文用回复字体',
    'Use the reply font for replies',
    'Использовать шрифт ответов для текста ответов',
  ),
  'components.userLabel': ('我的小标签', 'My label', 'Подпись моих сообщений'),
  'components.assistantLabel': ('助手小标签', 'Assistant label', 'Подпись ассистента'),
  'components.composerHint': ('输入框提示语', 'Composer hint', 'Подсказка поля ввода'),
  'components.assistantAvatar': ('助手头像', 'Assistant avatar', 'Аватар ассистента'),
  'components.userAvatar': ('我的头像', 'My avatar', 'Мой аватар'),
  'emptyState.layout': ('新对话页的版式', 'New chat layout', 'Компоновка нового чата'),
  'emptyState.heroStyle': ('主视觉', 'Hero', 'Главный элемент'),
  'emptyState.heroImage': ('主视觉图', 'Hero image', 'Главное изображение'),
  'emptyState.heroGlyph': ('主视觉上的字', 'Hero characters', 'Символы главного элемента'),
  'emptyState.heroScale': ('主视觉大小', 'Hero size', 'Размер главного элемента'),
  'emptyState.greeting': ('问候语', 'Greeting', 'Приветствие'),
  'emptyState.subtitle': ('副标题', 'Subtitle', 'Подзаголовок'),
  'emptyState.useReadingFontForGreeting': (
    '问候语用回复字体',
    'Use the reply font for the greeting',
    'Использовать шрифт ответов для приветствия',
  ),
  'emptyState.showConnectedSubtitle': (
    '连上后显示副标题',
    'Show the subtitle once connected',
    'Показывать подзаголовок после подключения',
  ),
  'emptyState.suggestionsDisplay': ('建议卡', 'Suggestions', 'Подсказки'),
};

/// The control's name for [path], or null when no control edits it.
String? _fieldName(String path) {
  String? pick((String, String, String)? names) =>
      names == null ? null : AppLocale.inline(names.$1, names.$2, names.$3);
  if (pick(_fieldNames[path]) case final name?) return name;
  for (final (mode, zh, en, ru) in const [
    ('light', '浅色', 'Light', 'Светлая тема'),
    ('dark', '深色', 'Dark', 'Тёмная тема'),
  ]) {
    final prefix = 'palette.$mode.';
    if (!path.startsWith(prefix)) continue;
    final color = studioColorName(path.substring(prefix.length));
    return color == null ? null : '${AppLocale.inline(zh, en, ru)} · $color';
  }
  // One half of a text the pack supplies in two languages.
  for (final (suffix, zh, en, ru) in const [
    ('.zh', '中文', 'Chinese', 'китайский'),
    ('.en', '英文', 'English', 'английский'),
  ]) {
    if (!path.endsWith(suffix)) continue;
    final base = pick(_fieldNames[path.substring(0, path.length - suffix.length)]);
    return base == null ? null : AppLocale.inline('$base（$zh）', '$base ($en)', '$base ($ru)');
  }
  return null;
}

String _plain(String number) => number.replaceFirst(RegExp(r'\.0$'), '');

/// [message] from the pack parser, said the way the studio's controls are labelled. A message in a form this
/// does not know stays generic in Russian rather than announcing raw parser diagnostics.
String studioProblemText(String message) {
  final english = AppLocale.usesEnglishFallback;
  final unknown = RegExp(r'^Unknown theme\.json field: (.+)$').firstMatch(message);
  if (unknown != null) {
    return AppLocale.inline(
      '不认识「${unknown[1]}」这一项。',
      'There is no field called "${unknown[1]}".',
      'Поля «${unknown[1]}» нет.',
    );
  }
  final text = message.startsWith('theme.json ') ? message.substring('theme.json '.length) : message;
  final space = text.indexOf(' ');
  if (space <= 0) return AppLocale.isRussian ? 'Проверьте параметры темы.' : message;
  final path = text.substring(0, space);
  final rule = text.substring(space + 1);
  final known = _fieldName(path);
  if (AppLocale.isRussian) return _russianProblem(path, known ?? path, rule);
  if (english) return known == null ? message : '$known $rule';
  final name = '「${known ?? path}」';
  final range = RegExp(r'between (\S+) and (\S+)$').firstMatch(rule);
  if (rule.startsWith('must be between ') && range != null) {
    return '$name要在 ${_plain(range[1]!)} 到 ${_plain(range[2]!)} 之间。';
  }
  if (rule.startsWith('must be a multiple of 100') && range != null) {
    return '$name要填 ${range[1]} 到 ${range[2]} 之间的整百数。';
  }
  if (rule.startsWith('is not supported') || rule.startsWith('is not a supported')) return '$name这一项不认识。';
  if (rule == 'is invalid') return '$name填得不对。';
  if (rule.startsWith('must be #RRGGBB')) return '$name的颜色要写成 #RRGGBB。';
  if (rule.contains('or a local ')) return '$name要选一种自带的字体，或者包里的字体文件。';
  if (rule.startsWith('must be a local ')) return '$name要选一个包里的文件。';
  if (rule.startsWith('is required when ')) return '$name还没填。';
  if (rule == 'must be a boolean') return '$name只能是 true 或 false。';
  if (rule == 'must be an object' || rule == 'must be a string') return '$name的写法不对。';
  if (rule == 'needs zh or en') return '$name的中文和英文至少要填一个。';
  final length = RegExp(r'^must be (?:non-empty up to|1 to) (\d+) char').firstMatch(rule);
  if (length != null) return '$name要填 1 到 ${length[1]} 个字。';
  return switch (path) {
    'id' => '主题 ID 只能用小写字母、数字和连字符，最多 40 个字符。',
    'tags' when rule.contains('unique') => '标签不能重复。',
    'tags' => '标签最多 8 个。',
    'source' => '来源链接要以 https:// 开头。',
    _ => message,
  };
}

String _russianProblem(String path, String name, String rule) {
  final field = '«$name»';
  final range = RegExp(r'between (\S+) and (\S+)$').firstMatch(rule);
  if (rule.startsWith('must be between ') && range != null) {
    return '$field: введите значение от ${_plain(range[1]!)} до ${_plain(range[2]!)}.';
  }
  if (rule.startsWith('must be a multiple of 100') && range != null) {
    return '$field: введите число, кратное 100, от ${range[1]} до ${range[2]}.';
  }
  if (rule.startsWith('is not supported') || rule.startsWith('is not a supported')) {
    return '$field: значение не поддерживается.';
  }
  if (rule == 'is invalid') return '$field: недопустимое значение.';
  if (rule == 'must be #RRGGBB or #AARRGGBB') return '$field: введите цвет в формате #RRGGBB или #AARRGGBB.';
  if (rule.startsWith('must be #RRGGBB')) return '$field: введите цвет в формате #RRGGBB.';
  if (rule.contains('or a local ')) return '$field: выберите встроенный шрифт или файл шрифта из темы.';
  if (rule.startsWith('must be a local ')) return '$field: выберите файл из темы.';
  if (rule.startsWith('is required when ')) return '$field: заполните обязательное поле.';
  if (rule == 'must be a boolean') return '$field: допустимо только true или false.';
  if (rule == 'must be an object') return '$field: требуется объект JSON.';
  if (rule == 'must be a string') return '$field: требуется текстовая строка.';
  if (rule == 'needs zh or en') return '$field: введите текст на китайском или английском.';
  final length = RegExp(r'^must be (?:non-empty up to|1 to) (\d+) char').firstMatch(rule);
  if (length != null) return '$field: введите от 1 до ${length[1]} символов.';
  return switch (path) {
    'schema' when rule == 'must be 1' => 'Укажите версию формата 1.',
    'extends' when rule == 'must name a built-in theme' => 'Укажите имя встроенной базовой темы.',
    'id' => 'Идентификатор темы: до 40 строчных латинских букв, цифр и дефисов.',
    'tags' when rule.contains('unique') => 'Теги не должны повторяться.',
    'tags' => 'Можно указать не более 8 тегов.',
    'source' => 'Ссылка на источник должна начинаться с https://.',
    _ => '$field: проверьте параметры темы.',
  };
}
