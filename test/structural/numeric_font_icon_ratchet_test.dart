import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

class _LiteralVisitor extends RecursiveAstVisitor<void> {
  _LiteralVisitor(this.path);

  final String path;
  final counts = <String, int>{};

  @override
  void visitNamedExpression(NamedExpression node) {
    final value = node.expression;
    if (value is IntegerLiteral || value is DoubleLiteral) {
      final name = node.name.label.name;
      String? type;
      if (name == 'fontSize' || name == 'iconSize') {
        type = name;
      } else if (name == 'size' && _isIconArgument(node)) {
        type = 'Icon.size';
      }
      if (type != null) {
        final key = '$path|$type|${value.toSource()}';
        counts.update(key, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    super.visitNamedExpression(node);
  }

  bool _isIconArgument(NamedExpression node) {
    final arguments = node.parent;
    final creation = arguments is ArgumentList ? arguments.parent : null;
    return creation is InstanceCreationExpression &&
        creation.constructorName.type.name.lexeme == 'Icon';
  }
}

bool _isExcluded(String path) {
  final lower = path.toLowerCase();
  // PDF typography is print-specific and must not be migrated with UI roles.
  if (lower.contains('pdf')) return true;
  // Design previews and template editors intentionally preserve authored sizes.
  if (lower.contains('preview') || lower.contains('template')) return true;
  // The central scale itself defines literals, not UI usages.
  if (path == 'lib/core/design_system/type_scale.dart') return true;
  return false;
}

Map<String, int> _collectCounts() {
  final counts = <String, int>{};
  for (final root in ['lib/presentation', 'mobile_pos/lib', 'mobile_admin/lib']) {
    final directory = Directory(root);
    if (!directory.existsSync()) continue;
    for (final entity in directory.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (_isExcluded(path)) continue;
      final visitor = _LiteralVisitor(path);
      parseString(content: entity.readAsStringSync(), path: path)
          .unit
          .accept(visitor);
      for (final entry in visitor.counts.entries) {
        counts.update(entry.key, (count) => count + entry.value,
            ifAbsent: () => entry.value);
      }
    }
  }
  return counts;
}

void main() {
  test('numeric font and icon literals do not exceed their baseline', () {
    final baselineFile = File('test/structural/font_icon_baseline.txt');
    final current = _collectCounts();
    final generated = current.keys.toList()..sort();
    final content = generated
        .map((key) => '$key|${current[key]}')
        .join('\n');

    if (Platform.environment['UPDATE_FONT_ICON_BASELINE'] == '1') {
      baselineFile.writeAsStringSync('$content\n');
      return;
    }

    expect(baselineFile.existsSync(), isTrue,
        reason: 'Missing font_icon_baseline.txt; explicit update mode is required.');
    final baseline = <String, int>{};
    for (final line in baselineFile.readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      final separator = line.lastIndexOf('|');
      expect(separator > 0, isTrue, reason: 'Malformed baseline row: $line');
      baseline[line.substring(0, separator)] =
          int.parse(line.substring(separator + 1));
    }

    final problems = <String>[];
    for (final entry in current.entries) {
      final allowed = baseline[entry.key];
      if (allowed == null) {
        problems.add('${entry.key}: new numeric literal (count ${entry.value})');
      } else if (entry.value > allowed) {
        problems.add(
            '${entry.key}: count ${entry.value} exceeds baseline $allowed');
      }
    }
    for (final entry in baseline.entries) {
      if ((current[entry.key] ?? 0) < entry.value) {
        stdout.writeln(
            '${entry.key}: count decreased to ${current[entry.key] ?? 0}; update baseline toward the lower count with UPDATE_FONT_ICON_BASELINE=1');
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
