import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/attachments.dart' as attachments;
import 'package:dsh_app/ui/files/workspace_browser.dart';
import 'package:dsh_app/ui/session/workspace_files.dart' as workspace;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Russian file labels use local units, decimal comma and date order', () {
    final before = AppLocale.current;
    addTearDown(() => AppLocale.use(before));
    AppLocale.use(AppLocale.ru);
    expect(workspace.formatBytes(12), '12 Б');
    expect(workspace.formatBytes(1536), '1,5 КБ');
    expect(attachments.formatBytes(1536), '1,5 КБ');
    expect(workspace.formatBytes(1024 * 1024), '1 МБ');
    expect(workspace.formatBytes(3 * 1024 * 1024 * 1024), '3 ГБ');
    expect(fileTimeLabel(DateTime(2025, 1, 3), DateTime(2026, 10, 24)), '03.01.2025');

    AppLocale.use(AppLocale.en);
    expect(workspace.formatBytes(1536), '1.5 KB');
    expect(attachments.formatBytes(1536), '2 KB');
    expect(fileTimeLabel(DateTime(2025, 1, 3), DateTime(2026, 10, 24)), '2025/1/3');
  });
}
