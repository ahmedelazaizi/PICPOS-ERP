// Value-preserving codemod: replaces numeric literals given to `fontSize`,
// `iconSize` and `Icon(... size:)` with the central FontScale / IconScale
// constant that has exactly the same value. AST based; only the literal and
// the import line are edited, nothing else in the file is touched.
//
// Usage (from the repo root):
//   dart run tool/codemod/font_icon_codemod.dart [--dry-run]
//       [--exclude-list=<file with repo-relative paths>] <dir-or-file>...
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

const String scaleImportPackage =
    'package:picpos_erp/core/design_system/type_scale.dart';
const String scaleLibPath = 'lib/core/design_system/type_scale.dart';

/// Font roles keyed by the numeric value they carry.
final Map<double, String> fontConstants = {
  11: 'FontScale.micro',
  12: 'FontScale.caption',
  13: 'FontScale.bodySmall',
  14: 'FontScale.body',
  15: 'FontScale.bodyLarge',
  16: 'FontScale.title',
  18: 'FontScale.section',
  20: 'FontScale.metric',
  28: 'FontScale.metricLarge',
  32: 'FontScale.display',
  21: 'FontScale.emphasisSmall',
  25: 'FontScale.emphasisMedium',
  30: 'FontScale.emphasisLarge',
  38: 'FontScale.emphasisDisplay',
  10.5: 'FontScale.compat105',
  11.5: 'FontScale.compat115',
  12.5: 'FontScale.compat125',
  13.5: 'FontScale.compat135',
  14.5: 'FontScale.compat145',
  9.5: 'FontScale.compat95',
};

/// Icon roles keyed by the numeric value they carry.
final Map<double, String> iconConstants = {
  12: 'IconScale.micro',
  14: 'IconScale.compact',
  16: 'IconScale.small',
  18: 'IconScale.action',
  20: 'IconScale.medium',
  24: 'IconScale.large',
  48: 'IconScale.illustration',
  64: 'IconScale.illustrationLarge',
};

/// Path rules shared with the structural ratchet plus the frozen areas.
bool isExcludedPath(String path) {
  final p = path.replaceAll('\\', '/');
  final lower = p.toLowerCase();
  if (lower.contains('pdf')) return true;
  if (lower.contains('preview') || lower.contains('template')) return true;
  if (p.endsWith('.g.dart')) return true;
  if (p.endsWith(scaleLibPath)) return true;
  if (p.contains('lib/presentation/screens/first_run/')) return true;
  return false;
}

class CodemodResult {
  CodemodResult(this.source, this.fontEdits, this.iconEdits, this.skipReason,
      {this.partRootUri});

  /// For `part of` files: the root library that must get the import.
  final String? partRootUri;

  final String source;
  final int fontEdits;
  final int iconEdits;

  /// Non-null when a file had replaceable literals but could not be edited.
  final String? skipReason;

  bool get changed => fontEdits + iconEdits > 0;
}

class _Edit {
  _Edit(this.offset, this.length, this.text);
  final int offset;
  final int length;
  final String text;
}

class _Collector extends RecursiveAstVisitor<void> {
  final edits = <_Edit>[];
  int fonts = 0;
  int icons = 0;

  @override
  void visitNamedExpression(NamedExpression node) {
    final value = node.expression;
    final number = _numberOf(value);
    if (number != null) {
      final name = node.name.label.name;
      String? constant;
      var isIcon = false;
      if (name == 'fontSize') {
        constant = fontConstants[number];
      } else if (name == 'iconSize') {
        constant = iconConstants[number];
        isIcon = true;
      } else if (name == 'size' && _isIconArgument(node)) {
        constant = iconConstants[number];
        isIcon = true;
      }
      if (constant != null) {
        edits.add(_Edit(value.offset, value.length, constant));
        if (isIcon) {
          icons++;
        } else {
          fonts++;
        }
      }
    }
    super.visitNamedExpression(node);
  }

  static double? _numberOf(Expression e) {
    if (e is IntegerLiteral) return e.value?.toDouble();
    if (e is DoubleLiteral) return e.value;
    return null;
  }

  /// `Icon(...)` is a MethodInvocation without `new`/`const` in unresolved
  /// parses and an InstanceCreationExpression otherwise; accept both.
  static bool _isIconArgument(NamedExpression node) {
    final list = node.parent;
    if (list is! ArgumentList) return false;
    final owner = list.parent;
    if (owner is InstanceCreationExpression) {
      return owner.constructorName.type.name.lexeme == 'Icon' &&
          owner.constructorName.name == null &&
          owner.constructorName.type.importPrefix == null;
    }
    if (owner is MethodInvocation) {
      return owner.target == null && owner.methodName.name == 'Icon';
    }
    return false;
  }
}

/// Applies the migration to [source]. [path] (repo-relative, `/` separated)
/// decides the import style and is used for exclusions by the caller.
CodemodResult migrateSource(String source, String path) {
  final unit = parseString(content: source, path: path, throwIfDiagnostics: false)
      .unit;
  final collector = _Collector();
  unit.accept(collector);
  if (collector.edits.isEmpty) return CodemodResult(source, 0, 0, null);

  final partOf = unit.directives.whereType<PartOfDirective>().toList();
  if (partOf.isNotEmpty) {
    final uriNode = partOf.first.uri;
    final rootUri = uriNode?.stringValue;
    if (rootUri == null || rootUri.contains(':')) {
      return CodemodResult(source, 0, 0, 'part-of library cannot be resolved');
    }
    final out = _apply(source, collector.edits);
    return CodemodResult(out, collector.fonts, collector.icons, null,
        partRootUri: rootUri);
  }

  final imports = unit.directives.whereType<ImportDirective>().toList();
  var hasImport = false;
  for (final i in imports) {
    final uri = i.uri.stringValue ?? '';
    if (uri.endsWith('core/design_system/type_scale.dart') ||
        uri == 'type_scale.dart') {
      if (i.prefix != null || i.combinators.isNotEmpty) {
        return CodemodResult(
            source, 0, 0, 'existing type_scale import has prefix/combinators');
      }
      hasImport = true;
    }
  }

  final edits = [...collector.edits];
  if (!hasImport) {
    final edit = _importEdit(source, path, unit, imports);
    if (edit == null) {
      return CodemodResult(source, 0, 0, 'no place to insert the import');
    }
    edits.add(edit);
  }
  return CodemodResult(
      _apply(source, edits), collector.fonts, collector.icons, null);
}

String _apply(String source, List<_Edit> edits) {
  final sorted = [...edits]..sort((a, b) => b.offset.compareTo(a.offset));
  var out = source;
  for (final e in sorted) {
    out = out.replaceRange(e.offset, e.offset + e.length, e.text);
  }
  return out;
}

/// Adds the type_scale import to a library root when it is missing; returns
/// null when nothing has to change or the import cannot be placed.
String? addImportOnly(String source, String path) {
  final unit = parseString(content: source, path: path, throwIfDiagnostics: false)
      .unit;
  final imports = unit.directives.whereType<ImportDirective>().toList();
  for (final i in imports) {
    final uri = i.uri.stringValue ?? '';
    if (uri.endsWith('core/design_system/type_scale.dart') ||
        uri == 'type_scale.dart') {
      return null;
    }
  }
  final edit = _importEdit(source, path, unit, imports);
  return edit == null ? null : _apply(source, [edit]);
}

_Edit? _importEdit(String source, String path, CompilationUnit unit,
    List<ImportDirective> imports) {
  var pkg = 0;
  var rel = 0;
  for (final i in imports) {
    final uri = i.uri.stringValue ?? '';
    if (uri.startsWith('package:picpos_erp/')) pkg++;
    if (!uri.contains(':')) rel++;
  }
  final useRelative = rel > pkg;
  final uri = useRelative ? _relativeUri(path) : scaleImportPackage;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final line = "import '$uri';";

  bool sameGroup(ImportDirective i) {
    final u = i.uri.stringValue ?? '';
    return useRelative ? !u.contains(':') : u.startsWith('package:picpos_erp/');
  }

  final group = imports.where(sameGroup).toList();
  if (group.isNotEmpty) {
    for (final i in group) {
      if ((i.uri.stringValue ?? '').compareTo(uri) > 0) {
        return _Edit(_lineStart(source, i.offset), 0, '$line$eol');
      }
    }
    return _Edit(_lineEnd(source, group.last.end), 0, '$line$eol');
  }
  if (imports.isNotEmpty) {
    // New group: after the last import, separated by a blank line.
    return _Edit(_lineEnd(source, imports.last.end), 0, '$eol$line$eol');
  }
  // No imports at all: before the first declaration (after library directive).
  final first = unit.declarations.isEmpty ? null : unit.declarations.first;
  if (first == null) return null;
  final firstToken = first.beginToken;
  var offset = firstToken.offset;
  final comment = first.documentationComment;
  if (comment != null) offset = comment.offset;
  return _Edit(_lineStart(source, offset), 0, '$line$eol$eol');
}

int _lineStart(String s, int offset) {
  if (offset == 0) return 0;
  final i = s.lastIndexOf('\n', offset - 1);
  return i < 0 ? 0 : i + 1;
}

/// Offset just after the line break that ends the line containing [offset].
int _lineEnd(String s, int offset) {
  final i = s.indexOf('\n', offset);
  return i < 0 ? s.length : i + 1;
}

String _relativeUri(String path) {
  final from = path.replaceAll('\\', '/').split('/')..removeLast();
  final to = scaleLibPath.split('/');
  var common = 0;
  while (common < from.length &&
      common < to.length - 1 &&
      from[common] == to[common]) {
    common++;
  }
  final ups = List.filled(from.length - common, '..');
  return [...ups, ...to.sublist(common)].join('/');
}

/// `lf`, `crlf`, `mixed` or null (unknown) according to the git index.
String? indexEol(String path) {
  final r = Process.runSync('git', ['ls-files', '--eol', '--', path]);
  final m = RegExp(r'i/(\S+)').firstMatch(r.stdout as String);
  return m?.group(1);
}

Map<String, int> _sizeBaseline() {
  final file = File('test/structural/file_size_baseline.txt');
  final out = <String, int>{};
  if (!file.existsSync()) return out;
  for (final line in file.readAsLinesSync()) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final k = t.lastIndexOf(' ');
    out[t.substring(0, k)] = int.parse(t.substring(k + 1));
  }
  return out;
}

int _lfBytes(List<int> bytes) => bytes.where((b) => b != 0x0D).length;

void main(List<String> args) {
  final dry = args.contains('--dry-run');
  final targets = args.where((a) => !a.startsWith('--')).toList();
  if (targets.isEmpty) {
    stderr.writeln('usage: font_icon_codemod [--dry-run] '
        '[--exclude-list=<file>] <dir-or-file>...');
    exit(64);
  }
  final excluded = <String>{};
  for (final a in args.where((a) => a.startsWith('--exclude-list='))) {
    excluded.addAll(File(a.substring('--exclude-list='.length))
        .readAsLinesSync()
        .map((l) => l.trim().replaceAll('\\', '/'))
        .where((l) => l.isNotEmpty));
  }
  final sizeBaseline = _sizeBaseline();
  const limit = 30 * 1024;

  final files = <String>[];
  final repoPrefix = '${Directory.current.absolute.path.replaceAll('\\', '/')}/';
  for (final target in targets) {
    final normalized = target.replaceAll('\\', '/');
    final t = normalized.toLowerCase().startsWith(repoPrefix.toLowerCase())
        ? normalized.substring(repoPrefix.length)
        : normalized;
    if (FileSystemEntity.isDirectorySync(t)) {
      for (final e in Directory(t).listSync(recursive: true)) {
        if (e is File && e.path.endsWith('.dart')) files.add(e.path);
      }
    } else {
      files.add(t);
    }
  }
  files.sort();

  bool allowed(String p) => !(isExcludedPath(p) || excluded.contains(p));

  /// Same rule as test/structural/file_size_ratchet_test.dart, but only for
  /// files that would grow: a file may not cross the limit or its baseline.
  bool fits(String path, String newText) {
    final newSize = _lfBytes(utf8.encode(newText));
    final oldSize = _lfBytes(File(path).readAsBytesSync());
    if (newSize <= oldSize || newSize <= limit) return true;
    final cap = sizeBaseline[path];
    return cap != null && newSize <= cap;
  }

  String? convertEol(String path, String text) {
    final eol = indexEol(path);
    if (eol == 'lf') return text.replaceAll('\r\n', '\n');
    if (eol == 'crlf') {
      return text.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
    }
    stdout.writeln('SKIP $path: index eol is $eol');
    return null;
  }

  final plan = <String, String>{};
  final counts = <String, List<int>>{};
  final partsOf = <String, List<String>>{}; // root -> part files in the plan

  for (final raw in files) {
    final path = raw.replaceAll('\\', '/');
    if (!allowed(path)) continue;
    final result = migrateSource(File(raw).readAsStringSync(), path);
    if (result.skipReason != null) {
      stdout.writeln('SKIP $path: ${result.skipReason}');
      continue;
    }
    if (!result.changed) continue;
    String? rootPath;
    if (result.partRootUri != null) {
      final segments = path.split('/')..removeLast();
      for (final s in result.partRootUri!.split('/')) {
        if (s == '..') {
          if (segments.isEmpty) break;
          segments.removeLast();
        } else if (s != '.') {
          segments.add(s);
        }
      }
      rootPath = segments.join('/');
      if (!allowed(rootPath) || !File(rootPath).existsSync()) {
        stdout.writeln('SKIP $path: part root $rootPath is excluded or missing');
        continue;
      }
    }
    final text = convertEol(path, result.source);
    if (text == null) continue;
    if (!fits(path, text)) {
      stdout.writeln('SIZE-SKIP $path: would exceed the file size ceiling');
      continue;
    }
    plan[path] = text;
    counts[path] = [result.fontEdits, result.iconEdits];
    if (rootPath != null) partsOf.putIfAbsent(rootPath, () => []).add(path);
  }

  final importOnly = <String>{};
  for (final root in partsOf.keys.toList()..sort()) {
    final current = plan[root] ?? File(root).readAsStringSync();
    final updated = addImportOnly(current, root);
    if (updated == null) continue;
    final text = convertEol(root, updated);
    if (text != null && fits(root, text)) {
      plan[root] = text;
      if (!counts.containsKey(root)) importOnly.add(root);
    } else {
      stdout.writeln('SIZE-SKIP $root: import would exceed the ceiling; '
          'dropping its ${partsOf[root]!.length} part file(s)');
      for (final p in partsOf[root]!) {
        plan.remove(p);
        counts.remove(p);
      }
    }
  }

  var fonts = 0, icons = 0;
  for (final path in plan.keys.toList()..sort()) {
    if (!dry) File(path).writeAsStringSync(plan[path]!);
    final c = counts[path];
    if (c == null) {
      stdout.writeln('${dry ? 'WOULD ' : ''}IMPORT-ONLY $path');
    } else {
      fonts += c[0];
      icons += c[1];
      stdout.writeln(
          '${dry ? 'WOULD ' : ''}EDIT $path font=${c[0]} icon=${c[1]}');
    }
  }
  stdout.writeln('files=${plan.length} font=$fonts icon=$icons '
      'importOnlyRoots=${importOnly.length}${dry ? ' (dry-run)' : ''}');
}
