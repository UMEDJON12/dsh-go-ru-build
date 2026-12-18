// Local static triage. Run with the pinned Flutter tools package_config, e.g.
// dart --packages=.../flutter_tools/.dart_tool/package_config.json tooling/audit-ru200-controls.dart app/lib
// Prints locations, not UI text or values. It cannot substitute for TalkBack.
import 'dart:io';
import 'dart:convert';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

final candidates = <String>[];
final sites = <String, int>{};
final area = <String, int>{};
int files = 0, syntax = 0;
const visible = {
  'label',
  'tooltip',
  'semanticLabel',
  'semanticsLabel',
  'title',
  'subtitle',
  'hintText',
  'labelText',
  'semanticTitle',
  'semanticValue',
};
final text = RegExp(
  r'\b(?:SelectableText|Text|RichText|Semantics|Tooltip|TextField|SwitchListTile|ListTile|CheckboxListTile|SwitchRowSemantics|MergeSemantics|ReaderText)\s*[(.]|\b(?:label|tooltip|hintText|semanticLabel|semanticsLabel|semanticsValue)\s*:',
);
final icon = RegExp(
  r'\b(?:AppIcon|Icon|CupertinoIcons|SvgPicture|AppIcons|Image|CustomPaint|IconButton|CircularProgressIndicator|Switch|Checkbox|AppGlyph)\s*[(.]|\b(?:icon|glyph)\s*:',
);
String? name(AstNode node) => switch (node) {
  MethodInvocation n => n.methodName.name,
  InstanceCreationExpression n => n.constructorName.type.name.lexeme,
  _ => null,
};
final tap = {
  'onTap',
  'onPressed',
  'onDoubleTap',
  'onLongPress',
  'onChanged',
  'onSelected',
  'onTapUp',
  'onTapDown',
};
final interesting = {
  'InkWell',
  'InkResponse',
  'GestureDetector',
  'IconButton',
  'TextButton',
  'TextFormField',
  'TextField',
  'SelectableText',
  'CupertinoTextField',
  'DropdownButton',
  'OutlinedButton',
  'FilledButton',
  'ElevatedButton',
  'Semantics',
  'Tooltip',
  'Switch',
  'Checkbox',
  'MergeSemantics',
  'ExcludeSemantics',
  'Pressable',
  'SwitchRowSemantics',
  'PopupMenuButton',
  'Slider',
  'Radio',
  'SnackBar',
  'AlertDialog',
  'Dialog',
  'CircularProgressIndicator',
  'LinearProgressIndicator',
  'ListTile',
  'CheckboxListTile',
  'SwitchListTile',
  'FloatingActionButton',
  'ReorderableListView',
  'Actions',
  'Focus',
  'FocusTraversalGroup',
  'PopupMenuItem',
  'DropdownMenuItem',
  'readerIconButton',
};

class Audit extends RecursiveAstVisitor<void> {
  Audit(this.path, this.source, this.line);
  final String path, source;
  final int Function(int) line;
  @override
  void visitArgumentList(ArgumentList n) {
    final p = n.parent!;
    final s = name(p);
    if (s != null) {
      final props = {
        for (final x in n.arguments.whereType<NamedExpression>())
          x.name.label.name: x.expression,
      };
      final hasTap = props.keys.any(tap.contains);
      if (interesting.contains(s) || hasTap) {
        sites[s] = (sites[s] ?? 0) + 1;
        final dir = path.split('/').length > 2 ? path.split('/')[1] : '.';
        area[dir] = (area[dir] ?? 0) + 1;
        final wrappers = <String>[];
        int depth = 0;
        bool shell = false;
        for (
          AstNode? parent = p.parent;
          parent != null && depth < 6;
          parent = parent.parent
        ) {
          if (parent is FunctionBody || parent is Statement) break;
          String? w = name(parent);
          if (w == null) continue;
          if (w == 'Semantics' ||
              w == 'ExcludeSemantics' ||
              w == 'Tooltip' ||
              w == 'MergeSemantics' ||
              w == 'SwitchRowSemantics')
            shell = true;
          wrappers.add(w);
          if (w == 'Row' ||
              w == 'Column' ||
              w == 'Stack' ||
              w == 'Wrap' ||
              w == 'ListView')
            break;
          depth++;
        }
        final own = props.keys.any(visible.contains);
        final excluded = props['excludeFromSemantics']?.toSource() == 'true';
        final v = source.substring(n.offset, n.end);
        void candidate(String kind) {
          candidates.add(
            [
              kind,
              path,
              line(n.offset),
              s,
              wrappers.join('/'),
              props.keys.join(','),
            ].join('\t'),
          );
        }

        if (s == 'IconButton') {
          if (!shell && path != 'ui/common/reader_icon_button.dart')
            candidate('tooltip-only');
          if (Platform.environment.containsKey('RU_AUDIT_ICONS')) {
            stdout.writeln(
              jsonEncode([
                path,
                line(n.offset),
                props.keys.toList(),
                props['tooltip']?.toSource(),
                wrappers,
                shell,
                p.offset,
                p.end,
              ]),
            );
          }
        }
        if (!shell && !excluded && !own) {
          if (s == 'IconButton' && !v.contains('semanticLabel:'))
            candidate('icon');
          else if (hasTap && !text.hasMatch(v) && icon.hasMatch(v))
            candidate('icon-content');
          else if (hasTap &&
              [
                'InkWell',
                'GestureDetector',
                'Pressable',
                'InkResponse',
              ].contains(s) &&
              !text.hasMatch(v))
            candidate('indirect-tap');
          else if ([
                'TextField',
                'TextFormField',
                'CupertinoTextField',
              ].contains(s) &&
              !v.contains('labelText:') &&
              !v.contains('hintText:'))
            candidate('field');
          else if (['Switch', 'Checkbox', 'Slider', 'Radio'].contains(s))
            candidate('toggle');
          else if (s.endsWith('ProgressIndicator'))
            candidate('progress');
          else if (s == 'Semantics' &&
              props['excludeSemantics']?.toSource() == 'true' &&
              !props.keys.contains('value') &&
              !props.keys.contains('hint') &&
              hasTap)
            candidate('excluded-action');
        }
      }
    }
    super.visitArgumentList(n);
  }
}

void main(List<String> args) {
  final filesToRead =
      Directory(args.first)
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where(
            (f) =>
                f.path.endsWith('.dart') &&
                !f.path.endsWith('.g.dart') &&
                !f.path.contains('/l10n/gen/'),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in filesToRead) {
    final source = f.readAsStringSync();
    final r = parseString(
      content: source,
      path: f.path,
      throwIfDiagnostics: false,
    );
    syntax += r.errors.length;
    files++;
    r.unit.accept(
      Audit(
        f.path.substring(args.first.length + 1),
        source,
        (offset) => r.lineInfo.getLocation(offset).lineNumber,
      ),
    );
  }
  final buckets = <String, int>{};
  for (final c in candidates) {
    final key = c.split('\t').first;
    buckets[key] = (buckets[key] ?? 0) + 1;
    stdout.writeln(c);
  }
  stderr.writeln(
    jsonEncode({
      'dartSources': files,
      'syntaxDiagnostics': syntax,
      'controlOrSemanticsSites': sites.values.fold<int>(0, (v, e) => v + e),
      'byType': sites,
      'triageOnly': buckets,
      'byArea': area,
    }),
  );
  if (syntax != 0) exitCode = 1;
}
