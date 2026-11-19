import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../../mobile_pos/lib/sales/pos_invoice_calculator.dart';
import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late LanDevice phone;
  late int productId;
  late int safeId;
  late String originalCurrency;

  setUp(() async {
    originalCurrency = AppConstants.currencyCode;
    host = await LanHost.start();
    final fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    await host.db.setSetting('system_currency', 'JOD');
    AppConstants.setCurrency('JOD');
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    final safe = (await host.db.select(host.db.safes).get()).firstWhere(
      (s) => s.safeType == 'cash' && s.isActive,
    );
    safeId = safe.id;
    await (host.db.update(host.db.safes)..where((s) => s.id.equals(safeId)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    productId = await host.db.insertProduct(
      ProductsCompanion.insert(
        code: 'M1-LINE-DISCOUNT',
        name: 'Line discount regression',
        salePrice: const Value(100),
        costPrice: const Value(60),
        warehouseId: Value(warehouse.id),
        trackInventory: const Value(true),
      ),
    );
    await host.db.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 20,
      type: 'in',
      unitCost: 60,
    );
    phone = LanDevice(
      host.overHttp(await host.serve()),
      'line-discount-pos',
      rolesFrom: host.db,
    );
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect(
      (await phone.pair(
        offer.code,
        kind: 'pos',
        branchId: fixture.branch1,
      )).status,
      200,
    );
    expect((await phone.login('admin', kHostAdminPw)).status, 200);
  });
  tearDown(() async {
    await phone.dispose();
    await host.close();
    AppConstants.setCurrency(originalCurrency);
  });

  // DEFECT-093: replay must not add the line discount a second time.
  // Cases: none / line only / header only / both; VAT excluded / included.
  for (final scenario in [
    (name: 'none', line: 0.0, header: 0.0),
    (name: 'percentage line', line: 5.0, header: 0.0),
    (name: 'percentage line and header', line: 5.0, header: 2.345),
    (name: 'header', line: 0.0, header: 2.345),
    // The wire contract expresses a fixed JOD 1.235 line amount as a percent
    // of the JOD 100 line, not as a different discount field or unit.
    (name: 'fixed line and header', line: 1.235, header: 2.345),
  ]) {
    for (final inclusive in [false, true]) {
      test(
        '${scenario.name}, inclusive=$inclusive: preview replay preserves totals',
        () async {
          await host.db.setSetting('prices_include_tax', '$inclusive');
          final sale = <String, dynamic>{
            'globalId': 'line-${scenario.name}-$inclusive',
            'discount': scenario.header,
            'paymentMethod': 'cash',
            'cashSafeId': safeId,
            'items': [
              {
                'productId': productId,
                'quantity': 1.0,
                'unitPrice': 100.0,
                'discount': scenario.line,
                'taxRate': 16.0,
                'quantityInBase': 1.0,
              },
            ],
          };
          final preview = await phone.post('/api/m1/pos/sales', {
            ...sale,
            'dryRun': true,
          });
          expect(preview.status, 200, reason: '$preview');
          final discount = scenario.line + scenario.header;
          final discounted = 100 - discount;
          final expectedTax = double.parse(
            (inclusive ? discounted - discounted / 1.16 : discounted * 0.16)
                .toStringAsFixed(3),
          );
          final expectedTotal = inclusive
              ? discounted
              : discounted + expectedTax;
          expect(preview.json['discount'], closeTo(discount, 0.00001));
          expect(preview.json['tax'], closeTo(expectedTax, 0.00001));
          expect(preview.json['total'], closeTo(expectedTotal, 0.00001));
          expect(await host.db.select(host.db.salesInvoices).get(), isEmpty);
          final payload = <String, dynamic>{
            ...sale,
            ...preview.json,
            'paid': preview.json['total'],
            'cashAmount': preview.json['total'],
          };
          final tampered = await phone.post('/api/m1/pos/sales', {
            ...payload,
            'total': expectedTotal - 0.1,
          });
          expect(tampered.status, 422, reason: '$tampered');
          expect(tampered.json['code'], 'totals_mismatch');
          if (scenario.line > 0) {
            final understatedDiscount = await phone.post('/api/m1/pos/sales', {
              ...payload,
              'discount': scenario.line / 2,
            });
            expect(
              understatedDiscount.status,
              422,
              reason: '$understatedDiscount',
            );
            expect(understatedDiscount.json['code'], 'totals_mismatch');
            expect(understatedDiscount.json['fields'], contains('discount'));
          }
          expect(await host.db.select(host.db.salesInvoices).get(), isEmpty);
          final created = await phone.post('/api/m1/pos/sales', payload);
          expect(created.status, 200, reason: '$created');
          final invoice =
              (await host.db.select(host.db.salesInvoices).get()).single;
          expect(invoice.discount, closeTo(discount, 0.00001));
          expect(invoice.tax, closeTo(expectedTax, 0.00001));
          expect(invoice.total, closeTo(expectedTotal, 0.00001));
          final savedLine =
              (await host.db.select(host.db.salesInvoiceItems).get()).single;
          expect(savedLine.discount, scenario.line);
          expect(savedLine.taxAmount, closeTo(expectedTax, 0.00001));
          expect(savedLine.total, closeTo(expectedTotal, 0.00001));
          // Older/local payloads may omit the canonical per-line totals and policy.
          final minimal = await phone.post(
            '/api/m1/pos/sales',
            {
              ...payload,
              'globalId': '${sale['globalId']}-minimal',
              'items': sale['items'],
            }..remove('pricesIncludeTax'),
          );
          expect(minimal.status, 200, reason: '$minimal');
          expect(
            (minimal.json['receipt'] as Map)['total'],
            preview.json['total'],
          );
          final localFields = PosInvoiceCalculator.calculate(
            lines: [
              PosSaleLine(
                productId: productId,
                quantity: 1,
                unitPrice: 100,
                discountPercent: scenario.line,
                taxRate: 16,
              ),
            ],
            pricesIncludeTax: inclusive,
            decimals: 3,
            invoiceDiscountAmount: scenario.header,
          ).toPreviewFields(pricesIncludeTax: inclusive);
          final localCreated = await phone.post('/api/m1/pos/sales', {
            ...payload,
            ...localFields,
            'globalId': '${sale['globalId']}-local',
          });
          expect(localCreated.status, 200, reason: '$localCreated');
          final receipt = created.json['receipt'] as Map;
          for (final field in ['subtotal', 'discount', 'tax', 'total']) {
            expect(receipt[field], preview.json[field], reason: field);
          }
        },
      );
    }
  }
}
