// تسعيرُ أطقم الباقة: القاعدةُ الواحدةُ التي تطبّقها السلّة ويتحقّق بها المضيف
// والخادم (`offer_price_verifier.dart`). مجموعُ الأطقم = سعر العرض × عددها.
import 'dart:math' as math;

import '../../core/constants/app_constants.dart';
import '../../core/utils/number_utils.dart';
import '../entities/product_entity.dart';

/// مستوياتُ أسعار البيع التي تعرفها السلّة.
const List<String> kSalePriceLevels = [
  'retail',
  'wholesale',
  'talabat',
  'careem',
  'ashyae',
];

/// سعرُ [product] عند [level]؛ المستوى غيرُ المسعَّر يعود إلى سعر البيع.
double productPriceAtLevel(ProductEntity product, String level) {
  final resolved = switch (level) {
    'wholesale' => product.wholesalePrice,
    'talabat' => product.priceTalabat,
    'careem' => product.priceCareem,
    'ashyae' => product.priceAshyae,
    _ => product.salePrice,
  };
  return resolved > 0 ? resolved : product.salePrice;
}

/// كميةٌ من صنفٍ بسعر وحدةٍ واحد.
typedef OfferSegment = ({double quantity, double unitPrice});

/// صنفٌ في طقمٍ واحد: كميتُه فيه وسعرُه العاديّ.
typedef OfferSetItem = ({double quantity, double basePrice});

/// يوزّع `offerPrice × sets` على أصناف الطقم بنسبة أسعارها العاديّة.
///
/// لكلّ صنفٍ شريحةٌ واحدةٌ غالباً، وشريحتان حين لا يتّسع سعرُ الوحدة بثلاث
/// خانات لباقي التقريب (٣ وحدات بـ١٠ ⇒ ٢ × ٣٫٣٣٣ + ١ × ٣٫٣٣٤).
/// `null` إن لم يكن السعرُ تخفيضاً على [items].
List<List<OfferSegment>>? priceOfferSets({
  required double offerPrice,
  required int sets,
  required List<OfferSetItem> items,
}) {
  if (sets <= 0 || items.isEmpty || offerPrice < 0) return null;
  final normal = items.fold<double>(0, (s, i) => s + i.quantity * i.basePrice);
  if (normal <= 0 || NumberUtils.roundCurrency(normal - offerPrice) <= 0) {
    return null;
  }

  final quantities = [for (final i in items) i.quantity * sets];
  final prices = [
    for (final i in items)
      NumberUtils.roundCurrency(i.basePrice * offerPrice / normal),
  ];
  final target = offerPrice * sets;
  settleOfferRemainder(
    quantities: quantities,
    unitPrices: prices,
    maxUnitPrices: [for (final i in items) i.basePrice],
    target: target,
  );

  final segments = [
    for (var i = 0; i < items.length; i++)
      [(quantity: quantities[i], unitPrice: prices[i])],
  ];
  _absorbLastSteps(segments, items, target);
  return segments;
}

/// ما بقي بعد [settleOfferRemainder] أقلُّ من خطوةٍ على سطرٍ كامل: يُحمَل على
/// بضع وحداتٍ من سطرٍ واحد.
void _absorbLastSteps(
  List<List<OfferSegment>> segments,
  List<OfferSetItem> items,
  double target,
) {
  final step = 1 / math.pow(10, AppConstants.decimalPlaces);
  final sum = segments.fold<double>(
      0, (s, l) => s + l.single.quantity * l.single.unitPrice);
  final steps = ((target - sum) / step).round();
  if (steps == 0) return;
  final units = steps.abs().toDouble();
  for (var i = 0; i < segments.length; i++) {
    final line = segments[i].single;
    final moved =
        NumberUtils.roundCurrency(line.unitPrice + (steps > 0 ? step : -step));
    if (line.quantity <= units || moved < 0 || moved > items[i].basePrice) {
      continue;
    }
    segments[i] = [
      (quantity: line.quantity - units, unitPrice: line.unitPrice),
      (quantity: units, unitPrice: moved),
    ];
    return;
  }
}

/// يوزّع باقي التقريب على أسعار الوحدات ليقترب المجموعُ من [target].
/// الشرحُ والقياسُ عند `CartPricingService.settleBundleRemainder`.
void settleOfferRemainder({
  required List<double> quantities,
  required List<double> unitPrices,
  required List<double> maxUnitPrices,
  required double target,
}) {
  final step = 1 / math.pow(10, AppConstants.decimalPlaces);

  double residual = target;
  for (var i = 0; i < quantities.length; i++) {
    residual -= unitPrices[i] * quantities[i];
  }

  // الأصغرُ كميةً أوّلاً: خطوتُه على المجموع هي الأنعم.
  final order = List<int>.generate(quantities.length, (i) => i)
    ..sort((a, b) => quantities[a].compareTo(quantities[b]));

  for (final i in order) {
    if (residual.abs() < step / 2) break;
    final qty = quantities[i];
    if (qty <= 0) continue;

    final steps = (residual / (qty * step)).round();
    if (steps == 0) continue;

    // لا يصعد فوق السعر العاديّ ولا ينزل تحت الصفر.
    final adjusted = NumberUtils.clamp(
      NumberUtils.roundCurrency(unitPrices[i] + steps * step),
      0,
      maxUnitPrices[i],
    );
    final delta = adjusted - unitPrices[i];
    if (delta == 0) continue;

    final next = residual - delta * qty;
    if (next.abs() >= residual.abs()) continue;
    unitPrices[i] = adjusted;
    residual = next;
  }
}