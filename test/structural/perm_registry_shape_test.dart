// perm-registry batch 1: shape rules of the central registry.
//   * a matrix number appears once; keys are unique;
//   * `UNMAPPED.<n>` keys are sequential and carry no matrix data;
//   * a mapped key has the matrix format and its module/screen prefix;
//   * every entry has an Arabic and an English name;
//   * a legacy code and a constant name each appear once;
//   * the registry is frozen against test/structural/perm_registry_map.snapshot.txt.
// The package is not a root dependency in batch 1; imported by relative path.
// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../packages/picpos_permissions/lib/picpos_permissions.dart';

final _matrixRef = RegExp(r'^M(0[1-9]|[12]\d|3[0-2])\.\d{2}\.\d{2}$');
final _unmapped = RegExp(r'^UNMAPPED\.(\d+)$');

void main() {
  test('keys are unique and no matrix number is used twice', () {
    final keys = PermissionRegistry.all.map((e) => e.key).toList();
    expect(keys.toSet().length, keys.length);
    final mapped = PermissionRegistry.mapped.map((e) => e.key).toList();
    expect(mapped.toSet().length, mapped.length);
  });

  test('legacy code and dartName are unique', () {
    final codes = PermissionRegistry.all.map((e) => e.legacyCode).toList();
    expect(codes.toSet().length, codes.length);
    final names = PermissionRegistry.all
        .where((e) => e.dartName != null)
        .map((e) => '${e.ownerClass}.${e.dartName}')
        .toList();
    expect(names.toSet().length, names.length);
  });

  test('key format: matrix number or sequential UNMAPPED.<n>', () {
    final seq = <int>[];
    for (final e in PermissionRegistry.all) {
      final u = _unmapped.firstMatch(e.key);
      if (u != null) {
        seq.add(int.parse(u.group(1)!));
        expect(e.isMapped, isFalse);
        expect(e.module, isNull, reason: e.key);
        expect(e.confidence, isNot(MappingConfidence.exact), reason: e.key);
      } else {
        expect(_matrixRef.hasMatch(e.key), isTrue, reason: e.key);
        expect(e.confidence, MappingConfidence.exact, reason: e.key);
        expect(e.module, e.key.substring(0, 3));
        expect(e.screen, e.key.substring(0, 6));
        expect(e.screenNameAr, isNotEmpty);
        expect(e.actionNameAr, isNotEmpty);
      }
    }
    seq.sort();
    expect(seq, [for (var i = 1; i <= seq.length; i++) i]);
  });

  test('a suggested ref is a well-formed matrix number', () {
    for (final e in PermissionRegistry.all) {
      final s = e.suggestedRef;
      if (s != null) expect(_matrixRef.hasMatch(s), isTrue, reason: e.key);
      if (e.confidence == MappingConfidence.none) {
        expect(s, isNull, reason: e.key);
      }
    }
  });

  test('every code has an Arabic and an English name', () {
    final arabic = RegExp('[\u0600-\u06FF]');
    for (final e in PermissionRegistry.all) {
      expect(e.nameAr.trim(), isNotEmpty, reason: e.legacyCode);
      expect(arabic.hasMatch(e.nameAr), isTrue, reason: e.legacyCode);
      expect(e.nameEn.trim(), isNotEmpty, reason: e.legacyCode);
      expect(e.category, isNotEmpty, reason: e.legacyCode);
    }
  });

  test('allowedStates default to the three matrix states', () {
    for (final e in PermissionRegistry.all) {
      expect(e.allowedStates, PermissionEntry.allStates);
    }
  });

  test('frozen map of the 279 codes (snapshot)', () {
    final lines = File('test/structural/perm_registry_map.snapshot.txt')
        .readAsStringSync()
        .replaceAll('\r\n', '\n')
        .split('\n')
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();
    final current = [
      for (final e in PermissionRegistry.all)
        '${e.legacyCode}|${e.key}|${e.confidence.name}|${e.category}|'
            '${e.inMasterList}',
    ];
    expect(current.length, 279);
    expect(current, lines,
        reason: 'the legacy-code -> key map changed. Update the snapshot only '
            'with an explicit decision (tool/gen_perm_registry.dart).');
  });
}
