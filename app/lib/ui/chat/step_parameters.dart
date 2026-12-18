// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:convert';

import '../../l10n/l10n.dart';
import '../common/tool_glyph.dart';
import 'step_excerpt.dart';

// An external plugin may place an opaque call UUID first and encode the actual
// parameters in a second layer of JSON. Pick named fields rather than the first
// string in the map. Never fall back to raw map.toString(), IDs, env or stdin.
final _nonWord = RegExp('[^a-z0-9]');
String stepFieldKey(String key) => key.toLowerCase().replaceAll(_nonWord, '');

Object? decodeStepPayload(String value) {
  if (value.length > 32768) return null;
  try {
    return jsonDecode(value);
  } on FormatException {
    return null;
  }
}

const _containers = {
  'args',
  'arguments',
  'params',
  'parameters',
  'input',
  'payload',
  'request',
  'tool',
  'toolinput',
  'toolargs',
  'toolarguments',
  'toolcall',
  'function',
  'calls',
  'toolcalls',
  'options',
  'data',
  'action',
  'spec',
  'task',
  'toolparameters',
  'invocation',
  'call',
  'command',
  'body',
};

Map<String, String> _parameters(Map<String, Object?> arguments) {
  final values = <String, String>{};
  var budget = 72;
  void visit(Object? data, int depth) {
    if (depth > 5 || budget <= 0) return;
    if (data is List) {
      for (final value in data.take(4)) {
        visit(value, depth + 1);
      }
    } else if (data is Map) {
      for (final entry in data.entries) {
        if (--budget < 0) return;
        if (entry.key is! String || (entry.key as String).length > 64) continue;
        final key = stepFieldKey(entry.key as String);
        final value = entry.value;
        if (value is String) {
          if (value.isEmpty) continue;
          if (_containers.contains(key) && (value.trimLeft().startsWith('{') || value.trimLeft().startsWith('['))) {
            visit(decodeStepPayload(value), depth + 1);
          } else {
            values.putIfAbsent(key, () => value);
          }
        } else if (value is List &&
            (key == 'command' || key == 'argv' || key == 'cmd') &&
            value.isNotEmpty &&
            value.first is String) {
          values[key] = value
              .take(12)
              .whereType<String>()
              .map((s) => s.length > 512 ? s.substring(0, 512) : s)
              .join(' ');
        } else if (_containers.contains(key)) {
          visit(value, depth + 1);
        }
      }
    }
  }

  visit(arguments, 0);
  return values;
}

bool isAgentBridge(String name) => name == 'agy_tool' || name.endsWith('__agy_tool');

/// Summarize parameters without falling back to an opaque id or an arbitrary
/// map value. Agent bridges get a translated title from ToolView as well.
String externalAction({
  required Map<String, Object?>? args,
  required String name,
  required String verb,
  required bool detailed,
  bool includeAgent = true,
}) {
  final l = appL10n;
  final limit = detailed ? 320 : 104;
  final delegated = isAgentBridge(name);
  final params = _parameters(args ?? const {});
  String first(List<String> names) {
    for (final k in names) {
      final value = params[k];
      if (value == null) continue;
      final clean = stepExcerpt(value, limit);
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  final command = first(const ['commandline', 'command', 'cmd', 'argv', 'shellcommand', 'script', 'bash', 'shell']);
  final path = first(const [
    'filepath',
    'absolutepath',
    'path',
    'targetfile',
    'filename',
    'targetpath',
    'sourcepath',
    'absolutefilepath',
    'directorypath',
    'searchpath',
    'file',
    'cwd',
    'directory',
  ]);
  final url = first(const ['url', 'uri', 'link', 'targeturl', 'website']);
  final query = first(const ['query', 'pattern', 'searchterm', 'searchquery', 'querytext', 'search', 'question']);
  final task = first(const [
    'description',
    'objective',
    'instruction',
    'prompt',
    'summary',
    'task',
    'action',
    'input',
    'target',
    'instructiontext',
    'taskdescription',
    'actiondescription',
  ]);
  final type = first(const ['toolname', 'functionname', 'tool', 'operation', 'function', 'name', 'method']);
  final receiver = delegated ? l.stepReaderAgent : l.activityToolCall;
  // A bridge verb such as run_command can resemble a generated run id.
  // Only use the original spelling for this closed vocabulary, never as speech.
  final rawKind = params['toolname'] ?? params['functionname'] ?? params['tool'] ?? params['name'] ?? type;
  final kind = stepFieldKey(rawKind.isEmpty || rawKind.length > 96 ? name.split('__').last : rawKind);
  final alias = switch (kind) {
    'runcommand' || 'executecommand' || 'exec' || 'bash' || 'shell' || 'command' => l.stepReaderCommand,
    'readfile' || 'viewfile' || 'read' => l.activityToolRead,
    'writefile' || 'writetofile' || 'write' => l.activityToolWrite,
    'editfile' || 'replacefilecontent' || 'edit' => l.commonEdit,
    'opensearch' || 'websearch' || 'searchweb' => ToolGlyphs.labelFor('web_search'),
    'fetch' || 'readurlcontent' || 'webfetch' => ToolGlyphs.labelFor('web_fetch'),
    'grep' || 'grepsearch' || 'search' || 'findbyname' => ToolGlyphs.labelFor('grep'),
    'task' when name.startsWith('mcp__phone__') => l.stepReaderAction,
    _ => '',
  };
  final heading = alias.isNotEmpty
      ? alias
      : command.isNotEmpty
      ? l.stepReaderCommand
      : url.isNotEmpty
      ? ToolGlyphs.labelFor('web_fetch')
      : path.isNotEmpty
      ? l.stepReaderFile
      : receiver;
  // Technical plugin names can disambiguate external actions; a raw id is
  // neither a name nor an argument. Unknown plugin payloads stay in details.
  final provider = stepExcerpt(type.isNotEmpty ? type : verb, 60);
  final detail = <String>{
    if (command.isNotEmpty) command,
    if (query.isNotEmpty) query,
    if (url.isNotEmpty) url,
    if (path.isNotEmpty) path,
    if (task.isNotEmpty) task,
  };
  final parameter = detail.isEmpty && !delegated && provider.isNotEmpty && alias.isEmpty
      ? provider
      : stepExcerpt(detail.take(detailed ? 3 : 2).join('; '), limit);
  return [
    if (delegated && includeAgent && heading != receiver) receiver,
    if (includeAgent || heading != receiver) heading,
    if (parameter.isNotEmpty) parameter,
  ].join(': ');
}
