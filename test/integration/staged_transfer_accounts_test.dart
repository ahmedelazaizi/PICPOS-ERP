// Staged-transfer accounts out of the box (owner decision 2026-11): `inventory`
// and `goods_in_transit` («بضاعة بالطريق») are mapped on a fresh database, and
// the idempotent startup step ensureStagedTransferAccounts() repairs a database
// where they are missing without ever remapping or duplicating.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/wh_mobile_docs_schema.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_desk_transfers.dart';

import '../helpers/wh_api_harness.dart';

const _gitName = 'بضاعة بالطريق';

Future<int> _globalMappings(AppDatabase db, String purpose) async =>
    (await (db.select(db.accountMappings)..where((m) => m.purpose.equals(purpose))).get()).length;

Future<int> _gitNamed(AppDatabase db) async =>
    (await (db.select(db.accounts)..where((a) => a.name.equals(_gitName))).get()).length;

/// Simulates an install where the account and both mappings are missing.
Future<void> _unbind(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await (db.delete(db.accountMappings)
        ..where((m) => m.purpose.isIn(['goods_in_transit', 'inventory'])))
      .go();
  await (db.delete(db.accounts)..where((a) => a.name.equals(_gitName))).go();
  await db.customStatement('PRAGMA foreign_keys = ON');
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test('fresh database: goods_in_transit is a dedicated current asset next to inventory, both mapped', () async {
    final git = await db.getAccountByPurpose('goods_in_transit');
    final inv = await db.getAccountByPurpose('inventory');
    expect(git, isNotNull);
    expect(git!.name, _gitName);
    expect(git.accountType, 'asset');
    expect(git.accountNature, 'detail');
    expect(git.normalBalance, 'debit');
    expect(git.code, '1138');
    expect(inv!.code, '1136');
    expect(git.parentId, inv.parentId, reason: 'next to the inventory account (113)');
    expect(await _globalMappings(db, 'goods_in_transit'), 1);
    expect(await _globalMappings(db, 'inventory'), 1);
    expect(await _gitNamed(db), 1);
  });

  test('missing on an existing install: created once, second run is a no-op', () async {
    await _unbind(db);
    expect(await _gitNamed(db), 0);
    final accountsBefore = (await db.select(db.accounts).get()).length;

    final first = await db.ensureStagedTransferAccounts();
    expect(first, hasLength(3), reason: first.join(' | '));
    expect(first.where((m) => m.startsWith('created account 1138')), hasLength(1));
    final git = await db.getAccountByPurpose('goods_in_transit');
    expect(git!.name, _gitName);
    expect(git.code, '1138');
    expect((await db.getAccountByPurpose('inventory'))!.code, '1136');
    expect((await db.select(db.accounts).get()).length, accountsBefore + 1);

    final second = await db.ensureStagedTransferAccounts();
    expect(second, isEmpty);
    expect((await db.select(db.accounts).get()).length, accountsBefore + 1);
    expect(await _globalMappings(db, 'goods_in_transit'), 1);
    expect(await _globalMappings(db, 'inventory'), 1);
  });

  test('an already mapped purpose is never remapped and no account is created', () async {
    await _unbind(db);
    final cash = (await db.getAccountByCode('1111'))!;
    final finished = (await db.getAccountByCode('1134'))!;
    await db.setAccountMapping('goods_in_transit', cash.id);
    await db.setAccountMapping('inventory', finished.id);
    final accountsBefore = (await db.select(db.accounts).get()).length;

    expect(await db.ensureStagedTransferAccounts(), isEmpty);

    expect((await db.getAccountByPurpose('goods_in_transit'))!.id, cash.id);
    expect((await db.getAccountByPurpose('inventory'))!.id, finished.id);
    expect((await db.select(db.accounts).get()).length, accountsBefore);
    expect(await _gitNamed(db), 0);
  });

  test('an existing «بضاعة بالطريق» account is reused, not duplicated', () async {
    final git = (await db.getAccountByPurpose('goods_in_transit'))!;
    await db.customStatement('DELETE FROM account_mappings WHERE purpose = ?', ['goods_in_transit']);

    final did = await db.ensureStagedTransferAccounts();
    expect(did, hasLength(1), reason: did.join(' | '));
    expect(did.single, startsWith('mapped goods_in_transit'));
    expect((await db.getAccountByPurpose('goods_in_transit'))!.id, git.id);
    expect(await _gitNamed(db), 1);
  });

  test('code 1138 taken by another account: the new account takes the next free code', () async {
    await _unbind(db);
    await db.customStatement(
        "INSERT INTO accounts (code, name, account_type, account_nature, normal_balance, level, balance, is_system, is_active, is_hidden_from_entries) "
        "VALUES ('1138', 'حساب آخر', 'asset', 'detail', 'debit', 4, 0, FALSE, TRUE, FALSE)");
    await db.ensureStagedTransferAccounts();
    final git = (await db.getAccountByPurpose('goods_in_transit'))!;
    expect(git.name, _gitName);
    // WP3b: 1139 is now the semi-finished inventory account, so the next free code is 1140.
    expect(git.code, '1140');
    expect(await db.getAccountByCode('1138').then((a) => a!.name), 'حساب آخر');
  });

  test('startup wiring: runBeforeOpen calls ensureStagedTransferAccounts after syncDefaultAccounts', () {
    final lines = File('lib/data/database/database_startup.dart').readAsLinesSync();
    final sync = lines.indexWhere((l) => l.contains('accountingDao.syncDefaultAccounts()') && !l.trimLeft().startsWith('//'));
    final call = lines.indexWhere((l) => l.contains('ensureStagedTransferAccounts()') && !l.trimLeft().startsWith('//'));
    expect(sync, isNonNegative);
    expect(call, greaterThan(sync));
  });

  group('remap of the auto-default 1134 mapping', () {
    const autoDesc = 'Default mapping for goods_in_transit';
    Future<void> legacy(String desc) async {
      final fin = (await db.getAccountByCode('1134'))!;
      await db.customStatement('DELETE FROM account_mappings WHERE purpose = ?', ['goods_in_transit']);
      await db.customStatement(
          'INSERT INTO account_mappings (purpose, account_id, description) VALUES (?, ?, ?)',
          ['goods_in_transit', fin.id, desc]);
    }

    test('auto 1134 mapping, no transfers: remapped once, second run no-op', () async {
      await legacy(autoDesc);
      final did = await db.ensureStagedTransferAccounts();
      expect(did.where((m) => m.startsWith('remapped goods_in_transit 1134 -> 1138')), hasLength(1),
          reason: did.join(' | '));
      final git = (await db.getAccountByPurpose('goods_in_transit'))!;
      expect(git.code, '1138');
      expect(git.name, _gitName);
      expect(await _globalMappings(db, 'goods_in_transit'), 1);
      final accountsAfter = (await db.select(db.accounts).get()).length;
      expect(await db.ensureStagedTransferAccounts(), isEmpty);
      expect((await db.getAccountByPurpose('goods_in_transit'))!.id, git.id);
      expect((await db.select(db.accounts).get()).length, accountsAfter);
    });

    test('user-edited description or account is never touched', () async {
      await legacy('my own mapping');
      final fin = (await db.getAccountByCode('1134'))!;
      final r1 = await db.ensureStagedTransferAccounts();
      expect((await db.getAccountByPurpose('goods_in_transit'))!.id, fin.id);
      expect(r1.single, contains('edited by the user'));

      final cash = (await db.getAccountByCode('1111'))!;
      await db.setAccountMapping('goods_in_transit', cash.id);
      expect(await db.ensureStagedTransferAccounts(), isEmpty);
      expect((await db.getAccountByPurpose('goods_in_transit'))!.id, cash.id);
    });

    test('auto mapping but a dispatched transfer exists: untouched', () async {
      await legacy(autoDesc);
      final fin = (await db.getAccountByCode('1134'))!;
      await db.ensureWhMobileDocsSchema();
      await db.customStatement(
          "INSERT INTO wh_mobile_docs (global_id, kind, state, warehouse_id, created_by, created_at, updated_at) "
          "VALUES ('t-1', 'transfer', 'in_transit', 1, 1, 0, 0)");
      final did = await db.ensureStagedTransferAccounts();
      expect(did.single, contains('reached in_transit'));
      expect((await db.getAccountByPurpose('goods_in_transit'))!.id, fin.id);
    });

    test('auto mapping but a staged-transfer journal line hit 1134: untouched', () async {
      await legacy(autoDesc);
      final fin = (await db.getAccountByCode('1134'))!;
      final inv = (await db.getAccountByPurpose('inventory'))!;
      await db.createJournalEntry(
        description: 'legacy out',
        date: DateTime.now(),
        lines: [
          JournalLine(accountId: fin.id, debit: 5),
          JournalLine(accountId: inv.id, credit: 5),
        ],
        referenceType: 'wh_transfer_out',
        referenceId: 1,
        isAutoPosted: true,
      );
      final did = await db.ensureStagedTransferAccounts();
      expect(did.single, contains('already posted to 1134'));
      expect((await db.getAccountByPurpose('goods_in_transit'))!.id, fin.id);
    });

    test('fresh database: nothing to do', () async {
      expect(await db.ensureStagedTransferAccounts(), isEmpty);
      expect((await db.getAccountByPurpose('goods_in_transit'))!.code, '1138');
    });
  });
  group('lifecycle on a fresh database without manual mapping', () {
    late WhHarness h;
    setUp(() async => h = await WhHarness.create());
    tearDown(() => h.dispose());

    test('request -> approve -> dispatch -> receive posts balanced journal entries', () async {
      final flow = WhDeskTransfers(h.db);
      final rice = await h.product('RICE');
      await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
      var seq = 0;
      Future<void> act(int user, String action, [Map<String, Object?> body = const {}]) =>
          flow.act(user, 'desk-1', 'acct-key-${seq++}', 'acct-transfer-0001', action, body);

      await flow.create(h.keeper, 'desk-1', 'acct-key-create', {
        'globalId': 'acct-transfer-0001',
        'fromWarehouseId': h.a1,
        'toWarehouseId': h.a2,
        'lines': [
          {'lineGlobalId': 'aline-acct-0001', 'productId': rice, 'quantity': '10'},
        ],
      });
      await act(h.supervisor, 'approve');
      await act(h.keeper, 'dispatch');
      await act(h.supervisor2, 'receive', {
        'lines': [
          {'lineGlobalId': 'aline-acct-0001', 'received': '10', 'damaged': '0'},
        ],
      });

      final git = (await h.db.getAccountByPurpose('goods_in_transit'))!;
      final inv = (await h.db.getAccountByPurpose('inventory'))!;
      expect(git.name, _gitName);
      final rows = await h.db.customSelect(
          "SELECT je.reference_type AS t, jl.account_id AS a, jl.debit AS d, jl.credit AS c "
          "FROM journal_entries je JOIN journal_entry_lines jl ON jl.entry_id = je.id "
          "WHERE je.reference_type LIKE 'wh_transfer%' ORDER BY je.id, jl.id").get();
      expect(rows.map((r) => r.data['t']).toSet(), {'wh_transfer_out', 'wh_transfer_in'});
      final debit = rows.fold<double>(0, (s, r) => s + (r.data['d'] as num).toDouble());
      final credit = rows.fold<double>(0, (s, r) => s + (r.data['c'] as num).toDouble());
      expect(debit, closeTo(200, 1e-6), reason: 'out 100 + in 100');
      expect(debit, closeTo(credit, 1e-9));
      double net(int id) => rows
          .where((r) => r.data['a'] == id)
          .fold<double>(0, (s, r) => s + (r.data['d'] as num).toDouble() - (r.data['c'] as num).toDouble());
      expect(net(git.id), closeTo(0, 1e-9), reason: 'goods in transit cleared');
      expect(net(inv.id), closeTo(0, 1e-9), reason: 'inventory out and back in');
      expect(rows.where((r) => r.data['a'] == git.id), hasLength(2));
      expect(await h.stock(rice, h.a2), 10);
    });
  });
}
