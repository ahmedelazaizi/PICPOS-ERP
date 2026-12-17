import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';

const _allowedRowKeys = {
  'key', 'type', 'at', 'branchId', 'user', 'ref', 'amount', 'status', 'note', //
};

/// The contract's payload rules, shared by the real check and its mutations.
void _expectContractShape(Map payload, {List<String> secrets = const []}) {
  expect(payload.keys.toSet().difference({'kind', 'scope', 'asOf'}), {'limit', 'rows'});
  final rows = (payload['rows'] as List).cast<Map>();
  expect(rows.length, lessThanOrEqualTo(50));
  final keys = <Object?>{};
  for (final row in rows) {
    expect(row.keys.toSet().difference(_allowedRowKeys), isEmpty);
    expect(keys.add(row['key']), isTrue, reason: 'duplicate ${row['key']}');
    expect(((row['note'] as String?) ?? '').runes.length, lessThanOrEqualTo(80));
  }
  final text = jsonEncode(payload);
  for (final secret in secrets) {
    expect(text, isNot(contains(secret)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late PayloadSigner signer;
  late int wh;
  late int cashier;
  late int manager;
  late int branchA;
  late int branchB;
  final at = DateTime.utc(2026, 2, 10, 12);
  String money(num v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  setUp(() async {
    db = AppDatabase.forTesting();
    signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => i));
    wh = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'W'));
    Future<int> user(String name) => db.into(db.users).insert(
      UsersCompanion.insert(
        username: name.toLowerCase(),
        passwordHash: 'pw-hash-secret',
        displayName: name,
      ),
    );
    cashier = await user('Ahmed');
    manager = await user('Manager');
    branchA = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'A'));
    branchB = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'B'));
  });
  tearDown(() => db.close());

  Future<int> invoice(
    String number,
    DateTime when, {
    String saleType = 'default',
    int? branch,
    double total = 12.5,
    String status = 'completed',
  }) => db.into(db.salesInvoices).insert(
    SalesInvoicesCompanion.insert(
      invoiceNumber: number,
      warehouseId: wh,
      userId: cashier,
      invoiceDate: when,
      branchId: Value(branch),
      total: Value(total),
      saleType: Value(saleType),
      status: Value(status),
    ),
  );

  Future<Map> snapshot(String scope) async {
    final all = await AdminSnapshotBuilder(db, signer).buildOpsRecent(at);
    return all.singleWhere((s) => s['scope'] == scope);
  }

  Future<List<Map>> rows(String scope) async =>
      (((await snapshot(scope))['payload'] as Map)['rows'] as List).cast<Map>();

  test('one snapshot per scope, signed, verifies with the existing key', () async {
    final all = await AdminSnapshotBuilder(db, signer).buildOpsRecent(at);
    final ids = (await db.select(db.branches).get()).map((b) => b.id);
    expect(all.map((s) => s['scope']), ['all', for (final id in ids) 'branch:$id']);
    expect(ids, containsAll([branchA, branchB]));
    expect(all.every((s) => s['kind'] == SnapshotKinds.opsRecent), isTrue);
    final verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
    for (final s in all) {
      expect(await verifySnapshot(SignedPayload.fromJson(s), verifier), isTrue);
    }
    expect(
      (await AdminSnapshotBuilder(db, signer).buildAll(at)).last['kind'],
      SnapshotKinds.opsRecent,
    );
  });

  test('sale, return, void, shift, force close and expense appear with keys and amounts', () async {
    final sale = await invoice('S-1', DateTime.utc(2026, 2, 10, 9), branch: branchA, total: 20);
    final ret = await invoice('SRET-4', DateTime.utc(2026, 2, 10, 10),
        saleType: 'return', branch: branchA, total: 12.75);
    final voided = await invoice('S-2', DateTime.utc(2026, 2, 10, 8), branch: branchA, total: 7);
    await (db.update(db.salesInvoices)..where((i) => i.id.equals(voided))).write(
      SalesInvoicesCompanion(
        status: const Value('voided'),
        isDeleted: const Value(true),
        deletedAt: Value(DateTime.utc(2026, 2, 10, 11)),
        deletedBy: Value(manager),
      ),
    );
    final normal = await db.into(db.shifts).insert(ShiftsCompanion.insert(
      userId: cashier, startTime: DateTime.utc(2026, 2, 10, 6), status: 'closed',
      branchId: Value(branchA), openingBalance: const Value(5),
      endTime: Value(DateTime.utc(2026, 2, 10, 7)), actualCash: const Value(30),
    ));
    final forced = await db.into(db.shifts).insert(ShiftsCompanion.insert(
      userId: cashier, startTime: DateTime.utc(2026, 2, 10, 4), status: 'closed',
      branchId: Value(branchA), closingMethod: const Value('force_close'),
      endTime: Value(DateTime.utc(2026, 2, 10, 5)), actualCash: const Value(0),
      notes: const Value('الهاتف فُقد'),
    ));
    await db.logActivity(
      userId: manager, userName: 'Manager', action: 'shift_force_close',
      entityType: 'shift', entityId: forced, description: 'إغلاق قسري — secret-desc',
    );
    final cat = await db.into(db.opExpenseCategories)
        .insert(OpExpenseCategoriesCompanion.insert(name: 'Rent'));
    final expense = await db.into(db.opExpenses).insert(OpExpensesCompanion.insert(
      categoryId: cat, amount: 40, expenseDate: DateTime.utc(2026, 2, 1),
      userId: cashier, branchId: Value(branchA), status: const Value('paid'),
      createdAt: Value(DateTime.utc(2026, 2, 10, 11, 30)),
    ));

    final list = await rows('all');
    Map byKey(String key) => list.singleWhere((r) => r['key'] == key);
    expect(byKey('sale:$sale'), containsPair('amount', money(20)));
    expect(byKey('sale:$sale'), containsPair('user', 'Ahmed'));
    expect(byKey('sale:$sale'), containsPair('status', 'completed'));
    expect(byKey('sale_return:$ret'), containsPair('ref', 'SRET-4'));
    expect(byKey('sale_return:$ret'), containsPair('amount', money(12.75)));
    expect(byKey('sale_return:$ret'), containsPair('status', 'posted'));
    expect(byKey('invoice_void:$voided'), containsPair('user', 'Manager'));
    expect(byKey('invoice_void:$voided'), containsPair('status', 'cancelled'));
    expect(byKey('invoice_void:$voided')['at'], DateTime.utc(2026, 2, 10, 11).millisecondsSinceEpoch);
    expect(byKey('shift_open:$normal'), containsPair('amount', money(5)));
    expect(byKey('shift_open:$normal'), containsPair('status', 'open'));
    expect(byKey('shift_close:$normal'), containsPair('amount', money(30)));
    expect(byKey('shift_close:$normal'), containsPair('status', 'closed'));
    expect(byKey('shift_force_close:$forced'), containsPair('user', 'Manager'));
    expect(byKey('shift_force_close:$forced'), containsPair('note', 'الهاتف فُقد'));
    expect(list.where((r) => r['key'] == 'shift_close:$forced'), isEmpty);
    expect(byKey('expense:$expense'), containsPair('amount', money(40)));
    expect(byKey('expense:$expense'), containsPair('status', 'posted'));
    expect(list.where((r) => r['key'] == 'sale:$voided'), isEmpty);
    expect(jsonEncode(list), isNot(contains('secret-desc')));
    expect(jsonEncode(list), isNot(contains('pw-hash-secret')));
  });

  test('newest first and capped at 50', () async {
    for (var i = 0; i < 55; i++) {
      await invoice('S-$i', DateTime.utc(2026, 2, 1).add(Duration(hours: i)));
    }
    final payload = (await snapshot('all'))['payload'] as Map;
    final list = (payload['rows'] as List).cast<Map>();
    expect(payload['limit'], 50);
    expect(list, hasLength(50));
    final times = list.map((r) => r['at'] as int).toList();
    expect(times, [...times]..sort((a, b) => b.compareTo(a)));
    expect(list.first['ref'], 'S-54');
    expect(list.last['ref'], 'S-5');
  });

  test('a form return draft and its posted invoice are listed once', () async {
    await db.ensureReturnDraftsSchema();
    final original = await invoice('S-9', DateTime.utc(2026, 2, 9), branch: branchA);
    final ret = await invoice('SRET-9', DateTime.utc(2026, 2, 10),
        saleType: 'return', branch: branchA);
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,branch_id,total,global_id,row_version,posted_number) VALUES('sales','posted',?,?,12.5,'ops-draft-1',1,'SRET-9')",
      [original, branchA],
    );
    final list = await rows('all');
    expect(list.where((r) => r['type'] == 'sale_return'), hasLength(1));
    expect(list.where((r) => '${r['key']}'.startsWith('sale_return:')).single['key'],
        'sale_return:$ret');
    _expectContractShape((await snapshot('all'))['payload'] as Map);
  });

  test('a branch scope holds only that branch events', () async {
    final a = await invoice('A-1', DateTime.utc(2026, 2, 10, 1), branch: branchA);
    final b = await invoice('B-1', DateTime.utc(2026, 2, 10, 2), branch: branchB);
    final none = await invoice('N-1', DateTime.utc(2026, 2, 10, 3));
    expect((await rows('branch:$branchA')).map((r) => r['key']), ['sale:$a']);
    expect((await rows('branch:$branchB')).map((r) => r['key']), ['sale:$b']);
    expect((await rows('all')).map((r) => r['key']), containsAll(['sale:$a', 'sale:$b', 'sale:$none']));
  });

  test('payload has only the contract keys: no customer, phone, items or long note', () async {
    final party = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'Zaid Customer'));
    await db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
      invoiceNumber: 'S-C', warehouseId: wh, userId: cashier,
      invoiceDate: DateTime.utc(2026, 2, 10, 5), customerId: Value(party),
      adhocCustomerName: const Value('Walk-in Name'),
      adhocCustomerPhone: const Value('0790001111'),
      notes: const Value('private invoice note'),
    ));
    final longReason = 'س' * 200;
    final forced = await db.into(db.shifts).insert(ShiftsCompanion.insert(
      userId: cashier, startTime: DateTime.utc(2026, 2, 10, 1), status: 'closed',
      closingMethod: const Value('force_close'),
      endTime: Value(DateTime.utc(2026, 2, 10, 2)), notes: Value('$longReason\nline2'),
    ));
    final payload = (await snapshot('all'))['payload'] as Map;
    _expectContractShape(payload,
        secrets: ['Zaid Customer', 'Walk-in Name', '0790001111', 'private invoice note']);
    final note = (payload['rows'] as List).cast<Map>()
        .singleWhere((r) => r['key'] == 'shift_force_close:$forced')['note'] as String;
    expect(note.runes.length, 80);
    expect(note.contains('\n'), isFalse);
  });

  group('mutations are caught by the contract check', () {
    test('a customer name in the payload fails', () {
      expect(
        () => _expectContractShape({
          'limit': 50,
          'rows': [
            {'key': 'sale:1', 'type': 'sale', 'at': 1, 'customer': 'Zaid Customer'},
          ],
        }, secrets: ['Zaid Customer']),
        throwsA(anything),
      );
    });

    test('a duplicated return fails', () {
      final row = {'key': 'sale_return:7', 'type': 'sale_return', 'at': 1};
      expect(
        () => _expectContractShape({'limit': 50, 'rows': [row, Map.of(row)]}),
        throwsA(anything),
      );
    });
  });
}
