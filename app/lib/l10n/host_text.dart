/// Selects text already supplied by the host; never translates or executes it.
///
/// The exact locale and its language come first, then the app's existing
/// English/Chinese fallbacks. Blank values do not hide a useful fallback.
/// Callers keep their own display, truncation and credential masking rules.
String? localizedHostText(Map<String, String?> text, {required String locale, String? fallback}) {
  String normalize(String value) => value.trim().replaceAll('_', '-').toLowerCase();
  final tag = normalize(locale);
  final language = tag.split('-').first;
  final translations = <String, String>{};
  for (final MapEntry(:key, :value) in text.entries) {
    final clean = value?.trim();
    if (clean != null && clean.isNotEmpty) translations.putIfAbsent(normalize(key), () => clean);
  }
  final keys = <String>{
    // Keep the shipped Simplified Chinese order for 'zh' and 'zh_CN'.
    if (tag != 'zh') tag,
    if (language == 'zh') ...['zh-cn', 'zh-hans', 'zh'] else language,
    if (language != 'zh') ...translations.keys.where((k) => k.startsWith('$language-')),
    'en',
    ...translations.keys.where((k) => k.startsWith('en-')),
    'zh-cn', 'zh-hans', 'zh',
  };
  for (final key in keys) {
    if (translations[key] case final value?) return value;
  }
  final value = fallback?.trim();
  return value == null || value.isEmpty ? null : value;
}
