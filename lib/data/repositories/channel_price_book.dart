// أسعارُ قائمةِ قناةٍ واحدة لمن يسعّر أصنافاً كثيرةً دفعةً: فاتورة A4 وهاتف
// الكاشير. الحسابُ في الدالّة الواحدة (`resolveLinePrice`)، بلا عروضٍ ولا إضافات.
import '../../domain/pricing/line_price_resolver.dart';
import '../database/database.dart';
import 'line_price_loader.dart';

/// سعرُ وحدةٍ كما تقوله قائمة.
typedef ListedPrice = ({double price, int priceListId});

class ChannelPriceBook {
  const ChannelPriceBook._(this._facts, this.channel);

  /// `null` إن لم تسعّر قائمةٌ سارية للقناة أيَّ صنفٍ من [productIds]
  /// (`null` = كلُّ الأصناف): الأسعارُ عندها أسعارُ البطاقة كما كانت.
  static Future<ChannelPriceBook?> load(
    AppDatabase db, {
    String channel = PriceChannel.pos,
    Set<int>? productIds,
    DateTime? at,
  }) async {
    final now = at ?? DateTime.now();
    final listed = await db.listedProductIds(channel, now);
    final wanted =
        productIds == null ? listed : listed.intersection(productIds);
    if (wanted.isEmpty) return null;
    return ChannelPriceBook._(
        await db.loadLinePriceFacts(wanted, at: now), channel);
  }

  final LinePriceFacts _facts;
  final String channel;

  /// أسعارُ المحلّ لمن يختار مخزناً لا فرعاً (فاتورة A4): الفرعُ فرعُ مخزنه.
  static Future<
      ListedPrice? Function(int productId,
          {required double quantity,
          required int? warehouseId})> byWarehouse(AppDatabase db) async {
    final book = await load(db);
    final branches = {
      for (final w in await db.select(db.warehouses).get()) w.id: w.branchId,
    };
    return (productId, {required quantity, required warehouseId}) =>
        book?.priceOf(productId,
            quantity: quantity, branchId: branches[warehouseId]);
  }

  /// سعرُ القائمة لـ[quantity] من الصنف، أو `null` إن لم تسعّره قائمة.
  ListedPrice? priceOf(int productId,
      {double quantity = 1, int? branchId, int? unitId}) {
    final quote = _facts.quote(
      productId: productId,
      channel: channel,
      branchId: branchId,
      unitId: unitId,
      quantity: quantity,
      offerIds: const {},
    );
    return switch (quote?.priceListId) {
      final int list => (price: quote!.listed, priceListId: list),
      null => null,
    };
  }

  /// هل [price] سعرٌ تعطيه القائمةُ للصنف عند أيٍّ من شرائحها؟
  bool lists(int productId, double price, {int? branchId}) => {
        1.0,
        for (final r in _facts.rows[productId] ?? const <ChannelPriceRow>[])
          r.item.minQuantity,
      }.any((quantity) {
        final listed =
            priceOf(productId, quantity: quantity, branchId: branchId);
        return listed != null &&
            (listed.price - price).abs() <= kLinePriceTolerance;
      });
}
