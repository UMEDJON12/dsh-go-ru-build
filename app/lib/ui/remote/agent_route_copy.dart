// Only translate stock display copy. Keep channel IDs, configured account
// labels, protocol names and stored provider presets byte-for-byte unchanged.
import 'package:dsh_client/dsh_client.dart';

import '../../l10n/l10n.dart';
import '../../state/model_channels_state.dart';

extension AgentRouteCopy on L10n {
  String get agentListSeparator => localeName.startsWith('zh') ? '、' : ', ';

  String presetTitle(String name) => localeName.startsWith('ru') && name == '智谱 GLM' ? 'Zhipu GLM' : name;

  String channelTitle(ModelChannel entry) =>
      entry.name == '智谱 GLM' && presetOf(entry)?.id == 'zhipu' ? presetTitle(entry.name) : entry.name;

  String routeTitle(AgentApiKey entry) =>
      entry.baseUrl == 'https://open.bigmodel.cn/api/anthropic' ? presetTitle(entry.name) : entry.name;
}
