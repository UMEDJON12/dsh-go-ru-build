// The Theme Studio's groups. Each shows the handful of choices most themes need and folds the rest of its part
// of the pack behind 「更多选项」, so every field can be reached without the sheet opening as a wall of knobs.

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../state/attachments.dart' show formatBytes;
import '../../common/app_sheet.dart';
import '../../common/capsule_chip.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import 'hue_slider.dart';
import 'theme_studio_colors.dart';
import 'theme_studio_controller.dart';
import 'theme_studio_controls.dart';

String _t(String zh, String en, String ru) => studioText(zh, en, ru);

String? _blankToNull(String text) => text.trim().isEmpty ? null : text;

abstract class _Group extends StatelessWidget {
  const _Group({super.key, required this.c, required this.open, required this.onToggle});

  final ThemeStudioController c;
  final bool open;
  final VoidCallback onToggle;
}

class StudioInfoGroup extends _Group {
  const StudioInfoGroup({super.key, required super.c, required super.open, required super.onToggle});

  static List<String> _readTags(String text) => [
    for (final tag in text.split(RegExp('[,，、]')))
      if (tag.trim().isNotEmpty) tag.trim(),
  ];

  @override
  Widget build(BuildContext context) {
    final p = c.pack;
    return StudioGroup(
      id: 'info',
      title: _t('基本信息', 'Basics', 'Основное'),
      open: open,
      onToggle: onToggle,
      basics: [
        StudioField.text(
          key: const ValueKey('theme-studio-name'),
          value: p.name,
          onChanged: c.setName,
          label: _t('主题名称', 'Theme name', 'Название темы'),
          hint: _t('例如：松烟纸墨', 'e.g. Warm Paper', 'Например, «Тёплая бумага»'),
        ),
        StudioField.text(
          key: const ValueKey('theme-studio-id'),
          value: p.id,
          onChanged: (text) => c.update(c.pack.copyWith(id: text)),
          label: _t(
            '主题 ID（小写字母、数字、连字符）',
            'Theme ID (lower-case letters, digits, hyphens)',
            'Идентификатор темы (строчные латинские буквы, цифры и дефисы)',
          ),
          hint: 'warm-paper',
        ),
        StudioField.text(
          key: const ValueKey('theme-studio-description'),
          value: p.description,
          onChanged: (text) => c.update(c.pack.copyWith(description: text)),
          label: _t('一句话简介（可选）', 'Summary (optional)', 'Описание (необязательно)'),
        ),
      ],
      more: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StudioField.text(
                value: p.titleZh ?? '',
                onChanged: (text) => c.setMeta(titleZh: () => _blankToNull(text)),
                label: _t('中文名称', 'Chinese name', 'Название на китайском'),
                hint: _t('不填就用主题名称', 'Defaults to the theme name', 'По умолчанию используется название темы'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: StudioField.text(
                value: p.titleEn ?? '',
                onChanged: (text) => c.setMeta(titleEn: () => _blankToNull(text)),
                label: _t('英文名称', 'English name', 'Название на английском'),
                hint: _t('不填就用主题名称', 'Defaults to the theme name', 'По умолчанию используется название темы'),
              ),
            ),
          ],
        ),
        StudioField<List<String>>(
          value: p.tags,
          read: _readTags,
          show: (tags) => tags.join(_t('、', ', ', ', ')),
          same: listEquals,
          onChanged: (tags) => c.update(c.pack.copyWith(tags: tags)),
          label: _t('标签（用逗号隔开，最多 8 个）', 'Tags (comma separated, up to 8)', 'Теги (до 8, через запятую)'),
        ),
        StudioField.text(
          value: p.author ?? '',
          onChanged: (text) => c.setMeta(author: () => _blankToNull(text)),
          label: _t('作者', 'Author', 'Автор'),
        ),
        StudioField.text(
          value: p.license ?? '',
          onChanged: (text) => c.setMeta(license: () => _blankToNull(text)),
          label: _t('许可协议', 'License', 'Лицензия'),
          hint: 'CC-BY-4.0',
        ),
        StudioField.text(
          value: p.source ?? '',
          onChanged: (text) => c.setMeta(source: () => _blankToNull(text)),
          label: _t('来源链接', 'Source link', 'Ссылка на источник'),
          hint: 'https://',
        ),
      ],
    );
  }
}

class StudioColorGroup extends _Group {
  const StudioColorGroup({
    super.key,
    required super.c,
    required super.open,
    required super.onToggle,
    required this.previewDark,
  });

  final bool previewDark;

  static const _seeds = <(int, String, String, String, double)>[
    (0xFFA14732, '赤陶', 'Terracotta', 'Терракота', 74),
    (0xFF2B6A58, '青瓷', 'Celadon', 'Селадон', 162),
    (0xFF4B67B4, '雾蓝', 'Mist Blue', 'Дымчато-синий', 260),
    (0xFF0D736A, '矩阵青', 'Matrix Teal', 'Бирюзовый', 192),
    (0xFF9A5B1F, '琥珀', 'Amber', 'Янтарь', 52),
    (0xFF5F7A55, '苔绿', 'Moss', 'Мох', 140),
    (0xFF726291, '暮紫', 'Dusk', 'Сумерки', 295),
    (0xFFB85A7C, '落樱', 'Sakura', 'Сакура', 342),
    (0xFF4E525B, '石墨', 'Graphite', 'Графит', 262),
  ];

  /// What [token] looks like in the draft now, set or not.
  Color _now(String token, {bool dark = false}) =>
      studioTokenColor(token, studioThemeOf(c.pack, dark: dark), c.pack) ?? Color(c.pack.palette.seed);

  Future<void> _pick(BuildContext context, Color from, ValueChanged<int> apply, {bool opacity = true}) async {
    final picked = await showStudioColorPicker(context, initial: from, opacity: opacity);
    if (picked != null) apply(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = c.pack.palette;
    final changed = ThemeColorOverrides.tokenKeys
        .where((key) => palette.light[key] != null || palette.dark[key] != null)
        .length;
    final hue = palette.tintHue;
    return StudioGroup(
      id: 'colors',
      title: _t('颜色', 'Colors', 'Цвета'),
      open: open,
      onToggle: onToggle,
      basics: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (rgb, zh, en, ru, tint) in _seeds)
              CapsuleChoiceChip(
                label: _t(zh, en, ru),
                selected: palette.seed == rgb,
                onSelected: () => c.setSeed(rgb, tintHue: tint),
              ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-seed-hex'),
                value: palette.seed,
                // The accent cannot be empty: clearing the field leaves it as it was.
                onChanged: (argb) {
                  if (argb != null) c.setSeed(argb);
                },
                label: _t('自定义主色', 'Custom accent', 'Свой акцентный цвет'),
                onPick: () => unawaited(_pick(context, Color(palette.seed), c.setSeed, opacity: false)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-bubble-hex'),
                value: palette.light.userBubble,
                onChanged: c.setUserBubble,
                label: _t('我的气泡（可选）', 'My bubble (optional)', 'Фон моих сообщений (необязательно)'),
                hint: '#ECE8E2',
                onPick: () => unawaited(_pick(context, _now('userBubble'), c.setUserBubble)),
              ),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-light-bg-hex'),
                value: palette.light.backdropTop,
                onChanged: (argb) => c.setBackdropColor(argb, dark: false),
                label: _t('浅色背景（可选）', 'Light page (optional)', 'Светлый фон страницы (необязательно)'),
                hint: '#F7F4EC',
                onPick: () =>
                    unawaited(_pick(context, _now('backdropTop'), (argb) => c.setBackdropColor(argb, dark: false))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-dark-bg-hex'),
                value: palette.dark.backdropTop,
                onChanged: (argb) => c.setBackdropColor(argb, dark: true),
                label: _t('深色背景（可选）', 'Dark page (optional)', 'Тёмный фон страницы (необязательно)'),
                hint: '#181614',
                onPick: () => unawaited(
                  _pick(context, _now('backdropTop', dark: true), (argb) => c.setBackdropColor(argb, dark: true)),
                ),
              ),
            ),
          ],
        ),
        StudioChoice<double>(
          label: _t('背景光晕', 'Backdrop glow', 'Свечение фона'),
          items: [
            (0.0, _t('没有', 'None', 'Нет')),
            (0.45, _t('柔和', 'Soft', 'Мягкий')),
            (1.0, _t('明显', 'Full', 'Выраженный')),
          ],
          value: palette.glowOpacity,
          onChanged: (v) => c.palette((p) => p.copyWith(glowOpacity: v)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('theme-studio-all-colors'),
              icon: const Icon(AppIcons.color, size: 16),
              label: Text(
                changed == 0
                    ? _t('全部颜色', 'All colors', 'Все цвета')
                    : _t('全部颜色 · 已改 $changed 项', 'All colors · $changed changed', 'Все цвета · изменено: $changed'),
              ),
              onPressed: () => unawaited(
                showAppSheet<void>(
                  context,
                  heightFactor: 0.92,
                  builder: (_) => ThemeStudioColorsSheet(controller: c, startDark: previewDark),
                ),
              ),
            ),
            if (changed > 0)
              OutlinedButton.icon(
                key: const ValueKey('theme-studio-harmonize'),
                icon: const Icon(AppIcons.featured, size: 16),
                label: Text(_t('按主色自动协调', 'Harmonize from accent', 'Подобрать цвета по акценту')),
                onPressed: c.harmonizeFromSeed,
              ),
          ],
        ),
      ],
      more: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StudioHexField(
                value: palette.seedDark,
                onChanged: (argb) => c.palette((p) => p.copyWith(seedDark: () => argb)),
                label: _t('深色主色（可选）', 'Dark accent', 'Акцент для тёмной темы'),
                onPick: () => unawaited(
                  _pick(
                    context,
                    _now('primary', dark: true),
                    (argb) => c.palette((p) => p.copyWith(seedDark: () => argb)),
                    opacity: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-dark-bubble-hex'),
                value: palette.dark.userBubble,
                onChanged: (argb) => c.setUserBubble(argb, dark: true),
                label: _t('深色气泡（可选）', 'Dark bubble', 'Фон сообщений в тёмной теме'),
                hint: '#2F2A25',
                onPick: () => unawaited(
                  _pick(context, _now('userBubble', dark: true), (argb) => c.setUserBubble(argb, dark: true)),
                ),
              ),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-light-bg-bottom-hex'),
                value: palette.light.backdropBottom,
                onChanged: (argb) => c.setBackdropBottom(argb, dark: false),
                label: _t('浅色渐变底端（可选）', 'Light bottom end', 'Нижний цвет светлого градиента'),
                hint: '#F3EEE2',
                onPick: () =>
                    unawaited(_pick(context, _now('backdropBottom'), (argb) => c.setBackdropBottom(argb, dark: false))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: StudioHexField(
                key: const ValueKey('theme-studio-dark-bg-bottom-hex'),
                value: palette.dark.backdropBottom,
                onChanged: (argb) => c.setBackdropBottom(argb, dark: true),
                label: _t('深色渐变底端（可选）', 'Dark bottom end', 'Нижний цвет тёмного градиента'),
                hint: '#141210',
                onPick: () => unawaited(
                  _pick(context, _now('backdropBottom', dark: true), (argb) => c.setBackdropBottom(argb, dark: true)),
                ),
              ),
            ),
          ],
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 30,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _t('背景和文字偏向的色调', 'Tint of backgrounds and text', 'Оттенок фона и текста'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    hue == null ? _t('跟随主色', 'Follows the accent', 'По акцентному цвету') : '${hue.round()}°',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (hue != null)
                    TextButton(
                      onPressed: () => c.palette((p) => p.copyWith(tintHue: () => null)),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(_t('跟随主色', 'Follow the accent', 'Использовать акцентный цвет')),
                    ),
                ],
              ),
            ),
            HueSlider(
              hue: hue ?? Oklch.fromColor(Color(palette.seed)).h,
              brightness: theme.brightness,
              onChanged: (h) => c.palette((p) => p.copyWith(tintHue: () => h.roundToDouble())),
            ),
          ],
        ),
        StudioSlider(
          label: _t('色调的浓淡', 'Tint strength', 'Насыщенность оттенка'),
          value: palette.tintChroma,
          min: 0,
          max: 2,
          fallback: 1,
          format: StudioSlider.times,
          onChanged: (v) => c.palette((p) => p.copyWith(tintChroma: v)),
        ),
        StudioSlider(
          label: _t('光晕强度', 'Glow strength', 'Интенсивность свечения'),
          value: palette.glowOpacity,
          min: 0,
          max: 1,
          fallback: 1,
          format: StudioSlider.percent,
          onChanged: (v) => c.palette((p) => p.copyWith(glowOpacity: v)),
        ),
      ],
    );
  }
}

class StudioSurfaceGroup extends _Group {
  const StudioSurfaceGroup({
    super.key,
    required super.c,
    required super.open,
    required super.onToggle,
    required this.resolved,
  });

  /// The draft as a theme: where an untouched tuning value is read from.
  final ThemeData resolved;

  @override
  Widget build(BuildContext context) {
    final s = c.pack.surfaces;
    final hasImage = s.backdropImage != null;
    final glass = resolved.extension<DshSurfaces>()!;
    Widget tune(
      String label,
      double? value,
      double max,
      double effective,
      ThemeSurfaceSpec Function(double? v) write, {
      double step = 0.05,
      String Function(double)? format,
    }) => StudioSlider(
      label: label,
      value: value,
      min: 0,
      max: max,
      effective: effective,
      follows: _t('跟随材质', 'Follows material', 'По настройкам материала'),
      step: step,
      format: format,
      onChanged: (v) => c.surfaces((_) => write(v)),
    );
    return StudioGroup(
      id: 'surfaces',
      title: _t('材质与背景', 'Material & backdrop', 'Материал и фон'),
      open: open,
      onToggle: onToggle,
      basics: [
        StudioChoice<ThemeSurfacePreset>(
          label: _t('材质', 'Material', 'Материал'),
          items: [
            (ThemeSurfacePreset.glass, _t('磨砂玻璃', 'Frosted glass', 'Матовое стекло')),
            (ThemeSurfacePreset.paper, _t('实心纸面', 'Solid paper', 'Непрозрачная бумага')),
            (ThemeSurfacePreset.elevated, _t('浮雕卡片', 'Elevated', 'Объёмный')),
            (ThemeSurfacePreset.flat, _t('纯平', 'Flat', 'Плоский')),
            (ThemeSurfacePreset.outlined, _t('线框', 'Outlined', 'С контуром')),
          ],
          value: s.preset,
          onChanged: c.setPreset,
        ),
        StudioChoice<ThemeBackdropGradient>(
          label: _t('背景渐变方向', 'Backdrop gradient', 'Градиент фона'),
          items: [
            (ThemeBackdropGradient.vertical, _t('竖向', 'Vertical', 'Вертикальный')),
            (ThemeBackdropGradient.diagonal, _t('斜向', 'Diagonal', 'Диагональный')),
            (ThemeBackdropGradient.horizontal, _t('横向', 'Horizontal', 'Горизонтальный')),
            (ThemeBackdropGradient.radial, _t('径向', 'Radial', 'Радиальный')),
          ],
          value: s.backdropGradient,
          onChanged: (v) => c.surfaces((s) => s.copyWith(backdropGradient: v)),
        ),
        StudioAssetRow(
          title: _t('背景图', 'Backdrop', 'Фон'),
          pickLabel: _t(
            '选择背景图（PNG / WebP / GIF）',
            'Pick a backdrop (PNG / WebP / GIF)',
            'Выбрать фон (PNG, WebP или GIF)',
          ),
          fileName: s.backdropImage,
          missing: c.isMissing(s.backdropImage),
          onPick: () => unawaited(c.pickImage(ThemeImageSlot.backdrop)),
          onClear: () => c.setImage(ThemeImageSlot.backdrop, null),
        ),
        if (hasImage) ...[
          StudioSlider(
            label: _t('背景图不透明度', 'Backdrop opacity', 'Непрозрачность фона'),
            value: s.backdropOpacity,
            min: 0,
            max: 1,
            fallback: 0.18,
            step: 0.01,
            format: StudioSlider.percent,
            onChanged: (v) => c.surfaces((s) => s.copyWith(backdropOpacity: v)),
          ),
          StudioSwitch(
            label: _t('小图平铺', 'Tile the image', 'Заполнить фон повторяющимся изображением'),
            value: s.backdropRepeat,
            onChanged: (v) => c.surfaces((s) => s.copyWith(backdropRepeat: v)),
          ),
        ],
      ],
      more: [
        if (hasImage) ...[
          StudioSlider(
            label: _t('背景图模糊', 'Backdrop blur', 'Размытие фона'),
            value: s.backdropBlur,
            min: 0,
            max: 40,
            fallback: 0,
            step: 1,
            onChanged: (v) => c.surfaces((s) => s.copyWith(backdropBlur: v)),
          ),
          StudioChoice<ThemeBackdropAlign>(
            label: _t('背景图对齐', 'Backdrop alignment', 'Выравнивание фона'),
            items: [
              (ThemeBackdropAlign.center, _t('居中', 'Center', 'По центру')),
              (ThemeBackdropAlign.top, _t('靠上', 'Top', 'Сверху')),
              (ThemeBackdropAlign.bottom, _t('靠下', 'Bottom', 'Снизу')),
            ],
            value: s.backdropAlign,
            onChanged: (v) => c.surfaces((s) => s.copyWith(backdropAlign: v)),
          ),
          StudioSwitch(
            label: _t('动图保持播放', 'Keep animated images playing', 'Не останавливать анимацию изображений'),
            value: s.backdropAnimate,
            onChanged: (v) => c.surfaces((s) => s.copyWith(backdropAnimate: v)),
          ),
        ],
        StudioChoice<ThemeBackdropPattern>(
          label: _t('背景纹理', 'Backdrop pattern', 'Узор фона'),
          items: [
            (ThemeBackdropPattern.none, _t('没有', 'None', 'Нет')),
            (ThemeBackdropPattern.dots, _t('圆点', 'Dots', 'Точки')),
            (ThemeBackdropPattern.grid, _t('网格', 'Grid', 'Сетка')),
            (ThemeBackdropPattern.lines, _t('横线', 'Lines', 'Линии')),
            (ThemeBackdropPattern.diagonal, _t('斜线', 'Diagonal', 'Диагональный')),
            (ThemeBackdropPattern.cross, _t('十字星', 'Cross', 'Крестики')),
            (ThemeBackdropPattern.waves, _t('水波', 'Waves', 'Волны')),
            (ThemeBackdropPattern.grain, _t('颗粒', 'Grain', 'Зерно')),
          ],
          value: s.pattern,
          onChanged: (v) => c.surfaces((s) => s.copyWith(pattern: v)),
        ),
        if (s.pattern != ThemeBackdropPattern.none) ...[
          StudioSlider(
            label: _t('纹理深浅', 'Pattern strength', 'Интенсивность узора'),
            value: s.patternOpacity,
            min: 0,
            max: 1,
            fallback: 0.06,
            step: 0.01,
            format: StudioSlider.percent,
            onChanged: (v) => c.surfaces((s) => s.copyWith(patternOpacity: v)),
          ),
          StudioSlider(
            label: _t('纹理疏密', 'Pattern spacing', 'Расстояние между элементами узора'),
            value: s.patternScale,
            min: 0.5,
            max: 3,
            fallback: 1,
            step: 0.1,
            format: StudioSlider.times,
            onChanged: (v) => c.surfaces((s) => s.copyWith(patternScale: v)),
          ),
        ],
        StudioChoice<ThemeGlowLayout>(
          label: _t('光晕位置', 'Glow position', 'Положение свечения'),
          items: [
            (ThemeGlowLayout.corners, _t('两角', 'Corners', 'Углы')),
            (ThemeGlowLayout.top, _t('顶部', 'Top', 'Сверху')),
            (ThemeGlowLayout.bottom, _t('底部', 'Bottom', 'Снизу')),
            (ThemeGlowLayout.center, _t('中间', 'Center', 'По центру')),
          ],
          value: s.glowLayout,
          onChanged: (v) => c.surfaces((s) => s.copyWith(glowLayout: v)),
        ),
        StudioCaption(
          _t(
            '材质微调（没动过的跟着材质走）',
            'Material tuning (untouched values follow the material)',
            'Настройка материала (неизменённые значения берутся из предустановки)',
          ),
        ),
        tune(
          _t('顶栏模糊', 'Top bar blur', 'Размытие верхней панели'),
          s.chromeBlur,
          40,
          glass.chrome.blurSigma,
          (v) => s.copyWith(chromeBlur: () => v),
          step: 1,
        ),
        tune(
          _t('面板模糊', 'Sheet blur', 'Размытие панели'),
          s.sheetBlur,
          40,
          glass.sheet.blurSigma,
          (v) => s.copyWith(sheetBlur: () => v),
          step: 1,
        ),
        tune(
          _t('卡片不透明度', 'Card opacity', 'Непрозрачность карточек'),
          s.cardOpacity,
          1,
          glass.card.fill.a,
          (v) => s.copyWith(cardOpacity: () => v),
          format: StudioSlider.percent,
        ),
        tune(
          _t('胶囊不透明度', 'Pill opacity', 'Непрозрачность плашек'),
          s.pillOpacity,
          1,
          glass.pill.fill.a,
          (v) => s.copyWith(pillOpacity: () => v),
          format: StudioSlider.percent,
        ),
        tune(
          _t('描边粗细', 'Edge width', 'Толщина контура'),
          s.hairlineWidth,
          3,
          glass.chrome.hairlineWidth,
          (v) => s.copyWith(hairlineWidth: () => v),
          step: 0.1,
        ),
        // The last two scale what the material has: untouched is all of it.
        tune(
          _t('边缘高光', 'Edge highlight', 'Подсветка краёв'),
          s.rimOpacity,
          1,
          1,
          (v) => s.copyWith(rimOpacity: () => v),
          format: StudioSlider.percent,
        ),
        tune(
          _t('阴影', 'Shadow', 'Тень'),
          s.shadowOpacity,
          1,
          1,
          (v) => s.copyWith(shadowOpacity: () => v),
          format: StudioSlider.percent,
        ),
      ],
    );
  }
}

/// One font role: a built-in face, a font file already in the pack, or a new file.
class _FontChoice extends StatelessWidget {
  const _FontChoice({required this.c, required this.role, required this.label});

  final ThemeStudioController c;
  final ThemeFontRole role;
  final String label;

  @override
  Widget build(BuildContext context) {
    final code = role == ThemeFontRole.code;
    final current = c.fontOf(role);
    // 'mono', 'monospace' and 'JetBrainsMono' are all accepted everywhere; each role offers the ones it tells apart.
    final shown = code
        ? (current == 'mono' ? 'monospace' : current)
        : (current == 'monospace' || current == 'JetBrainsMono' ? 'mono' : current);
    final builtIn = code
        ? [('JetBrainsMono', 'JetBrains Mono'), ('monospace', _t('系统等宽', 'System mono', 'Системный моноширинный'))]
        : [
            ('system', _t('系统', 'System', 'Системный')),
            ('serif', _t('衬线', 'Serif', 'С засечками')),
            ('mono', _t('等宽', 'Mono', 'Моноширинный')),
          ];
    final files = {...c.fontFiles, if (ThemeTypographySpec.isCustomFontAsset(current)) current};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StudioCaption(label),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (value, name) in builtIn)
              CapsuleChoiceChip(label: name, selected: shown == value, onSelected: () => c.chooseFont(role, value)),
            for (final file in files)
              CapsuleChoiceChip(
                label: c.assets[file] == null ? file : '$file · ${formatBytes(c.assets[file]!.length)}',
                icon: AppIcons.files,
                selected: current == file,
                onSelected: () => c.chooseFont(role, file),
              ),
            ActionChip(
              key: ValueKey('theme-studio-font-${role.name}'),
              avatar: const Icon(AppIcons.add, size: 14),
              label: Text(_t('选字体文件', 'Pick a font file', 'Выбрать файл шрифта')),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const StadiumBorder(),
              onPressed: () => unawaited(c.pickFont(role)),
            ),
          ],
        ),
        if (ThemeTypographySpec.isCustomFontAsset(current) && c.isMissing(current)) StudioMissingNote(current),
      ],
    );
  }
}

class StudioTypographyGroup extends _Group {
  const StudioTypographyGroup({super.key, required super.c, required super.open, required super.onToggle});

  @override
  Widget build(BuildContext context) {
    final t = c.pack.typography;
    return StudioGroup(
      id: 'typography',
      title: _t('字体', 'Fonts', 'Шрифты'),
      open: open,
      onToggle: onToggle,
      basics: [
        _FontChoice(
          c: c,
          role: ThemeFontRole.reading,
          label: _t(
            '回复字体（.ttf / .otf 也可以）',
            'Reply font (.ttf / .otf work too)',
            'Шрифт ответов (поддерживаются .ttf и .otf)',
          ),
        ),
        StudioCaption(context.l10n.themeFontBudget),
        if (ThemeTypographySpec.isCustomFontAsset(t.readingFont) && t.uiFont != t.readingFont)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('theme-studio-apply-font'),
              icon: const Icon(AppIcons.selectText, size: 18),
              label: Text(context.l10n.themeApplyFontToUiAndTavern),
              onPressed: () => c.chooseFont(ThemeFontRole.ui, t.readingFont),
            ),
          ),
        StudioChoice<double>(
          label: _t('回复行距', 'Reply line spacing', 'Межстрочный интервал ответов'),
          items: [
            (1.45, _t('紧凑', 'Compact', 'Компактный')),
            (1.55, _t('标准', 'Standard', 'Стандартный')),
            (1.68, _t('舒展', 'Open', 'Свободный')),
          ],
          value: t.readingLineHeight,
          onChanged: (v) => c.typography((t) => t.copyWith(readingLineHeight: v)),
        ),
      ],
      more: [
        _FontChoice(c: c, role: ThemeFontRole.ui, label: _t('界面字体', 'Interface font', 'Шрифт интерфейса')),
        _FontChoice(c: c, role: ThemeFontRole.heading, label: _t('标题字体', 'Heading font', 'Шрифт заголовков')),
        _FontChoice(c: c, role: ThemeFontRole.code, label: _t('代码字体', 'Code font', 'Шрифт кода')),
        StudioSwitch(
          label: _t('回复正文用回复字体', 'Use the reply font for replies', 'Использовать шрифт ответов для текста ответов'),
          value: c.pack.components.useReadingFontForReply,
          onChanged: (v) => c.components((p) => p.copyWith(useReadingFontForReply: v)),
        ),
        StudioSlider(
          label: _t('回复字号', 'Reply size', 'Размер текста ответов'),
          value: t.readingScale,
          min: 0.85,
          max: 1.25,
          fallback: 1,
          step: 0.01,
          format: StudioSlider.times,
          onChanged: (v) => c.typography((t) => t.copyWith(readingScale: v)),
        ),
        StudioSlider(
          label: _t('回复行距（精确）', 'Reply line spacing (exact)', 'Точный межстрочный интервал ответов'),
          value: t.readingLineHeight,
          min: 1.2,
          max: 2,
          fallback: 1.55,
          step: 0.01,
          onChanged: (v) => c.typography((t) => t.copyWith(readingLineHeight: v)),
        ),
        StudioSlider(
          label: _t('回复字距', 'Reply letter spacing', 'Межбуквенный интервал ответов'),
          value: t.readingLetterSpacing,
          min: -0.5,
          max: 2,
          fallback: 0,
          step: 0.1,
          onChanged: (v) => c.typography((t) => t.copyWith(readingLetterSpacing: v)),
        ),
        StudioSlider(
          label: _t('标题字号', 'Heading size', 'Размер заголовков'),
          value: t.headingScale,
          min: 0.85,
          max: 1.35,
          fallback: 1,
          step: 0.01,
          format: StudioSlider.times,
          onChanged: (v) => c.typography((t) => t.copyWith(headingScale: v)),
        ),
        StudioSlider(
          label: _t('标题字距', 'Heading letter spacing', 'Межбуквенный интервал заголовков'),
          value: t.headingLetterSpacing,
          min: -1,
          max: 4,
          fallback: 0,
          step: 0.1,
          onChanged: (v) => c.typography((t) => t.copyWith(headingLetterSpacing: v)),
        ),
        StudioChoice<int?>(
          label: _t('标题粗细', 'Heading weight', 'Толщина шрифта заголовков'),
          items: [
            (null, _t('默认', 'Default', 'По умолчанию')),
            for (final weight in const [300, 400, 500, 600, 700, 800, 900]) (weight, '$weight'),
          ],
          value: t.headingWeight,
          onChanged: (v) => c.typography((t) => t.copyWith(headingWeight: () => v)),
        ),
        StudioSlider(
          label: _t('代码字号', 'Code size', 'Размер текста кода'),
          value: t.codeScale,
          min: 0.85,
          max: 1.2,
          fallback: 1,
          step: 0.01,
          format: StudioSlider.times,
          onChanged: (v) => c.typography((t) => t.copyWith(codeScale: v)),
        ),
      ],
    );
  }
}

class StudioShapeGroup extends _Group {
  const StudioShapeGroup({
    super.key,
    required super.c,
    required super.open,
    required super.onToggle,
    required this.resolved,
  });

  /// The draft as a theme: where a radius that follows the overall roundness is read from.
  final ThemeData resolved;

  @override
  Widget build(BuildContext context) {
    final s = c.pack.shapes;
    final style = resolved.extension<DshThemeStyle>()!;
    Widget radius(String label, double? value, double effective, ThemeShapeSpec Function(double? v) write) =>
        StudioSlider(
          label: label,
          value: value,
          min: 0,
          max: 36,
          step: 1,
          effective: effective,
          follows: _t('跟随整体', 'Follows overall', 'По общим настройкам'),
          onChanged: (v) => c.shapes((_) => write(v)),
        );
    return StudioGroup(
      id: 'shapes',
      title: _t('形状与间距', 'Shape & spacing', 'Формы и отступы'),
      open: open,
      onToggle: onToggle,
      basics: [
        StudioChoice<double>(
          label: _t('圆角', 'Corners', 'Углы'),
          items: [
            (0.28, _t('硬朗', 'Sharp', 'Острые')),
            (0.85, _t('微圆', 'Gentle', 'Слегка скруглённые')),
            (1.0, _t('标准', 'Standard', 'Стандартный')),
            (1.32, _t('圆润', 'Soft', 'Мягкий')),
          ],
          value: s.cornerScale,
          onChanged: (v) => c.shapes((s) => s.copyWith(cornerScale: v)),
        ),
        StudioChoice<double>(
          label: _t('疏密', 'Density', 'Плотность'),
          items: [
            (16.0, _t('紧凑', 'Compact', 'Компактный')),
            (24.0, _t('标准', 'Standard', 'Стандартный')),
            (30.0, _t('宽松', 'Airy', 'Просторная')),
          ],
          value: s.turnGap,
          // One choice sets all three gaps; each has its own slider under 「更多选项」.
          onChanged: (v) => c.shapes(
            (s) => s.copyWith(
              turnGap: v,
              inTurnGap: v <= 18 ? 6.0 : (v >= 28 ? 10.0 : 8.0),
              gutter: v <= 18 ? 14.0 : 16.0,
            ),
          ),
        ),
      ],
      more: [
        StudioChoice<ThemeCornerStyle>(
          label: _t('角型', 'Corner style', 'Форма углов'),
          items: [
            (ThemeCornerStyle.squircle, _t('圆润', 'Smooth', 'Плавная')),
            (ThemeCornerStyle.round, _t('正圆角', 'Round', 'Скруглённая')),
            (ThemeCornerStyle.bevel, _t('切角', 'Bevel', 'Со скосом')),
          ],
          value: s.cornerStyle,
          onChanged: (v) => c.shapes((s) => s.copyWith(cornerStyle: v)),
        ),
        StudioChoice<ThemeBubbleCorners>(
          label: _t('气泡四角', 'Bubble corners', 'Углы сообщений'),
          items: [
            (ThemeBubbleCorners.uniform, _t('四角一样', 'Even', 'Одинаковые')),
            (ThemeBubbleCorners.tail, _t('带小尾巴', 'Tail', 'С хвостиком')),
            (ThemeBubbleCorners.leaf, _t('叶片', 'Leaf', 'Лист')),
          ],
          value: s.bubbleCorners,
          onChanged: (v) => c.shapes((s) => s.copyWith(bubbleCorners: v)),
        ),
        StudioSlider(
          label: _t('整体圆角', 'Overall roundness', 'Общее скругление'),
          value: s.cornerScale,
          min: 0,
          max: 1.6,
          fallback: 1,
          step: 0.01,
          format: StudioSlider.times,
          onChanged: (v) => c.shapes((s) => s.copyWith(cornerScale: v)),
        ),
        radius(
          _t('气泡圆角', 'Bubble radius', 'Скругление сообщений'),
          s.bubbleRadius,
          style.bubbleRadius,
          (v) => s.copyWith(bubbleRadius: () => v),
        ),
        radius(
          _t('卡片圆角', 'Card radius', 'Скругление карточек'),
          s.cardRadius,
          style.cardRadius,
          (v) => s.copyWith(cardRadius: () => v),
        ),
        radius(
          _t('代码块圆角', 'Code block radius', 'Скругление блоков кода'),
          s.codeRadius,
          style.codeRadius,
          (v) => s.copyWith(codeRadius: () => v),
        ),
        radius(
          _t('输入框圆角', 'Composer radius', 'Скругление поля ввода'),
          s.composerRadius,
          style.composerRadius,
          (v) => s.copyWith(composerRadius: () => v),
        ),
        StudioSlider(
          label: _t('气泡左右留白', 'Bubble side padding', 'Боковые отступы в сообщениях'),
          value: s.bubblePadH,
          min: 10,
          max: 24,
          fallback: 16,
          step: 1,
          onChanged: (v) => c.shapes((s) => s.copyWith(bubblePadH: v)),
        ),
        StudioSlider(
          label: _t('气泡上下留白', 'Bubble top and bottom padding', 'Верхний и нижний отступы в сообщениях'),
          value: s.bubblePadV,
          min: 6,
          max: 16,
          fallback: 8,
          step: 1,
          onChanged: (v) => c.shapes((s) => s.copyWith(bubblePadV: v)),
        ),
        StudioSlider(
          label: _t('气泡最大宽度', 'Bubble max width', 'Максимальная ширина сообщения'),
          value: s.bubbleMaxWidth,
          min: 0.65,
          max: 0.92,
          fallback: 0.82,
          step: 0.01,
          format: StudioSlider.percent,
          onChanged: (v) => c.shapes((s) => s.copyWith(bubbleMaxWidth: v)),
        ),
        StudioSlider(
          label: _t('描边粗细', 'Border width', 'Толщина рамки'),
          value: s.borderWidth,
          min: 0,
          max: 2.5,
          fallback: 0.5,
          step: 0.1,
          onChanged: (v) => c.shapes((s) => s.copyWith(borderWidth: v)),
        ),
        StudioSlider(
          label: _t('两轮对话之间', 'Between turns', 'Между репликами'),
          value: s.turnGap,
          min: 12,
          max: 40,
          fallback: 24,
          step: 1,
          onChanged: (v) => c.shapes((s) => s.copyWith(turnGap: v)),
        ),
        StudioSlider(
          label: _t('同一轮里的消息之间', 'Within a turn', 'Внутри реплики'),
          value: s.inTurnGap,
          min: 4,
          max: 20,
          fallback: 8,
          step: 1,
          onChanged: (v) => c.shapes((s) => s.copyWith(inTurnGap: v)),
        ),
        StudioSlider(
          label: _t('左右页边距', 'Side margin', 'Боковые поля'),
          value: s.gutter,
          min: 10,
          max: 28,
          fallback: 16,
          step: 1,
          onChanged: (v) => c.shapes((s) => s.copyWith(gutter: v)),
        ),
      ],
    );
  }
}

class StudioComponentGroup extends _Group {
  const StudioComponentGroup({super.key, required super.c, required super.open, required super.onToggle});

  @override
  Widget build(BuildContext context) {
    final p = c.pack.components;
    return StudioGroup(
      id: 'components',
      title: _t('界面组件', 'Components', 'Элементы интерфейса'),
      open: open,
      onToggle: onToggle,
      basics: [
        StudioChoice<ThemeHeaderStyle>(
          label: _t('顶栏', 'Top bar', 'Верхняя панель'),
          items: [
            (ThemeHeaderStyle.glass, _t('玻璃', 'Glass', 'Стекло')),
            (ThemeHeaderStyle.ghost, _t('透明无框', 'Ghost', 'Прозрачный')),
            (ThemeHeaderStyle.outlined, _t('细线框', 'Outlined', 'С контуром')),
            (ThemeHeaderStyle.minimal, _t('柔和实底', 'Minimal', 'Минимальный')),
          ],
          value: p.headerStyle,
          onChanged: (v) => c.components((p) => p.copyWith(headerStyle: v)),
        ),
        StudioChoice<ThemeComposerStyle>(
          label: _t('输入框', 'Composer', 'Поле ввода'),
          items: [
            (ThemeComposerStyle.floatingGlass, _t('玻璃', 'Glass', 'Стекло')),
            (ThemeComposerStyle.solidPaper, _t('实心纸面', 'Solid paper', 'Непрозрачная бумага')),
            (ThemeComposerStyle.outlined, _t('线框', 'Outlined', 'С контуром')),
          ],
          value: p.composerStyle,
          onChanged: (v) => c.components((p) => p.copyWith(composerStyle: v)),
        ),
        StudioChoice<ThemeSendButtonStyle>(
          label: _t('发送键', 'Send button', 'Кнопка отправки'),
          items: [
            (ThemeSendButtonStyle.primary, _t('主色', 'Accent', 'Акцентный цвет')),
            (ThemeSendButtonStyle.ink, _t('深墨反白', 'Ink', 'Чернила')),
            (ThemeSendButtonStyle.tonal, _t('柔和浅底', 'Tonal', 'В тон')),
            (ThemeSendButtonStyle.outlined, _t('线框', 'Outlined', 'С контуром')),
          ],
          value: p.sendButtonStyle,
          onChanged: (v) => c.components((p) => p.copyWith(sendButtonStyle: v)),
        ),
        StudioChoice<ThemeUserBubbleStyle>(
          label: _t('我的消息', 'My messages', 'Мои сообщения'),
          items: [
            (ThemeUserBubbleStyle.soft, _t('软气泡', 'Soft', 'Мягкий')),
            (ThemeUserBubbleStyle.outlined, _t('细框', 'Outlined', 'С контуром')),
            (ThemeUserBubbleStyle.accent, _t('主色浅底', 'Accent', 'Акцентный цвет')),
            (ThemeUserBubbleStyle.gradient, _t('流光渐变', 'Gradient', 'Градиент')),
            (ThemeUserBubbleStyle.minimal, _t('右侧竖线', 'Side rule', 'Боковая линия')),
          ],
          value: p.userBubbleStyle,
          onChanged: (v) => c.components((p) => p.copyWith(userBubbleStyle: v)),
        ),
        StudioChoice<ThemeAssistantStyle>(
          label: _t('助手回复', 'Replies', 'Ответы'),
          items: [
            (ThemeAssistantStyle.plain, _t('直接排版', 'Plain', 'Обычный')),
            (ThemeAssistantStyle.card, _t('卡片', 'Card', 'Карточка')),
            (ThemeAssistantStyle.glass, _t('毛玻璃卡', 'Glass card', 'Стеклянная карточка')),
            (ThemeAssistantStyle.leftRule, _t('左侧引线', 'Side rule', 'Боковая линия')),
            (ThemeAssistantStyle.quote, _t('引用块', 'Quote', 'Цитата')),
          ],
          value: p.assistantStyle,
          onChanged: (v) => c.components((p) => p.copyWith(assistantStyle: v)),
        ),
        StudioChoice<ThemeCodeBlockStyle>(
          label: _t('代码块', 'Code blocks', 'Блоки кода'),
          items: [
            (ThemeCodeBlockStyle.well, _t('深底', 'Well', 'Углубление')),
            (ThemeCodeBlockStyle.outlined, _t('线框', 'Outlined', 'С контуром')),
            (ThemeCodeBlockStyle.card, _t('卡片', 'Card', 'Карточка')),
          ],
          value: p.codeBlockStyle,
          onChanged: (v) => c.components((p) => p.copyWith(codeBlockStyle: v)),
        ),
      ],
      more: [
        StudioChoice<ThemeSendButtonShape>(
          label: _t('发送键形状', 'Send button shape', 'Форма кнопки отправки'),
          items: [
            (ThemeSendButtonShape.circle, _t('圆形', 'Circle', 'Круг')),
            (ThemeSendButtonShape.squircle, _t('圆角方', 'Rounded', 'Скруглённая')),
            (ThemeSendButtonShape.square, _t('方形', 'Square', 'Квадрат')),
          ],
          value: p.sendButtonShape,
          onChanged: (v) => c.components((p) => p.copyWith(sendButtonShape: v)),
        ),
        StudioChoice<ThemeCodeHeaderStyle>(
          label: _t('代码块标题条', 'Code block header', 'Заголовок блока кода'),
          items: [
            (ThemeCodeHeaderStyle.bar, _t('填色', 'Filled', 'С заливкой')),
            (ThemeCodeHeaderStyle.plain, _t('只留文字', 'Text only', 'Только текст')),
          ],
          value: p.codeHeaderStyle,
          onChanged: (v) => c.components((p) => p.copyWith(codeHeaderStyle: v)),
        ),
        StudioChoice<ThemeTurnDivider>(
          label: _t('两轮对话之间的分隔', 'Divider between turns', 'Разделитель реплик'),
          items: [
            (ThemeTurnDivider.none, _t('没有', 'None', 'Нет')),
            (ThemeTurnDivider.hairline, _t('细线', 'Hairline', 'Тонкая линия')),
            (ThemeTurnDivider.dashed, _t('虚线', 'Dashed', 'Пунктир')),
            (ThemeTurnDivider.dots, _t('圆点', 'Dots', 'Точки')),
            (ThemeTurnDivider.fade, _t('柔光淡出', 'Fade', 'Затухание')),
          ],
          value: p.turnDivider,
          onChanged: (v) => c.components((p) => p.copyWith(turnDivider: v)),
        ),
        StudioChoice<ThemeHeadingStyle>(
          label: _t('回复里的标题', 'Headings in replies', 'Заголовки в ответах'),
          items: [
            (ThemeHeadingStyle.plain, _t('普通', 'Plain', 'Обычный')),
            (ThemeHeadingStyle.accent, _t('上色', 'Coloured', 'Цветные')),
            (ThemeHeadingStyle.underline, _t('下划线', 'Underlined', 'Подчёркнутые')),
            (ThemeHeadingStyle.marker, _t('小竖条', 'Marker', 'С маркером')),
          ],
          value: p.headingStyle,
          onChanged: (v) => c.components((p) => p.copyWith(headingStyle: v)),
        ),
        StudioChoice<ThemeBulletStyle>(
          label: _t('列表符号', 'List bullets', 'Маркеры списков'),
          items: [
            (ThemeBulletStyle.dot, _t('圆点 •', 'Dot •', 'Точка •')),
            (ThemeBulletStyle.dash, _t('短横 –', 'Dash –', 'Тире –')),
            (ThemeBulletStyle.diamond, _t('菱形 ◆', 'Diamond ◆', 'Ромб ◆')),
            (ThemeBulletStyle.arrow, _t('箭头 ›', 'Arrow ›', 'Стрелка ›')),
            (ThemeBulletStyle.square, _t('方块 ▪', 'Square ▪', 'Квадрат ▪')),
          ],
          value: p.bulletStyle,
          onChanged: (v) => c.components((p) => p.copyWith(bulletStyle: v)),
        ),
        StudioChoice<ThemeHeaderTitleFont>(
          label: _t('顶栏标题用哪种字体', 'Top bar title font', 'Шрифт заголовка верхней панели'),
          items: [
            (ThemeHeaderTitleFont.ui, _t('界面字体', 'Interface', 'Интерфейс')),
            (ThemeHeaderTitleFont.heading, _t('标题字体', 'Heading', 'Заголовок')),
            (ThemeHeaderTitleFont.code, _t('代码字体', 'Code', 'Код')),
          ],
          value: p.headerTitleFont,
          onChanged: (v) => c.components((p) => p.copyWith(headerTitleFont: v)),
        ),
        StudioLocalizedText(
          label: _t('我的小标签', 'My label', 'Подпись моих сообщений'),
          value: p.userLabel,
          maxLength: 16,
          onChanged: (v) => c.components((p) => p.copyWith(userLabel: () => v)),
        ),
        StudioLocalizedText(
          label: _t('助手小标签', 'Assistant label', 'Подпись ассистента'),
          value: p.assistantLabel,
          maxLength: 16,
          onChanged: (v) => c.components((p) => p.copyWith(assistantLabel: () => v)),
        ),
        StudioLocalizedText(
          label: _t('输入框提示语', 'Composer hint', 'Подсказка поля ввода'),
          value: p.composerHint,
          maxLength: 30,
          onChanged: (v) => c.components((p) => p.copyWith(composerHint: () => v)),
        ),
        StudioAssetRow(
          title: _t('助手头像', 'Assistant avatar', 'Аватар ассистента'),
          pickLabel: _t('选择助手头像', 'Pick an assistant avatar', 'Выбрать аватар ассистента'),
          fileName: p.assistantAvatar,
          missing: c.isMissing(p.assistantAvatar),
          onPick: () => unawaited(c.pickImage(ThemeImageSlot.assistantAvatar)),
          onClear: () => c.setImage(ThemeImageSlot.assistantAvatar, null),
        ),
        if (p.assistantAvatar != null) const AssistantAvatarSizePicker(),
        StudioAssetRow(
          title: _t('我的头像', 'My avatar', 'Мой аватар'),
          pickLabel: _t('选择我的头像', 'Pick my avatar', 'Выбрать мой аватар'),
          fileName: p.userAvatar,
          missing: c.isMissing(p.userAvatar),
          onPick: () => unawaited(c.pickImage(ThemeImageSlot.userAvatar)),
          onClear: () => c.setImage(ThemeImageSlot.userAvatar, null),
        ),
      ],
    );
  }
}

class StudioEmptyStateGroup extends _Group {
  const StudioEmptyStateGroup({super.key, required super.c, required super.open, required super.onToggle});

  @override
  Widget build(BuildContext context) {
    final e = c.pack.emptyState;
    final drawsGlyph = e.heroStyle == ThemeHeroStyle.glyph || e.heroStyle == ThemeHeroStyle.seal;
    return StudioGroup(
      id: 'empty',
      title: _t('新对话页', 'New chat page', 'Экран нового чата'),
      open: open,
      onToggle: onToggle,
      basics: [
        StudioChoice<ThemeEmptyLayout>(
          label: _t('版式', 'Layout', 'Компоновка'),
          items: [
            (ThemeEmptyLayout.centered, _t('居中', 'Centered', 'По центру')),
            (ThemeEmptyLayout.editorial, _t('靠左', 'Left aligned', 'По левому краю')),
            (ThemeEmptyLayout.compact, _t('紧凑', 'Compact', 'Компактный')),
          ],
          value: e.layout,
          onChanged: (v) => c.emptyState((e) => e.copyWith(layout: v)),
        ),
        StudioChoice<ThemeHeroStyle>(
          label: _t('主视觉', 'Hero', 'Главный элемент'),
          items: [
            (ThemeHeroStyle.whale, _t('鲸尾', 'Whale', 'Кит')),
            (ThemeHeroStyle.badge, _t('徽章', 'Badge', 'Значок')),
            (ThemeHeroStyle.glyph, _t('文字', 'Glyph', 'Символ')),
            (ThemeHeroStyle.seal, _t('印章', 'Seal', 'Печать')),
            (ThemeHeroStyle.customImage, _t('自选图片', 'Own image', 'Своё изображение')),
            (ThemeHeroStyle.hidden, _t('不显示', 'Hidden', 'Скрыто')),
          ],
          value: e.heroStyle,
          // Without an image yet, the choice only takes once one is picked.
          onChanged: (v) => v == ThemeHeroStyle.customImage && e.heroImage == null
              ? unawaited(c.pickImage(ThemeImageSlot.hero))
              : c.emptyState((e) => e.copyWith(heroStyle: v)),
        ),
        if (drawsGlyph)
          StudioField.text(
            key: const ValueKey('theme-studio-hero-glyph'),
            value: e.heroGlyph ?? '',
            onChanged: (text) => c.emptyState((e) => e.copyWith(heroGlyph: () => _blankToNull(text))),
            label: _t('主视觉上的字（1–4 个）', 'Hero characters (1–4)', 'Символы главного элемента (1–4)'),
            maxLength: 4,
            errorText: e.heroGlyph == null ? _t('这里要填', 'Required', 'Обязательное поле') : null,
          ),
        if (e.heroStyle == ThemeHeroStyle.customImage)
          StudioAssetRow(
            title: _t('主视觉图', 'Hero image', 'Главное изображение'),
            pickLabel: _t(
              '选择主视觉图（PNG / WebP / GIF）',
              'Pick a hero image (PNG / WebP / GIF)',
              'Выбрать главное изображение (PNG, WebP или GIF)',
            ),
            fileName: e.heroImage,
            missing: c.isMissing(e.heroImage),
            onPick: () => unawaited(c.pickImage(ThemeImageSlot.hero)),
            onClear: () => c.setImage(ThemeImageSlot.hero, null),
          ),
        StudioChoice<ThemeSuggestionsDisplay>(
          label: _t('建议卡', 'Suggestions', 'Подсказки'),
          items: [
            (ThemeSuggestionsDisplay.expanded, _t('展开', 'Expanded', 'Развёрнутые')),
            (ThemeSuggestionsDisplay.grid, _t('双列', 'Two columns', 'Два столбца')),
            (ThemeSuggestionsDisplay.collapsible, _t('折叠', 'Collapsed', 'Свёрнутые')),
          ],
          value: e.suggestionsDisplay,
          // The collapsed list is a quieter page: no connection subtitle, paper cards.
          onChanged: (v) => c.update(
            c.pack.copyWith(
              emptyState: c.pack.emptyState.copyWith(
                suggestionsDisplay: v,
                showConnectedSubtitle: v != ThemeSuggestionsDisplay.collapsible,
              ),
              components: v == ThemeSuggestionsDisplay.collapsible
                  ? c.pack.components.copyWith(suggestionCardStyle: ThemeSuggestionCardStyle.paper)
                  : null,
            ),
          ),
        ),
      ],
      more: [
        StudioSlider(
          label: _t('主视觉大小', 'Hero size', 'Размер главного элемента'),
          value: e.heroScale,
          min: 0.6,
          max: 2,
          fallback: 1,
          format: StudioSlider.times,
          onChanged: (v) => c.emptyState((e) => e.copyWith(heroScale: v)),
        ),
        StudioLocalizedText(
          label: _t('问候语', 'Greeting', 'Приветствие'),
          value: e.greeting,
          maxLength: 40,
          onChanged: (v) => c.emptyState((e) => e.copyWith(greeting: () => v)),
        ),
        StudioLocalizedText(
          label: _t('副标题', 'Subtitle', 'Подзаголовок'),
          value: e.subtitle,
          maxLength: 60,
          onChanged: (v) => c.emptyState((e) => e.copyWith(subtitle: () => v)),
        ),
        StudioSwitch(
          label: _t('问候语用回复字体', 'Use the reply font for the greeting', 'Использовать шрифт ответов для приветствия'),
          value: e.useReadingFontForGreeting,
          onChanged: (v) => c.emptyState((e) => e.copyWith(useReadingFontForGreeting: v)),
        ),
        StudioSwitch(
          label: _t('连上后显示副标题', 'Show the subtitle once connected', 'Показывать подзаголовок после подключения'),
          value: e.showConnectedSubtitle,
          onChanged: (v) => c.emptyState((e) => e.copyWith(showConnectedSubtitle: v)),
        ),
        StudioChoice<ThemeSuggestionCardStyle>(
          label: _t('建议卡样式', 'Suggestion card style', 'Стиль карточек подсказок'),
          items: [
            (ThemeSuggestionCardStyle.glass, _t('玻璃', 'Glass', 'Стекло')),
            (ThemeSuggestionCardStyle.paper, _t('纸面', 'Paper', 'Бумага')),
            (ThemeSuggestionCardStyle.outlined, _t('线框', 'Outlined', 'С контуром')),
            (ThemeSuggestionCardStyle.minimal, _t('极简', 'Minimal', 'Минимальный')),
          ],
          value: c.pack.components.suggestionCardStyle,
          onChanged: (v) => c.components((p) => p.copyWith(suggestionCardStyle: v)),
        ),
      ],
    );
  }
}
