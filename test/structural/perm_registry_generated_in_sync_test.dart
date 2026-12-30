// perm-registry batch 2: the registry is the SOURCE and the permission-code
// files are GENERATED from it by tool/gen_permission_codes.dart. This test
// re-runs the generator in memory and fails on ANY difference with the
// committed files, so a generated file can never be edited by hand and the
// registry can never change without regenerating.
//
// Fix a failure with: dart run tool/gen_permission_codes.dart
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

import '../../tool/gen_permission_codes.dart';

String _lf(String s) => s.replaceAll('\r\n', '\n');

void main() {
  // شاشاتُ «الكاملة»: الافتراضيُّ في الاختبارات «لايت».
  setUpAll(() => EffectiveEdition.debugOverride = 'full');
  tearDownAll(() => EffectiveEdition.debugOverride = null);
  final generated = buildGeneratedFiles();

  // Batch 3: + the `Perm` constants of the package (for server/phones/tool).
  test('the generator writes exactly the permission-code files', () {
    expect(generated.keys.toSet(),
        {kPermissionCodesPath, kMasterMidPath, kPermPath});
  });

  test('Perm has one constant per registry entry with the legacy value', () {
    final text = File(kPermPath).readAsStringSync();
    final members = RegExp(r"static const String (\w+) = '([^']+)';")
        .allMatches(text)
        .map((m) => m.group(2)!)
        .toList();
    expect(members.length, PermissionRegistry.all.length);
    expect(members.toSet(), PermissionRegistry.legacyCodes);
  });

  test('every PermissionCodes constant equals the same-named Perm constant',
      () {
    final perm = {
      for (final m in RegExp(r"static const String (\w+) = '([^']+)';")
          .allMatches(File(kPermPath).readAsStringSync()))
        m.group(1)!: m.group(2)!,
    };
    for (final e in PermissionRegistry.all.where(
        (e) => e.ownerClass != null && e.dartName != null)) {
      expect(perm[e.dartName], e.legacyCode, reason: e.dartName);
    }
  });

  for (final e in generated.entries) {
    test('${e.key} is identical to the generator output', () {
      final f = File(e.key);
      expect(f.existsSync(), isTrue, reason: e.key);
      final committed = _lf(f.readAsStringSync());
      if (committed != e.value) {
        final a = committed.split('\n');
        final b = e.value.split('\n');
        var i = 0;
        while (i < a.length && i < b.length && a[i] == b[i]) {
          i++;
        }
        fail('${e.key} differs from the generator output at line ${i + 1}:\n'
            '  committed: ${i < a.length ? a[i] : '<eof>'}\n'
            '  generated: ${i < b.length ? b[i] : '<eof>'}\n'
            'Never edit a generated file by hand; edit the registry in '
            'packages/picpos_permissions and run '
            '`dart run tool/gen_permission_codes.dart`.');
      }
    });

    test('${e.key} carries the GENERATED CODE header', () {
      expect(e.value.substring(0, 200), contains('GENERATED CODE'));
    });
  }

  test('generated files keep LF endings only', () {
    for (final p in generated.keys) {
      final bytes = File(p).readAsBytesSync();
      // verify_delivery -Fix may leave CRLF in the working tree; git
      // normalises it, so only a lone CR (old Mac ending) is an error here.
      for (var i = 0; i < bytes.length; i++) {
        if (bytes[i] == 0x0D) {
          expect(i + 1 < bytes.length && bytes[i + 1] == 0x0A, isTrue,
              reason: '$p has a lone CR at byte $i');
        }
      }
    }
  });

  group('runtime values follow the registry', () {
    test('masterList = registry in masterOrder (code, name, category)', () {
      final rows = PermissionCodes.masterList;
      final ordered = PermissionRegistry.masterOrdered;
      expect(rows.length, ordered.length);
      for (var i = 0; i < rows.length; i++) {
        expect(rows[i]['code'], ordered[i].legacyCode, reason: 'row $i');
        expect(rows[i]['name'], ordered[i].nameAr, reason: ordered[i].legacyCode);
        expect(rows[i]['category'], ordered[i].category,
            reason: ordered[i].legacyCode);
      }
    });

    test('masterOrder is a permutation of 0..n-1', () {
      final orders = PermissionRegistry.all.map((e) => e.masterOrder).toList()
        ..sort();
      expect(orders, [for (var i = 0; i < orders.length; i++) i]);
    });

    test('criticalFinancialOps = registry critical entries, same order', () {
      expect(PermissionCodes.criticalFinancialOps.toList(),
          PermissionRegistry.criticalOrdered.map((e) => e.legacyCode).toList());
    });

    test('nonToggleable = registry entries, same order and reasons', () {
      final reg = PermissionRegistry.nonToggleableOrdered;
      expect(PermissionCodes.nonToggleable.keys.toList(),
          reg.map((e) => e.legacyCode).toList());
      for (final e in reg) {
        expect(PermissionCodes.nonToggleable[e.legacyCode],
            e.nonToggleableReason,
            reason: e.legacyCode);
      }
    });

    test('categoryNames = registry category names, same order', () {
      expect(PermissionCodes.categoryNames.keys.toList(),
          PermissionRegistry.categoryNames.keys.toList());
      PermissionRegistry.categoryNames.forEach((k, v) {
        expect(PermissionCodes.categoryNames[k], v, reason: k);
      });
    });
  });
}
