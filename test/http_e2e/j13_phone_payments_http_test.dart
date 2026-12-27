@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'http_dsl.dart';
import 'pg_fleet.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  PgFleet.bindEnvironment();
  late PgFleet fleet;
  late LanDevice phone;
  late Map<String, dynamic> bootstrap;
  late int terminalId;
  var sequence = 0;
  var shift = 'phone-rc1-shift';

  setUpAll(() async {
    HttpOverrides.global = null;
    fleet = await PgFleet.startMain(shim: false);
    await giveTill(fleet.serverDb, fleet.userIds['cashier']!);
    phone = LanDevice(fleet.main.overHttp(fleet.base), 'phone-rc1-http');
    final offer = await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    expect((await phone.pair(offer.code, kind: 'pos', branchId: fleet.branch1)).status, 200);
    expect((await phone.login('cashier', kCashPw)).status, 200);
    final response = await phone.get('/api/m1/pos/bootstrap');
    expect(response.status, 200, reason: '$response');
    bootstrap = response.json;
    terminalId = (bootstrap['policy'] as Map)['terminalId'] as int;
    final opened = await phone.transport('POST', '/api/m1/pos/shifts/open',
      {...phone.headers(), 'x-idempotency-key': 'phone-rc1-shift-open'},
      jsonEncode({'globalId': shift, 'openingBalance': 0}));
    expect(opened.status, 201, reason: '$opened');
  });
  tearDownAll(() async { await phone.dispose(); await fleet.dispose(); });
  setUp(ApiRateLimiter.reset);

  Future<ApiResp> sale(String method, {bool noReference = false, String? proof, int? receivingSafeId}) async {
    final n = ++sequence;
    final electronicSafe = receivingSafeId ?? fleet.bankSafeId;
    final cash = method == 'cash' ? 100 : method == 'mixed' ? 30 : 0;
    final click = method == 'click' ? 100 : method == 'mixed' ? 70 : 0;
    final bank = const {'transfer', 'card'}.contains(method) ? 100 : 0;
    final body = <String, dynamic>{
      'globalId': 'phone-rc1-sale-$n', 'invoiceNumber': 'B1-T$terminalId-POS-$n',
      'terminalId': terminalId, 'shiftGlobalId': shift,
      'subtotal': 100, 'discount': 0, 'tax': 0, 'total': 100,
      'paid': method == 'credit' ? 0 : 100, 'paymentMethod': method,
      if (method == 'credit') 'customerId': fleet.customerId,
      'cashAmount': cash, 'cashSafeId': fleet.cashSafeId,
      'bankAmount': bank, 'bankSafeId': electronicSafe,
      'clickAmount': click, 'clickSafeId': electronicSafe,
      'paymentParts': [
        if (cash > 0) {'method': 'cash', 'amount': cash, 'safeId': fleet.cashSafeId},
        if (click > 0) {'method': 'click', 'amount': click, 'safeId': electronicSafe,
          if (!noReference) 'reference': 'CLICK-$n'},
        if (bank > 0) {'method': method, 'amount': bank, 'safeId': electronicSafe,
          if (!noReference) 'reference': 'BANK-$n'},
      ],
      'items': [{'productId': fleet.productA, 'quantity': 1, 'unitPrice': 100,
        'discount': 0, 'taxRate': 0, 'taxAmount': 0, 'total': 100, 'quantityInBase': 1}],
    };
    final response = await phone.transport('POST', '/api/m1/pos/sales', {
      ...phone.headers(), 'x-idempotency-key': 'phone-rc1-payment-$n',
      if (proof != null) 'X-Approval-Proof': proof,
    }, jsonEncode(body));
    if (response.status == 200) {
      expect(response.json['invoiceNumber'], body['invoiceNumber'], reason: 'DEFECT-064 printed == stored');
    }
    return response;
  }

  test('owner default grants are present in phone bootstrap; credit remains denied', () async {
    final perms = (bootstrap['policy'] as Map)['permissions'] as List;
    expect(perms, containsAll([
      'pos_payment_card', 'pos_payment_transfer', 'pos_payment_multiple']));
    // Owner 2026-11-15: the BASIC cashier does not hold sales_return_create
    // by default; a return needs a manager approval proof (X-Approval-Proof).
    expect(perms, isNot(contains('sales_return_create')));
    final before = await fleet.count('sales_invoices');
    final denied = await sale('credit');
    expect(denied.status, 403, reason: '$denied');
    expect(denied.json['error'], 'permission_denied:pos_payment_credit');
    expect(await fleet.count('sales_invoices'), before);
  });

  for (final method in ['click', 'transfer', 'mixed', 'card']) {
    test('phone $method posts to BANK safe, not drawer; journal balances', () async {
      final response = await sale(method);
      expect(response.status, 200, reason: '$response');
      final id = response.json['serverId'] as int;
      final bankExpected = method == 'mixed' ? 70.0 : 100.0;
      final bankAccount = await fleet.num1('SELECT linked_account_id FROM safes WHERE id=${fleet.bankSafeId}');
      expect(await fleet.num1('SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id=l.entry_id WHERE e.reference_id=$id '
        "AND e.reference_type IN ('sale','sales_invoice') AND l.account_id=${bankAccount.toInt()}"),
        closeTo(bankExpected, .005));
      expect(await fleet.num1('SELECT coalesce(sum(amount),0) FROM safe_transactions '
        'WHERE reference_id=$id AND safe_id=${fleet.cashSafeId}'), method == 'mixed' ? 30 : 0);
      final entries = await fleet.journalOf(['sale', 'sales_invoice'], id);
      expect(entries, hasLength(1));
      expect(entries.single['d'], entries.single['c']);
      expect((response.json['receipt'] as Map)['paymentParts'], isNotEmpty);
    });
  }

  for (final method in ['card', 'click', 'transfer']) {
    test('phone $method can land in a CLICK safe and debits its linked account', () async {
      final db = fleet.serverDb;
      final safeId = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'Receiving Click $method', safeType: const Value('click'), branchId: Value(fleet.branch1)));
      await db.linkUnlinkedSafesToSubAccounts();
      final response = await sale(method, receivingSafeId: safeId);
      expect(response.status, 200, reason: '$response');
      final id = response.json['serverId'] as int;
      final safe = (await db.getSafeById(safeId))!;
      expect(safe.balance, 100);
      expect(await fleet.num1('SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id=l.entry_id WHERE e.reference_id=$id '
        "AND e.reference_type='sale' AND l.account_id=${safe.linkedAccountId}"), 100);
      final entries = await fleet.journalOf(['sale'], id);
      expect(entries, hasLength(1));
      expect(entries.single['d'], entries.single['c']);
    });
  }

  test('cash receipt debits the receiving drawer linked account and balances', () async {
    final response = await sale('cash');
    expect(response.status, 200, reason: '$response');
    final id = response.json['serverId'] as int;
    final safe = (await fleet.serverDb.getSafeById(fleet.cashSafeId))!;
    expect(await fleet.num1('SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id=l.entry_id WHERE e.reference_id=$id '
      "AND e.reference_type='sale' AND l.account_id=${safe.linkedAccountId}"), 100);
    final entries = await fleet.journalOf(['sale'], id);
    expect(entries, hasLength(1));
    expect(entries.single['d'], entries.single['c']);
  });

  test('missing transfer reference is rejected without a write', () async {
    final before = await fleet.count('sales_invoices');
    final response = await sale('transfer', noReference: true);
    expect(response.status, 422, reason: '$response');
    expect(await fleet.count('sales_invoices'), before);
  });

  test('cashier credit requires an exact manager proof, accepted with the desktop protocol', () async {
    final approval = await phone.post('/api/approvals/grant', {
      'permission': 'pos_payment_credit', 'username': 'manager', 'password': kMgrPw,
    });
    expect(approval.status, 200, reason: '$approval');
    final response = await sale('credit', proof: approval.json['proof'] as String);
    expect(response.status, 200, reason: '$response');
  });

  test('phone return chooses quantities; server freezes original cost and rejects over-return', () async {
    final sold = await sale('cash');
    expect(sold.status, 200, reason: '$sold');
    final originalId = sold.json['serverId'] as int;
    final lookup = await phone.get('/api/m1/pos/returns/invoices');
    expect(lookup.status, 200, reason: '$lookup');
    final invoice = (lookup.json['sales'] as List).cast<Map>().firstWhere((s) => s['id'] == originalId);
    final line = (invoice['items'] as List).single as Map;
    // Owner 2026-11-15: the basic cashier has no sales_return_create default.
    // Without a manager approval proof the return is refused and writes nothing.
    Future<ApiResp> returnWith(Map<String, dynamic> body, {String? proof}) =>
        phone.transport('POST', '/api/m1/pos/returns', {
          ...phone.headers(), 'x-idempotency-key': 'phone-rc1-ret-${++sequence}',
          if (proof != null) 'X-Approval-Proof': proof,
        }, jsonEncode(body));
    Future<String> managerProof() async {
      final g = await phone.post('/api/approvals/grant', {
        'permission': 'sales_return_create', 'username': 'manager', 'password': kMgrPw,
      });
      expect(g.status, 200, reason: '$g');
      return g.json['proof'] as String;
    }
    final beforeNoProof = await fleet.count('sales_invoices');
    final noProof = await returnWith({
      'globalId': 'phone-rc1-return-noproof', 'originalInvoiceId': originalId,
      'paymentMethod': 'cash', 'reason': 'PHONE-RC1-RETURN',
      'items': [{'id': line['id'], 'quantity': .5}],
    });
    expect(noProof.status, 403, reason: '$noProof');
    expect(await fleet.count('sales_invoices'), beforeNoProof);
    final returned = await returnWith({
      'globalId': 'phone-rc1-return', 'originalInvoiceId': originalId,
      'paymentMethod': 'cash', 'reason': 'PHONE-RC1-RETURN',
      'items': [{'id': line['id'], 'quantity': .5, 'costPrice': 999}],
    }, proof: await managerProof());
    expect(returned.status, 200, reason: '$returned');
    final returnId = returned.json['serverId'] as int;
    final persisted = (await fleet.rows('SELECT cost_price, quantity FROM sales_invoice_items WHERE invoice_id=$returnId')).single;
    expect(persisted['cost_price'], 60);
    expect(persisted['quantity'], .5);
    final entries = await fleet.journalOf(['sales_return'], returnId);
    expect(entries, hasLength(1));
    expect(entries.single['d'], entries.single['c']);
    final before = await fleet.count('sales_invoices');
    final excessive = await returnWith({
      'globalId': 'phone-rc1-over-return', 'originalInvoiceId': originalId,
      'paymentMethod': 'cash', 'reason': 'too much',
      'items': [{'id': line['id'], 'quantity': .75}],
    }, proof: await managerProof());
    expect(excessive.status, 403, reason: '$excessive');
    expect(await fleet.count('sales_invoices'), before);
  });

  test('branch manager credit sale passes server credit limit and has balanced ledger', () async {
    await giveTill(fleet.serverDb, fleet.userIds['manager']!);
    final manager = LanDevice(fleet.main.overHttp(fleet.base), 'phone-rc1-manager');
    addTearDown(manager.dispose);
    final offer = await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    expect((await manager.pair(offer.code, kind: 'pos', branchId: fleet.branch1)).status, 200);
    expect((await manager.login('manager', kMgrPw)).status, 200);
    final originalPhone = phone;
    phone = manager;
    final init = await phone.get('/api/m1/pos/bootstrap');
    terminalId = (init.json['policy'] as Map)['terminalId'] as int;
    final opened = await phone.transport('POST', '/api/m1/pos/shifts/open',
      {...phone.headers(), 'x-idempotency-key': 'phone-manager-open'},
      jsonEncode({'globalId': 'phone-rc1-manager-shift', 'openingBalance': 0}));
    expect(opened.status, 201, reason: '$opened');
    shift = 'phone-rc1-manager-shift';
    final created = await sale('credit');
    expect(created.status, 200, reason: '$created');
    final id = created.json['serverId'] as int;
    final stored = (await fleet.rows('SELECT paid, customer_id FROM sales_invoices WHERE id=$id')).single;
    expect(stored['paid'], 0);
    expect(stored['customer_id'], fleet.customerId);
    final entries = await fleet.journalOf(['sale'], id);
    expect(entries, hasLength(1));
    expect(entries.single['d'], entries.single['c']);
    final customer = (await fleet.serverDb.getPartyById(fleet.customerId))!;
    expect(await fleet.num1('SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id=l.entry_id WHERE e.reference_id=$id '
      "AND e.reference_type='sale' AND l.account_id=${customer.accountId}"), 100);
    phone = originalPhone;
    await fleet.checkInvariants(ctx: 'phone payment methods');
  });
}
