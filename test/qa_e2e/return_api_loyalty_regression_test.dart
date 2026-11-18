import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart'
    show SaleRequest;
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/return_receipt_loyalty.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/domain/models/return_original_link.dart';
import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final deferred in [false, true]) {
    for (final available in [0, 200, 1000]) {
      test(
        'DEFECT-036 ${deferred ? 'API deferred' : 'quick'} return deducts persisted shortfall, balance=$available',
        () async {
          final q = await QaWorld.create();
          addTearDown(q.dispose);
          await q.db.ensureAccountPurposeConfiguration();
          final cat = await q.seedCatalog();
          final user = await q.user(QaRole.admin);
          await q.openShift(user, opening: 100);
          final customer = await q.addCustomer('عميل مرتجع API');
          final program = await q.db
              .into(q.db.loyaltyPrograms)
              .insert(
                LoyaltyProgramsCompanion.insert(
                  name: 'ولاء',
                  pointsPerUnit: 10,
                  redemptionRate: .1,
                ),
              );
          final sale = await q.sell(user, [
            q.line(cat.a, 1, 100),
          ], customerId: customer);
          final original = (await q.db.getSalesInvoiceById(sale))!;
          final item = (await q.db.getSalesInvoiceItems(sale)).single;
          if (available < 1000) {
            await q.db.adjustLoyaltyPointsManual(
              customerId: customer,
              programId: program,
              points: available - 1000,
            );
          }
          final safeBefore = (await q.db.getSafeById(q.cashSafeId))!.balance;
          final costBefore = (await q.db.getProductById(cat.a))!.costPrice;
          late int rid;
          await q.db.transaction(() async {
            rid = await q.db.createSalesInvoice(
              customerId: customer,
              warehouseId: q.warehouseId,
              userId: user.id,
              subtotal: 100,
              discount: 0,
              tax: 0,
              total: 100,
              paid: 100,
              paymentMethod: 'cash',
              cashSafeId: q.cashSafeId,
              saleType: 'return',
              deferAutoPost: deferred,
              notes: buildReturnOriginalLinkNote(
                sale,
                originalGlobalId: original.globalId,
              ),
              items: [
                SalesInvoiceItemsCompanion(
                  productId: Value(cat.a),
                  quantity: const Value(1),
                  unitPrice: const Value(100),
                  total: const Value(100),
                  costPrice: Value(item.costPrice),
                ),
              ],
            );
            if (deferred)
              await q.db.reverseAndPostReturnLeg(
                original: original,
                returnId: rid,
              );
          });
          final returned = (await q.db.getSalesInvoiceById(rid))!;
          expect(
            safeBefore - (await q.db.getSafeById(q.cashSafeId))!.balance,
            closeTo(available / 10, .001),
          );
          expect(returned.paid, closeTo(available / 10, .001));
          expect((await q.db.getProductById(cat.a))!.costPrice, costBefore);
          expect(await q.db.loyaltyBalanceForCustomer(customer), 0);
          final credits = await q.db.customSelect('''
SELECT coalesce(sum(l.credit),0) AS c FROM journal_entry_lines l
JOIN journal_entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id
WHERE e.reference_type='sales_return' AND e.reference_id=$rid AND a.code='4213'
''').getSingle();
          expect(
            (credits.data['c'] as num).toDouble(),
            closeTo(100 - available / 10, .001),
          );
          await q.db.adjustLoyaltyPointsManual(
            customerId: customer,
            programId: program,
            points: 5000,
          );
          final receipt = await q.w.container
              .read(returnsRepositoryProvider)
              .getSalesReturnPrintData(
                invoiceNumber: original.invoiceNumber,
                returnTotal: 100,
              );
          expect(receipt!.cashRefund, closeTo(available / 10, .001));
          expect(
            receipt.notesFor(null),
            contains('نقاط مكتسبة على الأصل: 1000'),
          );
          expect(receipt.notesFor(null), contains('نقاط مستخدمة على الأصل: 0'));
          expect(
            receipt.notesFor(null),
            contains('نقاط مكتسبة معكوسة: $available'),
          );
          expect(receipt.notesFor(null), contains('نقاط مستخدمة معادة: 0'));
        },
      );
    }
  }

  test(
    'DEFECT-036 API restores used points, reverses earn, ignores forged shortfall and retries once',
    () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      await q.db.ensureAccountPurposeConfiguration();
      final cat = await q.seedCatalog();
      final user = await q.user(QaRole.admin);
      await q.openShift(user, opening: 100);
      final customer = await q.addCustomer('عميل استبدال ومرتجع API');
      final program = await q.db
          .into(q.db.loyaltyPrograms)
          .insert(
            LoyaltyProgramsCompanion.insert(
              name: 'ولاء',
              pointsPerUnit: 10,
              redemptionRate: .1,
              minRedeemPoints: const Value(10),
            ),
          );
      await q.db.adjustLoyaltyPointsManual(
        customerId: customer,
        programId: program,
        points: 100,
      );
      final sale = await q.w.sales.completeSalesTransaction(
        SaleRequest(
          items: [q.line(cat.a, 2, 100)],
          customerId: customer,
          warehouseId: q.warehouseId,
          userId: user.id,
          paymentMethod: 'cash',
          paidAmount: 190,
          cashAmount: 190,
          cashSafeId: q.cashSafeId,
          taxEnabled: false,
          loyaltyRedeemValue: 10,
        ),
      );
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final original = (await q.db.getSalesInvoiceById(sale.invoiceId!))!;
      expect(await q.db.loyaltyBalanceForCustomer(customer), 1900);
      await q.db.adjustLoyaltyPointsManual(
        customerId: customer,
        programId: program,
        points: -1900,
      );
      final before = (await q.db.getSafeById(q.cashSafeId))!.balance;
      final payload = {
        'globalId': 'sol-return-redeem',
        'originalInvoiceId': original.id,
        'originalInvoiceGlobalId': original.globalId,
        'customerId': customer,
        'warehouseId': q.warehouseId,
        'userId': user.id,
        'subtotal': 200,
        'discount': 10,
        'tax': 0,
        'total': 190,
        'paid': 190,
        'paymentMethod': 'cash',
        'loyaltyShortfallValue': 0,
        'isFullReturn': true,
        'items': [
          {
            'productId': cat.a,
            'quantity': 2,
            'unitPrice': 100,
            'total': 200,
            'costPrice': 999,
          },
        ],
      };
      final handler = ApiSalesHandler(q.db, {});
      Future<Response> post() => handler.postSalesReturn(
        Request(
          'POST',
          Uri.parse('http://localhost/api/sales/return'),
          context: {ApiUserCtx.userIdKey: user.id},
          headers: {'content-type': 'application/json'},
          body: jsonEncode(payload),
        ),
      );
      final response = await post();
      expect(response.statusCode, 200, reason: await response.readAsString());
      final ret = (await q.db.select(q.db.salesInvoices).get()).singleWhere(
        (i) => i.saleType == 'return',
      );
      expect(ret.paid, 10);
      expect(before - (await q.db.getSafeById(q.cashSafeId))!.balance, 10);
      expect(await q.db.loyaltyBalanceForCustomer(customer), 0);
      final restored = (await q.db.select(q.db.loyaltyTransactions).get())
          .singleWhere((t) => t.type == 'reverse_redeem');
      expect(restored.points, 100);
      final receipt = await q.w.container
          .read(returnsRepositoryProvider)
          .getSalesReturnPrintData(
            invoiceNumber: original.invoiceNumber,
            returnTotal: 190,
          );
      expect(receipt!.cashRefund, 10);
      expect(receipt.notesFor('QA'), contains('نقاط مستخدمة على الأصل: 100'));
      expect(receipt.notesFor(null), contains('نقاط مستخدمة معادة: 100'));
      expect(receipt.notesFor(null), contains('خصم عجز الولاء: 180.000'));
      final retry = await post();
      expect(retry.statusCode, 200);
      expect(before - (await q.db.getSafeById(q.cashSafeId))!.balance, 10);
      final journal = await q.db
          .customSelect(
            "SELECT sum(l.credit) AS c FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id WHERE e.reference_type='sales_return' AND e.reference_id=${ret.id} AND a.code='2136'",
          )
          .getSingle();
      expect((journal.data['c'] as num).toDouble(), 10);
      await (q.db.update(
        q.db.salesInvoices,
      )..where((i) => i.id.equals(ret.id))).write(
        SalesInvoicesCompanion(
          notes: Value(
            buildReturnOriginalLinkNote(
              999,
              originalGlobalId: original.globalId,
            ),
          ),
        ),
      );
      await q.db.resignSalesInvoice(ret.id);
      expect(
        await returnReceiptPoints(q.db, ret.id),
        contains('نقاط مكتسبة على الأصل: 1900'),
        reason: 'receipt resolves the original by GID when numeric ids differ',
      );
      await q.db.customStatement(
        'UPDATE loyalty_transactions SET sale_id = 900 WHERE sale_id = ?',
        [original.id],
      );
      final remapped = await q.w.container
          .read(returnsRepositoryProvider)
          .getSalesReturnPrintData(
            invoiceNumber: original.invoiceNumber,
            returnTotal: 190,
          );
      expect(
        remapped!.cashRefund,
        10,
        reason:
            'ledger server sale_id must not be confused with the local invoice id',
      );
      expect(remapped.notesFor(null), contains('نقاط مكتسبة على الأصل: 1900'));
    },
  );
}
