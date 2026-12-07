// Perm-unification batch 3: "no permission-code literal outside the registry".
//
// A permission code must be written ONCE (the registry in
// packages/picpos_permissions); everywhere else it is a reference:
// `PermissionCodes.x` in lib/, `Perm.x` (package picpos_permissions) in the
// cloud server, the phone apps, picpos_api_client and tool/.
//
// This guard scans lib/, server/, mobile*/, packages/picpos_api_client/ and
// tool/ (not their test folders: tests are batch 3's optional follow-up) and
// fails on every quoted value that equals one of the registry codes, except:
//   * [_kExemptFiles]  historical files that must keep the old values, and
//   * [_kHomonyms]     files holding a quoted value that is NOT a permission
//                      (audit action, movement category, enum text ...).
// Comments are ignored, and so is a code quoted inside a longer string (SQL).
//
// RATCHET: the ceiling [kMaxLiteralHits] equals the sum of the homonym counts
// measured after the batch-3 conversion. It only goes DOWN. Raising it (or
// adding an exemption) is a decision, not a fix: record the reason next to the
// entry and in the batch report. A stale entry (count lower than listed) also
// fails so the list stays exact.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// Files that keep literal codes on purpose (reason per file).
const Map<String, String> _kExemptFiles = {
  // ── Historical: run on data from BEFORE any code unification (risk kh-9) ──
  'lib/data/database/migrations/epoch_3_v119_v133.dart':
      'historical migrations v119-v133 grant by code on pre-unification data',
  'lib/data/database/database_seeder_permissions_v77.dart':
      'seed bound to schema version v77: keeps the values it seeded then',
  'lib/core/permissions/role_grant_matrix_v201.dart':
      'v201 grant sets used by the schema_v201 migration: historical values',
  // ── Seeds that duplicate masterList: file_size_ratchet forbids growth and
  // `PermissionCodes.x` is longer than the quoted code (measured +3379 and
  // +645 bytes over the baseline). They go away when the seed is derived from
  // the registry; the baseline must not be raised for them.
  'lib/data/database/database_seeder_permissions.dart':
      'seed list (399 codes): converting grows the file past its ratchet size',
  'lib/data/database/database_seeder_postgres.dart':
      'PG role seed (70 codes): converting grows the file past its ratchet size',
  // ── Registry layer in lib/core/permissions, hand-maintained today. They are
  // the "definition files" of permission_enforcement_coverage_test and
  // tool/permission_audit.dart / picpos_permission_baseline_test read their
  // TEXT, so converting them is a batch-2 section-7 follow-up (derive from the
  // registry), not a mechanical replacement.
  'lib/core/permissions/role_grant_matrix.dart':
      'default role grants (hand-kept; derive from registry: batch-2 sec. 7)',
  'lib/core/permissions/permission_categories.dart':
      'display groups (hand-kept; derive from registry: batch-2 sec. 7)',
  'lib/core/permissions/web_table_policy.dart':
      'web table read policy: definition file of the coverage test',
  'lib/core/permissions/permission_enforcement_registry.dart':
      'knownUnenforced: hand-kept registry, read as text by the audit tooling',
  'lib/core/permissions/screen_access_resolver.dart':
      'screen-opening groups: definition file of the coverage test',
  'lib/core/permissions/financial_figures_access.dart':
      'financial-figure code groups: definition file',
  'lib/core/permissions/permission_master_entries_v201.dart':
      'v201 unenforced set: definition file of the coverage test',
  'lib/core/permissions/warehouse_permission_codes.dart':
      'DEFINES the warehouse-mobile constants (the value lives here)',
  'lib/core/permissions/fiscal_permission_codes.dart':
      'DEFINES the fiscal constants (the value lives here)',
  'lib/core/permissions/mirror_permission_codes.dart':
      'DEFINES the mirror constant (the value lives here)',
};

/// Files holding quoted values that equal a code but are NOT permissions.
/// path -> (allowed hits, reason).
const Map<String, (int, String)> _kHomonyms = {
  'lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart':
      (17, 'audit-action names of activity_logs.action (filters + labels)'),
  'lib/presentation/activity_log_picpos/screens/activity_log_items_picpos.dart':
      (1, 'audit-action name in a switch (pos_discount)'),
  'lib/presentation/widgets/activity_timeline.dart':
      (2, 'audit-action names in switches (pos_discount)'),
  'lib/services/customer_refund_service.dart':
      (2, 'safe_transactions.category value and entityType, not a permission'),
  'lib/services/logging/log_financial.dart':
      (1, 'audit action fiscal_year_close written to activity_logs'),
  'lib/services/logging/log_inventory.dart':
      (1, 'audit action stock_audit written to activity_logs'),
  'lib/data/database/daos/treasury_reports_dao.dart':
      (1, 'safe_transactions.category value customer_refund'),
  'lib/data/database/daos/sod_matrix_dao.dart':
      (1, 'sod_conflicts seed row (own vocabulary: p1 create_journal is no '
          'code); stored text, migrated by UPDATE in batch 4'),
};

/// Must equal the sum of [_kHomonyms] counts. Lower it, never raise it.
const int kMaxLiteralHits = 26;
const _roots = [
  'lib',
  'server',
  'mobile',
  'mobile_pos',
  'mobile_warehouse',
  'mobile_admin',
  'packages/picpos_api_client',
  'tool',
];

const _skipDirs = {
  '.dart_tool',
  'build',
  'android',
  'ios',
  'windows',
  'linux',
  'macos',
  'node_modules',
};

/// Test folders of the sub-projects (tool/ is scanned whole).
const _testDirs = {'test', 'integration_test'};

bool _generated(String rel, String head) =>
    rel.endsWith('.g.dart') ||
    rel == 'lib/core/permissions/permission_codes.dart' ||
    head.contains('GENERATED CODE');

Map<String, int> _scan() {
  final codes = PermissionRegistry.legacyCodes;
  final out = <String, int>{};
  for (final root in _roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    _walk(dir, root, codes, out);
  }
  return out;
}

void _walk(Directory dir, String root, Set<String> codes, Map<String, int> out) {
  for (final e in dir.listSync(followLinks: false)) {
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (e is Directory) {
      if (_skipDirs.contains(name) || name.startsWith('.')) continue;
      if (root != 'tool' && root != 'lib' && _testDirs.contains(name)) continue;
      _walk(e, root, codes, out);
    } else if (e is File && name.endsWith('.dart')) {
      final rel = e.path.replaceAll('\\', '/');
      final text = e.readAsStringSync();
      if (_generated(rel, text.length > 2048 ? text.substring(0, 2048) : text)) {
        continue;
      }
      final n = _DartStrings(text).simpleLiterals().where(codes.contains).length;
      if (n > 0) out[rel] = n;
    }
  }
}

/// Minimal Dart lexer: finds the string literals of a source text (skipping
/// comments) and returns the value of those without interpolation. A code
/// quoted INSIDE a longer string (SQL text, a message) is not a literal.
class _DartStrings {
  _DartStrings(this.s);
  final String s;
  final List<String> _values = [];

  List<String> simpleLiterals() {
    _code(0, false);
    return _values;
  }

  bool _isIdent(String c) => RegExp(r'[A-Za-z0-9_$]').hasMatch(c);

  int _code(int start, bool inInterpolation) {
    var i = start;
    var depth = 0;
    final n = s.length;
    while (i < n) {
      final c = s[i];
      if (s.startsWith('//', i)) {
        final j = s.indexOf('\n', i);
        i = j < 0 ? n : j;
        continue;
      }
      if (s.startsWith('/*', i)) {
        var d = 1;
        i += 2;
        while (i < n && d > 0) {
          if (s.startsWith('/*', i)) {
            d++;
            i += 2;
          } else if (s.startsWith('*/', i)) {
            d--;
            i += 2;
          } else {
            i++;
          }
        }
        continue;
      }
      final rawStart = c == 'r' &&
          i + 1 < n &&
          (s[i + 1] == "'" || s[i + 1] == '"') &&
          !(i > 0 && _isIdent(s[i - 1]));
      if (c == "'" || c == '"' || rawStart) {
        i = _string(i);
        continue;
      }
      if (inInterpolation) {
        if (c == '{') {
          depth++;
        } else if (c == '}') {
          if (depth == 0) return i + 1;
          depth--;
        }
      }
      i++;
    }
    return i;
  }

  int _string(int start) {
    final n = s.length;
    var i = start;
    var raw = false;
    if (s[i] == 'r') {
      raw = true;
      i++;
    }
    final q = s[i];
    final triple = s.startsWith(q * 3, i);
    i += triple ? 3 : 1;
    var simple = true;
    final buf = StringBuffer();
    while (i < n) {
      final c = s[i];
      if (!raw && c == r'\') {
        simple = false; // an escape: never a plain code
        i += 2;
        continue;
      }
      if (triple) {
        if (s.startsWith(q * 3, i)) {
          i += 3;
          break;
        }
      } else {
        if (c == q) {
          i++;
          break;
        }
        if (c == '\n') break; // unterminated: bail out
      }
      if (!raw && c == r'$') {
        simple = false;
        if (s.startsWith(r'${', i)) {
          i = _code(i + 2, true);
          continue;
        }
        final m = RegExp(r'\$[A-Za-z_]\w*').matchAsPrefix(s, i);
        if (m != null) {
          i = m.end;
          continue;
        }
      }
      buf.write(c);
      i++;
    }
    if (simple) _values.add(buf.toString());
    return i;
  }
}
void main() {
  final found = _scan();

  test('the registry still has the 279 codes this guard matches', () {
    expect(PermissionRegistry.legacyCodes.length, 279);
  });

  test('no permission-code literal outside the documented lists', () {
    final problems = <String>[];
    found.forEach((file, n) {
      if (_kExemptFiles.containsKey(file)) return;
      final allowed = _kHomonyms[file]?.$1 ?? 0;
      if (n > allowed) {
        problems.add('$file: $n literal code(s), allowed $allowed -> use '
            'PermissionCodes.x (lib/) or Perm.x (package picpos_permissions)');
      }
    });
    expect(problems, isEmpty, reason: '\n${problems.join('\n')}');
  });

  test('every exemption / homonym entry is exact (no stale entry)', () {
    final problems = <String>[];
    _kHomonyms.forEach((file, v) {
      final n = found[file] ?? 0;
      if (n != v.$1) problems.add('$file: lists ${v.$1}, found $n');
      if (v.$2.trim().length < 8) problems.add('$file: reason missing');
    });
    _kExemptFiles.forEach((file, reason) {
      if (!File(file).existsSync()) problems.add('$file: exempt file missing');
      if ((found[file] ?? 0) == 0) {
        problems.add('$file: exempt but holds no literal any more: drop it');
      }
      if (reason.trim().length < 8) problems.add('$file: reason missing');
    });
    expect(problems, isEmpty, reason: '\n${problems.join('\n')}');
  });

  test('total literal hits (outside exemptions) stay under the ceiling', () {
    var total = 0;
    found.forEach((file, n) {
      if (!_kExemptFiles.containsKey(file)) total += n;
    });
    expect(total, lessThanOrEqualTo(kMaxLiteralHits),
        reason: 'ceiling only goes down; see the header of this file');
  });

  test('the ceiling equals the sum of the homonym counts', () {
    final sum = _kHomonyms.values.fold<int>(0, (a, v) => a + v.$1);
    expect(kMaxLiteralHits, sum);
  });
}
