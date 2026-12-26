// CASH-2: «the cash customer is always cash, never short» — every path that
// moves its balance, through the repositories the screens call and the
// interceptors a client device uses.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart'
    show JournalLine;
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/services/cheque_receipt_service.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/tls_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../scenarios/scenario_world.dart';

final _refused = throwsA(isA<Object>()
    .having((e) => '$e', 'message', contains('عميل نقدي')));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late ScenarioWorld w;
  late AppDatabase db;
  late int cashId, customerId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    w = await ScenarioWorld.create();
    db = w.db;
    await db.ensureSystemCashParties();
    cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
    customerId = await w.addCustomer('c2 registered');
  });
  tearDown(() => w.dispose());

  Future<String> footprint() async => (await db.customSelect('SELECT '
          '(SELECT COUNT(*) FROM journal_entries) AS je, '
          '(SELECT COUNT(*) FROM safe_transactions) AS st, '
          '(SELECT COUNT(*) FROM commercial_papers) AS cp, '
          '(SELECT COUNT(*) FROM sync_outbox) AS ob, '
          '(SELECT SUM(balance) FROM safes) AS sb, '
          '(SELECT SUM(balance) FROM parties) AS pb').getSingle())
      .data
      .toString();

  Future<void> refused(String what, Future<Object?> Function() act) async {
    final before = await footprint();
    await expectLater(act(), _refused, reason: what);
    expect(await footprint(), before, reason: '$what left a trace');
  }

  final now = DateTime.now();
  final due = now.add(const Duration(days: 30));

  ChequeReceiptRequest cheque(int party) => ChequeReceiptRequest(
        globalId: 'c2-chq-$party',
        safeId: w.cashSafeId,
        category: 'customer_payment',
        partyId: party,
        lines: [
          ChequeReceiptLine(
              number: 'C2-1',
              amount: 5,
              dueDate: due,
              issueDate: now,
              partyId: party),
        ],
      );

  test('the repositories behind the dialogs refuse cheques and payments',
      () async {
    final treasury = w.container.read(treasuryRepositoryProvider);
    final papers = w.container.read(commercialPapersRepositoryProvider);
    final account = (await db.getAccountByCode('1111'))!.id;
    await w.grant(PermissionCodes.treasuryReceiptsCreate);
    await w.grant(PermissionCodes.treasuryPaymentsCreate);

    await refused(
        'cheque voucher',
        () => treasury.createReceiptVoucher(
            amount: 5,
            category: 'customer_payment',
            partyId: cashId,
            safeId: w.cashSafeId,
            paperType: 'cheque'));
    await refused('cheque receipt', () => db.createChequeReceipt(cheque(cashId)));
    for (final direction in ['received', 'issued']) {
      await refused(
          '$direction paper',
          () => papers.createPaper(
              paperNumber: 'C2-9',
              type: 'cheque',
              direction: direction,
              partyId: cashId,
              amount: 5,
              issueDate: now,
              dueDate: due,
              globalId: 'c2-p-$direction'));
    }
    await refused(
        'payment',
        () => treasury.createPaymentVoucher(
            amount: 5,
            category: 'other',
            partyId: cashId,
            safeId: w.cashSafeId));
    for (final receipt in [true, false]) {
      await refused(
          'transfer receipt=$receipt',
          () => treasury.createAccountTransferVoucher(
              isReceipt: receipt,
              amount: 5,
              treasuryAccountId: account,
              category: 'customer_payment',
              userId: w.userId,
              partyId: cashId));
    }
  });

  test('a cheque is not endorsed to the cash customer', () async {
    final paper =
        (await db.createChequeReceipt(cheque(customerId))).paperIds.single;
    await refused(
        'reissue',
        () => db.reissueToParty(
            paperId: paper, newPartyId: cashId, changedBy: w.userId));
    await refused(
        'endorse',
        () => db.changePaperStatus(
            paperId: paper,
            newStatus: 'endorsed',
            changedBy: w.userId,
            endorsedToPartyId: cashId));
    expect((await db.getCommercialPaper(paper))!.status, 'pending');
  });

  test('a cash sale is returned in cash, never left as a credit', () async {
    final product = await w.addProduct('C2-R', stock: 10);
    final sale = await w.sell([w.line(product, 2, 100)]);
    final invoice = (await db.getSalesInvoiceById(sale.invoiceId!))!;
    expect(invoice.customerId, cashId);
    final item = (await db.getSalesInvoiceItems(invoice.id)).single;
    final p = (await db.getProductById(product))!;
    Future<bool> giveBack(ReturnRefundMode mode) =>
        w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: invoice,
          returnQuantities: {item.id: 1},
          productCache: {
            product: ProductEntity(
                id: p.id,
                name: p.name,
                code: p.code,
                salePrice: p.salePrice,
                costPrice: p.costPrice,
                currentStock: p.currentStock,
                minStock: p.minStock,
                trackInventory: p.trackInventory),
          },
          reason: 'c2',
          userId: w.userId,
          userName: 'c2',
          refundMode: mode,
        );

    await refused('deferred', () => giveBack(ReturnRefundMode.deferred));
    expect(await w.stock(product), 8);
    expect(await giveBack(ReturnRefundMode.immediate), isTrue);
    expect(await w.partyBalance(cashId), 0);
    expect(await w.safeBalance(), closeTo(100, kEps));
  });

  test('its card is not edited by hand', () async {
    final party = (await db.getPartyById(cashId))!;
    await db.updateParty(party.copyWith(name: 'c2 cash', balance: 50));
    final after = (await db.getPartyById(cashId))!;
    expect((after.name, after.balance), ('c2 cash', 0));
  });

  test('selling an asset to it: cash leaves no balance, credit is refused',
      () async {
    Future<int> account(String code) => db.into(db.accounts).insert(
        AccountsCompanion.insert(
            code: code,
            name: code,
            accountType: 'asset',
            accountNature: const Value('detail')));
    final category = await db.into(db.assetCategories).insert(
        AssetCategoriesCompanion.insert(
            name: 'c2',
            accountId: Value(await account('C2-1291')),
            depreciationAccountId: Value(await account('C2-1391'))));
    Future<int> request(String code, String collection) async {
      final asset = await db.into(db.fixedAssets).insert(
          FixedAssetsCompanion.insert(
              code: code,
              name: code,
              categoryId: category,
              purchasePrice: 100,
              purchaseDate: DateTime(2026),
              usefulLifeYears: 5));
      return db.createAssetDisposalRequest(
          assetId: asset,
          disposalDate: now,
          method: 'sale',
          disposalValue: 100,
          collectionMethod: collection,
          reason: 'c2',
          buyerPartyId: cashId);
    }

    final onCredit = await request('C2-A', 'credit');
    await refused('credit',
        () => db.approveAssetDisposal(onCredit, approvedBy: w.userId));
    final inCash = await request('C2-B', 'cash');
    await db.approveAssetDisposal(inCash,
        safeId: w.cashSafeId, approvedBy: w.userId);
    expect(await w.partyBalance(cashId), 0);
    expect(await w.safeBalance(), closeTo(100, kEps));
  });

  test('two drafts written against one old balance do not both post', () async {
    await w.grant(PermissionCodes.accountingJournal);
    await w.grant(PermissionCodes.accountingJournalApprove);
    final books = w.container.read(accountingRepositoryProvider);
    final party = (await db.getPartyById(cashId))!;
    final cash = (await db.getAccountByCode('1111'))!.id;
    await db.accountingDao.createJournalEntry(
      description: 'old shortfall',
      date: now,
      lines: [
        JournalLine(accountId: party.accountId!, debit: 5),
        JournalLine(accountId: cash, credit: 5),
      ],
      referenceType: 'sale',
      referenceId: 990001,
      isAutoPosted: true,
    );
    final maker = (await db.select(db.users).get())
        .firstWhere((u) => u.username == 'admin')
        .id;
    final drafts = [
      for (var i = 0; i < 2; i++)
        await db.accountingDao.createJournalEntry(
          description: 'c2 draft $i',
          date: now,
          lines: [
            JournalLine(accountId: cash, debit: 5),
            JournalLine(accountId: party.accountId!, credit: 5),
          ],
          referenceType: 'daily',
          asDraft: true,
          createdBy: maker,
        ),
    ];
    await books.approveJournalEntry(drafts.first, w.userId);
    await refused(
        'second draft', () => books.approveJournalEntry(drafts.last, w.userId));
  });

  test('a client device refuses before anything is sent or queued', () async {
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance.setServerAddress('http://127.0.0.1:9');
    addTearDown(() {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      TlsTrust.resetSharedClientForTest();
    });
    Future<Object?> voucher(
            {required bool receipt,
            bool transfer = false,
            bool dialog = false,
            String? paperType}) =>
        ClientVoucherInterceptor.submit(
            isReceipt: receipt,
            transfer: transfer,
            dialog: dialog,
            globalId: 'c2-client-$receipt-$transfer-$dialog-$paperType',
            amount: 5,
            category: 'customer_payment',
            partyId: cashId,
            safeId: w.cashSafeId,
            paperType: paperType);

    await refused('receipt', () => voucher(receipt: true));
    await refused('dialog receipt', () => voucher(receipt: true, dialog: true));
    await refused('cheque', () => voucher(receipt: true, paperType: 'cheque'));
    await refused('payment', () => voucher(receipt: false));
    await refused('dialog payment', () => voucher(receipt: false, dialog: true));
    await refused('transfer', () => voucher(receipt: false, transfer: true));
    await refused('old receipt', () => ClientWriteInterceptor.createReceipt(
        amount: 5,
        category: 'customer_payment',
        partyId: cashId,
        safeId: w.cashSafeId,
        globalId: 'c2-old-r'));
    await refused('expense', () => ClientWriteInterceptor.createExpense(
        amount: 5,
        category: 'other',
        partyId: cashId,
        safeId: w.cashSafeId,
        globalId: 'c2-old-p'));
    await refused('cheques', () => ClientChequeReceiptInterceptor.submit(
        cheque(cashId)));
    await refused('paper', () => ClientWriteInterceptor.createCommercialPaper(
        paperNumber: 'C2-7',
        type: 'cheque',
        direction: 'received',
        partyId: cashId,
        amount: 5,
        issueDate: now,
        dueDate: due,
        globalId: 'c2-old-c'));
  });
}
