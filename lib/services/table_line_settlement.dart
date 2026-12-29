// ما يحفظه الرئيسي على سطر الطاولة الجديد: وحدتُه من بطاقة الصنف، وتكوينُه
// بأسماء قاعدته وأسعارها، والسعرُ الذي أقرّه. لا يُصدَّق في ذلك جهاز.
//
// سعرٌ لا تفسّره قاعدةٌ لا يُرفض هنا: يُحفظ بلا إقرار، فتطلب بوّابةُ البيع
// `pos_price_edit` عند تحصيله كما كانت.
import '../core/i18n/tr.dart';
import '../core/utils/number_utils.dart';
import '../data/database/database.dart';
import '../data/repositories/line_config_loader.dart';
import '../data/repositories/line_price_loader.dart';
import '../data/repositories/offer_price_verifier.dart';
import '../domain/models/line_extras.dart';
import '../domain/models/offer_bundle_pricing.dart';
import '../domain/pricing/combo_allocation.dart';
import '../domain/pricing/line_price_resolver.dart';
import 'table_kitchen_dispatch.dart';
import 'tables_net/table_wire.dart';

/// وحدةُ [extras] كما في بطاقة الصنف: بالاسم ثم بالمعامل؛ `null` للحبّة. يرمي
/// `validation_failed` لوحدةٍ لا تعرفها البطاقة: معاملُها هو ما يخرج من المخزون.
ProductUnit? hostUnitOf(LinePriceFacts facts, int productId, LineExtras extras) {
  final units = facts.units.values.where((u) => u.productId == productId);
  final unit =
      units.where((u) => u.unitName == extras.unitName).firstOrNull ??
          (extras.quantityInBase == 1
              ? null
              : units
                  .where((u) => u.quantityInBase == extras.quantityInBase)
                  .firstOrNull);
  if (unit == null && extras.quantityInBase != 1) {
    throw TableApiException(TableErrorCode.validationFailed,
        serverMessage: tr(
            'الوحدة «{p0}» غير معرّفة للصنف «{p1}» على الجهاز الرئيسي.', {
          'p0': extras.unitName ?? '×${extras.quantityInBase}',
          'p1': facts.products[productId]?.name ?? '',
        }));
  }
  return unit;
}

/// [raw] بأسماء هذه القاعدة وأسعارها. سعرٌ حُفظ على الطلب نفسِه ([saved]) يبقى:
/// تعديلُ ملاحظةٍ على ما طُلب لا يعيد تسعيرَه.
Future<LineConfig?> hostConfigOf(
    AppDatabase db, String? raw, List<KitchenCartLine> saved) async {
  final config = LineConfig.parse(raw);
  if (config == null) return null;
  final known = await db.addOnsByGid({for (final a in config.addOns) a.itemGid});
  final ordered = [
    for (final l in saved) ...?LineConfig.parse(l.extras.config)?.addOns,
  ];
  return LineConfig(
    combo: config.combo,
    addOns: [
      for (final a in config.addOns)
        if (ordered.any((o) =>
            o.itemGid == a.itemGid && o.name == a.name && o.price == a.price))
          a
        else if (known[a.itemGid] case final row?)
          a.copyWith(groupGid: row.groupGid, name: row.name, price: row.price)
        else
          throw TableApiException(TableErrorCode.validationFailed,
              serverMessage: tr(
                  'الإضافة «{p0}» غير معرّفة على الجهاز الرئيسي. حدّث الأصناف وأعد المحاولة.',
                  {'p0': a.name})),
    ],
  );
}

/// [cart] كما تُحفظ على طلبٍ عليه [saved]: السطرُ المحفوظ بإقراره كما هو، وغيرُه
/// يُسوّى.
Future<List<KitchenCartLine>> settleOrderLines(
  AppDatabase db,
  List<KitchenCartLine> cart,
  List<KitchenCartLine> saved, {
  int? branchId,
}) async {
  final settled = {
    for (final l in saved)
      if (l.extras.config != null) l.orderKey,
  };
  final combos =
      await db.comboProductIds([for (final l in cart) l.productId]);
  if (combos.isEmpty && cart.every((l) => settled.contains(l.orderKey))) {
    return cart;
  }

  final now = DateTime.now();
  final facts = await db.loadLinePriceFacts({for (final l in cart) l.productId},
      at: now, enforceUsageLimit: false);
  final offers = await verifyOfferLines(
      db,
      [
        for (final l in cart)
          OfferSaleLine(
            productId: l.productId,
            quantity: l.quantity,
            unitPrice: l.unitPrice,
            quantityInBase: l.extras.quantityInBase,
            offerId: l.extras.offerId,
          ),
      ],
      at: now,
      enforceUsageLimit: false);

  final out = <KitchenCartLine>[];
  for (final (index, line) in cart.indexed) {
    // الوجبةُ المحفوظةُ تبقى بتكوين الطلب، لا بما أرسله الجهاز.
    final kept = combos.contains(line.productId)
        ? saved.where((s) => s.orderKey == line.orderKey).firstOrNull
        : null;
    if (kept != null) {
      out.add(line.withExtras(kept.extras));
      continue;
    }
    if (settled.contains(line.orderKey) ||
        !facts.products.containsKey(line.productId)) {
      out.add(line);
      continue;
    }
    final unit = hostUnitOf(facts, line.productId, line.extras);
    final factor = unit?.quantityInBase ?? 1;
    var config = await hostConfigOf(
            db,
            line.extras.config ??
                (await db.lineConfigOf(line.modifiers))?.encode(),
            saved) ??
        const LineConfig();
    if (combos.contains(line.productId)) {
      config = LineConfig(
          addOns: config.addOns,
          combo: await _hostCombo(db, line, config));
    }
    final base =
        NumberUtils.roundCurrency(line.unitPrice - config.extrasPrice);
    final offerId = line.extras.offerId;
    final discounted = (facts.offers[line.productId] ?? const [])
        .any((o) => o.id == offerId);
    // خصمُ العرض على سعر القائمة إن حسمته قائمة، لا على سعر البطاقة.
    final onList = facts
            .quote(
              productId: line.productId,
              channel: PriceChannel.tables,
              branchId: branchId,
              unitId: unit?.id,
              quantity: line.quantity,
            )
            ?.priceListId !=
        null;
    final origin = _ordered(saved, line, base) ??
        (offers.verified.contains(index) && !(onList && discounted)
            ? (offerId: offerId, priceListId: null)
            : _listed(facts, line, unit, base, branchId,
                offerId: onList && discounted ? offerId : null));
    out.add(line.withExtras(LineExtras(
      unitName: unit?.unitName ?? line.extras.unitName,
      quantityInBase: factor,
      offerId: origin?.offerId,
      priceListId: origin?.priceListId,
      config: LineConfig(
        addOns: config.addOns,
        combo: config.combo,
        basePrice: origin == null ? null : base,
      ).encode(),
    )));
  }
  return out;
}

typedef _PriceOrigin = ({int? offerId, int? priceListId});

/// وجبةٌ جديدةٌ على الطلب: اختياراتُها من هذه القاعدة، ومعها حصصُها وضريبتُها.
/// جهازٌ لا يعرف الكومبو لا يرسل اختياراتٍ فيُرفض.
Future<List<Object?>> _hostCombo(
    AppDatabase db, KitchenCartLine line, LineConfig config) async {
  final choices = comboChoicesOf(config.combo);
  if (choices.isEmpty) {
    throw TableApiException(TableErrorCode.validationFailed,
        serverMessage: tr('هذا الصنف يحتاج تحديث التطبيق'));
  }
  try {
    final meal = await db.comboMeal(line.productId, choices, line.unitPrice,
        newChoice: true);
    return [for (final p in meal.portions) p.toJson(priced: true)];
  } on ComboException catch (e) {
    throw TableApiException(TableErrorCode.validationFailed,
        serverMessage: e.message);
  }
}

/// السعرُ نفسُه أُقرّ لهذا الصنف ووحدته على الطلب من قبل.
_PriceOrigin? _ordered(
    List<KitchenCartLine> saved, KitchenCartLine line, double base) {
  for (final l in saved) {
    final agreed = LineConfig.parse(l.extras.config)?.basePrice;
    if (l.productId == line.productId &&
        l.extras.unit == line.extras.unit &&
        agreed != null &&
        (agreed - base).abs() <= kLinePriceTolerance) {
      return (offerId: l.extras.offerId, priceListId: l.extras.priceListId);
    }
  }
  return null;
}

/// قائمةُ قناة الطاولات إن حسمت السعر، وإلا أيُّ مستوى من بطاقة الصنف.
_PriceOrigin? _listed(LinePriceFacts facts, KitchenCartLine line,
    ProductUnit? unit, double base, int? branchId, {int? offerId}) {
  LinePriceQuote? quote(String level) => facts.quote(
        productId: line.productId,
        channel: PriceChannel.tables,
        branchId: branchId,
        unitId: unit?.id,
        quantity: line.quantity,
        customerLevel: level,
        offerIds: {?offerId},
      );
  for (final level in kSalePriceLevels) {
    final listed = quote(level);
    if (listed == null) return null;
    if ((listed.price - base).abs() <= kLinePriceTolerance) {
      return (offerId: listed.offerId, priceListId: listed.priceListId);
    }
    if (listed.priceListId != null) return null;
  }
  return null;
}
