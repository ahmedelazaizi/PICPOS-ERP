part of '../database.dart';

// الكومبو (مخطط 203 · الأثر 4-ج): تعريفُه، وحلُّ اختيارٍ إلى حصص، وفحصُ سطوره
// على الفاتورة. الحصصُ تُحسب من هذه القاعدة؛ لا يحدّدها جهاز.

/// رمزُ رفض صنف كومبو أُرسل بلا مكوّناته (هاتفٌ أو جهازٌ لا يعرف الكومبو).
const String kItemNeedsUpgradeCode = 'item_needs_upgrade';
const String kComboMismatchCode = 'combo_mismatch';

class ComboException implements Exception {
  const ComboException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

const double _comboTolerance = 0.0005;

/// أصنافُ الكومبو على فاتورة: كلُّ أبٍ وأرقامُ أسطر مكوّناته.
typedef ComboSaleLines = ({Map<int, List<int>> meals, Set<int> portions});

/// وجباتُ فاتورةٍ كما تُسعَّر ([ComboDao.comboMealPrices]).
typedef ComboMealPrices = ({
  Map<int, ({double price, double package})> meals,
  Set<int> portions,
});

extension ComboDao on AppDatabase {
  Future<int> saveComboGroup({
    required int productId,
    required String name,
    int minSelect = 1,
    int maxSelect = 1,
    int sortOrder = 0,
  }) async {
    final product = await getProductById(productId);
    if (product == null || product.trackInventory) {
      throw ComboException(kComboMismatchCode,
          tr('صنف الكومبو لا يتتبّع مخزوناً: مكوّناتُه هي التي تُخصم.'));
    }
    return into(comboGroups).insert(ComboGroupsCompanion.insert(
        productId: productId,
        name: name,
        minSelect: Value(minSelect),
        maxSelect: Value(maxSelect),
        sortOrder: Value(sortOrder),
        globalId: Value(UuidV7.generate())));
  }

  /// يرجع المعرّفَ العامَّ للبند.
  Future<String> addComboItem({
    required int groupId,
    required int componentProductId,
    double quantity = 1,
    double extraPrice = 0,
    int sortOrder = 0,
  }) async {
    if (quantity <= 0 ||
        extraPrice < 0 ||
        await isComboProduct(componentProductId)) {
      throw ComboException(
          kComboMismatchCode, tr('مكوّنُ الكومبو صنفٌ عاديٌّ بكميّةٍ موجبة.'));
    }
    final gid = UuidV7.generate();
    await into(comboItems).insert(ComboItemsCompanion.insert(
        groupId: groupId,
        componentProductId: componentProductId,
        quantity: Value(quantity),
        extraPrice: Value(extraPrice),
        sortOrder: Value(sortOrder),
        globalId: Value(gid)));
    return gid;
  }

  Future<List<ComboGroupData>> _comboGroups(int productId) =>
      (select(comboGroups)
            ..where((g) => g.productId.equals(productId))
            ..orderBy([
              (g) => OrderingTerm.asc(g.sortOrder),
              (g) => OrderingTerm.asc(g.id),
            ]))
          .get();

  Future<Set<int>> comboProductIds(Iterable<int> productIds) async {
    if (productIds.isEmpty) return const {};
    final rows = await (select(comboGroups)
          ..where((g) =>
              g.productId.isIn(productIds.toSet()) &
              g.isActive.equals(true) &
              g.deletedAt.isNull()))
        .get();
    return {for (final g in rows) g.productId};
  }

  Future<bool> isComboProduct(int productId) async =>
      (await comboProductIds([productId])).isNotEmpty;

  /// وجبةٌ من [choices] (معرّفاتُ البنود) بسعر [price] شاملاً إضافاتِ البدائل.
  /// [newChoice] لطلبٍ جديد: البندُ الموقوفُ مرفوض. وما طُلب من قبلُ يبقى بعد
  /// إيقافه. حدودُ المجموعات العاملة تُفرض دائماً.
  Future<ComboMeal> comboMeal(int productId, List<String> choices, double price,
      {bool newChoice = false}) async {
    ComboException refuse() => ComboException(kComboMismatchCode,
        tr('اختياراتُ الوجبة لا تطابق تعريفَها على هذا الجهاز.'));
    final groups = await _comboGroups(productId);
    final items = groups.isEmpty
        ? const <ComboItemData>[]
        : await (select(comboItems)
              ..where((i) => i.groupId.isIn([for (final g in groups) g.id]))
              ..orderBy([
                (i) => OrderingTerm.asc(i.sortOrder),
                (i) => OrderingTerm.asc(i.id),
              ]))
            .get();
    final chosen = <(ComboGroupData, ComboItemData)>[];
    for (final group in groups) {
      final live = group.isActive && group.deletedAt == null;
      var count = 0;
      for (final item in items.where((i) => i.groupId == group.id)) {
        final times = choices.where((c) => c == item.globalId).length;
        if (times == 0) continue;
        if (newChoice && !(live && item.isActive && item.deletedAt == null)) {
          throw refuse();
        }
        count += times;
        for (var n = 0; n < times; n++) {
          chosen.add((group, item));
        }
      }
      if (live && (count < group.minSelect || count > group.maxSelect)) {
        throw refuse();
      }
    }
    if (chosen.isEmpty || chosen.length != choices.length) throw refuse();

    final products = <int, Product>{};
    for (final (_, item) in chosen) {
      final product = await getProductById(item.componentProductId);
      if (product == null) throw refuse();
      products[product.id] = product;
    }
    final exempt = await getTaxExemptProductIds(products.keys);
    final package =
        price - chosen.fold<double>(0, (s, c) => s + c.$2.extraPrice);
    if (package < -_comboTolerance) throw refuse();
    final shares = allocateCombo(package < 0 ? 0 : package, [
      for (final (_, item) in chosen)
        products[item.componentProductId]!.salePrice * item.quantity,
    ]);
    return ComboMeal(price, [
      for (final (index, (group, item)) in chosen.indexed)
        ComboPortion(
          groupGid: group.globalId ?? '',
          itemGid: item.globalId!,
          name: products[item.componentProductId]!.name,
          productId: item.componentProductId,
          quantity: item.quantity,
          extra: item.extraPrice,
          share: ((shares[index] + item.extraPrice) * 1e6).round() / 1e6,
          taxRate: exempt.contains(item.componentProductId)
              ? 0
              : products[item.componentProductId]!.taxRate,
          taxExempt: exempt.contains(item.componentProductId),
        ),
    ]);
  }

  /// أيُّ أسطر [items] وجبةٌ وأيُّها مكوّنٌ لها، ببنيتها كما وصلت.
  Future<ComboSaleLines> comboSaleLines(
      List<SalesInvoiceItemsCompanion> items, String? invoiceGid) async {
    final combos =
        await comboProductIds([for (final i in items) i.productId.value]);
    final meals = <int, List<int>>{};
    final portions = <int>{};
    for (final (index, line) in items.indexed) {
      if (!combos.contains(line.productId.value)) continue;
      final gid = line.globalId.present && line.globalId.value != null
          ? line.globalId.value
          : (invoiceGid == null || invoiceGid.isEmpty
              ? null
              : saleLineGlobalId(invoiceGid, index));
      meals[index] = [
        for (final (i, other) in items.indexed)
          if (gid != null &&
              i != index &&
              other.parentLineGlobalId.present &&
              other.parentLineGlobalId.value == gid)
            i,
      ];
      portions.addAll(meals[index]!);
    }
    return (meals: meals, portions: portions);
  }

  /// وجباتُ فاتورةٍ كما تُسعَّر: رقمُ سطر الأب ← سعرُ الوجبة وسعرُ باقتها (بلا
  /// إضافات البدائل، وهي من هذه القاعدة)، وأرقامُ أسطر المكوّنات. فحارسُ السعر
  /// يحكم على سعر الوجبة لا على حصص مكوّناتها.
  Future<ComboMealPrices> comboMealPrices(
      List<SalesInvoiceItemsCompanion> items, String? invoiceGid) async {
    final lines = await comboSaleLines(items, invoiceGid);
    final meals = <int, ({double price, double package})>{};
    for (final MapEntry(key: index, value: children) in lines.meals.entries) {
      final raw = items[index].configJson;
      final choices = comboChoicesOf(
          LineConfig.parse(raw.present ? raw.value : null)?.combo ?? const []);
      if (children.isEmpty || choices.isEmpty) continue; // يرفضه حفظُ الفاتورة.
      final price =
          children.fold<double>(0, (s, i) => s + items[i].unitPrice.value);
      final meal = await comboMeal(items[index].productId.value, choices, price);
      meals[index] = (price: price, package: price - meal.extras);
    }
    return (meals: meals, portions: lines.portions);
  }

  /// كلُّ صنف كومبو على بيعٍ: أبٌ بصفر، ومكوّناتُه بالحصص التي تحسبها هذه
  /// القاعدة من سعر الوجبة (مجموع حصصها).
  Future<void> requireComboLines(
      List<SalesInvoiceItemsCompanion> items, String? invoiceGid) async {
    final lines = await comboSaleLines(items, invoiceGid);
    for (final (index, line) in items.indexed) {
      // مكوّنٌ بلا وجبةٍ يمرّ بمعاملٍ وسعرٍ لا يحكمهما شيء.
      if (line.parentLineGlobalId.present &&
          line.parentLineGlobalId.value != null &&
          !lines.portions.contains(index)) {
        throw ComboException(kComboMismatchCode,
            tr('اختياراتُ الوجبة لا تطابق تعريفَها على هذا الجهاز.'));
      }
    }
    for (final MapEntry(key: index, value: children) in lines.meals.entries) {
      final meal = items[index];
      final config =
          LineConfig.parse(meal.configJson.present ? meal.configJson.value : null);
      final choices = comboChoicesOf(config?.combo ?? const []);
      if (children.isEmpty ||
          choices.isEmpty ||
          meal.unitPrice.value.abs() > _comboTolerance) {
        throw ComboException(
            kItemNeedsUpgradeCode, tr('هذا الصنف يحتاج تحديث التطبيق'));
      }
      final price = children.fold<double>(
          0, (s, i) => s + items[i].unitPrice.value);
      final expected =
          (await comboMeal(meal.productId.value, choices, price)).portions;
      final meals = meal.quantity.value;
      var matches = expected.length == children.length;
      for (var n = 0; matches && n < expected.length; n++) {
        final line = items[children[n]];
        final factor =
            line.quantityInBase.present ? line.quantityInBase.value : 1.0;
        matches = line.productId.value == expected[n].productId &&
            (line.quantity.value - meals).abs() < 1e-9 &&
            (factor - expected[n].quantity).abs() < 1e-9 &&
            (line.unitPrice.value - expected[n].share).abs() <= _comboTolerance;
      }
      if (!matches) {
        throw ComboException(kComboMismatchCode,
            tr('حصصُ مكوّنات الوجبة لا تطابق حسابَ هذا الجهاز.'));
      }
    }
  }
}
