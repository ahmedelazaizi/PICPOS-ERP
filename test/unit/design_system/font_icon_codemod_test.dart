import 'package:flutter_test/flutter_test.dart';

import '../../../tool/codemod/font_icon_codemod.dart';

String _run(String source, {String path = 'lib/presentation/foo/bar.dart'}) {
  final result = migrateSource(source, path);
  expect(result.skipReason, isNull);
  return result.source;
}

const _header = "import 'package:flutter/material.dart';\n\n";

void main() {
  group('font and icon codemod', () {
    test('replaces fontSize with the matching FontScale role, keeping const',
        () {
      final out = _run("${_header}final a = const TextStyle(fontSize: 12);\n");
      expect(out, contains('const TextStyle(fontSize: FontScale.caption)'));
      expect(out, isNot(contains('fontSize: 12')));
    });

    test('maps every font value to its own role', () {
      final cases = <String, String>{
        '11': 'FontScale.micro',
        '12': 'FontScale.caption',
        '13': 'FontScale.bodySmall',
        '14': 'FontScale.body',
        '15': 'FontScale.bodyLarge',
        '16': 'FontScale.title',
        '18': 'FontScale.section',
        '20': 'FontScale.metric',
        '28': 'FontScale.metricLarge',
        '32': 'FontScale.display',
        '21': 'FontScale.emphasisSmall',
        '25': 'FontScale.emphasisMedium',
        '30': 'FontScale.emphasisLarge',
        '38': 'FontScale.emphasisDisplay',
        '10.5': 'FontScale.compat105',
        '11.5': 'FontScale.compat115',
        '12.5': 'FontScale.compat125',
        '13.5': 'FontScale.compat135',
        '14.5': 'FontScale.compat145',
        '9.5': 'FontScale.compat95',
        '12.0': 'FontScale.caption',
      };
      cases.forEach((literal, constant) {
        expect(_run('${_header}final a = TextStyle(fontSize: $literal);\n'),
            contains('TextStyle(fontSize: $constant)'),
            reason: literal);
      });
    });

    test('replaces Icon size and iconSize with the IconScale role', () {
      final cases = <String, String>{
        '12': 'IconScale.micro',
        '14': 'IconScale.compact',
        '16': 'IconScale.small',
        '18': 'IconScale.action',
        '20': 'IconScale.medium',
        '24': 'IconScale.large',
        '48': 'IconScale.illustration',
        '64': 'IconScale.illustrationLarge',
      };
      cases.forEach((literal, constant) {
        expect(
            _run('${_header}final a = const Icon(Icons.add, size: $literal);\n'),
            contains('const Icon(Icons.add, size: $constant)'),
            reason: 'const Icon $literal');
        expect(_run('${_header}final a = Icon(Icons.add, size: $literal);\n'),
            contains('Icon(Icons.add, size: $constant)'),
            reason: 'Icon $literal');
        expect(
            _run('${_header}final a = IconButton(iconSize: $literal, '
                'onPressed: null, icon: x);\n'),
            contains('iconSize: $constant'),
            reason: 'iconSize $literal');
      });
    });

    test('the same number has different names for font and icon', () {
      final out = _run('${_header}final a = [\n'
          '  TextStyle(fontSize: 12),\n'
          '  Icon(Icons.add, size: 12),\n'
          '];\n');
      expect(out, contains('fontSize: FontScale.caption'));
      expect(out, contains('size: IconScale.micro'));
      expect(out, isNot(contains('FontScale.micro')));
      expect(out, isNot(contains('IconScale.caption')));
    });

    test('leaves values without an exact constant untouched', () {
      const body = 'final a = [\n'
          '  TextStyle(fontSize: 17),\n'
          '  TextStyle(fontSize: 22),\n'
          '  TextStyle(fontSize: 9),\n'
          '  Icon(Icons.add, size: 17),\n'
          '  Icon(Icons.add, size: 11),\n'
          '  IconButton(iconSize: 22, onPressed: null, icon: x),\n'
          '];\n';
      final result = migrateSource('$_header$body', 'lib/presentation/a.dart');
      expect(result.changed, isFalse);
      expect(result.source, '$_header$body');
    });

    test('ignores comments, strings, variables and computed values', () {
      const body = "// fontSize: 12\n"
          "/// Icon(Icons.add, size: 16)\n"
          "const s = 'fontSize: 12 size: 16';\n"
          'final a = [\n'
          '  TextStyle(fontSize: base * 1.2),\n'
          '  TextStyle(fontSize: someVar),\n'
          '  TextStyle(fontSize: 12 + 1),\n'
          '  SizedBox(width: 16, height: 16, child: Icon(Icons.add, size: sz)),\n'
          '  SomethingElse(size: 16),\n'
          '];\n';
      final result = migrateSource('$_header$body', 'lib/presentation/a.dart');
      expect(result.changed, isFalse);
      expect(result.source, '$_header$body');
    });

    test('adds the import exactly once and never duplicates it', () {
      final first = _run("${_header}final a = [TextStyle(fontSize: 12), "
          "TextStyle(fontSize: 14), Icon(Icons.add, size: 16)];\n");
      expect(
          RegExp('type_scale.dart').allMatches(first).length, 1);
      final second = migrateSource(first, 'lib/presentation/foo/bar.dart');
      expect(second.changed, isFalse);
      expect(second.source, first);
      // A file that already imports it is not given a second import.
      const existing =
          "import 'package:picpos_erp/core/design_system/type_scale.dart';\n"
          'final a = TextStyle(fontSize: 12);\n';
      final out = _run(existing);
      expect(RegExp('type_scale.dart').allMatches(out).length, 1);
      expect(out, contains('FontScale.caption'));
    });

    test('follows the import style and order of the file', () {
      const rel = "import '../../core/a.dart';\n"
          "import '../../core/z.dart';\n\n"
          'final a = TextStyle(fontSize: 12);\n';
      final relOut = _run(rel, path: 'lib/presentation/foo/bar.dart');
      expect(
          relOut,
          "import '../../core/a.dart';\n"
          "import '../../core/design_system/type_scale.dart';\n"
          "import '../../core/z.dart';\n\n"
          'final a = TextStyle(fontSize: FontScale.caption);\n');

      const pkg = "import 'package:picpos_erp/core/a.dart';\n\n"
          'final a = TextStyle(fontSize: 12);\n';
      final pkgOut = _run(pkg);
      expect(
          pkgOut,
          "import 'package:picpos_erp/core/a.dart';\n"
          "import 'package:picpos_erp/core/design_system/type_scale.dart';\n\n"
          'final a = TextStyle(fontSize: FontScale.caption);\n');
    });

    test('preserves CRLF line endings and everything but the edited parts', () {
      const source = "import 'package:flutter/material.dart';\r\n\r\n"
          'final a = const Icon(Icons.add,\r\n'
          '    size: 18);\r\n';
      final out = _run(source);
      expect(out.replaceAll('\r\n', ''), isNot(contains('\n')));
      expect(out, contains('size: IconScale.action);\r\n'));
      expect(out.split('\r\n').length, source.split('\r\n').length + 2); // blank line + import
    });

    test('part files get no import and name their root library', () {
      const part = "part of 'root.dart';\n"
          'final a = TextStyle(fontSize: 12);\n';
      final result = migrateSource(part, 'lib/presentation/foo/part.dart');
      expect(result.skipReason, isNull);
      expect(result.partRootUri, 'root.dart');
      expect(result.source, isNot(contains('import')));
      expect(result.source, contains('FontScale.caption'));
      final root = addImportOnly(
          "import 'dart:io';\n\npart 'part.dart';\n", 'lib/presentation/foo/root.dart');
      expect(root, contains('type_scale.dart'));
    });

    test('excludes first run, PDF, preview, template and generated paths', () {
      expect(isExcludedPath('lib/presentation/screens/a.dart'), isFalse);
      expect(isExcludedPath('lib/presentation/screens/first_run/a.dart'),
          isTrue);
      expect(isExcludedPath('lib/presentation/hr_picpos/payslip_pdf.dart'),
          isTrue);
      expect(isExcludedPath('lib/presentation/x/quick_sale_display_preview.dart'),
          isTrue);
      expect(isExcludedPath('lib/presentation/template_editor_picpos/a.dart'),
          isTrue);
      expect(isExcludedPath('lib/presentation/x/a.g.dart'), isTrue);
      expect(isExcludedPath('lib/core/design_system/type_scale.dart'), isTrue);
      expect(isExcludedPath('lib/presentation/dashboard_picpos/a.dart'),
          isFalse);
    });
  });
}
