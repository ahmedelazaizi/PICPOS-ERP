// الوجبةُ في السلّة: سطرُها ثم مكوّناتُها تحته مباشرةً (`combo_cart_lines.dart`).
// هنا كلُّ ما يعاملها سطراً واحداً: حدودُها، وسعرُها الظاهر، ونصُّ مكوّناتها.
import '../pricing/combo_allocation.dart';
import 'cart_item_entity.dart';

/// بادئةُ المكوّن في ملاحظة سطر الوجبة. الملاحظةُ جزءٌ من هويّة السطر عند
/// المطبخ والطلب: وجبتان بسعرٍ واحدٍ ومشروبين مختلفين سطران.
const String kMealPartPrefix = '- ';

/// [start] سطرُ الوجبة و[end] ما بعد آخر مكوّناتها؛ وسطرٌ عاديٌّ وحدَه.
({int start, int end}) mealSpan(List<CartItemEntity> items, int index) {
  var start = index;
  while (start > 0 && items[start].comboPortion) {
    start--;
  }
  if (items[start].combo == null) return (start: index, end: index + 1);
  var end = start + 1;
  while (end < items.length && items[end].comboPortion) {
    end++;
  }
  return (start: start, end: end);
}

/// [items] بوضع [group] مكان الوجبة التي عند [index].
List<CartItemEntity> withMeal(
    List<CartItemEntity> items, int index, List<CartItemEntity> group) {
  final span = mealSpan(items, index);
  return [
    ...items.take(span.start),
    ...group,
    ...items.skip(span.end),
  ];
}

/// [group] بسعر وجبةٍ [price]: تُعاد الحصصُ ولا تتغيّر الاختيارات.
List<CartItemEntity> mealAtPrice(List<CartItemEntity> group, double price) {
  final meal = group.first.combo!.at(price);
  return [
    group.first.copyWith(combo: meal),
    for (final (index, line) in group.skip(1).indexed)
      line.copyWith(
          unitPrice: meal.portions[index].share,
          customPrice: meal.portions[index].share),
  ];
}

/// السطورُ كما يعدّها الكاشير: الوجبةُ سطر.
Iterable<CartItemEntity> cartLinesShown(List<CartItemEntity> items) =>
    items.where((i) => !i.comboPortion);

extension CartMealLine on CartItemEntity {
  double get shownPrice => combo?.price ?? effectivePrice;

  Iterable<CartItemEntity> get _priced => combo == null
      ? [this]
      : [for (final p in combo!.portions) copyWith(customPrice: p.share)];

  double _sum(double Function(CartItemEntity line) of) =>
      (_priced.fold<double>(0, (sum, line) => sum + of(line)) * 1e6).round() /
      1e6;

  /// قبل خصم السطر.
  double get shownSubtotal => _sum((line) => line.subtotal);

  /// بعد خصم السطر وقبل الضريبة: مجموعُ مكوّناتها.
  double get shownNet => _sum((line) => line.totalBeforeTax);
}

String _amount(double q) =>
    q == q.roundToDouble() ? q.toStringAsFixed(0) : '$q';

/// «عصير»، أو «2 × حلوى» لأكثر من واحد.
String mealPartText(String name, double quantity) =>
    quantity == 1 ? name : '${_amount(quantity)} × $name';

/// مكوّناتُ [meal] بالترتيب، والمكرّرُ منها مجموع.
List<String> mealParts(ComboMeal meal) {
  final amounts = <String, double>{};
  for (final p in meal.portions) {
    amounts[p.name] = (amounts[p.name] ?? 0) + p.quantity;
  }
  return [for (final e in amounts.entries) mealPartText(e.key, e.value)];
}

/// ملاحظةُ سطر الوجبة: مكوّناتُها ثم [rest] (الإضافاتُ وملاحظةُ الكاشير).
String mealNote(Iterable<String> parts, String? rest) => [
      for (final p in parts) '$kMealPartPrefix$p',
      if (rest != null && rest.isNotEmpty) rest,
    ].join(' | ');

/// [note] بلا مكوّنات الوجبة، أو `null` إن لم يبقَ شيء.
String? noteWithoutMealParts(String? note) {
  final rest = [
    for (final p in note?.split(' | ') ?? const <String>[])
      if (!p.startsWith(kMealPartPrefix)) p,
  ].join(' | ');
  return rest.isEmpty ? null : rest;
}
