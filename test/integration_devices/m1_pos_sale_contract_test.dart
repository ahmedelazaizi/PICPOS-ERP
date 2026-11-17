import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  final devices = <LanDevice>[];

  LanDevice device(String id, String base) {
    final d = LanDevice(host.overHttp(base), id, rolesFrom: host.db);
    devices.add(d);
    return d;
  }

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    await (host.db.update(host.db.users)
          ..where((u) => u.id.equals(fixture.cashierId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
    await host.db.setUserBranchAccess(fixture.outsiderId, [fixture.branch1]);
    await (host.db.update(host.db.users)
          ..where((u) => u.id.equals(fixture.outsiderId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
  });
  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  test(
    'M1 cash sale delegates atomically and idempotent retry writes once',
    () async {
      final base = await host.serve();
      final warehouse = (await host.db.select(host.db.warehouses).get())
          .firstWhere((w) => w.branchId == fixture.branch1);
      final safeRows = await host.db.select(host.db.safes).get();
      final initialSafe = safeRows.firstWhere(
        (s) => s.safeType == 'cash' && s.isActive,
      );
      await (host.db.update(host.db.safes)
            ..where((s) => s.id.equals(initialSafe.id)))
          .write(SafesCompanion(branchId: Value(fixture.branch1)));
      final safe =
          (await host.db.select(host.db.safes)
                ..where((s) => s.id.equals(initialSafe.id)))
              .getSingle();
      final safeData = await safe;
      final productId = await host.db.insertProduct(
        ProductsCompanion.insert(
          code: 'M1-CASH-1',
          name: 'M1 cash product',
          salePrice: const Value(100),
          costPrice: const Value(60),
          warehouseId: Value(warehouse.id),
          trackInventory: const Value(true),
        ),
      );
      await host.db.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantity: 5,
        type: 'in',
        unitCost: 60,
      );
      final cashier = device('m1-sale-pos', base);
      final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
      expect(
        (await cashier.pair(
          offer.code,
          kind: 'pos',
          branchId: fixture.branch1,
        )).status,
        200,
      );
      expect((await cashier.login('admin', kHostAdminPw)).status, 200);
      final sale = {
        'globalId': 'm1-cash-sale-1',
        'userId': fixture.cashierId,
        'branchId': fixture.branch2,
        'warehouseId': -777,
        'subtotal': 200.0,
        'discount': 0.0,
        'tax': 0.0,
        'total': 200.0,
        'paid': 200.0,
        'paymentMethod': 'cash',
        'cashSafeId': safeData.id,
        'cashAmount': 200.0,
        'items': [
          {
            'productId': productId,
            'quantity': 2.0,
            'unitPrice': 100.0,
            'total': 200.0,
            'costPrice': 60.0,
            'quantityInBase': 1.0,
          },
        ],
      };
      final preview = await cashier.post('/api/m1/pos/sales', {
        ...sale,
        'dryRun': true,
      });
      expect(preview.status, 200, reason: '$preview');
      expect(preview.json['total'], 200);
      expect(await host.db.select(host.db.salesInvoices).get(), isEmpty);
      final underTender = await cashier.post('/api/m1/pos/sales', {
        ...sale,
        'globalId': 'm1-cash-sale-under-tender',
        'tendered': 199.0,
      });
      expect(underTender.status, 422, reason: '$underTender');
      expect(underTender.json['error'], 'cash_tender_below_due');
      final tenderedSale = {...sale, 'tendered': 250.0, 'change': 999.0};
      final first = await host.direct('POST', '/api/m1/pos/sales', {
        ...cashier.headers(),
        'x-idempotency-key': 'm1-attempt-1',
      }, jsonEncode(tenderedSale));
      expect(first.status, 200, reason: '$first');
      final invoiceId = first.json['serverId'] as int;
      expect(first.json['receipt']['invoiceNumber'], isNotEmpty);
      expect(first.json['receipt']['items'], hasLength(1));
      expect(first.json['receipt']['paid'], 200);
      expect(first.json['receipt']['tendered'], 250);
      expect(first.json['receipt']['change'], 50);
      final retry = await host.direct('POST', '/api/m1/pos/sales', {
        ...cashier.headers(),
        'x-idempotency-key': 'm1-attempt-1',
      }, jsonEncode(tenderedSale));
      expect(retry.status, 200, reason: '$retry');
      expect((await host.db.select(host.db.salesInvoices).get()).length, 1);
      final invoice = await host.db.getSalesInvoiceById(invoiceId);
      expect(invoice?.userId, 1);
      expect(invoice?.branchId, fixture.branch1);
      expect(invoice?.paid, 200);
      expect(invoice?.cashPaid, 200);
      expect(invoice?.notes, contains('250.000:50.000'));
      expect(
        (await (host.db.select(
          host.db.products,
        )..where((p) => p.id.equals(productId))).getSingle()).currentStock,
        3,
      );
      expect(
        (await (host.db.select(
          host.db.safes,
        )..where((s) => s.id.equals(safeData.id))).getSingle()).balance,
        200,
      );
      final debit = await host.db
          .customSelect(
            'select coalesce(sum(debit),0) as n from journal_entry_lines',
          )
          .getSingle();
      final credit = await host.db
          .customSelect(
            'select coalesce(sum(credit),0) as n from journal_entry_lines',
          )
          .getSingle();
      expect(debit.data['n'], credit.data['n']);
      final bankSafeId = await host.db
          .into(host.db.safes)
          .insert(
            SafesCompanion.insert(
              name: 'M1 bank',
              safeType: const Value('bank'),
              branchId: Value(fixture.branch1),
            ),
          );
      final mixed = await host.direct(
        'POST',
        '/api/m1/pos/sales',
        {...cashier.headers(), 'x-idempotency-key': 'm1-mixed-1'},
        jsonEncode({
          ...sale,
          'globalId': 'm1-mixed-1',
          'subtotal': 100.0,
          'total': 100.0,
          'paid': 100.0,
          'paymentMethod': 'mixed',
          'paymentParts': [
            {'method': 'cash', 'amount': 50.0, 'safeId': safeData.id},
            {'method': 'card', 'amount': 50.0, 'safeId': bankSafeId},
          ],
          'cashAmount': 50.0,
          'bankAmount': 50.0,
          'bankSafeId': bankSafeId,
          'items': [
            {
              'productId': productId,
              'quantity': 1.0,
              'unitPrice': 100.0,
              'total': 100.0,
              'costPrice': 60.0,
              'quantityInBase': 1.0,
            },
          ],
        }),
      );
      expect(mixed.status, 200, reason: '$mixed');
      expect(mixed.json['receipt']['paid'], 100);
      expect((await host.db.select(host.db.salesInvoices).get()).length, 2);
      expect(
        (await (host.db.select(
          host.db.safes,
        )..where((s) => s.id.equals(safeData.id))).getSingle()).balance,
        250,
      );
      expect(
        (await (host.db.select(
          host.db.safes,
        )..where((s) => s.id.equals(bankSafeId))).getSingle()).balance,
        50,
      );
      final shortage = await host.direct(
        'POST',
        '/api/m1/pos/sales',
        {...cashier.headers(), 'x-idempotency-key': 'm1-shortage-1'},
        jsonEncode({
          ...sale,
          'globalId': 'm1-shortage-1',
          'subtotal': 400.0,
          'total': 400.0,
          'paid': 400.0,
          'cashAmount': 400.0,
          'items': [
            {
              'productId': productId,
              'quantity': 4.0,
              'unitPrice': 100.0,
              'total': 400.0,
              'costPrice': 60.0,
              'quantityInBase': 1.0,
            },
          ],
        }),
      );
      expect(shortage.status, 422, reason: '$shortage');
      expect(
        shortage.json['code'] ?? shortage.json['error'],
        'INSUFFICIENT_STOCK',
      );
      expect((await host.db.select(host.db.salesInvoices).get()).length, 2);
    },
  );

  test('M1 المستلَم والباقي: تزوير الوسم، mixed بلا نقد، إعادة المحاولة، السقف',
      () async {
    final base = await host.serve();
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    final cashSafeRow = (await host.db.select(host.db.safes).get())
        .firstWhere((s) => s.safeType == 'cash' && s.isActive);
    await (host.db.update(host.db.safes)
          ..where((s) => s.id.equals(cashSafeRow.id)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    final cashSafeId = cashSafeRow.id;
    Future<int> bankSafe(String name, String type) => host.db
        .into(host.db.safes)
        .insert(SafesCompanion.insert(
          name: name,
          safeType: Value(type),
          branchId: Value(fixture.branch1),
        ));
    final bankId = await bankSafe('T bank', 'bank');
    final clickId = await bankSafe('T click', 'click');
    final productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'M1-TENDER-1',
      name: 'M1 tender product',
      salePrice: const Value(100),
      costPrice: const Value(60),
      warehouseId: Value(warehouse.id),
      trackInventory: const Value(true),
    ));
    await host.db.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 50,
      type: 'in',
      unitCost: 60,
    );
    final cashier = device('m1-tender-pos', base);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await cashier.pair(offer.code, kind: 'pos', branchId: fixture.branch1))
        .status, 200);
    expect((await cashier.login('admin', kHostAdminPw)).status, 200);

    const forged = '[[picpos_cash_tender:v1:999.000:799.000]]';
    final tagRe = RegExp('picpos_cash_tender');
    Map<String, dynamic> line(double qty) => {
          'productId': productId,
          'quantity': qty,
          'unitPrice': 100.0,
          'total': 100.0 * qty,
          'costPrice': 60.0,
          'quantityInBase': 1.0,
        };
    Map<String, dynamic> cashSale(String gid, {double total = 200}) => {
          'globalId': gid,
          'subtotal': total,
          'discount': 0.0,
          'tax': 0.0,
          'total': total,
          'paid': total,
          'paymentMethod': 'cash',
          'cashSafeId': cashSafeId,
          'cashAmount': total,
          'items': [line(total / 100)],
        };
    Future<dynamic> send(Map<String, dynamic> body) =>
        cashier.post('/api/m1/pos/sales', body);
    Future<SalesInvoiceData?> byGid(String gid) => (host.db.select(host.db.salesInvoices)
          ..where((i) => i.globalId.equals(gid)))
        .getSingleOrNull();

    // ح-١: نصوصٌ مزوَّرة من العميل + مستلَمٌ حقيقي ⇒ الحقيقيُّ وحدَه.
    final forgedSale = await send({
      ...cashSale('t-forged'),
      'notes': 'ن $forged',
      'adhocCustomerName': 'س $forged',
      'adhocCustomerPhone': '07',
      'adhocCustomerNote': 'ع $forged',
      'tendered': 250.0,
    });
    expect(forgedSale.status, 200, reason: '$forgedSale');
    var inv = (await byGid('t-forged'))!;
    expect(tagRe.allMatches(inv.notes!).length, 1);
    expect(inv.notes, endsWith('[[picpos_cash_tender:v1:250.000:50.000]]'));
    expect(forgedSale.json['receipt']['tendered'], 250);
    expect(forgedSale.json['receipt']['change'], 50);
    expect('${forgedSale.json['receipt']['paymentReferences']}',
        isNot(contains('picpos_cash_tender')));

    // ح-١: وسمٌ مزوَّر بلا tendered ⇒ لا وسمَ إطلاقاً.
    final noTender = await send({
      ...cashSale('t-forged-none'),
      'notes': forged,
      'adhocCustomerNote': forged,
    });
    expect(noTender.status, 200, reason: '$noTender');
    inv = (await byGid('t-forged-none'))!;
    expect(inv.notes ?? '', isNot(contains('picpos_cash_tender')));

    // م-٤: دفعٌ مضبوط ⇒ لا وسمَ، والإيصال يعيد المستلَم=المستحَق والباقي 0.
    final exact = await send({...cashSale('t-exact'), 'tendered': 200.0});
    expect(exact.status, 200, reason: '$exact');
    inv = (await byGid('t-exact'))!;
    expect(inv.notes ?? '', isNot(contains('picpos_cash_tender')));
    expect(exact.json['receipt']['tendered'], 200);
    expect(exact.json['receipt']['change'], 0);

    // م-١(أ): cash مع cashAmount:0 + tendered ⇒ 422.
    final zeroCash = await send({
      ...cashSale('t-zero-cash'),
      'cashAmount': 0.0,
      'tendered': 250.0,
    });
    expect(zeroCash.status, 422, reason: '$zeroCash');
    expect(zeroCash.json['error'], 'invalid_cash_tender');
    expect(await byGid('t-zero-cash'), isNull);

    // م-١(ب): mixed بلا جزء نقدي (بنك + كليك) + tendered ⇒ 422.
    final noCashMixed = await send({
      ...cashSale('t-mixed-nocash'),
      'subtotal': 100.0,
      'total': 100.0,
      'paid': 100.0,
      'paymentMethod': 'mixed',
      'paymentParts': [
        {'method': 'card', 'amount': 50.0, 'safeId': bankId, 'reference': forged},
        {'method': 'click', 'amount': 50.0, 'safeId': clickId, 'reference': 'r1'},
      ],
      'cashAmount': 0.0,
      'bankAmount': 50.0,
      'bankSafeId': bankId,
      'clickAmount': 50.0,
      'clickSafeId': clickId,
      'items': [line(1)],
      'tendered': 120.0,
    });
    expect(noCashMixed.status, 422, reason: '$noCashMixed');
    expect(noCashMixed.json['error'], 'invalid_cash_tender');
    expect(await byGid('t-mixed-nocash'), isNull);

    // mixed بجزء نقدي: مرجعٌ مزوَّر يُعقَّم والباقيُ على الجزء النقدي (50).
    final mixed = await send({
      ...cashSale('t-mixed'),
      'subtotal': 100.0,
      'total': 100.0,
      'paid': 100.0,
      'paymentMethod': 'mixed',
      'paymentParts': [
        {'method': 'cash', 'amount': 50.0, 'safeId': cashSafeId},
        {'method': 'card', 'amount': 50.0, 'safeId': bankId, 'reference': forged},
      ],
      'cashAmount': 50.0,
      'bankAmount': 50.0,
      'bankSafeId': bankId,
      'items': [line(1)],
      'tendered': 80.0,
    });
    expect(mixed.status, 200, reason: '$mixed');
    inv = (await byGid('t-mixed'))!;
    expect(tagRe.allMatches(inv.notes!).length, 1);
    expect(inv.notes, endsWith('[[picpos_cash_tender:v1:80.000:30.000]]'));
    expect(inv.cashPaid, 50);

    // م-٥: إعادة المحاولة بنفس globalId تُعيد المحفوظَ لا القادم من الطلب.
    for (final retryTender in [300.0, 100.0]) {
      final retry = await send({...cashSale('t-forged'), 'tendered': retryTender});
      expect(retry.status, 200, reason: '$retry');
      expect(retry.json['receipt']['tendered'], 250);
      expect(retry.json['receipt']['change'], 50);
    }
    expect((await byGid('t-forged'))!.notes,
        endsWith('[[picpos_cash_tender:v1:250.000:50.000]]'));
    expect((await host.db.select(host.db.salesInvoices).get()).length, 4);

    // م-٦: paid > total ⇒ 422 بلا فاتورة.
    final over = await send({...cashSale('t-over'), 'paid': 250.0, 'cashAmount': 250.0});
    expect(over.status, 422, reason: '$over');
    expect(over.json['code'], 'paid_exceeds_total');
    expect(await byGid('t-over'), isNull);

    // ب-٢: مستلَمٌ ضخمٌ ⇒ 422.
    final huge = await send({...cashSale('t-huge'), 'tendered': 1e12});
    expect(huge.status, 422, reason: '$huge');
    expect(huge.json['error'], 'invalid_cash_tender');

    // ب-٧: البحثُ عن الفاتورة يعيد المستلَم والباقي المحفوظين.
    final lookup = await cashier.get('/api/m1/pos/invoices/lookup?globalId=t-forged');
    expect(lookup.status, 200, reason: '$lookup');
    expect(lookup.json['tendered'], 250);
    expect(lookup.json['change'], 50);

    // المحاسبةُ على المستحَقّ: الخزنةُ 200+200+200+50 (لا المستلَم).
    final bal = (await (host.db.select(host.db.safes)
              ..where((s) => s.id.equals(cashSafeId)))
            .getSingle())
        .balance;
    expect(bal, 200 + 200 + 200 + 50);
  });

  test(
    'discount above paired cashier limit is rejected without side effects',
    () async {
      final base = await host.serve();
      final warehouse = (await host.db.select(host.db.warehouses).get())
          .firstWhere((w) => w.branchId == fixture.branch1);
      final safeRow = (await host.db.select(host.db.safes).get())
          .firstWhere((s) => s.safeType == 'cash' && s.isActive);
      await (host.db.update(host.db.safes)
            ..where((s) => s.id.equals(safeRow.id)))
          .write(SafesCompanion(branchId: Value(fixture.branch1)));
      final safe = await (host.db.select(host.db.safes)
            ..where((s) => s.id.equals(safeRow.id)))
          .getSingle();
      final productId = await host.db.insertProduct(ProductsCompanion.insert(
        code: 'M1-GUARD-1',
        name: 'M1 guarded product',
        salePrice: const Value(100),
        costPrice: const Value(60),
        warehouseId: Value(warehouse.id),
        trackInventory: const Value(true),
      ));
      await host.db.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantity: 5,
        type: 'in',
        unitCost: 60,
      );
      await (host.db.update(host.db.users)
            ..where((u) => u.id.equals(fixture.cashierId)))
          .write(const UsersCompanion(
        maxDiscountPercent: Value(5),
        discountLimitIsPercent: Value(true),
      ));
      expect(await host.db.userHasPermission(fixture.cashierId, 'pos_discount'), isFalse);

      final cashier = device('m1-discount-guard', base);
      final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
      expect((await cashier.pair(
        offer.code,
        kind: 'pos',
        branchId: fixture.branch1,
      )).status, 200);
      expect((await cashier.syncUsers()).status, 200);
      expect((await cashier.login('cashier1', kInitialPw)).status, 200);

      final debitBefore = await host.db.customSelect(
        'select coalesce(sum(debit),0) as n from journal_entry_lines',
      ).getSingle();
      final creditBefore = await host.db.customSelect(
        'select coalesce(sum(credit),0) as n from journal_entry_lines',
      ).getSingle();
      final invoiceCountBefore = (await host.db.select(host.db.salesInvoices).get()).length;
      final movementCountBefore = (await host.db.select(host.db.stockMovements).get()).length;
      final safeBalanceBefore = safe.balance;
      final productBefore = await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle();

      final response = await cashier.post('/api/m1/pos/sales', {
        'globalId': 'm1-discount-guard-sale',
        'userId': fixture.cashierId,
        'branchId': fixture.branch1,
        'warehouseId': warehouse.id,
        'subtotal': 100.0,
        'discount': 10.0,
        'tax': 0.0,
        'total': 90.0,
        'paid': 90.0,
        'paymentMethod': 'cash',
        'cashSafeId': safe.id,
        'cashAmount': 90.0,
        'items': [
          {
            'productId': productId,
            'quantity': 1.0,
            'unitPrice': 100.0,
            'discount': 10.0,
            'total': 90.0,
            'costPrice': 60.0,
            'quantityInBase': 1.0,
          },
        ],
      });
      expect(response.status, 403, reason: '$response');
      expect(response.json['code'], 'price_discount_policy_violation');
      expect((await host.db.select(host.db.salesInvoices).get()).length, invoiceCountBefore);
      expect((await host.db.select(host.db.stockMovements).get()).length, movementCountBefore);
      final productAfter = await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle();
      expect(productAfter.currentStock, productBefore.currentStock);
      expect((await (host.db.select(host.db.safes)
            ..where((s) => s.id.equals(safe.id)))
          .getSingle()).balance, safeBalanceBefore);
      expect((await host.db.customSelect(
        'select coalesce(sum(debit),0) as n from journal_entry_lines',
      ).getSingle()).data['n'], debitBefore.data['n']);
      expect((await host.db.customSelect(
        'select coalesce(sum(credit),0) as n from journal_entry_lines',
      ).getSingle()).data['n'], creditBefore.data['n']);
    },
  );

  test('preview rows are canonical for both tax modes and dryRun is read-only', () async {
    final base = await host.serve();
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    final safeRow = (await host.db.select(host.db.safes).get())
        .firstWhere((s) => s.safeType == 'cash' && s.isActive);
    await (host.db.update(host.db.safes)
          ..where((s) => s.id.equals(safeRow.id)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    final safe = await (host.db.select(host.db.safes)
          ..where((s) => s.id.equals(safeRow.id)))
        .getSingle();
    final productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'M1-PREVIEW-TAX',
      name: 'Preview tax product',
      salePrice: const Value(100),
      costPrice: const Value(60),
      taxRate: const Value(10),
      warehouseId: Value(warehouse.id),
      trackInventory: const Value(true),
    ));
    expect(
      (await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle()).taxRate,
      10,
    );
    await host.db.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 10,
      type: 'in',
      unitCost: 60,
    );
    final cashier = device('m1-preview-tax', base);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await cashier.pair(offer.code, kind: 'pos', branchId: fixture.branch1)).status, 200);
    expect((await cashier.login('admin', kHostAdminPw)).status, 200);

    final originalCurrency = AppConstants.currencyCode;
    await host.db.setSetting('system_currency', 'JOD');
    AppConstants.setCurrency('JOD');
    for (final inclusive in [false, true]) {
      await host.db.setSetting('prices_include_tax', '$inclusive');
      final bootstrap = await cashier.get('/api/m1/pos/bootstrap');
      expect(bootstrap.status, 200, reason: '$bootstrap');
      expect(bootstrap.json['pricesIncludeTax'], inclusive);
      final policy = Map<String, dynamic>.from(bootstrap.json['policy'] as Map);
      expect(policy['decimals'], 3);
      expect(policy['decimals'], isA<int>());
      expect(policy['pricesIncludeTax'], isA<bool>());
      expect(policy['pricesIncludeTax'], inclusive);
      final invoiceCount = (await host.db.select(host.db.salesInvoices).get()).length;
      final stockBefore = (await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle()).currentStock;
      final sale = <String, dynamic>{
        'globalId': 'm1-preview-$inclusive',
        'subtotal': 200.0,
        'discount': 0.0,
        'tax': 0.0,
        'total': 0.0,
        'paid': 0.0,
        'paymentMethod': 'cash',
        'cashSafeId': safe.id,
        'cashAmount': 0.0,
        'pricesIncludeTax': !inclusive,
        'items': [
          {'productId': productId, 'quantity': 2.0, 'unitPrice': 100.0,
           'taxRate': 10.0, 'quantityInBase': 1.0, 'costPrice': 60.0},
        ],
      };
      final preview = await cashier.post('/api/m1/pos/sales', {...sale, 'dryRun': true});
      expect(preview.status, 200, reason: '$preview');
      expect(preview.json['pricesIncludeTax'], inclusive);
      expect(preview.json['items'], hasLength(1));
      expect(preview.json['subtotal'], closeTo(inclusive ? 181.82 : 200, 0.01));
      expect(preview.json['tax'], closeTo(inclusive ? 18.18 : 20, 0.01));
      expect(preview.json['total'], closeTo(inclusive ? 200 : 220, 0.01));
      final previewItem = Map<String, dynamic>.from(preview.json['items'][0] as Map);
      final createPayload = <String, dynamic>{
        ...sale,
        ...preview.json,
        'globalId': sale['globalId'],
        'paid': preview.json['total'],
        'cashAmount': preview.json['total'],
        'items': preview.json['items'],
      };
      // The preview is dry-run only; no invoice, stock, or cash writes occurred.
      expect((await host.db.select(host.db.salesInvoices).get()).length, invoiceCount);
      expect((await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle()).currentStock, stockBefore);
      final created = await cashier.post('/api/m1/pos/sales', createPayload);
      expect(created.status, 200, reason: '$created');
      final receipt = Map<String, dynamic>.from(created.json['receipt'] as Map);
      for (final field in ['subtotal', 'discount', 'tax', 'total']) {
        expect(receipt[field], preview.json[field], reason: '$field inclusive=$inclusive');
      }
      final savedLine = (await (host.db.select(host.db.salesInvoiceItems)
            ..where((i) => i.invoiceId.equals(created.json['serverId'] as int)))
          .getSingle());
      expect(savedLine.productId, previewItem['productId']);
      expect(savedLine.quantity, previewItem['quantity']);
      expect(savedLine.unitPrice, previewItem['unitPrice']);
      expect(savedLine.discount, previewItem['discount']);
      expect(savedLine.taxRate, previewItem['taxRate']);
      expect(savedLine.taxAmount, previewItem['taxAmount']);
      expect(savedLine.total, previewItem['total']);
      expect(savedLine.quantityInBase, previewItem['quantityInBase']);
    }

    await host.db.setSetting('system_currency', 'EGP');
    AppConstants.setCurrency('EGP');
    final egpBootstrap = await cashier.get('/api/m1/pos/bootstrap');
    expect(egpBootstrap.status, 200, reason: '$egpBootstrap');
    final egpPolicy = Map<String, dynamic>.from(egpBootstrap.json['policy'] as Map);
    expect(egpPolicy['decimals'], 2);
    expect(egpPolicy['decimals'], isA<int>());
    AppConstants.setCurrency(originalCurrency);
  });

  test('exempt product preview matches saved sale and receipt', () async {
    await host.db.setSetting('prices_include_tax', 'false');
    final base = await host.serve();
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    final safeRow = (await host.db.select(host.db.safes).get())
        .firstWhere((s) => s.safeType == 'cash' && s.isActive);
    await (host.db.update(host.db.safes)
          ..where((s) => s.id.equals(safeRow.id)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    final safe = await (host.db.select(host.db.safes)
          ..where((s) => s.id.equals(safeRow.id)))
        .getSingle();
    final productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'M1-TAX-EXEMPT',
      name: 'M1 exempt product',
      salePrice: const Value(100),
      costPrice: const Value(60),
      taxRate: const Value(10),
      warehouseId: Value(warehouse.id),
      trackInventory: const Value(true),
    ));
    await host.db.setProductTaxExempt(productId, true);
    await host.db.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 5,
      type: 'in',
      unitCost: 60,
    );

    final cashier = device('m1-exempt-preview', base);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await cashier.pair(
      offer.code,
      kind: 'pos',
      branchId: fixture.branch1,
    )).status, 200);
    expect((await cashier.login('admin', kHostAdminPw)).status, 200);

    final bootstrap = await cashier.get('/api/m1/pos/bootstrap');
    expect(bootstrap.status, 200, reason: '$bootstrap');
    final catalog = (bootstrap.json['catalog'] as List)
        .cast<Map<String, dynamic>>();
    expect(
      catalog.singleWhere((product) => product['id'] == productId)['taxExempt'],
      isTrue,
    );

    final sale = <String, dynamic>{
      'globalId': 'm1-exempt-preview-sale',
      'subtotal': 200.0,
      'discount': 0.0,
      'tax': 0.0,
      'total': 200.0,
      'paid': 200.0,
      'paymentMethod': 'cash',
      'cashSafeId': safe.id,
      'cashAmount': 200.0,
      'items': [
        {
          'productId': productId,
          'quantity': 2.0,
          'unitPrice': 100.0,
          'taxRate': 10.0,
          'quantityInBase': 1.0,
          'costPrice': 60.0,
          // Client-supplied false must not override the DB exemption.
          'taxExempt': false,
        },
      ],
    };
    final preview = await cashier.post('/api/m1/pos/sales', {
      ...sale,
      'dryRun': true,
    });
    expect(preview.status, 200, reason: '$preview');
    expect(preview.json['pricesIncludeTax'], isFalse);
    expect(preview.json['subtotal'], closeTo(200, 0.01));
    expect(preview.json['tax'], closeTo(0, 0.001));
    expect(preview.json['total'], closeTo(200, 0.01));
    final previewItem =
        Map<String, dynamic>.from((preview.json['items'] as List).single as Map);
    expect(previewItem['taxAmount'], closeTo(0, 0.001));
    expect(previewItem['total'], closeTo(200, 0.01));

    final createPayload = <String, dynamic>{
      ...sale,
      ...preview.json,
      'globalId': sale['globalId'],
      'paid': preview.json['total'],
      'cashAmount': preview.json['total'],
      'items': preview.json['items'],
    };
    final created = await cashier.post('/api/m1/pos/sales', createPayload);
    expect(created.status, 200, reason: '$created');
    final receipt = Map<String, dynamic>.from(created.json['receipt'] as Map);
    expect(receipt['subtotal'], closeTo(preview.json['subtotal'] as num, 0.01));
    expect(receipt['tax'], closeTo(preview.json['tax'] as num, 0.001));
    expect(receipt['total'], closeTo(preview.json['total'] as num, 0.01));
    final receiptItem =
        Map<String, dynamic>.from((receipt['items'] as List).single as Map);
    expect(receiptItem['productId'], productId);
    expect(receiptItem['taxAmount'], closeTo(previewItem['taxAmount'] as num, 0.001));
    expect(receiptItem['total'], closeTo(previewItem['total'] as num, 0.01));

    final savedLine = (await (host.db.select(host.db.salesInvoiceItems)
          ..where((item) => item.invoiceId.equals(created.json['serverId'] as int)))
        .getSingle());
    expect(savedLine.productId, productId);
    expect(savedLine.taxAmount, closeTo(previewItem['taxAmount'] as num, 0.001));
    expect(savedLine.total, closeTo(previewItem['total'] as num, 0.01));
  });

  test('M1 create rejects tampered totals, tax, and negative quantities', () async {
    final base = await host.serve();
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    final safeRow = (await host.db.select(host.db.safes).get())
        .firstWhere((s) => s.safeType == 'cash' && s.isActive);
    await (host.db.update(host.db.safes)
          ..where((s) => s.id.equals(safeRow.id)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    final safe = await (host.db.select(host.db.safes)
          ..where((s) => s.id.equals(safeRow.id)))
        .getSingle();
    final productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'M1-HARDEN-TAX',
      name: 'M1 hardening tax product',
      salePrice: const Value(2.5),
      costPrice: const Value(1),
      taxRate: const Value(16),
      warehouseId: Value(warehouse.id),
      trackInventory: const Value(true),
    ));
    await host.db.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 10,
      type: 'in',
      unitCost: 1,
    );
    final cashier = device('m1-totals-hardening', base);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await cashier.pair(
      offer.code,
      kind: 'pos',
      branchId: fixture.branch1,
    )).status, 200);
    expect((await cashier.login('admin', kHostAdminPw)).status, 200);

    for (final inclusive in [true, false]) {
      await host.db.setSetting('prices_include_tax', '$inclusive');
      final sale = <String, dynamic>{
        'globalId': 'm1-hardening-$inclusive',
        'paymentMethod': 'cash',
        'cashSafeId': safe.id,
        'items': [
          {
            'productId': productId,
            'quantity': 1.0,
            'unitPrice': 2.5,
            'taxRate': 16.0,
            'costPrice': 1.0,
            'quantityInBase': 1.0,
          },
        ],
      };
      final preview = await cashier.post('/api/m1/pos/sales', {
        ...sale,
        'dryRun': true,
      });
      expect(preview.status, 200, reason: '$preview');
      expect(preview.json['total'], closeTo(inclusive ? 2.5 : 2.9, 0.001));
      if (inclusive) {
        expect(preview.json['subtotal'], closeTo(2.155, 0.001));
        expect(preview.json['tax'], closeTo(0.345, 0.001));
      }
      final canonical = <String, dynamic>{
        ...sale,
        ...preview.json,
        'paid': preview.json['total'],
        'cashAmount': preview.json['total'],
        'items': preview.json['items'],
      };
      final countBefore = (await host.db.select(host.db.salesInvoices).get()).length;
      final movementsBefore = (await host.db.select(host.db.stockMovements).get()).length;
      final stockBefore = (await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle()).currentStock;

      final tamperedTotal = await cashier.post('/api/m1/pos/sales', {
        ...canonical,
        'globalId': 'm1-tampered-total-$inclusive',
        'total': (preview.json['total'] as num).toDouble() - 0.1,
      });
      expect(tamperedTotal.status, 422, reason: '$tamperedTotal');
      expect(tamperedTotal.json['code'], 'totals_mismatch');
      expect(tamperedTotal.json['message'], isA<String>());
      expect((await host.db.select(host.db.salesInvoices).get()).length, countBefore);
      expect((await (host.db.select(host.db.products)
            ..where((p) => p.id.equals(productId)))
          .getSingle()).currentStock, stockBefore);
      expect((await host.db.select(host.db.stockMovements).get()).length, movementsBefore);

      final tamperedTax = await cashier.post('/api/m1/pos/sales', {
        ...canonical,
        'globalId': 'm1-tampered-tax-$inclusive',
        'tax': (preview.json['tax'] as num).toDouble() + 0.1,
      });
      expect(tamperedTax.status, 422, reason: '$tamperedTax');
      expect(tamperedTax.json['code'], 'totals_mismatch');
      expect((await host.db.select(host.db.salesInvoices).get()).length, countBefore);

      final negativeQuantity = await cashier.post('/api/m1/pos/sales', {
        ...canonical,
        'globalId': 'm1-negative-quantity-$inclusive',
        'items': [
          ...List<Map<String, dynamic>>.from(
            (canonical['items'] as List).map((item) => Map<String, dynamic>.from(item as Map)),
          ).map((item) => {...item, 'quantity': -1.0}),
        ],
      });
      expect(negativeQuantity.status, 422, reason: '$negativeQuantity');
      expect(negativeQuantity.json['error'], 'validation_failed');
      expect((await host.db.select(host.db.salesInvoices).get()).length, countBefore);

      final negativePrice = await cashier.post('/api/m1/pos/sales', {
        ...canonical,
        'globalId': 'm1-negative-price-$inclusive',
        'items': [
          {...Map<String, dynamic>.from((canonical['items'] as List).single as Map), 'unitPrice': -1.0},
        ],
      });
      expect(negativePrice.status, 422, reason: '$negativePrice');
      final unknownProduct = await cashier.post('/api/m1/pos/sales', {
        ...canonical,
        'globalId': 'm1-unknown-product-$inclusive',
        'items': [
          {...Map<String, dynamic>.from((canonical['items'] as List).single as Map), 'productId': 999999},
        ],
      });
      expect(unknownProduct.status, 422, reason: '$unknownProduct');
      expect(unknownProduct.json['code'], 'unknown_product');
      final invalidCash = await cashier.post('/api/m1/pos/sales', {
        ...canonical,
        'globalId': 'm1-invalid-cash-$inclusive',
        'paid': -1.0,
        'cashAmount': 0.0,
      });
      expect(invalidCash.status, 422, reason: '$invalidCash');
      expect((await host.db.select(host.db.salesInvoices).get()).length, countBefore);

      final created = await cashier.post('/api/m1/pos/sales', canonical);
      expect(created.status, 200, reason: '$created');
      expect((await host.db.select(host.db.salesInvoices).get()).length, countBefore + 1);
      final receipt = Map<String, dynamic>.from(created.json['receipt'] as Map);
      expect(receipt['total'], closeTo(inclusive ? 2.5 : 2.9, 0.001));
      expect(receipt['tax'], closeTo(inclusive ? 0.345 : 0.4, 0.001));
      final savedLine = await (host.db.select(host.db.salesInvoiceItems)
            ..where((line) => line.invoiceId.equals(created.json['serverId'] as int)))
          .getSingle();
      expect(savedLine.taxAmount, closeTo(inclusive ? 0.345 : 0.4, 0.001));
      expect(savedLine.total, closeTo(inclusive ? 2.5 : 2.9, 0.001));
    }
  });

  test(
    'paired cashier receives branch-scoped bootstrap; mirror is denied',
    () async {
      final safe = (await host.db.select(host.db.safes).get()).firstWhere(
        (safe) => safe.safeType == 'cash' && safe.isActive,
      );
      await (host.db.update(host.db.safes)
            ..where((row) => row.id.equals(safe.id)))
          .write(SafesCompanion(branchId: Value(fixture.branch1)));
      final foreignWarehouse = await host.db.into(host.db.warehouses).insert(
        WarehousesCompanion.insert(name: 'Branch 2 warehouse', branchId: Value(fixture.branch2)),
      );
      await host.db.insertProduct(ProductsCompanion.insert(
        code: 'FOREIGN-CATALOG-1', name: 'Foreign branch product',
        warehouseId: Value(foreignWarehouse),
      ));
      final base = await host.serve();
      final cashier = device('m1-pos', base);
      final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
      expect(
        (await cashier.pair(
          offer.code,
          kind: 'pos',
          branchId: fixture.branch1,
        )).status,
        200,
      );
      final unprivileged = await cashier.login(
        'outsider',
        HostFixture.outsiderPw,
      );
      expect(unprivileged.status, 403);
      expect(unprivileged.json['error'], contains('pos_access_denied'));
      expect((await cashier.login('admin', kHostAdminPw)).status, 200);
      final bootstrap = await cashier.get(
        '/api/m1/pos/bootstrap?page=0&pageSize=10',
      );
      expect(bootstrap.status, 200, reason: '$bootstrap');
      expect(bootstrap.json['branch']['id'], fixture.branch1);
      expect(bootstrap.json['user']['id'], 1);
      final bootstrapSafes = List<Map<String, dynamic>>.from(
        (bootstrap.json['safes'] as List).map(
          (safe) => Map<String, dynamic>.from(safe as Map),
        ),
      );
      expect(
        bootstrapSafes,
        contains(
          predicate<Map<String, dynamic>>(
            (safe) => safe['safeType'] == 'cash',
            'safe with safeType cash',
          ),
        ),
      );
      final expectedSafes = (await host.db.select(host.db.safes).get())
          .where((safe) => safe.branchId == fixture.branch1 && safe.isActive)
          .toList();
      expect(bootstrapSafes.map((safe) => safe['id']).toSet(),
          expectedSafes.map((safe) => safe.id).toSet());
      for (final safe in bootstrapSafes) {
        expect(
          safe['safeType'],
          expectedSafes.singleWhere((expected) => expected.id == safe['id']).safeType,
        );
      }
      expect((bootstrap.json['catalog'] as List).any((p) => p['code'] == 'FOREIGN-CATALOG-1'), isFalse);

      final mirror = device('m1-mirror', base);
      final mirrorOffer = await host.issue(kind: 'mirror');
      expect((await mirror.pair(mirrorOffer.code, kind: 'mirror')).status, 200);
      expect((await mirror.login('admin', kHostAdminPw)).status, 200);
      expect((await mirror.get('/api/m1/pos/bootstrap')).status, 403);

      final warehouse = device('m1-warehouse', base);
      final warehouseOffer = await host.issue(
        kind: 'warehouse',
        branchId: fixture.branch1,
        fingerprint:
            'aa11bb22cc33dd44ee55ff6600778899aa11bb22cc33dd44ee55ff6600778899',
      );
      expect(
        (await warehouse.pair(
          warehouseOffer.code,
          kind: 'warehouse',
          branchId: fixture.branch1,
        )).status,
        200,
      );
      expect((await warehouse.get('/api/m1/pos/bootstrap')).status, 403);
    },
  );
}
