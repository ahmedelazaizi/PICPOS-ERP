// «إظهار كمية الصنف بحسب التصنيف» في البيع السريع.
//
// مفتاح إعدادٍ قائم (بلا مخطط) يحفظ JSON بقائمة التصنيفات **المخفية** كميتها؛
// فالغياب = إظهار كما كان، والتصنيف الجديد والصنف بلا تصنيف يظهران. التصنيف
// يُعرَّف بـ`globalId` لأن المعرّف الرقمي يختلف بين الأجهزة. المفتاح ليس من
// المفاتيح المحلية للجهاز، فيتزامن مع بقية الإعدادات.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

const kPosStockHiddenCategoriesKey = 'pos_stock_hidden_categories';

String stockVisibilityKey(Category c) => c.globalId ?? 'id:${c.id}';

Set<String> decodeStockHiddenCategories(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final list = jsonDecode(raw);
    return list is List ? {...list.whereType<String>()} : {};
  } on FormatException {
    return {};
  }
}

/// كمية البطاقة: صحيحة بلا فاصلة، والكسرية حتى ثلاث خانات بلا أصفار زائدة
/// (كانت تُقرَّب إلى عدد صحيح فيظهر ٢٫٥ كيلو «3»).
String formatCardStock(double quantity) =>
    quantity.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

final posStockHiddenCategoriesProvider =
    FutureProvider<Set<String>>((ref) async {
  final db = ref.watch(databaseProvider);
  return decodeStockHiddenCategories(
      await db.getSettingValue(kPosStockHiddenCategoriesKey));
});

/// المعرّفات المحلية للتصنيفات المخفية كميتها على هذا الجهاز.
final posStockHiddenCategoryIdsProvider = Provider<Set<int>>((ref) {
  final keys = ref.watch(posStockHiddenCategoriesProvider).value;
  if (keys == null || keys.isEmpty) return const {};
  final categories = ref.watch(allCategoriesProvider).value ?? const [];
  return {
    for (final c in categories)
      if (keys.contains(stockVisibilityKey(c))) c.id,
  };
});
