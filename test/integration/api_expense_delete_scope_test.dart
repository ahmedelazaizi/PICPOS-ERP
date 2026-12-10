// `DELETE /api/expenses/{id}` على مضيف LAN حقيقيّ (الموجّه والوسيط الإنتاجيّان):
// لا يُحذف به إلا مصروف. الدالّة `deleteExpenseTransaction` تعكس الرصيد بحسب
// النوع ولا تعرف أصلَ الحركة، فقبولُ سند قبض كان يُفسد الخزنة (وهو ما يثبّته
// الاختبار ② على الكود القديم).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late HostFixture fx;
  late LanDevice admin;
  late int safeId;
  late Transport http;
  final devices = <LanDevice>[];

  setUp(() async {
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    await host.db.syncDefaultAccounts();
    http = host.overHttp(await host.serve());
    safeId = (await host.db.getDefaultSafeByType('cash'))!.id;

    admin = LanDevice(http, 'c-admin', rolesFrom: host.db);
    devices.add(admin);
    expect(
        (await admin.pair((await host.issue(kind: 'client', branchId: fx.branch1)).code))
            .status,
        200);
    expect((await admin.login('admin', kHostAdminPw)).status, 200);
  });

  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  // S-EXP: a reason is mandatory on the host (was a bare DELETE before).
  Future<ApiResp> del(LanDevice d, int id) => d.transport('DELETE',
      '/api/expenses/$id', d.headers(), jsonEncode({'reason': 'اختبار'}));

  Future<double> balance() async =>
      (await host.db.getSafeById(safeId))!.balance;

  Future<SafeTransactionData> row(int id) => (host.db.select(host.db.safeTransactions)
        ..where((t) => t.id.equals(id)))
      .getSingle();

  Future<int> reversalJournals() async =>
      (await (host.db.select(host.db.journalEntries)
                ..where((j) => j.description.like('قيد عكسى%')))
              .get())
          .length;

  test('① مصروف حقيقي في وردية المنفّذ المفتوحة يُلغى: الرصيد يعود وقيد العكس يُسجَّل', () async {
    // S-EXP: الإلغاء المباشر لمصروف المنفّذ نفسه داخل ورديته الحالية فقط.
    await host.db.openShift(1, 0, branchId: fx.branch1);
    final opening = await balance();
    final id = await host.db.createPaymentVoucher(
        amount: 300, category: 'expense', safeId: safeId, userId: 1);
    expect(await balance(), closeTo(opening - 300, 0.001));
    final revBefore = await reversalJournals();

    final r = await del(admin, id);
    expect(r.status, 200, reason: '$r');
    expect(await balance(), closeTo(opening, 0.001));
    expect((await row(id)).deletedAt, isNotNull);
    expect(await reversalJournals(), revBefore + 1);
  });

  test('② سند قبض بمعرّفه يُرفض: الرصيد والحركة كما هما', () async {
    final id = await host.db.createReceiptVoucher(
        amount: 500, category: 'other', safeId: safeId, userId: 1);
    final afterReceipt = await balance();
    final revBefore = await reversalJournals();

    final r = await del(admin, id);
    expect([r.status, r.code], [409, 'not_an_expense'], reason: '$r');
    expect(r.json['error'], 'لا يُحذف بهذا المسار إلا مصروف');
    expect(await balance(), closeTo(afterReceipt, 0.001),
        reason: 'القديم: +500 ثانيةً ⇒ فرقٌ 2×');
    expect((await row(id)).deletedAt, isNull);
    expect(await reversalJournals(), revBefore);
  });

  test('③ معرّف غير موجود ⇒ 404 not_found', () async {
    final r = await del(admin, 987654);
    expect([r.status, r.code], [404, 'not_found'], reason: '$r');
  });

  // S-EXP: before, a payment with ANY reference (purchase / op_expense) was
  // deleted and the safe rolled back while its source document stayed posted.
  // Only a plain expense is undone here; those are undone from their source.
  test('⑥ دفعة ذات مرجع (مشتريات/op_expense) ⇒ 409 not_an_expense ولا تُمسّ', () async {
    for (final ref in ['purchase', 'op_expense']) {
      final opening = await balance();
      await host.db.adjustSafeBalance(safeId, -50);
      final id = await host.db.into(host.db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber: 'P-$ref',
              safeId: safeId,
              transactionType: 'payment',
              category: 'expense',
              amount: 50,
              balanceAfter: opening - 50,
              referenceType: Value(ref),
              referenceId: const Value(7),
            ),
          );
      final r = await del(admin, id);
      expect([r.status, r.code], [409, 'not_an_expense'], reason: '$ref → $r');
      expect(await balance(), closeTo(opening - 50, 0.001), reason: ref);
      expect((await row(id)).deletedAt, isNull, reason: ref);
      await host.db.adjustSafeBalance(safeId, 50);
    }
  });
  test('④ تحويل بين خزائن أو تسوية ⇒ يُرفض ولا يُمسّ', () async {
    final opening = await balance();
    Future<int> insert(String type, String cat, {String? ref}) =>
        host.db.into(host.db.safeTransactions).insert(
              SafeTransactionsCompanion.insert(
                voucherNumber: 'T-$type-$cat-${ref ?? ''}',
                safeId: safeId,
                transactionType: type,
                category: cat,
                amount: 50,
                balanceAfter: opening,
                referenceType: Value(ref),
                referenceId: Value(ref == null ? null : 7),
              ),
            );
    final ids = [
      await insert('payment', 'transfer'),
      await insert('receipt', 'transfer'),
      await insert('payment', 'payment_adjustment'),
    ];
    for (final id in ids) {
      final r = await del(admin, id);
      expect([r.status, r.code], [409, 'not_an_expense'],
          reason: 'id=$id → $r');
      expect((await row(id)).deletedAt, isNull);
    }
    expect(await balance(), closeTo(opening, 0.001));
  });

  test('⑤ من لا يملك posExpenseDelete ⇒ 403 كما كان', () async {
    final id = await host.db.createPaymentVoucher(
        amount: 10, category: 'expense', safeId: safeId, userId: 1);
    final cashier = LanDevice(http, 'c-b2', rolesFrom: host.db);
    devices.add(cashier);
    expect(
        (await cashier
                .pair((await host.issue(kind: 'client', branchId: fx.branch2)).code))
            .status,
        200);
    expect((await cashier.login('b2cashier', HostFixture.b2Pw)).status, 200);

    final r = await del(cashier, id);
    expect(r.status, 403, reason: '$r');
    expect((await row(id)).deletedAt, isNull);
    expect(jsonDecode(r.body), isA<Map>());
  });
}
