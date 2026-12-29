// R5 / DEFECT-019 + N2 / DEFECT-021 — a document and its journal entry are ONE
// unit. Failure is injected at the journal write (the account the entry must
// credit/debit is flipped to a `view` account, which createJournalEntry
// refuses — the same injection tx_semantics_test uses) and every document type
// must leave NO side effect and report a clear `accounting_post_failed`.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/accounting_post_failure.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

import 'qa_world.dart';

/// Flips the leaf account mapped to [purpose] into a `view` account so that
/// `createJournalEntry` refuses any entry touching it. Returns the restore call.
Future<Future<void> Function()> poisonPurpose(AppDatabase db, String purpose) async {
  final code = await db.accountingDao
      .getMappedAccountCode(purpose, AccountingDao.accountPurposes[purpose]!);
  final acc = (await db.accountingDao.getAccountByCode(code))!;
  await (db.update(db.accounts)..where((a) => a.id.equals(acc.id)))
      .write(const AccountsCompanion(accountNature: Value('view')));
  return () => (db.update(db.accounts)..where((a) => a.id.equals(acc.id)))
      .write(AccountsCompanion(accountNature: Value(acc.accountNature)));
}

Future<int> _count(AppDatabase db, String sql) async =>
    (await db.customSelect(sql).getSingle()).data.values.first as int;

void main() {
  group('[ATOM-pos] standalone POS orchestrator', () {
    late QaWorld q;
    late QaCatalog cat;
    late QaUser u;

    setUp(() async {
      q = await QaWorld.create();
      cat = await q.seedCatalog();
      u = await q.user(QaRole.cashier);
      await q.grantReturns(u);
      await q.openShift(u);
    });
    tearDown(() => q.dispose());

    test('sale: journal failure ⇒ clear accounting_post_failed, NO invoice/stock/safe/journal',
        () async {
      final unpoison = await poisonPurpose(q.db, 'sales');
      addTearDown(() async {
        try {
          await unpoison();
        } catch (_) {}
      });
      final before = await q.snapshot();
      final safeTx0 = await _count(q.db, 'SELECT COUNT(*) FROM safe_transactions');
      final r = await q.sellRaw(u, [q.line(cat.a, 2, 100)]);
      expect(r.isFailure, isTrue);
      expect(r.errorMessage, contains(kAccountingPostFailedCode));
      expect(r.errorMessage, contains('لم يُحفظ'),
          reason: 'cashier-facing Arabic text says nothing was saved');
      await q.expectNoEffect(before);
      expect(await _count(q.db, 'SELECT COUNT(*) FROM safe_transactions'), safeTx0);
      expect(await _count(q.db, 'SELECT COUNT(*) FROM failed_autoposts'), 0,
          reason: 'no orphan to repair: there is no invoice');
    });

    test('sale: success path unchanged — one balanced entry, stock and safe moved', () async {
      final before = await q.snapshot();
      final id = await q.sell(u, [q.line(cat.a, 2, 100)]);
      expect(
          await _count(q.db,
              "SELECT COUNT(*) FROM journal_entries WHERE reference_id=$id AND reference_type IN ('sale','sales_invoice')"),
          1);
      await q.journalBalanced();
      expect(await q.stockOf(cat.a), before.stock[cat.a]! - 2);
      expect(await q.safeBalance(), greaterThan(before.safes[q.cashSafeId]!));
    });

    test('sale: idempotent retry after the cause is fixed ⇒ exactly ONE invoice and ONE entry',
        () async {
      final unpoison = await poisonPurpose(q.db, 'sales');
      final jes0 = await _count(q.db, 'SELECT COUNT(*) FROM journal_entries');
      final inv0 = await _count(q.db, 'SELECT COUNT(*) FROM sales_invoices');
      final failed = await q.sellRaw(u, [q.line(cat.a, 2, 100)]);
      expect(failed.isFailure, isTrue);
      await unpoison();
      final ok = await q.sellRaw(u, [q.line(cat.a, 2, 100)]);
      expect(ok.isSuccess, isTrue, reason: ok.errorMessage);
      expect(await _count(q.db, 'SELECT COUNT(*) FROM sales_invoices'), inv0 + 1);
      expect(await _count(q.db, 'SELECT COUNT(*) FROM journal_entries'), jes0 + 1);
      expect(await q.stockOf(cat.a), 48, reason: 'stock deducted once, not twice');
    });

    test('quick return (POS «مرتجع سريع»): journal failure ⇒ clear failure, NO side effect',
        () async {
      await q.sell(u, [q.line(cat.a, 2, 100)]);
      final unpoison = await poisonPurpose(q.db, 'sales_return');
      addTearDown(() async {
        try {
          await unpoison();
        } catch (_) {}
      });
      final before = await q.snapshot();
      final r = await q.quickReturn(u, cat.a, 1, 100);
      expect(r.isFailure, isTrue);
      expect(r.errorMessage, contains(kAccountingPostFailedCode));
      await q.expectNoEffect(before);
    });

    test('sales return of an invoice: journal failure ⇒ clear failure, stock/safes/party untouched',
        () async {
      final inv = await q.sell(u, [q.line(cat.a, 2, 100)]);
      final unpoison = await poisonPurpose(q.db, 'sales_return');
      addTearDown(() async {
        try {
          await unpoison();
        } catch (_) {}
      });
      final before = await q.snapshot();
      Object? thrown;
      bool? ok;
      try {
        ok = await q.returnInvoice(u, inv, {cat.a: 1});
      } catch (e) {
        thrown = e;
      }
      expect(ok == true, isFalse, reason: 'the return must not report success');
      expect(thrown, isNotNull);
      expect(isAccountingPostFailure(thrown!), isTrue, reason: '$thrown');
      await q.expectNoEffect(before);
      // the invoice is not marked returned
      expect((await q.db.getSalesInvoiceById(inv))!.status, isNot('returned'));
    });

    test('exchange: the SALE leg cannot post ⇒ whole exchange (incl. the return leg) rolls back',
        () async {
      final inv = await q.sell(u, [q.line(cat.a, 2, 100)]);
      final unpoison = await poisonPurpose(q.db, 'sales'); // return leg does not touch it
      addTearDown(() async {
        try {
          await unpoison();
        } catch (_) {}
      });
      final before = await q.snapshot();
      Object? thrown;
      try {
        await q.exchange(u, inv, back: {cat.a: 1}, out: [q.line(cat.b, 1, 80)]);
      } catch (e) {
        thrown = e;
      }
      expect(thrown, isNotNull);
      expect(thrown.toString(), contains(kAccountingPostFailedCode));
      await q.expectNoEffect(before,
          why: 'exchange = return leg + sale leg in ONE transaction');
    });

    test('shift close: variance entry cannot post ⇒ close FAILS clearly, shift stays open, '
        'nothing written; after the fix the close succeeds with one entry', () async {
      final shiftId = (await q.db.getCurrentOpenShift(u.id))!.id;
      await q.sell(u, [q.line(cat.a, 2, 100)]); // expected cash 200
      final unpoison = await poisonPurpose(q.db, 'cash_shortage');
      addTearDown(() async {
        try {
          await unpoison();
        } catch (_) {}
      });
      final before = await q.snapshot();
      double? warned;
      Object? thrown;
      try {
        await q.db.closeShiftWithAudit(shiftId, 150,
            onVarianceJeFailed: (v) => warned = v); // counted 150 ⇒ shortage 50
      } catch (e) {
        thrown = e;
      }
      expect(thrown, isA<AccountingPostFailedException>());
      expect(warned, closeTo(-50, 0.01), reason: 'UI callback still told the variance');
      final s = await q.shiftRow(shiftId);
      expect(s.status, 'open');
      expect(s.endTime, isNull);
      await q.expectNoEffect(before);
      expect(
          await _count(q.db,
              "SELECT COUNT(*) FROM safe_transactions WHERE category='shift_variance'"),
          0);
      expect(
          await _count(q.db,
              "SELECT COUNT(*) FROM journal_entries WHERE reference_type='shift_close'"),
          0);

      await unpoison();
      final closed = await q.closeShift(shiftId, counted: 150);
      expect(closed.status, 'closed');
      expect(
          await _count(q.db,
              "SELECT COUNT(*) FROM journal_entries WHERE reference_type='shift_close'"),
          1);
      expect(
          await _count(q.db,
              "SELECT COUNT(*) FROM safe_transactions WHERE category='shift_variance'"),
          1);
      await q.journalBalanced();
    });

    test('shift close without variance: success path unchanged (no variance entry)', () async {
      final shiftId = (await q.db.getCurrentOpenShift(u.id))!.id;
      await q.sell(u, [q.line(cat.a, 2, 100)]);
      final closed = await q.closeShift(shiftId, counted: 200);
      expect(closed.status, 'closed');
      expect(
          await _count(q.db,
              "SELECT COUNT(*) FROM journal_entries WHERE reference_type='shift_close'"),
          0);
    });
  });

  group('[ATOM-api] ApiSalesHandler.postSale', () {
    late AppDatabase db;
    late ApiSalesHandler api;
    late int userId;
    late int productId;
    late int warehouseId;

    setUp(() async {
      StockShortagePolicyService.resetCacheForTest();
      db = AppDatabase.forTesting();
      await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
      AuditLog.configure(ActivityLogger(db));
      await db.syncDefaultAccounts();
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'atom-api', isSystemRole: const Value(false)));
      userId = await db.createUser(
          username: 'atom-api', password: 'pw123456', displayName: 'API', roleId: roleId);
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(PermissionCodes.salesCreate)))
          .getSingle();
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
      warehouseId = (await db.getDefaultWarehouse())!.id;
      productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'ATOM-P',
        name: 'atom product',
        salePrice: const Value(10),
        costPrice: const Value(5),
        trackInventory: const Value(true),
      ));
      await db.adjustStock(
          productId: productId,
          warehouseId: warehouseId,
          quantity: 10,
          type: 'opening_stock',
          unitCost: 5);
      api = ApiSalesHandler(db, {});
    });
    tearDown(() async {
      StockShortagePolicyService.resetCacheForTest();
      await db.close();
    });

    Future<Response> postSale({String? idem}) => api.postSale(Request(
          'POST',
          Uri.parse('http://localhost/api/sales'),
          body: jsonEncode({
            'invoiceNumber': 'ATOM-1',
            'globalId': 'atom-gid-1',
            'subtotal': 20,
            'discount': 0,
            'tax': 0,
            'total': 20,
            'paid': 20,
            'paymentMethod': 'cash',
            'warehouseId': warehouseId,
            'userId': userId,
            'items': [
              {
                'productId': productId,
                'quantity': 2,
                'unitPrice': 10,
                'discount': 0,
                'total': 20,
                'costPrice': 5,
              }
            ],
          }),
          headers: {
            'content-type': 'application/json',
            'X-Idempotency-Key': ?idem,
          },
          context: {ApiUserCtx.userIdKey: userId},
        ));

    Future<List<int>> state() async => [
          await _count(db, 'SELECT COUNT(*) FROM sales_invoices'),
          await _count(db, 'SELECT COUNT(*) FROM journal_entries'),
          await _count(db, 'SELECT COUNT(*) FROM stock_movements'),
          await _count(db, 'SELECT COUNT(*) FROM safe_transactions'),
        ];

    test('journal failure ⇒ failure status + accounting_post_failed code, NO side effects; '
        'retry with the same key/globalId after the fix ⇒ exactly one invoice and one entry',
        () async {
      final unpoison = await poisonPurpose(db, 'sales');
      final before = await state();
      final stock0 = (await db.getProductById(productId))!.currentStock;

      final r1 = await postSale(idem: 'k-1');
      expect(r1.statusCode, 422); // ن4: رفضُ عملٍ يظهر على الجهاز، لا عطل
      final body = jsonDecode(await r1.readAsString()) as Map;
      expect(body['code'], kAccountingPostFailedCode);
      expect(await state(), before, reason: 'no invoice/journal/stock/safe movement');
      expect((await db.getProductById(productId))!.currentStock, stock0);

      await unpoison();
      final r2 = await postSale(idem: 'k-1');
      expect(r2.statusCode, 200, reason: await r2.readAsString());
      final after = await state();
      expect(after[0], before[0] + 1);
      expect(after[1], greaterThan(before[1]));
      final jeForSale = await _count(db,
          "SELECT COUNT(*) FROM journal_entries WHERE reference_type='sale'");
      expect(jeForSale, 1);
      expect((await db.getProductById(productId))!.currentStock, stock0 - 2);

      // a duplicate delivery of the same sale is idempotent
      final r3 = await postSale(idem: 'k-1');
      expect(r3.statusCode, 200);
      expect(await state(), after, reason: 'replay creates nothing new');
    });
  });

  group('[ATOM-N2] repair re-posts a part payment exactly as it was created', () {
    test('invoice 100 paid 40: orphan repost produces the same lines as the original entry',
        () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      await db.syncDefaultAccounts();
      final wh = (await db.getDefaultWarehouse())!.id;
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'n2', isSystemRole: const Value(false)));
      final uid = await db.createUser(
          username: 'n2-user', password: 'pw123456', displayName: 'n2', roleId: roleId);
      final customer = await db.into(db.parties).insert(
          PartiesCompanion.insert(name: 'عميل N2', isCustomer: const Value(true)));
      final pid = await db.insertProduct(ProductsCompanion.insert(
        code: 'N2-P',
        name: 'n2',
        salePrice: const Value(100),
        costPrice: const Value(50),
        trackInventory: const Value(false),
      ));
      final id = await db.createSalesInvoice(
        invoiceNumber: 'N2-1',
        customerId: customer,
        warehouseId: wh,
        userId: uid,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        paid: 40,
        paymentMethod: 'cash',
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: pid, quantity: 1, unitPrice: 100, total: 100),
        ],
      );
      Future<List<String>> lines() async => [
            for (final r in await db.customSelect(
                    'SELECT l.account_id a, l.debit d, l.credit c FROM journal_entry_lines l '
                    'JOIN journal_entries e ON e.id=l.entry_id '
                    "WHERE e.reference_type='sale' AND e.reference_id=$id "
                    'ORDER BY l.account_id, l.debit, l.credit')
                .get())
              '${r.data['a']}:${r.data['d']}:${r.data['c']}'
          ];
      final original = await lines();
      expect(original, isNotEmpty);

      // orphan the invoice: drop its entry (unlock first, as the repair expects)
      await db.customStatement(
          "DELETE FROM journal_entry_lines WHERE entry_id IN (SELECT id FROM journal_entries WHERE reference_type='sale' AND reference_id=$id)");
      await db.customStatement(
          "DELETE FROM journal_entries WHERE reference_type='sale' AND reference_id=$id");
      await db.customStatement('UPDATE sales_invoices SET is_locked=0 WHERE id=$id');
      expect(await lines(), isEmpty);

      final reposted = await db.repostOrphanedSalesInvoices();
      expect(reposted, greaterThanOrEqualTo(1));
      expect(await lines(), original,
          reason: 'before N2 the repair used the credit poster and booked the 40 on the wrong side');
    });
  });
}
