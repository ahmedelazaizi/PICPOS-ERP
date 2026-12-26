// CASH-2 on the host: the cash customer never carries a balance through a
// voucher, a cheque or a manual entry, and a holder of the permissions deletes
// a paid sale over DELETE. Same cases on SQLite and PostgreSQL.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart'
    show JournalLine;
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/api_voucher_handler.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

typedef _Route = Future<Response> Function(Request);

void defineCash2HostCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ApiDataHandler data;
  late ApiVoucherHandler vouchers;
  late int userId, cashId, cashAccount, customerId, safeId;
  var seq = 0;

  Future<int> userWith(String name, List<String> codes) async {
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: name, isSystemRole: const Value(false)));
    for (final code in codes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    return db.createUser(
        username: name, password: 'pw-$name-1', displayName: name, roleId: roleId);
  }

  setUp(() async {
    seq = 0;
    db = await open();
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    await db.setSetting('invoice_edit_policy', 'open');
    userId = await userWith('c2-host', const [
      PermissionCodes.treasuryReceiptsCreate,
      PermissionCodes.treasuryPaymentsCreate,
      PermissionCodes.commercialPapersManage,
      PermissionCodes.posExpense,
      PermissionCodes.accountingJournal,
    ]);
    await db.ensureSystemCashParties();
    cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
    cashAccount = (await db.getPartyById(cashId))!.accountId!;
    customerId = await db.insertParty(PartiesCompanion.insert(
        name: 'c2 registered', isCustomer: const Value(true)));
    safeId = (await db.getDefaultSafeByType('cash'))!.id;
    data = ApiDataHandler(db, {});
    vouchers = ApiVoucherHandler(db, {});
  });

  tearDown(() => close());

  Request request(String method, Map<String, dynamic>? body, int? actor) =>
      Request(method, Uri.parse('http://localhost/api/cash2'),
          body: body == null ? null : jsonEncode(body),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: ?actor});

  Future<(int, Map<String, dynamic>)> post(
      _Route route, Map<String, dynamic> body) async {
    final r = await route(request('POST', body, userId));
    return (
      r.statusCode,
      jsonDecode(await r.readAsString()) as Map<String, dynamic>
    );
  }

  Future<String> footprint() async => (await db.customSelect('SELECT '
          '(SELECT COUNT(*) FROM journal_entries) AS je, '
          '(SELECT COUNT(*) FROM safe_transactions) AS st, '
          '(SELECT COUNT(*) FROM commercial_papers) AS cp, '
          '(SELECT SUM(balance) FROM safes) AS sb, '
          '(SELECT SUM(balance) FROM parties) AS pb').getSingle())
      .data
      .toString();

  Future<int> cashMinor() async =>
      FinancialUtils.toMinorUnits((await db.getPartyById(cashId))!.balance);

  /// What an older version left on the cash customer: the card and its entry.
  Future<void> oldBalance(double amount) async {
    final other = (await db.getAccountByCode('313')) ??
        (await db.getAccountByCode('4101'))!;
    await db.accountingDao.createJournalEntry(
      description: 'old shortfall',
      date: DateTime.now(),
      lines: [
        JournalLine(accountId: cashAccount, debit: amount),
        JournalLine(accountId: other.id, credit: amount),
      ],
      referenceType: 'sale',
      referenceId: 990000 + (++seq),
      isAutoPosted: true,
    );
    await db.adjustPartyBalance(cashId, amount);
  }

  Map<String, dynamic> voucher(int party, double amount,
          [Map<String, dynamic> extra = const {}]) =>
      {
        'globalId': 'c2-v-${++seq}',
        'mode': 'standard',
        'amount': amount,
        'discount': 0,
        'category': 'customer_payment',
        'partyId': party,
        'safeId': safeId,
        ...extra,
      };

  final due = DateTime.now().add(const Duration(days: 30)).toIso8601String();
  Map<String, dynamic> paper(int party, String direction) => {
        'paperNumber': 'C2-${++seq}',
        'type': 'cheque',
        'direction': direction,
        'partyId': party,
        'amount': 5,
        'issueDate': DateTime.now().toIso8601String(),
        'dueDate': due,
        'globalId': 'c2-paper-$seq',
      };
  Map<String, dynamic> chequeReceipt(int party) => {
        'globalId': 'c2-chq-${++seq}',
        'category': 'customer_payment',
        'partyId': party,
        'safeId': safeId,
        'cheques': [
          {
            'paperNumber': 'C2-L-$seq',
            'amount': 5,
            'dueDate': due,
            'partyId': party,
          }
        ],
      };

  Future<void> refused(
      String what, _Route route, Map<String, dynamic> body, String code) async {
    final before = await footprint();
    final (status, json) = await post(route, body);
    expect(status, 422, reason: '$what: $json');
    expect(json['code'], code, reason: what);
    expect(json['error'], contains('عميل نقدي'), reason: what);
    expect(await footprint(), before, reason: '$what left a trace');
  }

  test('a cheque on the cash customer is refused on every route', () async {
    const code = 'cash_customer_no_cheque';
    await oldBalance(50); // even with an old balance to settle
    await refused('cheque receipt', vouchers.postChequeReceipt,
        chequeReceipt(cashId), code);
    await refused('voucher', vouchers.postReceiptVoucher,
        voucher(cashId, 5, {'paperType': 'cheque'}), code);
    await refused('receipt', data.postReceipt,
        voucher(cashId, 5, {'paperType': 'cheque'}), code);
    await refused(
        'received paper', data.postCommercialPaper, paper(cashId, 'received'), code);
    await refused(
        'issued paper', data.postCommercialPaper, paper(cashId, 'issued'), code);
  });

  test('a payment to the cash customer is refused on every route', () async {
    const code = 'cash_customer_no_payment';
    final treasury = (await db.getAccountByCode('1111'))!;
    await refused('voucher', vouchers.postPaymentVoucher, voucher(cashId, 5), code);
    await refused('cheque voucher', vouchers.postPaymentVoucher,
        voucher(cashId, 5, {'paperType': 'cheque'}), code);
    await refused(
        'transfer',
        vouchers.postPaymentVoucher,
        voucher(cashId, 5, {
          'mode': 'transfer',
          'treasuryAccount': {'id': treasury.id, 'code': treasury.code},
        }),
        code);
    await refused('its account, without the party', vouchers.postPaymentVoucher,
        {
          ...voucher(cashId, 5, {
            'beneficiaryAccount': {'id': cashAccount},
          }),
          'partyId': null,
        },
        code);
    await refused('expense', data.postExpense, voucher(cashId, 5), code);
  });

  test('cash is received from it only down to zero', () async {
    const code = 'cash_customer_over_receipt';
    await refused('nothing owed', vouchers.postReceiptVoucher,
        voucher(cashId, 0.001), code);
    await oldBalance(7.5);
    for (final (what, _Route route) in [
      ('voucher', vouchers.postReceiptVoucher),
      ('receipt', data.postReceipt),
    ]) {
      await refused(what, route, voucher(cashId, 7.501), code);
      await refused('$what with a discount', route,
          voucher(cashId, 7.5, {'discount': 0.001}), code);
    }

    final (part, partBody) =
        await post(vouchers.postReceiptVoucher, voucher(cashId, 3));
    expect(part, 200, reason: '$partBody');
    final (rest, restBody) =
        await post(data.postReceipt, voucher(cashId, 4, {'discount': 0.5}));
    expect(rest, 200, reason: '$restBody');
    expect(await cashMinor(), 0);
    await refused('settled', data.postReceipt, voucher(cashId, 0.001), code);
  });

  test('a manual entry may only bring its account back to zero', () async {
    const code = 'cash_customer_no_journal';
    final cash = (await db.getAccountByCode('1111'))!;
    Map<String, dynamic> entry(double debit, double credit) => {
          'description': 'c2',
          'date': DateTime.now().toIso8601String(),
          'globalId': 'c2-je-${++seq}',
          'referenceType': 'daily',
          'lines': [
            {'accountId': cashAccount, 'debit': debit, 'credit': credit},
            {'accountId': cash.id, 'debit': credit, 'credit': debit},
          ],
        };
    await refused('debit', data.postJournalEntry, entry(5, 0), code);
    await refused('credit', data.postJournalEntry, entry(0, 5), code);
    await oldBalance(5);
    await refused('further away', data.postJournalEntry, entry(1, 0), code);
    await refused('past zero', data.postJournalEntry, entry(0, 5.001), code);
    final (status, body) = await post(data.postJournalEntry, entry(0, 5));
    expect(status, 200, reason: '$body');
  });

  test('a registered customer is not affected', () async {
    final calls = <(String, _Route, Map<String, dynamic>)>[
      ('receipt', vouchers.postReceiptVoucher, voucher(customerId, 5)),
      ('payment', vouchers.postPaymentVoucher, voucher(customerId, 5)),
      ('cheques', vouchers.postChequeReceipt, chequeReceipt(customerId)),
      ('paper', data.postCommercialPaper, paper(customerId, 'received')),
    ];
    for (final (what, route, body) in calls) {
      final (status, json) = await post(route, body);
      expect(status, 200, reason: '$what: $json');
    }
  });

  test('DELETE /api/sales/<id> acts as the signed-in user', () async {
    final sales = ApiSalesHandler(db, {});
    final product = await db.insertProduct(ProductsCompanion.insert(
        code: 'C2-P',
        name: 'C2',
        salePrice: const Value(10),
        costPrice: const Value(5),
        trackInventory: const Value(false)));
    final warehouse = (await db.getDefaultWarehouse())!.id;
    Future<int> paidSale() => db.createSalesInvoice(
          invoiceNumber: 'C2-S-${++seq}',
          warehouseId: warehouse,
          userId: userId,
          customerId: customerId,
          subtotal: 10,
          discount: 0,
          tax: 0,
          total: 10,
          paid: 10,
          paymentMethod: 'cash',
          items: [
            SalesInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: product,
                quantity: 1,
                unitPrice: 10,
                total: 10,
                costPrice: const Value(5)),
          ],
        );
    Future<int> delete(int id, int? actor) async =>
        (await sales.deleteSalesInvoice(request('DELETE', null, actor), '$id'))
            .statusCode;
    Future<String> status(int id) async =>
        (await db.getSalesInvoiceById(id))?.status ?? 'voided';

    final deleter = await userWith('c2-del', [PermissionCodes.salesDelete]);
    final both = await userWith('c2-both',
        [PermissionCodes.salesDelete, PermissionCodes.voidPaidInvoice]);
    final id = await paidSale();

    expect(await delete(id, userId), 403, reason: 'no sales_delete');
    expect(await delete(id, deleter), 403, reason: 'no void_paid_invoice');
    expect(await delete(id, null), isNot(200), reason: 'nobody signed in');
    expect(await status(id), isNot('voided'));
    expect(await delete(id, both), 200);
    expect(await status(id), 'voided');
  });
}
