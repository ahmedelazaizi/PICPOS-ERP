// RET-1: a purchase or sales return on an invoice a voucher or a cheque had
// settled. Returns are recorded by the repository and by the host's API
// handlers; after every step the safe, the party's ledger account and
// `parties.balance` agree. Runs on SQLite (test/integration) and PostgreSQL.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/purchase_edit_change.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart'
    show isTerminalBusinessConflict;
import 'package:picpos_erp/services/purchase_return_cancel_service.dart';
import 'package:shelf/shelf.dart' show Request, Response;

import 'ar1_open_balance_scenarios.dart';
import 'fix40_settled_invoice.dart';
import 'pay1_voucher_flow.dart';

/// Where a return is recorded.
enum Via { local, host }

class ReturnedInvoice {
  ReturnedInvoice(this.s);
  final SettledInvoice s;
  VoucherFlow get v => s.v;
  AppDatabase get db => v.db;
  ApiPurchaseHandler get _purchases => ApiPurchaseHandler(db, {});

  static Future<ReturnedInvoice> create(AppDatabase db) async {
    final s = await SettledInvoice.create(db);
    final roleId = (await (db.select(db.users)
              ..where((u) => u.id.equals(s.v.f.userId)))
            .getSingle())
        .roleId!;
    for (final code in const [
      PermissionCodes.purchasesDelete,
      PermissionCodes.purchasesReturnCreate,
      PermissionCodes.purchasesReturnEdit,
      PermissionCodes.purchasesReturnDelete,
      PermissionCodes.salesReturnCreate,
    ]) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, perm.id);
    }
    return ReturnedInvoice(s);
  }

  Request _request(String method, String path, [Object? body]) => Request(
      method, Uri.parse('http://localhost:8080$path'),
      body: body == null ? null : json.encode(body),
      context: {ApiUserCtx.userIdKey: v.f.userId});

  Future<void> _accepted(Future<Response> sent) async {
    final res = await sent;
    expect(res.statusCode, 200, reason: await res.readAsString());
  }

  var _event = 0;

  /// The payload `purchases_repository_impl` sends from a client device.
  Future<Map<String, Object?>> _returnBody(
      OpenBalanceCase c, double units) async {
    final invoice = (await db.getPurchaseInvoiceById(c.invoiceId))!;
    final id = 'ret1-${c.invoiceId}-${++_event}';
    return {
      'globalId': id,
      'returnGlobalId': id,
      'purchaseId': invoice.id,
      'purchaseGlobalId': invoice.globalId,
      'invoiceNumber': invoice.invoiceNumber,
      'reason': 'ret1',
      'items': [
        {
          'productId': v.f.productId,
          'returnQuantity': units,
          'unitCost': 100.0,
        },
      ],
      'totalReturn': units * 100,
    };
  }

  Future<void> returnUnits(OpenBalanceCase c, double units, Via via) async {
    if (via == Via.local) return v.returnUnits(c, units);
    if (!c.supplier) return _hostSalesReturn(c, units);
    return _accepted(_purchases.postPurchaseReturn(_request(
        'POST', '/api/purchases/return', await _returnBody(c, units))));
  }

  /// The payload `returns_repository_impl` sends from a client device: `paid`
  /// is what the return exceeds the customer's debt by.
  Future<void> _hostSalesReturn(OpenBalanceCase c, double units) async {
    final invoice = await v.f.invoice(c);
    final total = units * 100;
    final debt = invoice.total - invoice.paid;
    await _accepted(ApiSalesHandler(db, {})
        .postSalesReturn(_request('POST', '/api/sales/return', {
      'globalId': 'ret1-sale-${c.invoiceId}-${++_event}',
      'originalInvoiceId': invoice.id,
      'originalInvoiceGlobalId': invoice.globalId,
      'originalInvoiceNumber': invoice.invoiceNumber,
      'isFullReturn': units == 10,
      'customerId': invoice.customerId,
      'items': [
        {
          'productId': v.f.productId,
          'quantity': units,
          'unitPrice': 100.0,
          'discount': 0.0,
          'total': total,
          'costPrice': 60.0,
          'quantityInBase': 1.0,
          'taxRate': 0.0,
          'taxAmount': 0.0,
        },
      ],
      'warehouseId': invoice.warehouseId,
      'userId': v.f.userId,
      'subtotal': total,
      'discount': 0.0,
      'tax': 0.0,
      'total': total,
      'paid': total > debt ? total - debt : 0.0,
      'paymentMethod': invoice.paymentMethod,
      'reason': 'ret1',
    })));
  }

  /// Changes what is returned to [units]; zero cancels the return.
  Future<void> editReturn(OpenBalanceCase c, double units, Via via) async {
    if (via == Via.host) {
      return _accepted(_purchases.postPurchaseReturnEdit(_request(
          'POST', '/api/purchases/return/edit', await _returnBody(c, units))));
    }
    final repo = v.f.container.read(purchasesRepositoryProvider);
    if (units == 0) {
      return PurchaseReturnCancelService(db, repo).cancel(
          invoiceId: c.invoiceId, reason: 'ret1', userId: v.f.userId);
    }
    final line =
        (await db.getPurchaseInvoiceItemsWithProduct(c.invoiceId)).single.item;
    await repo.editPurchaseReturn(
        invoice: (await db.getPurchaseInvoiceById(c.invoiceId))!,
        newReturnItems: [
          PurchaseReturnItem(
              itemId: line.id,
              productId: line.productId,
              returnQuantity: units,
              unitCost: line.unitCost,
              taxAmount: line.taxAmount,
              originalQuantity: line.quantity),
        ]);
  }

  Future<Response> put(OpenBalanceCase c,
          {required double units, required double paid, String? notes}) =>
      _purchases.putPurchase(
          _request('PUT', '/api/purchases/${c.invoiceId}', {
            'supplierId': c.partyId,
            'warehouseId': v.f.warehouseId,
            'paid': paid,
            'paymentMethod': 'credit',
            'notes': notes,
            'items': [
              {
                'productId': v.f.productId,
                'quantity': units,
                'unitCost': 100.0,
                'taxRate': 0,
              },
            ],
          }),
          '${c.invoiceId}');

  Future<Response> hostVoid(OpenBalanceCase c) => _purchases.postVoidPurchase(
      _request('POST', '/api/purchases/void', {'purchaseId': c.invoiceId}));

  Future<Response> hostDelete(OpenBalanceCase c) => _purchases.deletePurchase(
      _request('DELETE', '/api/purchases/${c.invoiceId}'), '${c.invoiceId}');

  Future<double> safeNow() async =>
      (await db.getSafeById(v.f.safeId))!.balance;

  Future<double> stockNow() async =>
      (await db.getProductById(v.f.productId))!.currentStock;

  /// Safe, ledger, balance and what is still open; [safe] is the change since
  /// [start].
  Future<void> expectMoney(OpenBalanceCase c, String step,
      {required double start,
      required double safe,
      required double owed,
      double? open}) async {
    final b = await s.read(c);
    expect((
      safe: b.safe - start,
      ledger: b.ledger,
      balance: b.balance,
      open: b.open,
    ), (
      safe: safe,
      ledger: owed,
      balance: owed,
      open: open ?? (owed > 0 ? owed : 0.0),
    ), reason: step);
  }
}

void returnedInvoiceTests(Future<AppDatabase> Function() open) {
  late ReturnedInvoice r;
  late VoucherFlow v;
  setUpAll(() async {
    r = await ReturnedInvoice.create(await open());
    v = r.v;
  });
  tearDownAll(() => v.f.container.dispose());

  for (final via in Via.values) {
    final where = via == Via.local ? 'here' : 'from a client';

    group('R-1: a return recorded $where', () {
      test('of a purchase a voucher settled is cash back only', () async {
        final c = await v.buy('$where settled');
        final start = await r.safeNow();
        await v.pay(c, 1000);
        await r.returnUnits(c, 4, via);
        await r.expectMoney(c, 'returned 400', start: start, safe: -600, owed: 0);
        await r.editReturn(c, 6, via);
        await r.expectMoney(c, 'edited to 600', start: start, safe: -400, owed: 0);
        await r.editReturn(c, 0, via);
        await r.expectMoney(c, 'cancelled', start: start, safe: -1000, owed: 0);
      });

      test('of a purchase paid in part takes the debt first', () async {
        final c = await v.buy('$where part');
        final start = await r.safeNow();
        await v.pay(c, 700);
        await r.returnUnits(c, 4, via);
        await r.expectMoney(c, '300 off the debt, 100 in cash',
            start: start, safe: -600, owed: 0);
        await r.editReturn(c, 2, via);
        await r.expectMoney(c, 'edited to 200', start: start, safe: -700, owed: 100);
        await r.editReturn(c, 0, via);
        await r.expectMoney(c, 'cancelled', start: start, safe: -700, owed: 300);
      });

      test('twice, then cancelled: what was posted is what is undone', () async {
        final c = await v.buy('$where twice');
        final start = await r.safeNow();
        await v.pay(c, 700);
        await r.returnUnits(c, 2, via);
        await r.returnUnits(c, 2, via);
        await r.editReturn(c, 0, via);
        await r.expectMoney(c, 'cancelled', start: start, safe: -700, owed: 300);
      });

      test('of a sale a voucher settled pays the customer back only', () async {
        final c = await v.f.sell('$where sale');
        final start = await r.safeNow();
        await v.pay(c, 1000);
        await r.returnUnits(c, 4, via);
        await r.expectMoney(c, 'returned 400', start: start, safe: 600, owed: 0);

        final part = await v.f.sell('$where sale, part');
        final again = await r.safeNow();
        await v.pay(part, 700);
        await r.returnUnits(part, 4, via);
        await r.expectMoney(part, '300 off the debt, 100 in cash',
            start: again, safe: 600, owed: 0);
      });
    });

    group('R-3: a cheque returned after a return recorded $where', () {
      for (final supplier in [true, false]) {
        final side = supplier ? 'purchase' : 'sale';
        // Cash comes in from a supplier and goes out to a customer.
        final sign = supplier ? 1.0 : -1.0;

        test('$side: the cash part does not lower what is open', () async {
          final c = await v.invoiceFor(supplier, '$where $side cheque');
          final start = await r.safeNow();
          final paper = (await v.payByCheques(c, [1000])).single;
          await r.returnUnits(c, 4, via);
          await r.expectMoney(c, 'returned 400',
              start: start, safe: 400 * sign, owed: 0);
          await v.cheque(paper, 'bounced');
          await r.expectMoney(c, 'cheque returned',
              start: start, safe: 400 * sign, owed: 1000);
          await v.expectSettled(
              c,
              (paid: 0, status: 'partial_return', open: 1000, balance: 1000),
              'every reader');
          await v.pay(c, 1000);
          await v.expectSettled(
              c,
              (paid: 1000, status: 'partial_return', open: 0, balance: 0),
              'and a voucher settles all of it');
        });

        test('$side: the part taken off the debt still does', () async {
          final c = await v.invoiceFor(supplier, '$where $side both parts');
          final paper = (await v.payByCheques(c, [700])).single;
          await r.returnUnits(c, 4, via);
          await v.cheque(paper, 'bounced');
          // 1000 bought, 300 came off the debt and 100 moved in cash.
          await v.expectSettled(
              c,
              (paid: 0, status: 'partial_return', open: 700, balance: 700),
              'returned 400, cheque of 700 returned');
        });
      }

      test('the return is then changed and cancelled as it was posted', () async {
        final c = await v.buy('$where cheque, edited');
        final start = await r.safeNow();
        final paper = (await v.payByCheques(c, [1000])).single;
        await r.returnUnits(c, 4, via);
        await v.cheque(paper, 'bounced');
        await r.editReturn(c, 2, via);
        await r.expectMoney(c, 'edited to 200: off the debt now',
            start: start, safe: 0, owed: 800);
        await r.editReturn(c, 0, via);
        await r.expectMoney(c, 'cancelled', start: start, safe: 0, owed: 1000);
      });
    });
  }

  group('R-2: a purchase with a standing return', () {
    test('is not edited, voided or deleted, until the return is cancelled',
        () async {
      for (final (paid, via) in [(1000.0, Via.local), (700.0, Via.host)]) {
        final c = await v.buy('guarded $paid');
        await v.pay(c, paid);
        await r.returnUnits(c, 4, via);
        // Saving a payment status over it must not hide the return.
        await v.db.updatePurchaseInvoiceStatus(c.invoiceId, 'partial');
        final before = await r.s.read(c);
        final rows = await r.s.rowCounts();
        final stock = await r.stockNow();
        final repo = v.f.container.read(purchasesRepositoryProvider);
        for (final (name, attempt) in <(String, Future<Object?> Function())>[
          ('edit', () => r.s.edit(c, units: 11, paid: paid)),
          ('void', () => r.s.voidPurchase(c)),
          ('delete', () => v.db
              .deletePurchaseInvoice(c.invoiceId, deletedBy: v.f.userId)),
          ('delete from the screen', () => repo.deleteInvoice(c.invoiceId)),
          ('void from the screen', () => repo.voidInvoice(c.invoiceId)),
        ]) {
          await expectLater(
              attempt(),
              throwsA(isA<PurchaseHasReturnException>()
                  .having((e) => '$e', 'message', contains('ألغِ المرتجع أولاً'))),
              reason: name);
        }
        for (final (name, send) in <(String, Future<Response> Function())>[
          ('PUT', () => r.put(c, units: 11, paid: paid)),
          ('POST void', () => r.hostVoid(c)),
          ('DELETE', () => r.hostDelete(c)),
        ]) {
          final res = await send();
          final body = await res.readAsString();
          expect(res.statusCode, 409, reason: '$name $body');
          expect((json.decode(body) as Map)['error'],
              contains('ألغِ المرتجع أولاً'),
              reason: name);
          expect(isTerminalBusinessConflict('Server error (409): $body'), isTrue,
              reason: 'the outbox may not take $name for a duplicate');
        }
        await r.s.expectBooks(c, before, 'nothing moved');
        expect(await r.s.rowCounts(), rows);
        expect(await r.stockNow(), stock);

        expect(await r.s.edit(c, units: 10, paid: paid, notes: 'note'),
            PurchaseEditOutcome.textOnly);
        expect((await r.put(c, units: 10, paid: paid, notes: 'other')).statusCode,
            200);
        await r.s.expectBooks(c, before, 'a note posts nothing');

        await r.editReturn(c, 0, via);
        expect(await r.s.edit(c, units: 11, paid: paid),
            PurchaseEditOutcome.reposted);
        final start = await r.safeNow();
        await r.expectMoney(c, 'edited after the cancel',
            start: start, safe: 0, owed: 1100 - paid);
        await r.s.voidPurchase(c);
        await r.expectMoney(c, 'voided after the cancel',
            start: start, safe: 0, owed: -paid);
      }
    });
  });
}