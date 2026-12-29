// ما تقوله قائمةُ القناة عن سعر كلّ سطر بيع، بالدالّة الواحدة
// (`line_price_resolver.dart`): لبوّابة البيع على الجهاز ولحارس الرئيسي. سطرٌ لا
// تحسمه قائمةٌ يغيب عن الناتج ويُحكم بأسعار البطاقة كما كان.
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/models/offer_bundle_pricing.dart' show kSalePriceLevels;
import '../../domain/pricing/line_price_resolver.dart';
import '../database/database.dart';
import 'line_price_loader.dart';

/// سطرُ بيعٍ كما وصل.
class PricedSaleLine {
  const PricedSaleLine({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.factor = 1,
    this.unitName,
    this.offerId,
    this.addOns,
    this.channel,
    this.mealPortion = false,
  });

  /// الوجبةُ سطرٌ واحدٌ بسعرها، و`extra_price` بدائلها إضافاتٌ عليه.
  PricedSaleLine.ofCart(CartItemEntity i)
      : this(
          productId: i.productId,
          quantity: i.quantity,
          unitPrice: i.combo?.price ?? i.effectivePrice,
          factor: i.quantityInBase > 0 ? i.quantityInBase : 1,
          unitName: i.selectedUnitName,
          offerId: i.offerId,
          addOns: i.modifiers.fold<double>(
              i.combo?.extras ?? 0, (sum, m) => sum + m.extraPrice),
          channel: i.priceChannel,
          mealPortion: i.comboPortion,
        );

  final int productId;
  final double quantity;
  final double unitPrice;
  final double factor;
  final String? unitName;
  final int? offerId;

  /// ثمنُ إضافات الوحدة، أو `null` إن لم يذكر السطرُ إضافاتِه.
  final double? addOns;

  /// القناةُ التي سُعِّر بها السطر، أو `null`: قناةُ الفاتورة. تغييرُ نوع البيع
  /// لا يعيد تسعيرَ سطرٍ قائم، فقد تحمل فاتورةٌ واحدةٌ قناتين.
  final String? channel;

  /// مكوّنُ وجبةٍ فوقه: سعرُه حصّةٌ منها، فلا تسعّره قائمةٌ ولا بطاقة.
  final bool mealPortion;
}

/// من أين جاء سعرٌ مقبول.
typedef PriceOrigin = ({int? priceListId, int? offerId});

class ChannelLinePrice {
  const ChannelLinePrice(this._quotes, {required this.exact});

  final List<LinePriceQuote> _quotes;

  /// The list price, and the list price under the offer the line claims.
  List<double> get prices => [for (final q in _quotes) q.price];

  /// `false` when the line does not say which add-ons it carries: a price above
  /// the list may then be add-ons, a price below it never is.
  final bool exact;

  bool accepts(double unitPrice) => exact
      ? originOf(unitPrice) != null
      : prices.any((p) => unitPrice >= p - kLinePriceTolerance);

  /// The list and offer that give exactly [unitPrice], or `null`.
  PriceOrigin? originOf(double unitPrice) {
    for (final q in _quotes) {
      if ((q.price - unitPrice).abs() <= kLinePriceTolerance) {
        return (priceListId: q.priceListId, offerId: q.offerId);
      }
    }
    return null;
  }
}

/// مواضعُ [lines] التي على الطلب [rows] بسعرها نفسِه.
Set<int> orderedAtTheirPrice(
        List<TableOrderItem> rows, List<PricedSaleLine> lines) =>
    {
      for (final (index, line) in lines.indexed)
        if (rows.any((o) =>
            o.productId == line.productId &&
            (o.unitPrice - line.unitPrice).abs() <= kLinePriceTolerance))
          index,
    };

extension TableOrderRowsLoading on AppDatabase {
  /// سطورُ الطلبات التي حُجزت لها الدفعات [paymentGids].
  Future<List<TableOrderItem>> tableOrderRows(List<String> paymentGids) async {
    final payments = await (select(tableOrderPayments)
          ..where((p) => p.globalId.isIn(paymentGids)))
        .get();
    return (select(tableOrderItems)
          ..where((i) =>
              i.tableOrderId.isIn({for (final p in payments) p.tableOrderId})))
        .get();
  }
}

extension SoldLineFacts on LinePriceFacts {
  ProductUnit? soldUnit(PricedSaleLine line) {
    final own = units.values.where((u) => u.productId == line.productId);
    final named =
        own.where((u) => line.unitName != null && u.unitName == line.unitName);
    if (named.length == 1) return named.single;
    if (line.factor == 1) return null;
    return own.where((u) => u.quantityInBase == line.factor).firstOrNull;
  }

  /// هل العرضُ الذي يذكره [line] خصمٌ سارٍ على صنفه؟
  bool namesLineOffer(PricedSaleLine line) =>
      (offers[line.productId] ?? const []).any((o) => o.id == line.offerId);

  /// أسعارُ القوائم للسطور بمواضعها. [offerVerified] سطورُ أطقمٍ أُعيد حسابُها:
  /// سعرُها سعرُ طقمها. و[ordered] سطورُ طلب الطاولة: تبقى بسعر طلبها.
  ///
  /// الشريحةُ بكمية السطر أو بمجموع الصنف في الفاتورة: طقمُ عرضٍ يقسم سطراً
  /// واحداً إلى سطرين.
  Map<int, ChannelLinePrice> channelPrices(
    List<PricedSaleLine> lines, {
    required String channel,
    int? branchId,
    Set<int> offerVerified = const {},
    Set<int> ordered = const {},
  }) {
    String channelOf(PricedSaleLine l) => l.channel ?? channel;
    final out = <int, ChannelLinePrice>{};
    for (final (index, line) in lines.indexed) {
      if (ordered.contains(index) || line.mealPortion) continue;
      final unit = soldUnit(line);
      if (unit == null && line.factor != 1) continue;
      final discounted = namesLineOffer(line);
      if (offerVerified.contains(index) && !discounted) continue;

      final together = lines
          .where((l) =>
              !l.mealPortion &&
              l.productId == line.productId &&
              l.factor == line.factor &&
              channelOf(l) == channelOf(line))
          .fold<double>(0, (sum, l) => sum + l.quantity);
      LinePriceQuote? quote(double quantity, Set<int> offerIds) => this.quote(
            productId: line.productId,
            channel: channelOf(line),
            branchId: branchId,
            unitId: unit?.id,
            quantity: quantity,
            offerIds: offerIds,
            addOns: line.addOns ?? 0,
          );
      final quotes = <LinePriceQuote>[];
      for (final quantity in {line.quantity, together}) {
        for (final offerIds in [
          const <int>{},
          if (discounted) {line.offerId!},
        ]) {
          final q = quote(quantity, offerIds);
          if (q != null && !quotes.any((k) => k.price == q.price)) {
            quotes.add(q);
          }
        }
      }
      if (quotes.every((q) => q.priceListId == null)) continue;
      out[index] = ChannelLinePrice(quotes, exact: line.addOns != null);
    }
    return out;
  }

  /// أسعارُ بطاقة الصنف لوحدة [line] على كلّ مستوى، قبل العرض وبعده.
  List<double> cardPrices(PricedSaleLine line) {
    if (line.mealPortion) return const [];
    final unit = soldUnit(line);
    if (unit == null && line.factor != 1) return const [];
    return [
      for (final level in kSalePriceLevels)
        for (final offerIds in [
          const <int>{},
          if (namesLineOffer(line)) {line.offerId!},
        ])
          ?quote(
            productId: line.productId,
            channel: '',
            unitId: unit?.id,
            quantity: line.quantity,
            customerLevel: level,
            offerIds: offerIds,
            addOns: line.addOns ?? 0,
          )?.price,
    ];
  }
}
