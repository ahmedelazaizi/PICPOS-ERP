import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/client_invoice_number.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('DEFECT-362: newly seeded main branch uses its id', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final branch = (await db.getBranches()).single;
    expect(branch.code, 'B${branch.id}');
  });

  test('default branch codes derive ASCII only and preserve supplied codes', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final cases = <(String, String?, String?)>[
      ('الفرع الرئيسي', null, null),
      ('Main Branch', null, 'MAI'),
      ('A-branch', null, null),
      ('Aعbranch', '', null),
      ('   ', null, null),
      ('Arabic', 'ABC', 'ABC'),
      ('Arabic', 'رمز', 'رمز'),
    ];
    for (final (name, code, expected) in cases) {
      final id = await db.createBranch(name: name, code: code);
      final branch = (await db.getBranchById(id))!;
      expect(branch.code, expected ?? 'B$id', reason: name);
    }
  });

  test('cashier number with safe branch prefix begins with Latin letter', () {
    final number = stampClientInvoiceNumber('POS', branchCode: 'B1', terminalId: 1);
    expect(number, 'B1-T1-POS');
    expect(number, matches(RegExp(r'^[A-Za-z]')));
  });

  test('reseeding never replaces an existing nonempty branch code', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final branch = (await db.getBranches()).single;
    for (final code in ['ABC', 'رمز']) {
      await db.updateBranch(branch.copyWith(code: Value(code)));
      await db.seedDefaultBranchAndWarehouse();
      expect((await db.getBranchById(branch.id))!.code, code);
    }
  });

  test('PostgreSQL backfill validates derived prefix and preserves existing codes', () {
    final source = File('lib/data/database/database_pg_sync_infra.dart').readAsStringSync();
    final backfill = source.substring(source.indexOf('// ── Step 1c'), source.indexOf('// ── Step 1d'));
    expect(backfill, contains(r"~ '^[A-Z0-9]{1,3}$'"));
    expect(backfill, contains("WHERE code IS NULL OR code = ''"));
    expect(backfill, contains("'B' || id"));
  });
}
