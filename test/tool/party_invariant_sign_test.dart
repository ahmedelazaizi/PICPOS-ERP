// DEFECT-105: INV-03 (رصيد الطرف مقابل أستاذه) يتحقق من الإشارة والقيمة بسماحية 0.001.
// قبل الإصلاح كان يقبل (b+g) فيمرّ رصيد عميل معكوس (-250.125 مقابل +250.125) ويمرّ مورد بإشارة العميل،
// وبسماحية 0.01 فيمرّ فرق 0.009. كل حالة «يجب أن تفشل» هنا كانت تمرّ في INV-03 القديم.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../tool/synthetic_db/sd_invariants.dart';

void main() {
  late Database db;
  setUp(() {
    db = sqlite3.openInMemory();
    db.execute('''
      CREATE TABLE parties (id INTEGER PRIMARY KEY, name TEXT, is_customer INTEGER, is_supplier INTEGER, balance REAL, account_id INTEGER, deleted_at INTEGER);
      CREATE TABLE journal_entries (id INTEGER PRIMARY KEY, is_posted INTEGER NOT NULL DEFAULT 1, is_deleted INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER);
      CREATE TABLE journal_entry_lines (id INTEGER PRIMARY KEY, entry_id INTEGER NOT NULL, account_id INTEGER NOT NULL, debit REAL NOT NULL DEFAULT 0, credit REAL NOT NULL DEFAULT 0);
    ''');
  });
  tearDown(() => db.dispose());

  // [debit]/[credit] على حساب الطرف الفرعي (account_id = id).
  void party(int id, double balance, {bool customer = false, bool supplier = false, double debit = 0, double credit = 0}) {
    db.execute('INSERT INTO parties (id, name, is_customer, is_supplier, balance, account_id) VALUES (?, ?, ?, ?, ?, ?)',
        [id, 'p$id', customer ? 1 : 0, supplier ? 1 : 0, balance, id]);
    db.execute('INSERT INTO journal_entries (id) VALUES (?)', [id]);
    db.execute('INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (?, ?, ?, ?)', [id, id, debit, credit]);
  }

  int bad() => partyBalanceMismatches(db).bad.length;

  test('عميل سليم: رصيد +250.125 مقابل مدين 250.125 يمرّ', () {
    party(1, 250.125, customer: true, debit: 250.125);
    expect(bad(), 0);
  });

  test('عميل معكوس: رصيد -250.125 مقابل مدين 250.125 يُلتقط (القديم كان يمرّره)', () {
    party(1, -250.125, customer: true, debit: 250.125);
    expect(bad(), 1);
  });

  test('البنية: INV-03 يقرأ من الدالة الواحدة ولا يعود إلى قبول (b+g)', () {
    final src = File('tool/synthetic_db/sd_invariants.dart').readAsStringSync();
    expect(src.contains("out.add(InvResult('INV-03'"), isTrue);
    expect(RegExp(r'partyBalanceMismatches\(db\)').allMatches(src).length, 1, reason: 'INV-03 يستدعيها');
    expect(src.contains('(b + g).abs() > _eps'), isFalse, reason: 'الصيغة القديمة المتسامحة بالإشارة');
  });

  test('مورد سليم: رصيد +4066.242 مقابل دائن 4066.242 (gl سالب) يمرّ', () {
    party(2, 4066.242, supplier: true, credit: 4066.242);
    expect(bad(), 0);
  });

  test('مورد بإشارة العميل: رصيد -4066.242 مقابل دائن 4066.242 يُلتقط', () {
    party(2, -4066.242, supplier: true, credit: 4066.242);
    expect(bad(), 1);
  });

  test('السماحية 0.001: فرق 0.001 يمرّ، وفرق 0.002 يُلتقط (القديم 0.01 يمرّر 0.009)', () {
    party(3, 100.001, customer: true, debit: 100.0);
    expect(bad(), 0);
    db.execute('UPDATE parties SET balance = 100.002 WHERE id = 3');
    expect(bad(), 1);
    db.execute('UPDATE parties SET balance = 100.009 WHERE id = 3');
    expect(bad(), 1, reason: 'فرق 0.009 كان يمرّ بسماحية 0.01');
  });

  test('رصيد صفر مقابل قيد غير صفري يُلتقط في الإشارتين', () {
    party(4, 0.0, customer: true, debit: 0.5);
    party(5, 0.0, supplier: true, credit: 0.5);
    expect(bad(), 2);
  });

  test('القيد المحذوف (is_deleted=1) لا يدخل مجموع الأستاذ', () {
    party(6, 0.0, customer: true, debit: 77.777);
    db.execute('UPDATE journal_entries SET is_deleted = 1 WHERE id = 6');
    expect(bad(), 0);
  });

  test('طرف مزدوج (عميل ومورد): الإشارة غير محدَّدة فتُقبل الاثنتان، والقيمة تُفحص، ويُعدّ في ambiguous', () {
    party(7, 10.0, customer: true, supplier: true, debit: 10.0);
    party(8, -10.0, customer: true, supplier: true, debit: 10.0);
    party(9, 11.0, customer: true, supplier: true, debit: 10.0);
    final m = partyBalanceMismatches(db);
    expect(m.ambiguous, 3);
    expect(m.bad.map((r) => r['id']).toList(), [9]);
  });
}
