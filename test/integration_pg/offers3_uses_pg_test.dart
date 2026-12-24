// OFFERS-3 على PostgreSQL: التحقّقُ من سعر العرض وزيادةُ العدّاد بالطقم داخل
// معاملة (الزيادةُ صارت بـ`currentUses + n` بدل نصّ SQL).
@Tags(['pg'])
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/offer_price_verifier.dart';

import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  late AppDatabase db;

  setUpAll(() async {
    fx = await bootPgTestSchema();
    db = fx.db;
    await db.customSelect('SELECT 1').get();
  });

  tearDownAll(() async => fx.tearDown());

  test('طقمان يُعَدّان استخدامين، والسعرُ المزوّر لا يُعتمَد ولا يُعَدّ', () async {
    Future<int> product(String code, double price) =>
        db.into(db.products).insert(ProductsCompanion.insert(
            code: code, name: code, salePrice: Value(price)));
    final tea = await product('OF3-TEA', 10);
    final sugar = await product('OF3-SUGAR', 5);
    final offer = await db
        .into(db.offers)
        .insert(OffersCompanion.insert(name: 'عرض الفطور', offerPrice: 12));
    for (final p in [tea, sugar]) {
      await db.into(db.offerItems).insert(
          OfferItemsCompanion.insert(offerId: offer, productId: p, quantity: 1));
    }
    List<OfferSaleLine> lines(double teaPrice) => [
          OfferSaleLine(
              productId: tea, quantity: 2, unitPrice: teaPrice, offerId: offer),
          OfferSaleLine(
              productId: sugar, quantity: 2, unitPrice: 4, offerId: offer),
        ];
    Future<int> uses() async => (await db.getOfferById(offer))!.currentUses;

    expect((await verifyOfferLines(db, lines(8))).verified, {0, 1});
    expect((await verifyOfferLines(db, lines(1))).verified, isEmpty);
    await db.transaction(() => db.recordSaleOfferUses(lines(8)));
    expect(await uses(), 2);
    await db.transaction(() => db.recordSaleOfferUses(lines(8)));
    expect(await uses(), 4);
    await db.recordSaleOfferUses(lines(1));
    expect(await uses(), 4);
  });
}
