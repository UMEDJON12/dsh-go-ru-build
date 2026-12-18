/// A short Russian file size for UI display, not for telemetry or wire data.
String formatRussianFileSize(int bytes) {
  const labels = ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ'];
  var unit = 0;
  var size = bytes.toDouble();
  while (size >= 1024 && unit < labels.length - 1) {
    size /= 1024;
    unit++;
  }
  final amount = unit == 0
      ? bytes.toString()
      : (size * 10).round() % 10 == 0
      ? size.round().toString()
      : size.toStringAsFixed(1).replaceFirst('.', ',');
  return '$amount ${labels[unit]}';
}
