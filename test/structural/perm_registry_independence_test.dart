// perm-registry batch 1: packages/picpos_permissions must stay standalone:
// SDK only, no import of lib/ (package:picpos_erp or a relative path into
// lib/), no other package, no dependencies in its pubspec.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _pkg = 'packages/picpos_permissions';

void main() {
  final dartFiles = Directory(_pkg)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('the package has Dart files', () {
    expect(dartFiles, isNotEmpty);
  });

  test('imports/exports are dart: or relative inside the package', () {
    final directive = RegExp(
        r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
        multiLine: true);
    for (final f in dartFiles) {
      final text = f.readAsStringSync();
      for (final m in directive.allMatches(text)) {
        final uri = m.group(1)!;
        // Only `dart:` or a relative path (no `package:`, no scheme).
        expect(uri.startsWith('dart:') || !uri.contains(':'), isTrue,
            reason: '${f.path}: $uri');
        if (!uri.startsWith('dart:')) {
          // A relative path must resolve inside the package directory.
          String norm(String p) => p.replaceAll('\\', '/').toLowerCase();
          final resolved = norm(f.absolute.parent.uri.resolve(uri).toFilePath());
          final root = norm(Directory(_pkg).absolute.uri.toFilePath());
          expect(resolved.startsWith(root), isTrue,
              reason: '${f.path}: $uri escapes the package');
        }
      }
    }
  });

  test('pubspec declares no dependencies', () {
    final text = File('$_pkg/pubspec.yaml').readAsStringSync();
    expect(RegExp(r'^dependencies:', multiLine: true).hasMatch(text), isFalse);
    expect(
        RegExp(r'^dev_dependencies:', multiLine: true).hasMatch(text), isFalse);
    expect(text.contains('flutter'), isFalse);
  });

  // Batch 2 (deliberate change): the package stays standalone (the three tests
  // above) and the ROOT now depends on it and imports it. Batch 3 wires the
  // server, phones and picpos_api_client (see below).
  test('root pubspec depends on the package by path (batch 2: wired)', () {
    final text = File('pubspec.yaml').readAsStringSync().replaceAll('\r\n', '\n');
    expect(
        RegExp(r'^  picpos_permissions:\n    path: packages/picpos_permissions$',
                multiLine: true)
            .hasMatch(text),
        isTrue);
  });

  test('root imports the package (the generator, via package:)', () {
    final hits = <String>[];
    for (final d in ['lib', 'tool', 'test']) {
      if (!Directory(d).existsSync()) continue;
      for (final f in Directory(d)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        if (f
            .readAsStringSync()
            .contains("import 'package:picpos_permissions/")) {
          hits.add(f.path.replaceAll('\\', '/'));
        }
      }
    }
    expect(hits, contains('tool/gen_permission_codes.dart'));
  });

  // Batch 3 (deliberate change): the cloud server, the three phone apps that
  // read permission codes and picpos_api_client depend on the package by path
  // (and import `Perm`). `mobile` (picpos_van, the rep app) holds no permission
  // code, so it must NOT take the dependency.
  const wired = {
    'server/pubspec.yaml': '../packages/picpos_permissions',
    'mobile_pos/pubspec.yaml': '../packages/picpos_permissions',
    'mobile_warehouse/pubspec.yaml': '../packages/picpos_permissions',
    'mobile_admin/pubspec.yaml': '../packages/picpos_permissions',
    'packages/picpos_api_client/pubspec.yaml': '../picpos_permissions',
  };
  wired.forEach((file, path) {
    test('$file depends on the package by path (batch 3)', () {
      final text = File(file).readAsStringSync().replaceAll('\r\n', '\n');
      expect(
          RegExp('^  picpos_permissions:\\n    path: ${RegExp.escape(path)}\$',
                  multiLine: true)
              .hasMatch(text),
          isTrue);
    });
  });

  test('the rep app (mobile) does not take the package: no codes in it', () {
    final text = File('mobile/pubspec.yaml').readAsStringSync();
    expect(text.contains('picpos_permissions'), isFalse);
  });
}