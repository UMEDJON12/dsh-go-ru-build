// Reads tests only; never creates/updates screenshots. Collect additional
// named, non-visual tests from libraries excluded from the broad CI job.
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

class Select extends RecursiveAstVisitor<void> {
  final names = <String>[];
  final rejected = <String>[];
  final image = RegExp(r'golden|matchesReference|expectSnapshot|expectImageEqual', caseSensitive: false);

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final args = node.argumentList.arguments;
    if ((name == 'testWidgets' || name == 'test') && args.length > 1 && args.first is StringLiteral) {
      final name = (args.first as StringLiteral).stringValue;
      if (name != null && name.length >= 12 && !name.contains('\n')) {
        final body = args[1].toSource().replaceAll(RegExp(r'\bgoldenApp\b'), 'fixtureApp');
        // Some fixtures wrap the matcher in a shared shoot() method. The
        // test name itself is not enough to determine the enclosing suite.
        var visualGroup = false;
        for (AstNode? ancestor = node.parent; ancestor != null; ancestor = ancestor.parent) {
          if (ancestor is MethodInvocation && ancestor.methodName.name == 'group') {
            final outerArgs = ancestor.argumentList.arguments;
            if (outerArgs.isNotEmpty && image.hasMatch(outerArgs.first.toSource())) {
              visualGroup = true;
              break;
            }
          }
        }
        if (visualGroup || image.hasMatch(name) || image.hasMatch(body)) {
          rejected.add(name);
        } else {
          names.add(name);
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

void main(List<String> args) {
  final plan = jsonDecode(File(args.first).readAsStringSync()) as Map;
  final chosen = <String, List<String>>{};
  final banned = <String>{};
  for (final file in (plan['visual'] as List).cast<String>()) {
    final selector = Select();
    final unit = parseString(content: File(file).readAsStringSync(), throwIfDiagnostics: false).unit;
    unit.accept(selector);
    chosen[file] = selector.names;
    banned.addAll(selector.rejected);
  }
  for (final names in chosen.values) {
    names.removeWhere((s) => banned.contains(s));
  }
  chosen.removeWhere((path, names) => names.isEmpty);
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(chosen));
}
