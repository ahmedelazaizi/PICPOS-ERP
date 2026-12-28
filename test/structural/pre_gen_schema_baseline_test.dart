// حارس ما قبل توليد 202: أرقام خط الأساس (الفحص 3 في
// `.agents/qa/schema_202_design_v9.md` §4-أ).
//
// ⚠️ الأرقام هنا **يُحدَّث عمداً عند التوليد** (نافذة 202 وحدها):
//   165 صنفاً ← 180، و201 ← 202، و{201} ← {201, 202}.
// ثم نافذة 203 (27-12-2026، بإذن المالك، D:\qa\schema203\design.md §6):
//   180 ← 189 (خمسة جداول، ثم أربعة لمركز التقارير)، و202 ← 203،
//   و{201, 202} ← {201, 202, 203}.
// أي تغيير خارج النافذة = جدول أو رقم مخطط دخل بلا قرار، فيفشل هذا الاختبار
// برسالة صريحة. لا تُحدَّث الأرقام لإسكات الفشل.
//
// يقرأ نص المصدر فقط (لا قاعدة ولا `database.g.dart`).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// حُدِّث عمداً في نافذة توليد 202 (06-12-2026): 165 + 15 = 180.
// ثم في نافذة 203: 180 + 9 = 189.
const int kPreGenDriftTableClasses = 189;
// حُدِّث عمداً في نافذة توليد 202: 201 ← 202.
// ثم في نافذة 203: 202 ← 203.
const int kPreGenSchemaVersion = 203;
// حُدِّث عمداً في نافذة توليد 202: {201} ← {201, 202}.
// ثم في نافذة 203: ومعه 203.
const Set<int> kPreGenColumnsAddedAtKeys = {201, 202, 203};
// لا يتغير في النافذة: رفع الحد الأدنى موجة بروتوكول مستقلة (v8 §1 بند 2).
const int kPreGenClientMinSupported = 195;

const _tablesDir = 'lib/data/database/tables';
const _databaseFile = 'lib/data/database/database.dart';
const _limitFile = 'lib/data/database/schema_version_limit.dart';
const _gateFile = 'lib/services/api/client_schema_gate.dart';
const _hostKeysFile = 'lib/services/sync/host_owned_setting_keys.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

List<String> _tableClasses() {
  final re = RegExp(r'class (\w+) extends Table\b');
  final out = <String>[];
  final files = Directory(_tablesDir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final f in files) {
    final text = f.readAsStringSync().replaceAll('\r\n', '\n');
    out.addAll(re.allMatches(text).map((m) => m[1]!));
  }
  return out;
}

/// Names inside `@DriftDatabase(tables: [ ... ])`, comments stripped.
List<String> _registeredTables() {
  final text = _read(_databaseFile);
  final start = text.indexOf('@DriftDatabase(');
  expect(start, isNot(-1), reason: '@DriftDatabase not found');
  final open = text.indexOf('tables: [', start);
  final close = text.indexOf(']', open);
  expect(open, isNot(-1));
  final body = text
      .substring(open + 'tables: ['.length, close)
      .replaceAll(RegExp(r'//[^\n]*'), '');
  return RegExp(r'\b[A-Z]\w*\b').allMatches(body).map((m) => m[0]!).toList();
}

int _intConst(String path, RegExp re) {
  final m = re.firstMatch(_read(path));
  expect(m, isNotNull, reason: '$path: ${re.pattern} not found');
  return int.parse(m![1]!);
}

void main() {
  test('Drift table classes under tables/: $kPreGenDriftTableClasses '
      '(updated on purpose at generation)', () {
    final classes = _tableClasses();
    expect(classes.toSet().length, classes.length,
        reason: 'duplicate table class name');
    expect(classes.length, kPreGenDriftTableClasses,
        reason: 'a Drift table was added/removed outside the 203 window. '
            'Adding a table class needs build_runner: only the generation '
            'window may change this number (v9 §5).');
  });

  test('no table class outside lib/data/database/tables', () {
    final re = RegExp(r'^\s*class \w+ extends Table\b', multiLine: true);
    final strays = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/');
      if (!p.endsWith('.dart') || p.endsWith('.g.dart')) continue;
      if (p.startsWith('$_tablesDir/')) continue;
      if (re.hasMatch(f.readAsStringSync())) strays.add(p);
    }
    expect(strays, isEmpty);
  });

  test('@DriftDatabase registers exactly the table classes', () {
    final registered = _registeredTables();
    final classes = _tableClasses().toSet();
    expect(registered.toSet().length, registered.length,
        reason: 'a table registered twice');
    expect(registered.length, kPreGenDriftTableClasses);
    expect(registered.toSet().difference(classes), isEmpty,
        reason: 'registered name without a class');
    expect(classes.difference(registered.toSet()), isEmpty,
        reason: 'table class not registered in @DriftDatabase');
  });

  test('schemaVersion = kMaxSupportedSchemaVersion = $kPreGenSchemaVersion',
      () {
    final schema = _intConst(
        _databaseFile, RegExp(r'int get schemaVersion => (\d+);'));
    final maxSupported = _intConst(
        _limitFile, RegExp(r'const int kMaxSupportedSchemaVersion = (\d+);'));
    expect(schema, kPreGenSchemaVersion,
        reason: 'schema version moved outside the generation window');
    expect(maxSupported, schema,
        reason: 'kMaxSupportedSchemaVersion must equal schemaVersion');
  });

  test('columnsAddedAt keys = $kPreGenColumnsAddedAtKeys and '
      'minSupported = $kPreGenClientMinSupported', () {
    final text = _read(_gateFile);
    final start = text.indexOf('columnsAddedAt = {');
    expect(start, isNot(-1));
    final keys = RegExp(r'^\s{4}(\d{3}): \{', multiLine: true)
        .allMatches(text.substring(start))
        .map((m) => int.parse(m[1]!))
        .toSet();
    expect(keys, kPreGenColumnsAddedAtKeys);
    final minSupported = _intConst(
        _gateFile, RegExp(r'static const int minSupported = (\d+);'));
    expect(minSupported, kPreGenClientMinSupported,
        reason: 'raising minSupported is a separate protocol wave, not part '
            'of the generation (v8 §1 item 2)');
  });

  test('system_profile is never a host-owned key (v8 §2-أ)', () {
    final text = _read(_hostKeysFile);
    final start = text.indexOf('kHostOwnedSettingKeys = <String>[');
    expect(start, isNot(-1));
    final list = text.substring(start, text.indexOf('];', start));
    expect(list.contains('system_profile'), isFalse,
        reason: 'kHostOwnedSettingKeys blocks the downward sync; '
            'system_profile must reach the branches. Register it in '
            'isEditionConfigSettingKey.');
  });

  test('once system_profile exists in lib/, it is an edition-config key', () {
    final users = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/');
      if (!p.endsWith('.dart') || p.endsWith('.g.dart')) continue;
      if (f.readAsStringSync().contains("'system_profile'")) users.add(p);
    }
    if (users.isEmpty) return; // the profile wave has not landed yet.
    final text = _read(_hostKeysFile);
    final fn = text.substring(text.indexOf('bool isEditionConfigSettingKey('));
    final body = fn.substring(0, fn.indexOf(';') + 1);
    final hasLiteral = body.contains("'system_profile'");
    final hasConst = RegExp(r'kSystemProfile\w*').hasMatch(body);
    expect(hasLiteral || hasConst, isTrue,
        reason: 'system_profile is used in $users but is not registered in '
            'isEditionConfigSettingKey (clients could write it)');
  });
}
