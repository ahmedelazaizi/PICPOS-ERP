// سعرُ سطر البيع: القاعدةُ الواحدة (تصميم 203، 1-و) للجهاز وللرئيسي.
//
// قائمةُ القناة ← مستوى العميل ← المفرق، ثمّ عرضٌ واحدٌ على الناتج، ثمّ الإضافات.
// دالّةٌ خالصة: الحقائقُ يحمّلها `line_price_loader.dart`.
import '../../core/utils/number_utils.dart';
import '../../data/database/database.dart';
import '../entities/product_entity.dart';
import '../models/offer_bundle_pricing.dart';
import '../models/offer_rules.dart';

/// أقصى فرقٍ يُعَدّ معه سعران متساويين: نصفُ فلس.
const double kLinePriceTolerance = 0.0005;

/// قنواتُ البيع المعروفة. ليست قيداً: القائمةُ تقبل قناةً غيرَها.
abstract final class PriceChannel {
  static const pos = 'pos';
  static const delivery = 'delivery';
  static const tables = 'tables';
  static const talabat = 'talabat';
  static const careem = 'careem';
  static const ashyae = 'ashyae';

  static const all = [pos, delivery, tables, talabat, careem, ashyae];
}

/// قناةُ بيعٍ نوعُه [saleType] (`sales_invoices.sale_type`).
///
/// `internal` هو «داخلي» في السلّة، و`default` ما يرسله الهاتف: كلاهما البيعُ
/// في المحلّ. وأيُّ نوعٍ آخر قناةٌ باسمه.
String priceChannelOf(String? saleType, {bool isTable = false}) {
  if (isTable) return PriceChannel.tables;
  return switch (saleType?.trim().toLowerCase()) {
    null || '' || 'default' || 'internal' => PriceChannel.pos,
    final type => type,
  };
}

/// بندٌ في قائمة أسعار مع قائمته.
typedef ChannelPriceRow = ({PriceListData list, PriceListItemData item});

enum LinePriceSource { manual, channelList, customerLevel, unit, retail }

/// سعرُ وحدةِ البيع وما أنتجه.
class LinePriceQuote {
  const LinePriceQuote({
    required this.price,
    required this.listed,
    required this.source,
    this.priceListId,
    this.offerId,
  });

  /// السعرُ النهائيّ لوحدة البيع.
  final double price;

  /// السعرُ قبل العرض والإضافات.
  final double listed;
  final LinePriceSource source;

  /// غيرُ فارغٍ فقط إذا جاء السعرُ من قائمة.
  final int? priceListId;
  final int? offerId;
}

/// سعرُ سطرٍ من [product] على [channel].
///
/// [unit] وحدةُ البيع (`null` = الأساسية)، و[quantity] الكميّةُ بها. [rows]
/// بنودُ الصنف في القوائم، و[offers] العروضُ الساريةُ على الصنف. [addOns] ثمنُ
/// إضافات الوحدة الواحدة. [manualPrice] سعرٌ كتبه صاحبُ `pos_price_edit`: يحلّ
/// محلَّ كلّ ما سبق ولا يُنسَب إلى قائمةٍ ولا إلى عرض.
///
/// `null`: وحدةٌ أكبرُ من الحبّة بلا سعرٍ في أيّ موضع؛ لا تُضرَب في المعامل ولا
/// تُباع حتى يُعرَّف سعرُها (كبوّابة إدخال الصنف اليوم).
LinePriceQuote? resolveLinePrice({
  required ProductEntity product,
  required String channel,
  required DateTime at,
  ProductUnit? unit,
  int? branchId,
  double quantity = 1,
  String customerLevel = 'retail',
  List<ChannelPriceRow> rows = const [],
  List<Offer> offers = const [],
  double addOns = 0,
  double? manualPrice,
}) {
  if (manualPrice != null) {
    final price = NumberUtils.roundCurrency(manualPrice);
    return LinePriceQuote(
      price: price,
      listed: price,
      source: LinePriceSource.manual,
    );
  }

  final isPiece = unit == null || _isPiece(unit, product);
  final row = _channelRow(
    rows,
    channel: channel,
    branchId: branchId,
    unitIds: [if (unit != null) unit.id, if (isPiece) null],
    quantity: quantity,
    at: at,
  );
  if (row == null && !isPiece && unit.salePrice <= 0) return null;
  final (listed, source) = row != null
      ? (row.item.price, LinePriceSource.channelList)
      : isPiece
          ? _piecePrice(product, customerLevel)
          : (unit.salePrice, LinePriceSource.unit);

  final offer = bestLineOffer(offers, quantity: quantity);
  final discounted =
      offer == null ? listed : offerDiscountedPrice(offer, listed);
  return LinePriceQuote(
    price: NumberUtils.roundCurrency(discounted + addOns),
    listed: NumberUtils.roundCurrency(listed),
    source: source,
    priceListId: row?.list.id,
    offerId: offer?.id,
  );
}

/// عرضُ السطر الواحد: الأعلى أولويةً، وعند التساوي الأقدم. الباقةُ و«اشترِ X»
/// أطقمٌ على مستوى السلّة لا خصمُ سطر.
Offer? bestLineOffer(List<Offer> offers, {required double quantity}) {
  final fitting = [
    for (final o in offers)
      if (isLineDiscountOffer(o) && quantity >= (o.minQuantity ?? 0)) o,
  ]..sort(compareOffers);
  return fitting.firstOrNull;
}

/// الأعلى أولويةً أوّلاً، وعند التساوي الأقدم.
int compareOffers(Offer a, Offer b) {
  final byPriority = b.priority.compareTo(a.priority);
  return byPriority != 0 ? byPriority : a.id.compareTo(b.id);
}

bool isLineDiscountOffer(Offer o) =>
    (o.offerType == 'percentage' || o.offerType == 'fixed_discount') &&
    (o.discountValue ?? 0) > 0;

/// وحدةُ الحبّة بلا سعرٍ خاصٍّ بها هي الحبّةُ نفسُها: تتبع مستوى العميل.
bool _isPiece(ProductUnit unit, ProductEntity product) =>
    unit.isBaseUnit ||
    (unit.quantityInBase == 1 &&
        (unit.salePrice <= 0 || unit.salePrice == product.salePrice));

(double, LinePriceSource) _piecePrice(ProductEntity product, String level) {
  final price = productPriceAtLevel(product, level);
  final source = price == product.salePrice
      ? LinePriceSource.retail
      : LinePriceSource.customerLevel;
  return (price, source);
}

/// أوّلُ قائمةٍ للقناة فيها سعرٌ لهذه الوحدة بكميةٍ محقَّقة، وأعلى شريحةٍ فيها.
/// الحدُّ 1 هو «بلا حدّ»: نصفُ كيلو يأخذ سعرَ القائمة أيضاً.
ChannelPriceRow? _channelRow(
  List<ChannelPriceRow> rows, {
  required String channel,
  required int? branchId,
  required List<int?> unitIds,
  required double quantity,
  required DateTime at,
}) {
  final fitting = [
    for (final r in rows)
      if (isPriceListLive(r.list, at) &&
          r.list.channel == channel &&
          (r.list.branchId == null || r.list.branchId == branchId) &&
          r.item.deletedAt == null &&
          unitIds.contains(r.item.productUnitId) &&
          r.item.price > 0 &&
          (r.item.minQuantity <= 1 ||
              r.item.minQuantity <= quantity + 1e-9))
        r,
  ]..sort((a, b) {
      final byList = _compareLists(a.list, b.list);
      if (byList != 0) return byList;
      final byUnit = unitIds
          .indexOf(a.item.productUnitId)
          .compareTo(unitIds.indexOf(b.item.productUnitId));
      if (byUnit != 0) return byUnit;
      final byTier = b.item.minQuantity.compareTo(a.item.minQuantity);
      return byTier != 0 ? byTier : a.item.id.compareTo(b.item.id);
    });
  return fitting.firstOrNull;
}

/// المقيّدةُ بالفرع أوّلاً، ثمّ الأعلى أولويةً، ثمّ الأقدم.
int _compareLists(PriceListData a, PriceListData b) {
  if ((a.branchId == null) != (b.branchId == null)) {
    return a.branchId == null ? 1 : -1;
  }
  final byPriority = b.priority.compareTo(a.priority);
  return byPriority != 0 ? byPriority : a.id.compareTo(b.id);
}

/// فعّالةٌ غيرُ محذوفةٍ ضمن تاريخها عند [at]؛ يومُ النهاية مشمولٌ كلُّه كالعروض.
bool isPriceListLive(PriceListData list, DateTime at) {
  final start = list.startDate;
  final end = list.endDate;
  return list.isActive &&
      list.deletedAt == null &&
      (start == null || !start.isAfter(at)) &&
      (end == null || !end.isBefore(DateTime(at.year, at.month, at.day)));
}
