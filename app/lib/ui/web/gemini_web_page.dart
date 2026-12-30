import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'web_view_page.dart';

/// Built-in Gemini Web (`https://gemini.google.com`) using [WebViewPage]
/// with Google-friendly cookies/User-Agent and the accessible file picker.
class GeminiWebPage extends StatelessWidget {
  const GeminiWebPage({super.key});

  static final Uri geminiUri = Uri.parse('https://gemini.google.com');

  @override
  Widget build(BuildContext context) {
    return WebViewPage(
      url: geminiUri,
      title: context.l10n.geminiWebTitle,
      allowOpenExternal: true,
      dshWeb: false,
      phoneLayout: false,
      geminiWeb: true,
      customFilePicker: true,
    );
  }
}
