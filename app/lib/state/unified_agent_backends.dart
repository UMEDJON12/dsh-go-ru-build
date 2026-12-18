import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import 'read_list_identity.dart';

const unifiedExternalChatEngines = ['codex', 'acp:agy'];

final unifiedAgentBackendsProvider = FutureProvider.autoDispose<AgentBackendsSnapshot?>((ref) async {
  final connection = ref.watch(readListLiveConnectionProvider);
  ref.watch(readListIdentityProvider);
  if (connection == null || !connection.client.canReachAgentBackends) return null;
  final lang = appL10n.localeName.startsWith('zh') ? 'zh' : 'en';
  try {
    return await connection.client.agentBackends(lang: lang, only: unifiedExternalChatEngines);
  } on DshRemoteException catch (error) {
    if (error.code == 'agent-backends/unsupported') return null;
    rethrow;
  }
});
