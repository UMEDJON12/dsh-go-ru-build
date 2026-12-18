// SPDX-License-Identifier: AGPL-3.0-only
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../../l10n/l10n.dart';
import '../../common/app_dialog.dart';
import '../../common/brief_notice.dart';
import 'web_links.dart';

/// Only called by the chat's link tap handlers. No probing, previews or
/// internal WebView: the external browser receives the validated spelling.
Future<void> openChatWebLink(BuildContext context, String target, {bool confirm = false}) async {
  final uri = chatWebUri(target);
  if (uri == null || !context.mounted) return;
  final l10n = context.l10n;
  if (confirm) {
    final accepted = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.pluginsOpenBrowserHost(uri.authority)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(l10n.commonCancel)),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(l10n.commonOpen)),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
  }
  final opened = await launchUrlString(target, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!opened && context.mounted) showBriefNotice(context, l10n.stateLinkOpenFailed);
}
