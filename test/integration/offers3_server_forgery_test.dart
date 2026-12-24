// OFFERS-3 — المضيفُ يعيد حسابَ سعر العرض من عرضه هو (POST /api/sales): بيعةُ
// كاشيرٍ بلا `pos_price_edit` تُقبل بسعر العرض الساري، ويُرفض كلُّ سعرٍ مزوّر
// يحمل معرّفَ العرض أو ملاحظتَه.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

typedef _Line = ({int product, double qty, double price, int? offer});

void main() {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late int cashierId;
  late int warehouseId;
  late int tea;
  late int sugar;
  late int breakfast;
  var seq = 0;

  Future<int> product(String name, double price, double cost) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: name,
      name: name,
      salePrice: Value(price),
      costPrice: Value(cost),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: id,
        warehouseId: warehouseId,
        quantity: 100,
        type: 'purchase',
        unitCost: cost);
    return id;
  }

  Future<int> offer(OffersCompanion row, List<int> of) async {
    final id = await db.into(db.offers).insert(row);
    for (final p in of) {
      await db.into(db.offerItems).insert(
          OfferItemsCompanion.insert(offerId: id, productId: p, quantity: 1));
    }
    return id;
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.setSetting('pos_default_tax_rate', '0');
    AuditLog.configure(ActivityLogger(db));
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    cashierId = await db.createUser(
        username: 'offers3',
        password: 'pw123456',
        displayName: 'كاشير',
        roleId: roleId);
    final create = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.salesCreate)))
        .getSingle();
    await db.addPermissionToRole(roleId, create.id);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    tea = await product('شاي', 10, 4);
    sugar = await product('سكر', 5, 2);
    breakfast = await offer(
        OffersCompanion.insert(name: 'عرض الفطور', offerPrice: 12),
        [tea, sugar]);
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() => db.close());

  Future<Response> post(List<_Line> lines, {String? note, DateTime? at}) {
    final n = ++seq;
    final total = lines.fold<double>(0, (s, l) => s + l.qty * l.price);
    return handler.postSale(Request(
      'POST',
      Uri.parse('http://localhost/api/sales'),
      body: jsonEncode({
        'invoiceNumber': 'OF3-$n',
        'globalId': 'of3-gid-$n',
        'subtotal': total,
        'discount': 0.0,
        'tax': 0.0,
        'total': total,
        'paid': total,
        'paymentMethod': 'cash',
        'saleType': 'default',
        'warehouseId': warehouseId,
        'userId': cashierId,
        'invoiceDate': ?at?.toUtc().toIso8601String(),
        'items': [
          for (final l in lines)
            {
              'productId': l.product,
              'quantity': l.qty,
              'unitPrice': l.price,
              'discount': 0.0,
              'total': l.qty * l.price,
              'costPrice': 0.0,
              'note': ?note,
              'offerId': ?l.offer,
            },
        ],
      }),
      headers: {'Content-Type': 'application/json'},
      context: {ApiUserCtx.userIdKey: cashierId},
    ));
  }

  Future<int> uses(int id) async => (await db.getOfferById(id))!.currentUses;

  Future<void> refused(List<_Line> lines, String why, {String? note}) async {
    final r = await post(lines, note: note);
    final body = await r.readAsString();
    expect(r.statusCode, 403, reason: '$why: $body');
    expect((jsonDecode(body) as Map)['code'], 'price_discount_policy_violation',
        reason: why);
    expect(await db.select(db.salesInvoices).get(), isEmpty, reason: why);
    expect(await uses(breakfast), 0, reason: why);
  }

  test('طقمان بسعر العرض الساري: يُقبلان ويُعَدّان استخدامين', () async {
    final r = await post([
      (product: tea, qty: 2, price: 8, offer: breakfast),
      (product: sugar, qty: 2, price: 4, offer: breakfast),
      (product: tea, qty: 1, price: 10, offer: null),
    ]);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await db.select(db.salesInvoices).getSingle()).total, 34);
    expect(await uses(breakfast), 2);
  });

  test('سعرٌ مزوّر يحمل معرّفَ العرض أو ملاحظتَه وحدَها ⇒ 403', () async {
    const note = 'عرض: عرض الفطور';
    await refused([
      (product: tea, qty: 1, price: 1, offer: breakfast),
      (product: sugar, qty: 1, price: 1, offer: breakfast),
    ], 'سعرٌ مزوّر', note: note);
    await refused([(product: tea, qty: 1, price: 8, offer: breakfast)],
        'نصفُ طقم', note: note);
    await refused([
      (product: tea, qty: 3, price: 8, offer: breakfast),
      (product: sugar, qty: 1, price: 4, offer: breakfast),
    ], 'كميةٌ زائدة بسعر العرض', note: note);
    await refused([
      (product: tea, qty: 1, price: 8, offer: null),
      (product: sugar, qty: 1, price: 4, offer: null),
    ], 'ملاحظةٌ بلا عرض', note: note);
    await refused([
      (product: tea, qty: 1, price: 8, offer: 999),
      (product: sugar, qty: 1, price: 4, offer: 999),
    ], 'عرضٌ غيرُ موجود', note: note);
  });

  test('عرضٌ موقوفٌ أو منتهٍ ⇒ 403', () async {
    final lines = [
      (product: tea, qty: 1.0, price: 8.0, offer: breakfast as int?),
      (product: sugar, qty: 1.0, price: 4.0, offer: breakfast as int?),
    ];
    await db.toggleOfferStatus(breakfast, false);
    await refused(lines, 'موقوف');
    await db.toggleOfferStatus(breakfast, true);
    await (db.update(db.offers)..where((o) => o.id.equals(breakfast))).write(
        OffersCompanion(
            endDate: Value(DateTime.now().subtract(const Duration(days: 3)))));
    await refused(lines, 'منتهٍ');
  });

  test('بيعةٌ تمّت أمسِ على جهازٍ منقطع تُقاس بعروض وقتها', () async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await (db.update(db.offers)..where((o) => o.id.equals(breakfast)))
        .write(OffersCompanion(endDate: Value(yesterday)));
    final r = await post([
      (product: tea, qty: 1, price: 8, offer: breakfast),
      (product: sugar, qty: 1, price: 4, offer: breakfast),
    ], at: yesterday);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(await uses(breakfast), 1);
  });

  test('المجانيُّ لا يزيد على ما أهّله المدفوع', () async {
    final gift = await offer(
        OffersCompanion.insert(
          name: 'اشترِ ٢ واحصل ١',
          offerPrice: 1,
          offerType: const Value('buy_x_get_y'),
          buyQuantity: const Value(2),
          getQuantity: const Value(1),
        ),
        [tea]);
    await refused([
      (product: tea, qty: 2, price: 10, offer: null),
      (product: tea, qty: 2, price: 0, offer: gift),
    ], 'مجانيّان بشراء اثنين');
    final r = await post([
      (product: tea, qty: 2, price: 10, offer: null),
      (product: tea, qty: 1, price: 0, offer: gift),
    ]);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(await uses(gift), 1);
  });
}
