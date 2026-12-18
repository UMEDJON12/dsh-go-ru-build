// Application-owned Russian labels for the bundled engine. Keep transport and
// package identity untouched; translations apply only at the display boundary.

import 'package:dsh_client/dsh_client.dart';

import 'engine_component_copy_ru.dart';
import 'engine_legacy_stock_ru.dart';
import 'engine_stock_ru.dart';
import 'l10n.dart';

final _localeSeparator = RegExp(r'[-_]');

bool russianEngineLocale(String locale) => locale.split(_localeSeparator).first.toLowerCase() == 'ru';

// Stock engine metadata can be localized but wrong (e.g. the run history
// translated as a treadmill). Only substitute the exact shipped field on
// its own module. Preserve revised host translations and unknown plugins.
String? engineModuleTitle(String module, LocalizedText? title, String locale, {String? rowId}) {
  if (!russianEngineLocale(locale)) return title?.resolve(locale);
  final backend = _terminalBackendTitle(module, rowId);
  if (backend != null) return backend;
  final variant = _russianVariant(title, locale);
  if (variant != null && variant != engineStockRu[module]?.title && variant != legacyEngineStockRu[module]?.title) {
    return variant;
  }
  if (module == '@deepseek-ai/dsh-agent-preset' && rowId != null && rowId.startsWith('preset-')) {
    final preset = builtInPresetTitle(rowId.substring('preset-'.length), lookupL10n(AppLocale.ru));
    if (preset != null) return preset;
  }
  return engineComponentCopyRu[module]?.title ?? title?.resolve(locale);
}

// The same backend implements two named entries in the official bundle.
String? _terminalBackendTitle(String module, String? rowId) {
  if (module != '@deepseek-ai/dsh-terminal-bash') return null;
  return switch (rowId) {
    'optional-terminal-bash' || 'terminal-bash' => 'Терминал Bash',
    'optional-terminal-pwsh' || 'terminal-pwsh' => 'Терминал PowerShell',
    _ => null,
  };
}

String? engineModuleDescription(String module, LocalizedText? description, String locale, {String? rowId}) {
  if (!russianEngineLocale(locale)) return description?.resolve(locale);
  final variant = _russianVariant(description, locale);
  if (variant != null &&
      variant != engineStockRu[module]?.description &&
      variant != legacyEngineStockRu[module]?.description) {
    return variant;
  }
  if (module == '@deepseek-ai/dsh-agent-preset' && rowId != null && rowId.startsWith('preset-')) {
    final l10n = lookupL10n(AppLocale.ru);
    final id = rowId.substring('preset-'.length);
    final preset = switch (id) {
      'standard' => l10n.featuresPresetStandardDescription,
      'minimal' => l10n.featuresPresetMinimalDescription,
      'ptc' => l10n.featuresPresetPtcDescription,
      'cordis' => l10n.featuresPresetCreatorDescription,
      _ => enginePresetCopyRu[id]?.description,
    };
    if (preset != null) return preset;
  }
  return engineComponentCopyRu[module]?.description ?? description?.resolve(locale);
}

String? _russianVariant(LocalizedText? copy, String locale) {
  if (copy == null) return null;
  final variants = {
    for (final MapEntry(:key, :value) in copy.values.entries)
      if (russianEngineLocale(key) && value.trim().isNotEmpty) key: value,
  };
  return variants.isEmpty ? null : LocalizedText(variants).resolve(locale);
}

extension AppPluginBundleCopy on PluginBundle {
  String presentedTitle([String? locale]) =>
      engineModuleTitle(name, meta?.title, locale ?? AppLocale.current.toLanguageTag()) ?? name;

  String? presentedSummary([String? locale]) =>
      engineModuleDescription(name, meta?.description, locale ?? AppLocale.current.toLanguageTag()) ?? description;
}

extension AppPluginRowCopy on PluginBundleRow {
  String? presentedTitle([String? locale]) =>
      engineModuleTitle(moduleName, meta?.title, locale ?? AppLocale.current.toLanguageTag(), rowId: rowId);
}

// The companion and diagnostics presets come from the bundled app overlay,
// not from a user's profile. Unknown preset IDs must keep their own names.
const enginePresetCopyRu = <String, ({String title, String description})>{
  'chat': (title: 'Чат', description: 'Обычный диалог с поиском в интернете и автоматическим сжатием контекста.'),
  'dsh-go-companion': (title: 'Спутник', description: 'Диалог со спутником в его комнате. Инструменты отключены.'),
  'dsh-go-companion-full': (
    title: 'Спутник: полный режим',
    description: 'Диалог со спутником со стандартными инструментами хоста и подключённого телефона.',
  ),
  'dsh-go-diagnostics': (
    title: 'Диагностика',
    description: 'Внутренний пресет для анализа диагностических данных. Инструменты отключены.',
  ),
};

String? builtInPresetTitle(String id, L10n l10n) =>
    (russianEngineLocale(l10n.localeName) ? enginePresetCopyRu[id]?.title : null) ??
    switch (id) {
      'standard' => l10n.featuresPresetStandard,
      'ptc' => l10n.featuresPresetPtc,
      'minimal' => l10n.featuresPresetMinimal,
      'cordis' => l10n.featuresPresetCreator,
      _ => null,
    };
