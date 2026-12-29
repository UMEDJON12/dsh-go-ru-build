// An external agent's settings on the active Host, as its settings page shows
// them: the API keys the Host keeps for it, installing it again, and what new
// chats with it start with.
//
// New-chat defaults live on this phone, per Host and agent. A backend only
// lists its models, modes and thinking levels once a session is open, so the
// choices its last session offered are kept beside the picks.

import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import 'agent_backend_state.dart';
import 'hosts_state.dart';

/// [backend]'s saved API keys on the active Host; null without a connection,
/// or from a Host that predates API keys.
final agentApiKeysProvider = FutureProvider.autoDispose.family<AgentApiKeys?, String>((ref, backend) async {
  final connection = ref.watch(agentBackendsConnectionProvider);
  if (connection == null) return null;
  final channel = connection.client.openAgentChannel();
  try {
    return await channel.apiKeys(backend);
  } on DshRemoteException catch (error) {
    if (error.code == 'agent-backends/unknown-op') return null;
    rethrow;
  } finally {
    unawaited(channel.dispose());
  }
}, retry: (_, _) => null);

/// An answer from a Host older than the op it was asked.
bool agentOpUnsupported(Object? error) =>
    error is DshRemoteException &&
    (error.code == 'agent-backends/unknown-op' || error.code == 'agent-backends/unsupported');

/// What the open conversation with [backend] has loaded (its MCP servers,
/// skills, subagents and instruction files); null without one. Fails with
/// [agentOpUnsupported] on an older Host.
final agentInventoryProvider = FutureProvider.autoDispose.family<AgentInventory?, String>((ref, backend) async {
  final key = ref.watch(agentChatProvider.select((v) => v.backendId == backend ? v.session?.key : null));
  if (key == null) return null;
  return ref.read(agentChatProvider.notifier).inventory();
}, retry: (_, _) => null);

/// Installs [backend] on the Host (again, when it is there already). [onLine]
/// gets the installer's latest output line. Null when it worked, else the
/// last thing it said; throws when the Host would not run it.
Future<String?> installAgentBackend(DshClient client, String backend, {required ValueChanged<String> onLine}) async {
  final channel = client.openAgentChannel();
  final progress = channel.installProgress.listen((update) {
    final line = update.text?.trim();
    if (update.backend == backend && line != null && line.isNotEmpty) onLine(line);
  });
  try {
    final result = await channel.installBackend(backend);
    return result.ok ? null : (result.tail.isEmpty ? '' : result.tail.last);
  } finally {
    unawaited(progress.cancel());
    unawaited(channel.dispose());
  }
}

/// What new chats with one agent start with; null picks leave it to the agent.
@immutable
class AgentChatDefaults {
  const AgentChatDefaults({
    this.model,
    this.mode,
    this.effort,
    this.loaded = false,
    this.learned = false,
    this.models = const [],
    this.modes = const [],
    this.efforts = const [],
    this.effortsByModel = const {},
    this.images = false,
    this.commands = const [],
  });

  factory AgentChatDefaults.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    List<AgentOption> options(String name) => [
      for (final option in map[name] is List ? map[name] as List : const []) AgentOption.fromJson(option),
    ];
    Map<String, List<AgentOption>> optionMap(String name) {
      final raw = map[name];
      if (raw is! Map) return const {};
      return {
        for (final entry in raw.entries)
          if (entry.key is String && (entry.key as String).trim().isNotEmpty && entry.value is List)
            (entry.key as String).trim(): [
              for (final option in entry.value as List) AgentOption.fromJson(option),
            ],
      };
    }
    String? pick(String name) => map[name] is String ? map[name] as String : null;
    return AgentChatDefaults(
      model: pick('model'),
      mode: pick('mode'),
      effort: pick('effort'),
      loaded: true,
      learned: map['learned'] == true,
      models: options('models'),
      modes: options('modes'),
      efforts: options('efforts'),
      effortsByModel: optionMap('effortsByModel'),
      images: map['images'] == true,
      commands: [
        for (final command in map['commands'] is List ? map['commands'] as List : const [])
          AgentCommand.fromJson(command),
      ],
    );
  }

  final String? model;
  final String? mode;
  final String? effort;

  /// True once local storage has been read (prevents syncing empty defaults before load).
  final bool loaded;

  /// A session has been open since these were first kept: empty choices then
  /// mean the agent offers none.
  final bool learned;
  final List<AgentOption> models;
  final List<AgentOption> modes;
  final List<AgentOption> efforts;

  /// Per-model thinking levels observed in real sessions (including an empty
  /// list when a model explicitly advertises no thinking-level control).
  final Map<String, List<AgentOption>> effortsByModel;

  /// Thinking levels known for [modelId] specifically; falls back to the
  /// agent's last non-empty list only when [modelId] has not been observed yet.
  List<AgentOption> effortsForModel(String? modelId, {bool fallbackToGlobal = true}) {
    final key = modelId?.trim();
    if (key != null && key.isNotEmpty && effortsByModel.containsKey(key)) {
      return effortsByModel[key]!;
    }
    return fallbackToGlobal ? efforts : const [];
  }

  /// The last session took pictures.
  final bool images;

  /// The agent's own "/" commands as its last session listed them, so they
  /// can be picked before the next one is running.
  final List<AgentCommand> commands;

  Map<String, Object?> toJson() {
    List<Map<String, Object?>> rows(List<AgentOption> options) => [
      for (final option in options) {'id': option.id, 'label': option.label, 'description': ?option.description},
    ];
    return {
      'model': ?model,
      'mode': ?mode,
      'effort': ?effort,
      'learned': learned,
      'models': rows(models),
      'modes': rows(modes),
      'efforts': rows(efforts),
      if (effortsByModel.isNotEmpty)
        'effortsByModel': {
          for (final entry in effortsByModel.entries) entry.key: rows(entry.value),
        },
      'images': images,
      'commands': [
        for (final command in commands)
          {'name': command.name, 'description': ?command.description, 'argumentHint': ?command.argumentHint},
      ],
    };
  }
}

/// Whether [mode] skips tool permission prompts.
bool agentModeIsBypass(String? mode) =>
    mode == 'bypassPermissions' || mode == 'full-access' || mode == 'danger-full-access';

/// The bypass permission mode id for [backendId], preferring any advertised
/// bypass option in [modes].
String agentBypassModeFor(String backendId, [List<AgentOption> modes = const []]) {
  for (final option in modes) {
    if (agentModeIsBypass(option.id)) return option.id;
  }
  return backendId == 'codex' ? 'full-access' : 'bypassPermissions';
}

/// The permission modes DSH, Claude, Codex and agy are known to offer, so one can
/// be picked for new chats before a session of theirs has listed its own.
List<AgentOption> agentKnownModes(String backend) {
  final l10n = appL10n;
  AgentOption mode(String id, String label) => AgentOption(id: id, label: label);
  return switch (backend) {
    'dsh' || 'acp:dsh' || 'dsh-desktop' => [
      mode('default', l10n.commonDefault),
      mode('bypassPermissions', l10n.agentModeBypass),
    ],
    'claude' => [
      mode('default', l10n.commonDefault),
      mode('acceptEdits', l10n.agentModeAcceptEdits),
      mode('plan', l10n.agentModePlan),
      mode('bypassPermissions', l10n.agentModeBypass),
    ],
    'codex' => [
      mode('read-only', l10n.agentModeReadOnly),
      mode('auto', l10n.agentModeAuto),
      mode('full-access', l10n.agentModeFullAccess),
    ],
    'acp:agy' => [
      mode('default', l10n.commonDefault),
      mode('accept-edits', l10n.agentModeAcceptEdits),
      mode('auto', l10n.agentModeAuto),
      mode('plan', l10n.agentModePlan),
      mode('bypassPermissions', l10n.agentModeBypass),
    ],
    _ => const [],
  };
}

String _defaultsKey(HostRef host, String backend) => 'agent_defaults.${host.kind.name}.${host.id}.$backend';

/// [backend]'s new-chat defaults on [host], read straight from storage (a
/// session opening cannot wait for a provider to load).
Future<AgentChatDefaults> readAgentChatDefaults(HostRef host, String backend) async {
  try {
    final stored = (await SharedPreferences.getInstance()).getString(_defaultsKey(host, backend));
    if (stored != null) {
      final defaults = AgentChatDefaults.fromJson(jsonDecode(stored));
      if (defaults.learned) return defaults;
      // A mode picked before any session keeps its place among the known ones.
      return AgentChatDefaults(mode: defaults.mode, modes: agentKnownModes(backend), loaded: true);
    }
  } catch (_) {}
  return AgentChatDefaults(modes: agentKnownModes(backend), loaded: true);
}

typedef AgentHostBackend = ({HostRef host, String backend});

/// One agent's new-chat defaults on a specific Host.
class AgentHostDefaultsController extends Notifier<AgentChatDefaults> {
  AgentHostDefaultsController(this._arg);

  final AgentHostBackend _arg;
  int _version = 0;
  Future<void> _queue = Future<void>.value();

  @override
  AgentChatDefaults build() {
    final version = ++_version;
    unawaited(
      readAgentChatDefaults(_arg.host, _arg.backend).then((stored) {
        if (ref.mounted && _version == version) state = stored;
      }),
    );
    return AgentChatDefaults(modes: agentKnownModes(_arg.backend));
  }

  /// A pick for new chats; null leaves that one to the agent.
  Future<void> pick({Object? model = _keep, Object? mode = _keep, Object? effort = _keep}) => _update(
    (d) => AgentChatDefaults(
      model: identical(model, _keep) ? d.model : model as String?,
      mode: identical(mode, _keep) ? d.mode : mode as String?,
      effort: identical(effort, _keep) ? d.effort : effort as String?,
      loaded: true,
      learned: d.learned,
      models: d.models,
      modes: d.modes,
      efforts: d.efforts,
      effortsByModel: d.effortsByModel,
      images: d.images,
      commands: d.commands,
    ),
  );

  /// Keeps what an open session of this agent offers. Empty lists keep the
  /// last known global choices, while [effortsByModel] records each model's
  /// real levels (including an empty list when that model offers none).
  Future<void> learn(AgentSessionCapabilities caps) => _update((d) {
    final modelKey = caps.model?.trim();
    final nextByModel = modelKey != null && modelKey.isNotEmpty
        ? {...d.effortsByModel, modelKey: caps.efforts}
        : d.effortsByModel;
    return AgentChatDefaults(
      model: d.model,
      mode: d.mode,
      effort: d.effort,
      loaded: true,
      learned: true,
      models: caps.models.isEmpty ? d.models : caps.models,
      modes: caps.modes.isEmpty ? d.modes : caps.modes,
      efforts: caps.efforts.isEmpty ? d.efforts : caps.efforts,
      effortsByModel: nextByModel,
      images: caps.images,
      commands: caps.commands.isEmpty ? d.commands : caps.commands,
    );
  });

  /// The session's commands changed (a skill was added, the list arrived late).
  Future<void> learnCommands(List<AgentCommand> commands) => _update(
    (d) => AgentChatDefaults(
      model: d.model,
      mode: d.mode,
      effort: d.effort,
      loaded: true,
      learned: d.learned,
      models: d.models,
      modes: d.modes,
      efforts: d.efforts,
      effortsByModel: d.effortsByModel,
      images: d.images,
      commands: commands,
    ),
  );

  /// Read, change and write against storage, not [state], which may not have
  /// loaded yet. Serialized so concurrent updates never overwrite each other.
  Future<void> _update(AgentChatDefaults Function(AgentChatDefaults) change) {
    ++_version;
    final task = _queue.catchError((_) {}).then((_) async {
      final next = change(await readAgentChatDefaults(_arg.host, _arg.backend));
      try {
        await (await SharedPreferences.getInstance()).setString(
          _defaultsKey(_arg.host, _arg.backend),
          jsonEncode(next.toJson()),
        );
      } catch (_) {}
      if (ref.mounted) state = next;
    });
    _queue = task;
    return task;
  }
}

final agentHostDefaultsProvider =
    NotifierProvider.family<AgentHostDefaultsController, AgentChatDefaults, AgentHostBackend>(
      AgentHostDefaultsController.new,
    );

/// One agent's new-chat defaults on the active Host.
class AgentChatDefaultsController extends Notifier<AgentChatDefaults> {
  AgentChatDefaultsController(this._backend);

  final String _backend;
  late HostRef _host;

  @override
  AgentChatDefaults build() {
    _host = ref.watch(activeHostProvider);
    return ref.watch(agentHostDefaultsProvider((host: _host, backend: _backend)));
  }

  /// A pick for new chats; null leaves that one to the agent.
  Future<void> pick({Object? model = _keep, Object? mode = _keep, Object? effort = _keep}) => ref
      .read(agentHostDefaultsProvider((host: _host, backend: _backend)).notifier)
      .pick(model: model, mode: mode, effort: effort);

  /// Keeps what an open session of this agent offers. A session that listed
  /// no commands (it may not have got to it yet) leaves the last list alone.
  Future<void> learn(AgentSessionCapabilities caps) =>
      ref.read(agentHostDefaultsProvider((host: _host, backend: _backend)).notifier).learn(caps);

  /// The session's commands changed (a skill was added, the list arrived late).
  Future<void> learnCommands(List<AgentCommand> commands) =>
      ref.read(agentHostDefaultsProvider((host: _host, backend: _backend)).notifier).learnCommands(commands);
}

const _keep = Object();

final agentChatDefaultsProvider = NotifierProvider.family<AgentChatDefaultsController, AgentChatDefaults, String>(
  AgentChatDefaultsController.new,
);

/// What the chat's model, thinking-depth and mode controls show and offer: the
/// open session's own, or before one opens, what a new chat will start on (the
/// new-chat defaults, among the choices the agent's last session offered).
/// An asleep saved conversation shows its own pending/last mode rather than
/// borrowing new-chat defaults.
/// [unknown]: no session of this agent has been seen, so there is nothing to
/// offer yet for models/efforts.
final agentChatControlsProvider = Provider<({AgentChatView view, bool unknown})>((ref) {
  final view = ref.watch(agentChatProvider);
  if (view.started) return (view: view, unknown: false);
  final defaults = ref.watch(agentChatDefaultsProvider(view.backendId));
  final modes = defaults.modes.isNotEmpty ? defaults.modes : agentKnownModes(view.backendId);
  final model = view.saved == null ? defaults.model : view.model;
  return (
    view: view.withCapabilities(
      AgentSessionCapabilities(
        model: model,
        models: defaults.models,
        mode: view.saved != null ? (view.pendingMode ?? view.transcript.mode) : defaults.mode,
        modes: modes,
        // A saved chat owns its level; only borrow a cached list of choices
        // until its real session is attached. Do not show a new-chat pick as
        // a successful update to this conversation.
        effort: view.saved == null ? defaults.effort : view.effort,
        efforts: view.capabilities.efforts.isEmpty ? defaults.effortsForModel(model) : view.capabilities.efforts,
      ),
    ),
    unknown: !defaults.learned,
  );
});

/// Picks [model] for the open or saved conversation, or before one opens,
/// for new chats (applied when the session opens).
Future<void> pickAgentModel(WidgetRef ref, String model) async {
  final view = ref.read(agentChatProvider);
  if (view.conversationKey != null) {
    await ref.read(agentChatProvider.notifier).setModel(model);
    return;
  }
  if (view.loading || view.opening) return;
  await ref.read(agentChatDefaultsProvider(view.backendId).notifier).pick(model: model);
}

/// As [pickAgentModel], for the thinking depth (null: the agent's own).
Future<AgentEffortPick> pickAgentEffort(WidgetRef ref, String? effort) async {
  final view = ref.read(agentChatProvider);
  if (view.conversationKey != null) return ref.read(agentChatProvider.notifier).setEffort(effort);
  if (view.loading || view.opening) return AgentEffortPick.busy;
  await ref.read(agentChatDefaultsProvider(view.backendId).notifier).pick(effort: effort);
  return AgentEffortPick.applied;
}

/// Picks the permission mode: switches a live session (returning an error
/// message on failure), stores a per-conversation pending mode on an asleep
/// chat without changing new-chat defaults, or updates new-chat defaults on a
/// fresh chat.
Future<String?> pickAgentMode(WidgetRef ref, String mode) async {
  final view = ref.read(agentChatProvider);
  if (view.started) return ref.read(agentChatProvider.notifier).setMode(mode);
  if (view.saved != null) {
    ref.read(agentChatProvider.notifier).setPendingMode(mode);
    return null;
  }
  await ref.read(agentChatDefaultsProvider(view.backendId).notifier).pick(mode: mode);
  return null;
}
