// د6: بيانات الربط الأردني (clientId/clientSecret الحقيقيان) لا تُكتب إلى
// `e_invoice_configs`. الحدود (نصّياً، على كود lib/):
//  1. الجدول يُكتب في ملف واحد: e_invoicing_dao.dart (الكاتب العام لكل المنصات).
//  2. كاتب الـDAO `saveEInvoiceConfig(` يُستدعى في lib/ من ملف واحد هو
//     drift_e_invoice_repository.dart (المستدعون الآخرون يمرّون بالمستودع).
//  3. داخل المستودع: كتلة `if (platform == kJoPlatform)` وترحيلُ القراءة كلاهما
//     يمرّر `kJoDbPlaceholder` للعمودين، ولا تصل قيمة الأردن إلى كاتب مصر.
//  4. وحدة jofotara/ لا تلمس الجدول ولا كاتبه.
//  5. `setEInvoiceSecret(` يُستدعى من المستودع والمخزن فقط.
// الاستثناءات المشروعة: مصر (`eta`) يكتب المعرّف في القاعدة كما كان (خارج نطاق
// هذه الدفعة)، وتعليقات الملفات لا تُحتسب.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _dao = 'lib/data/database/daos/e_invoicing_dao.dart';
const _repo = 'lib/data/repositories/drift_e_invoice_repository.dart';
const _store = 'lib/services/e_invoicing/jofotara/jo_credentials_store.dart';

/// أول سطر شيفرة في الكاتب العام (بعد كتلة الأردن).
const _genericMarker = "if (clientSecret != '********') {";

String _code(String s) => s
    .replaceAll('\r\n', '\n')
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

Map<String, String> _readLib() {
  final out = <String, String>{};
  for (final e in Directory('lib').listSync(recursive: true)) {
    if (e is! File || !e.path.endsWith('.dart') || e.path.endsWith('.g.dart')) continue;
    out[e.path.replaceAll('\\', '/')] = _code(e.readAsStringSync());
  }
  return out;
}

/// الكتلة بين بدايتين نصّيتين (أو null).
String? _between(String s, String from, String to) {
  final a = s.indexOf(from);
  if (a < 0) return null;
  final b = s.indexOf(to, a);
  return b < 0 ? null : s.substring(a, b);
}

List<String> violations(Map<String, String> files) {
  final v = <String>[];
  final writers = RegExp(r'EInvoiceConfigsCompanion|into\(\s*eInvoiceConfigs|update\(\s*eInvoiceConfigs|delete\(\s*eInvoiceConfigs');
  final daoSave = RegExp(r'(?:\b_?db|[dD]atabase|databaseProvider\)?)\s*\.saveEInvoiceConfig\(');
  for (final e in files.entries) {
    if (e.key != _dao && writers.hasMatch(e.value)) v.add('1: ${e.key} writes the table');
    if (e.key != _repo && daoSave.hasMatch(e.value)) v.add('2: ${e.key} calls the DAO writer');
    if (e.key.startsWith('lib/services/e_invoicing/jofotara/') &&
        RegExp(r'eInvoiceConfigs|saveEInvoiceConfig|e_invoice_configs').hasMatch(e.value)) {
      v.add('4: ${e.key} touches the configs table');
    }
    if (e.key != _repo && e.key != _store && e.key != 'lib/services/secure_storage_service.dart' &&
        e.value.contains('setEInvoiceSecret(')) {
      v.add('5: ${e.key} writes the secret directly');
    }
  }
  final repo = files[_repo];
  if (repo == null) return [...v, '3: repository missing'];
  final joSave = _between(repo, 'if (platform == kJoPlatform) {', _genericMarker);
  final joMigrate = _between(repo, 'Future<EInvoiceConfigData> _withJoCredentials', '@override');
  for (final entry in {'save': joSave, 'migration': joMigrate}.entries) {
    final b = entry.value;
    if (b == null) {
      v.add('3: Jordan ${entry.key} block not found');
      continue;
    }
    final call = _between(b, '_db.saveEInvoiceConfig(', ');');
    if (call == null ||
        !call.contains('clientId: kJoDbPlaceholder') ||
        !call.contains('clientSecret: kJoDbPlaceholder')) {
      v.add('3: Jordan ${entry.key} writes a real value to the DB');
    }
  }
  // الكاتب العام لا يُنادى للأردن: يسبقه رجوعٌ مبكر.
  final generic = repo.indexOf(_genericMarker);
  if (generic < 0 || repo.indexOf('if (platform == kJoPlatform) {', repo.indexOf('saveEInvoiceConfig({')) > generic) {
    v.add('3: generic writer reachable for Jordan');
  }
  return v;
}

void main() {
  final files = _readLib();

  test('لا ملف في lib يكتب clientId/clientSecret الأردنيين إلى e_invoice_configs', () {
    expect(files.containsKey(_dao) && files.containsKey(_repo) && files.containsKey(_store), isTrue);
    expect(violations(files), isEmpty);
  });

  test('طفرة: تمرير المعرّف الحقيقي في كتلة الأردن ⇒ الحارس يلتقطها', () {
    final m = Map<String, String>.of(files);
    m[_repo] = m[_repo]!.replaceFirst('clientId: kJoDbPlaceholder', 'clientId: id');
    expect(violations(m), isNotEmpty);
  });

  test('طفرة: ملف آخر يكتب الجدول أو يستدعي كاتب الـDAO ⇒ يلتقطها', () {
    final a = Map<String, String>.of(files)..['lib/x.dart'] = 'void f(){ db.saveEInvoiceConfig(); }';
    expect(violations(a), isNotEmpty);
    final b = Map<String, String>.of(files)..['lib/y.dart'] = 'x = EInvoiceConfigsCompanion(a);';
    expect(violations(b), isNotEmpty);
  });

  test('طفرة: وحدة jofotara تلمس الجدول ⇒ يلتقطها', () {
    final m = Map<String, String>.of(files)
      ..['lib/services/e_invoicing/jofotara/z.dart'] = 'final t = db.eInvoiceConfigs;';
    expect(violations(m), isNotEmpty);
  });
}
