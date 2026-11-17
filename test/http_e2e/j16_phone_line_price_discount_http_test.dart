@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

// Phone POS line discount / price edit against the real M1 server on PG.
// Proves the server (server_price_discount_guard.dart) refuses a line discount
// or price edit from a cashier WITHOUT pos_discount / pos_price_edit or above
// the cap, and accepts the permitted ones through the exact phone flow:
// dryRun preview -> create with `{...preview, ...payment}`.
import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  late PgFleet fleet;
  late LanDevice phone;
  late int terminalId;
  var n = 0;
  const shift = 'phone-line-shift';

  Future<Map<String, dynamic>> policy() async {
    final r = await phone.get('/api/m1/pos/bootstrap');
    expect(r.status, 200, reason: '$r');
    return Map<String, dynamic>.from(r.json['policy'] as Map);
  }

  setUpAll(() async {
    HttpOverrides.global = null;
    fleet = await PgFleet.startMain(shim: false);
    phone = LanDevice(fleet.main.overHttp(fleet.base), 'phone-line-http');
    final offer = await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    expect((await phone.pair(offer.code, kind: 'pos', branchId: fleet.branch1)).status, 200);
    expect((await phone.login('cashier', kCashPw)).status, 200);
    terminalId = (await policy())['terminalId'] as int;
    final opened = await phone.transport('POST', '/api/m1/pos/shifts/open',
        {...phone.headers(), 'x-idempotency-key': 'phone-line-shift-open'},
        jsonEncode({'globalId': shift, 'openingBalance': 0}));
    expect(opened.status, 201, reason: '$opened');
  });
  tearDownAll(() async {
    await phone.dispose();
    await fleet.dispose();
  });
  setUp(ApiRateLimiter.reset);

  Map<String, dynamic> body(double price, double discountPercent) => {
        'globalId': 'phone-line-${++n}',
        'subtotal': 0, 'discount': 0, 'tax': 0, 'total': 0, 'paid': 0,
        'paymentMethod': 'cash', 'cashSafeId': fleet.cashSafeId, 'cashAmount': 0,
        'items': [
          {
            'productId': fleet.productA, 'quantity': 1.0, 'unitPrice': price,
            'discount': discountPercent, 'taxRate': 0, 'taxExempt': false,
            'quantityInBase': 1.0,
          }
        ],
      };

  Future<ApiResp> preview(Map<String, dynamic> sale) => phone.post(
      '/api/m1/pos/sales', {...sale, 'dryRun': true});

  /// What `_salePayload` + `PosPayment.payload` send for a cash sale.
  Future<ApiResp> create(Map<String, dynamic> sale, Map<String, dynamic> pv,
      {double? tendered}) {
    final total = (pv['total'] as num).toDouble();
    final k = ++n;
    return phone.transport('POST', '/api/m1/pos/sales', {
      ...phone.headers(), 'x-idempotency-key': 'phone-line-key-$k',
    }, jsonEncode({
      ...pv,
      'globalId': sale['globalId'],
      'shiftGlobalId': shift,
      'invoiceNumber': 'B1-T$terminalId-POS-L$k',
      'terminalId': terminalId,
      'paymentMethod': 'cash', 'paid': total, 'cashAmount': total,
      'bankAmount': 0, 'clickAmount': 0, 'cashSafeId': fleet.cashSafeId,
      'paymentParts': [
        {'method': 'cash', 'amount': total, 'safeId': fleet.cashSafeId}
      ],
      'notes': 'cash: ${total.toStringAsFixed(2)}',
      'tendered': ?tendered,
      'items': pv['items'],
    }));
  }

  test('cashier without pos_discount / pos_price_edit: policy says no; server refuses', () async {
    final p = await policy();
    expect(p['canDiscount'], isFalse);
    expect(p['canEditPrice'], isFalse);
    final before = await fleet.count('sales_invoices');

    final disc = await preview(body(100, 5));
    expect(disc.status, 403, reason: '$disc');
    expect(disc.json['code'], 'price_discount_policy_violation');
    expect((disc.json['violations'] as List).map((v) => (v as Map)['kind']),
        contains('discountNotPermitted'));

    final price = await preview(body(40, 0)); // below cost 60
    expect(price.status, 403, reason: '$price');
    expect((price.json['violations'] as List).map((v) => (v as Map)['kind']),
        contains('priceBelowCost'));

    final belowCatalog = await preview(body(90, 0)); // >= cost, < catalog
    expect(belowCatalog.status, 403, reason: '$belowCatalog');
    expect((belowCatalog.json['violations'] as List).map((v) => (v as Map)['kind']),
        contains('priceBelowCatalog'));

    // Skipping the preview does not help: create refuses too.
    final okPreview = await preview(body(100, 0));
    expect(okPreview.status, 200, reason: '$okPreview');
    final forced = body(100, 5);
    final created = await create(forced, {...okPreview.json,
      'items': [{...(okPreview.json['items'] as List).single as Map, 'discount': 5.0}]});
    expect(created.status, 403, reason: '$created');
    expect(await fleet.count('sales_invoices'), before);
  });

  test('with permissions: price edit accepted, over-cap discount refused, line-discount create is a known server gap, tender computed by server', () async {
    await fleet.grant('كاشير', ['pos_discount', 'pos_price_edit']);
    await fleet.serverDb.setSetting('pos_manual_discount_cap', '10');
    final p = await policy();
    expect(p['canDiscount'], isTrue);
    expect(p['canEditPrice'], isTrue);
    expect((p['discountCapPercent'] as num).toDouble(), 10);

    final before = await fleet.count('sales_invoices');
    final over = await preview(body(100, 20));
    expect(over.status, 403, reason: '$over');
    expect((over.json['violations'] as List).map((v) => (v as Map)['kind']),
        contains('lineDiscountOverCap'));
    expect(await fleet.count('sales_invoices'), before);

    // Price edit (>= cost, < catalog) is allowed with pos_price_edit.
    final priceSale = body(90, 0);
    final priceView = await preview(priceSale);
    expect(priceView.status, 200, reason: '$priceView');
    expect(priceView.json['total'], 90);
    final priceCreated = await create(priceSale, priceView.json, tendered: 100);
    expect(priceCreated.status, 200, reason: '$priceCreated');
    final priceRow = (await fleet.rows('SELECT unit_price FROM sales_invoice_items '
        "WHERE invoice_id=${priceCreated.json['serverId']}")).single;
    expect(priceRow['unit_price'], 90);
    expect((priceCreated.json['receipt'] as Map)['tendered'], 100);
    expect((priceCreated.json['receipt'] as Map)['change'], 10);

    // Line discount inside the cap: preview accepts it...
    final discSale = body(100, 5);
    final discView = await preview(discSale);
    expect(discView.status, 200, reason: '$discView');
    expect(discView.json['discount'], 5);
    expect(discView.json['total'], 95);
    // ...but create, replaying the preview exactly as the phone does, is refused.
    // KNOWN SERVER GAP (not fixed here, server out of scope): _m1PosSale feeds the
    // preview's TOTAL discount (line + invoice) back as the invoice discount while
    // the items keep their line percent, so the line discount is counted twice.
    // The phone therefore ships price edit only; when the server is fixed this
    // expectation flips to 200 and the phone discount action can be enabled.
    final invoicesBeforeDiscount = await fleet.count('sales_invoices');
    final discCreated = await create(discSale, discView.json);
    expect(discCreated.status, 422, reason: '$discCreated');
    expect(discCreated.json['code'], 'totals_mismatch');
    expect(discCreated.json['fields'], contains('discount'));
    expect(await fleet.count('sales_invoices'), invoicesBeforeDiscount);
    await fleet.checkInvariants(ctx: 'phone line price/discount');
  });
}
