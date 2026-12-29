// هل سعرُ السطر ناتجُ عرضٍ ساري؟ يُجيب المضيفُ والخادمُ بإعادة حساب العرض من
// القاعدة. معرّفُ العرض القادمُ مع السطر يدلّ على العرض المطلوب فحصُه فقط، ونصُّ
// الملاحظة لا يُقرأ.
import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../../core/utils/number_utils.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/product_entity.dart';
import '../../domain/models/offer_bundle_pricing.dart';
import '../../domain/models/offer_rules.dart';
import '../database/database.dart';
import '../mappers/product_mapper.dart';

class OfferSaleLine {
  const OfferSaleLine({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.quantityInBase = 1,
    this.offerId,
    this.onHostList = false,
  });

  factory OfferSaleLine.ofCart(CartItemEntity i, {bool onHostList = false}) =>
      OfferSaleLine(
        productId: i.productId,
        quantity: i.quantity,
        unitPrice: i.effectivePrice,
        quantityInBase: i.quantityInBase > 0 ? i.quantityInBase : 1,
        offerId: i.offerId,
        onHostList: onHostList,
      );

  final int productId;
  final double quantity;
  final double unitPrice;
  final double quantityInBase;
  final int? offerId;

  /// السعرُ على قائمة قناةٍ تحقّق منها الحارس: قد ينزل عن أدنى سعرٍ في البطاقة.
  final bool onHostList;
}

class OfferVerification {
  const OfferVerification(this.verified, this.uses);

  static const none = OfferVerification({}, {});

  /// مواضعُ السطور التي سعرُها ناتجُ عرضٍ ساري.
  final Set<int> verified;

  /// عددُ مرّات استخدام كلِّ عرضٍ في هذه البيعة: الطقمُ الواحدُ استخدام.
  final Map<int, int> uses;
}

const double _tolerance = 0.0011;

/// [at] لحظةُ البيعة. [enforceUsageLimit] يُطفأ على الخادم: بيعةٌ تمّت على جهازٍ
/// منقطعٍ قبل بلوغ الحدّ تُعَدّ ولا تُرفض. [products] بطاقاتٌ بأسعار لحظةٍ مضت؛
/// الافتراضُ الأسعارُ الآن.
Future<OfferVerification> verifyOfferLines(
  AppDatabase db,
  List<OfferSaleLine> lines, {
  DateTime? at,
  bool enforceUsageLimit = true,
  Map<int, ProductEntity>? products,
}) async {
  final groups = <int, List<int>>{};
  for (var i = 0; i < lines.length; i++) {
    final id = lines[i].offerId;
    if (id != null) (groups[id] ??= []).add(i);
  }
  if (groups.isEmpty) return OfferVerification.none;

  final now = at ?? DateTime.now();
  final cards = products ?? <int, ProductEntity>{};
  if (products == null) {
    for (final id in {for (final l in lines) l.productId}) {
      final row = await db.getProductById(id);
      if (row != null) cards[id] = row.toEntity();
    }
  }

  final loaded = <int, ({Offer offer, Map<int, double> items})>{};
  for (final id in groups.keys) {
    final offer = await db.getOfferById(id);
    if (offer == null) continue;
    final status = offerStatus(
      offer,
      now: now,
      withinTimeWindow: isOfferWithinHours(offer, now),
      ignoreUsageLimit: !enforceUsageLimit,
    );
    if (status != OfferStatus.live) continue;
    final items = <int, double>{};
    for (final oi in await db.getOfferItems(id)) {
      items[oi.productId] = (items[oi.productId] ?? 0) + oi.quantity;
    }
    loaded[id] = (offer: offer, items: items);
  }

  // وحداتُ الباقة لا تُؤهّل «اشترِ X» مرّةً ثانية.
  final bundled = <int>{
    for (final e in loaded.entries)
      if (e.value.offer.offerType == 'bundle') ...groups[e.key]!,
  };

  final verified = <int>{};
  final uses = <int, int>{};
  for (final entry in loaded.entries) {
    final (:offer, :items) = entry.value;
    final indexes = groups[entry.key]!;
    final count = switch (offer.offerType) {
      'bundle' => _bundleSets(offer, items, lines, indexes, cards),
      'buy_x_get_y' => _giftSets(offer, items, lines, indexes, bundled),
      'percentage' || 'fixed_discount' =>
        await _discountUses(db, offer, items, lines, indexes, cards),
      _ => 0,
    };
    if (count <= 0) continue;
    final max = offer.maxUses;
    if (enforceUsageLimit && max != null && offer.currentUses + count > max) {
      continue;
    }
    verified.addAll(indexes);
    uses[offer.id] = count;
  }
  return OfferVerification(verified, uses);
}

extension OfferUsageRecording on AppDatabase {
  /// يعدّ استخدامَ العروض في بيعةٍ محفوظة؛ يُنادى داخل معاملتها.
  Future<void> recordCartOfferUses(List<CartItemEntity> items) async =>
      recordSaleOfferUses([
        // البوّابةُ قبِلت السلّةَ قبل حفظها.
        for (final i in items)
          OfferSaleLine.ofCart(i, onHostList: i.priceListId != null),
      ]);

  Future<void> recordSaleOfferUses(List<OfferSaleLine> lines,
          {DateTime? at}) async =>
      recordOfferUses((await verifyOfferLines(this, lines,
              at: at, enforceUsageLimit: false))
          .uses);
}

/// عددُ الأطقم إن كانت [indexes] أطقماً كاملةً بسعر العرض، وإلا 0.
int _bundleSets(
  Offer offer,
  Map<int, double> items,
  List<OfferSaleLine> lines,
  List<int> indexes,
  Map<int, ProductEntity> products,
) {
  if (items.isEmpty || items.keys.any((id) => products[id] == null)) return 0;
  final sold = <int, double>{};
  for (final i in indexes) {
    final l = lines[i];
    if (l.quantityInBase != 1 || !items.containsKey(l.productId)) return 0;
    sold[l.productId] = (sold[l.productId] ?? 0) + l.quantity;
  }
  final first = items.entries.first;
  final sets = ((sold[first.key] ?? 0) / first.value).round();
  if (sets <= 0 ||
      items.entries.any((e) =>
          ((sold[e.key] ?? 0) - e.value * sets).abs() > 0.0005)) {
    return 0;
  }

  final total = indexes.fold<double>(
      0, (s, i) => s + lines[i].quantity * lines[i].unitPrice);
  if ((total - offer.offerPrice * sets).abs() > _tolerance) return 0;

  final ids = items.keys.toList();
  final matchesSomeLevel = kSalePriceLevels.any((level) {
    final priced = priceOfferSets(
      offerPrice: offer.offerPrice,
      sets: sets,
      items: [
        for (final id in ids)
          (
            quantity: items[id]!,
            basePrice: productPriceAtLevel(products[id]!, level),
          ),
      ],
    );
    if (priced == null) return false;
    return indexes.every((i) => priced[ids.indexOf(lines[i].productId)]
        .any((s) => (s.unitPrice - lines[i].unitPrice).abs() < 0.0005));
  });
  return matchesSomeLevel ? sets : 0;
}

/// أطقمُ «اشترِ X واحصل Y»: المجانيُّ لا يزيد على ما أهّله المدفوع.
int _giftSets(
  Offer offer,
  Map<int, double> items,
  List<OfferSaleLine> lines,
  List<int> indexes,
  Set<int> bundled,
) {
  final buy = offer.buyQuantity ?? 0;
  final get = offer.getQuantity ?? 0;
  if (buy <= 0 || get <= 0) return 0;
  final gifts = <int, double>{};
  for (final i in indexes) {
    final l = lines[i];
    if (l.unitPrice != 0 ||
        l.quantityInBase != 1 ||
        !items.containsKey(l.productId)) {
      return 0;
    }
    gifts[l.productId] = (gifts[l.productId] ?? 0) + l.quantity;
  }
  var sets = 0;
  for (final gift in gifts.entries) {
    var paid = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (l.productId == gift.key &&
          l.unitPrice > 0 &&
          l.quantityInBase == 1 &&
          !bundled.contains(i)) {
        paid += l.quantity;
      }
    }
    if (gift.value > (paid / buy).floor() * get + 0.0005) return 0;
    sets += (gift.value / get).ceil();
  }
  return sets;
}

/// خصمُ النسبة أو المبلغ: لا سطرَ ينزل عن أدنى سعرِ كتالوجٍ لوحدته بعد الخصم.
/// لا أطقمَ في هذين النوعين، فالفاتورةُ استخدامٌ واحد.
Future<int> _discountUses(
  AppDatabase db,
  Offer offer,
  Map<int, double> items,
  List<OfferSaleLine> lines,
  List<int> indexes,
  Map<int, ProductEntity> products,
) async {
  final value = offer.discountValue ?? 0;
  if (value <= 0) return 0;
  for (final i in indexes) {
    final l = lines[i];
    final p = products[l.productId];
    if (p == null) return 0;
    final inOffer = items.containsKey(l.productId) ||
        (offer.categoryId != null && p.categoryId == offer.categoryId);
    if (!inOffer || l.quantity < (offer.minQuantity ?? 0)) return 0;
    if (l.onHostList) continue;

    final units = await (db.select(db.productUnits)
          ..where((u) =>
              u.productId.equals(l.productId) & u.deletedAt.isNull()))
        .get();
    final catalog = [
      for (final level in kSalePriceLevels)
        productPriceAtLevel(p, level) * l.quantityInBase,
      for (final u in units)
        if (u.quantityInBase == l.quantityInBase && u.salePrice > 0)
          u.salePrice,
    ].reduce((a, b) => a < b ? a : b);
    final floor = offerDiscountedPrice(offer, catalog);
    if (NumberUtils.roundCurrency(l.unitPrice) < floor - _tolerance) return 0;
  }
  return 1;
}