// Review candidates in DSH Go RU. Independent of generated ARB files.
// Local use only: dart --packages=<flutter_tools-config> tooling/audit-ru202.dart app/lib
import 'dart:io';
import 'dart:convert';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

String? name(AstNode node) => switch (node) {
  MethodInvocation n => n.methodName.name,
  InstanceCreationExpression n => n.constructorName.type.name.lexeme,
  _ => null,
};
final visible = RegExp(
  r'^(?:label|tooltip|semanticLabel|semanticsLabel|hintText|labelText|hint|helperText|errorText|title|subtitle|content|message|description|text|actionLabel|semanticTitle|semanticValue|valueLabel|displayName|placeholder|semanticsValue|confirmLabel|cancelLabel)$',
);
final taps = RegExp(
  r'\b(?:onTap|onDoubleTap|onTapUp|onLongPress|onChanged|onPressed|onPanStart|onPointer(?:Up|Down))\s*:',
);
final visual = RegExp(
  r'^(?:Text|TextSpan|SelectableText|Tooltip|Semantics|announce|errorNotice|briefNotice|showNotice|showError|showSnackBar|setError|showToast)$',
);
final human = RegExp(r'[A-Za-z]{2,}|[\u4e00-\u9fff]');
final nonUi = RegExp(
  r'^(?:[a-z][a-z0-9]*(?:(?:[_-]|[A-Z])[A-Za-z0-9]+)*|[A-Z0-9_./:+-]{2,}|[a-z\.]+://.*|(?:assets|[./~]?/|packages)/.*)$',
);
final cn = RegExp(r'[\u4e00-\u9fff]');
final ru = RegExp(r'[а-яёА-ЯЁ]');
int files = 0;

class Audit extends RecursiveAstVisitor<void> {
  Audit(this.path, this.line);
  final String path;
  final int Function(int) line;
  void candidate(String kind, AstNode p, String where, String value) {
    stdout.writeln(
      jsonEncode([
        kind,
        path,
        line(p.offset),
        where,
        value.replaceAll(RegExp(r'\s+'), ' ').trim(),
      ]),
    );
  }

  void literal(AstNode p, String s) {
    if (s.isEmpty || !human.hasMatch(s) || ru.hasMatch(s) || s.length > 460)
      return;
    var direct = false;
    String where = '';
    int depth = 0;
    for (AstNode? x = p.parent; x != null && depth < 7; x = x.parent) {
      if (x is Directive) return;
      if (x is NamedExpression) {
        where = x.name.label.name;
        direct = visible.hasMatch(where);
      }
      if (x is FunctionBody || x is Statement || x is SwitchExpressionCase)
        break;
      String? nm = name(x);
      if (nm == null) continue;
      if (nm == 'inline' || nm == 'russianCopy') return;
      if (where.isEmpty) where = nm;
      if (visual.hasMatch(nm)) direct = true;
      if (direct) break;
      if ([
        'tr',
        'get',
        'read',
        'containsKey',
        'platform',
        'startsWith',
        'endsWith',
        'split',
        'log',
        'RegExp',
        'has',
        'debugPrint',
      ].contains(nm))
        return;
      depth++;
    }
    if (direct ||
        (path.startsWith('ui/') &&
            !nonUi.hasMatch(s) &&
            (cn.hasMatch(s) ||
                RegExp(r'[A-Za-z]+\s|^[A-Z][a-z]+$').hasMatch(s)))) {
      candidate(direct ? 'literal' : 'review', p, where, s);
    }
  }

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral n) {
    literal(n, n.value);
  }

  @override
  void visitStringInterpolation(StringInterpolation n) {
    literal(
      n,
      n.elements
          .whereType<InterpolationString>()
          .map((e) => e.value)
          .join(' # '),
    );
    super.visitStringInterpolation(n);
  }

  @override
  void visitArgumentList(ArgumentList n) {
    final p = n.parent!, s = name(p);
    if (s != null) {
      final props = {
        for (final x in n.arguments.whereType<NamedExpression>())
          x.name.label.name: x.expression,
      };
      if ((s == 'Semantics' &&
              props['excludeSemantics']?.toSource() == 'true' &&
              !props.keys.any((k) => k.startsWith('on'))) ||
          s == 'ExcludeSemantics') {
        final child = props['child']?.toSource() ?? '';
        if (taps.hasMatch(child) ||
            child.contains('Button(') ||
            child.contains('Switch('))
          candidate('excluded', n, s, props.keys.join(','));
      }
      if ([
            'Listener',
            'GestureDetector',
            'Pressable',
            'InkWell',
            'InkResponse',
            'RawGestureDetector',
          ].contains(s) &&
          !props.keys.any((k) => k == 'onTap' || k == 'onLongPress') &&
          props.keys.any((k) => k.startsWith('on')))
        candidate('gesture', n, s, props.keys.join(','));
      if (s == 'Semantics' && props['liveRegion'] != null)
        candidate('live', n, s, props.keys.join(','));
      if ([
        'PageRouteBuilder',
        'DialogRoute',
        'GoRoute',
        'MaterialPageRoute',
        'CupertinoPageRoute',
        'showDialog',
        'showModalBottomSheet',
        'showAppSheet',
        'showAppDialog',
        'push',
        'pushNamed',
        'pushReplacement',
        'AppSheet',
      ].contains(s))
        candidate('route', n, s, props.keys.join(','));
    }
    super.visitArgumentList(n);
  }
}

void main(List<String> args) {
  final root = Directory(args.first);
  for (final f
      in root.listSync(recursive: true, followLinks: false).whereType<File>()) {
    final path = f.path.substring(root.path.length + 1);
    if (!path.endsWith('.dart') ||
        path.contains('/gen/') ||
        path.endsWith('.g.dart') ||
        path.endsWith('_ru.dart'))
      continue;
    final result = parseString(
      content: f.readAsStringSync(),
      path: path,
      throwIfDiagnostics: false,
    );
    result.unit.accept(
      Audit(path, (i) => result.lineInfo.getLocation(i).lineNumber),
    );
    files++;
  }
  stderr.writeln('Parsed $files Dart units.');
}
