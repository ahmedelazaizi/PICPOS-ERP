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

/// سطرٌ للفوترة: سعرُه وخصمُه قبل الضريبة، و[meal] اسمُ وجبته يسبق اسمَه.
typedef EInvoiceLine = ({
  SalesInvoiceItem item,
  String meal,
  double unitPrice,
  double discount,
});

extension ComboDao on AppDatabase {
  /// أسطرُ [sale] كما تُقدَّم للفوترة الإلكترونية: لا تقبل سطراً بسعر صفر، فأبُ
  /// الوجبة لا يُرسَل، ومكوّناتُه تحمل قيمتَها وضريبتَها واسمَها. والأسعارُ قبل
  /// الضريبة، وخصمُ الفاتورة موزَّعٌ على أسطرها كما حُفظ، فيساوي المجموعُ
  /// الفاتورة. فاتورةٌ بلا وجبةٍ تبقى أسطرُها كما هي.
  Future<List<EInvoiceLine>> eInvoiceLinesOf(
      SalesInvoiceData sale, List<SalesInvoiceItem> items) async {
    double gross(SalesInvoiceItem i) => i.quantity * i.unitPrice;
    final parents = {for (final i in items) ?i.parentLineGlobalId};
    // سطرُ المرتجع لا يذكر أباه: الوجبةُ فيه سطرُ كومبو بصفر.
    final combos = sale.saleType == 'return'
        ? await comboProductIds([
            for (final i in items)
              if (gross(i) == 0) i.productId,
          ])
        : const <int>{};
    bool isMeal(SalesInvoiceItem i) =>
        parents.contains(i.globalId) ||
        (gross(i) == 0 && combos.contains(i.productId));
    final priced = [
      for (final i in items)
        if (!isMeal(i) && (gross(i) > 0 || i.parentLineGlobalId == null)) i,
    ];
    if (!items.any(isMeal) || priced.isEmpty) {
      return [
        for (final i in items)
          (item: i, meal: '', unitPrice: i.unitPrice, discount: i.discount),
      ];
    }
    final names = await getProductsByIds([
      for (final i in items)
        if (isMeal(i)) i.productId,
    ]);
    final mealOf = {
      for (final i in items)
        if (isMeal(i)) i.globalId: '${names[i.productId]?.name} - ',
    };

    int units(double money) => FinancialUtils.toMinorUnits(money);
    double sum(double Function(SalesInvoiceItem) of) =>
        priced.fold<double>(0, (s, i) => s + of(i));
    final goods = sale.total - sale.deliveryFee;
    // `total` السطر بضريبته من البيع، وبدونها من مستند المرتجع.
    final withTax = units(sum((i) => i.total)) == units(goods);
    final plain = units(sum((i) => i.total)) == units(goods - sale.tax);
    final shares = withTax || plain
        ? const <double>[]
        : allocateCombo(goods - sale.tax, [for (final i in priced) gross(i)]);
    final inclusive = sale.tax > 0 &&
        (units(sum(gross) - sale.discount) - units(goods)).abs() <= 1;

    EInvoiceLine line(int index, SalesInvoiceItem i) {
      var net = shares.isNotEmpty
          ? shares[index]
          : i.total - (withTax ? i.taxAmount : 0);
      var price = i.unitPrice;
      if (inclusive) {
        final rate = 1 + i.taxRate / 100;
        net = (net + i.taxAmount) / rate;
        price /= rate;
      }
      final off = i.quantity * price - net;
      final discounted = off > 0.0005;
      return (
        item: i,
        meal: i.parentLineGlobalId == null
            ? ''
            : mealOf[i.parentLineGlobalId] ?? '',
        unitPrice: discounted || i.quantity == 0 ? price : net / i.quantity,
        discount: discounted ? off : 0.0,
      );
    }

    return [for (final (index, i) in priced.indexed) line(index, i)];
  }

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
    _requireComboRule(name, minSelect, maxSelect);
    final part = await (select(comboItems).join([
      innerJoin(comboGroups, comboGroups.id.equalsExp(comboItems.groupId)),
    ])
          ..where(comboItems.componentProductId.equals(productId) &
              comboItems.deletedAt.isNull() &
              comboGroups.deletedAt.isNull())
          ..limit(1))
        .get();
    if (part.isNotEmpty) {
      throw ComboException(kComboMismatchCode,
          tr('هذا الصنف مكوّنٌ في وجبة أخرى، فلا يصير وجبة.'));
    }
    return into(comboGroups).insert(ComboGroupsCompanion.insert(
        productId: productId,
        name: name,
        minSelect: Value(minSelect),
        maxSelect: Value(maxSelect),
        sortOrder: Value(sortOrder),
        globalId: Value(UuidV7.generate())));
  }

  static void _requireComboRule(String name, int minSelect, int maxSelect) {
    if (name.trim().isEmpty ||
        minSelect < 0 ||
        maxSelect < 1 ||
        minSelect > maxSelect) {
      throw ComboException(kComboMismatchCode,
          tr('اسمُ المجموعة مطلوب، وأقلُّ الاختيار لا يزيد على أكثره.'));
    }
  }

  Future<void> updateComboGroup(int id,
      {required String name,
      required int minSelect,
      required int maxSelect}) async {
    _requireComboRule(name, minSelect, maxSelect);
    await (update(comboGroups)..where((g) => g.id.equals(id))).write(
        ComboGroupsCompanion(
            name: Value(name.trim()),
            minSelect: Value(minSelect),
            maxSelect: Value(maxSelect)));
  }

  /// حذفٌ ناعم: وجبةٌ بيعت أو طُلبت تبقى تعرف مكوّناتها.
  Future<void> deleteComboGroup(int id) => transaction(() async {
        final now = Value(DateTime.now());
        await (update(comboItems)
              ..where((i) => i.groupId.equals(id) & i.deletedAt.isNull()))
            .write(ComboItemsCompanion(deletedAt: now));
        await (update(comboGroups)..where((g) => g.id.equals(id)))
            .write(ComboGroupsCompanion(deletedAt: now));
      });

  Future<void> updateComboItem(int id,
      {double? quantity, double? extraPrice, bool? isDefault}) async {
    if ((quantity ?? 1) <= 0 || (extraPrice ?? 0) < 0) {
      throw ComboException(
          kComboMismatchCode, tr('مكوّنُ الكومبو صنفٌ عاديٌّ بكميّةٍ موجبة.'));
    }
    await (update(comboItems)..where((i) => i.id.equals(id))).write(
        ComboItemsCompanion(
            quantity: Value.absentIfNull(quantity),
            extraPrice: Value.absentIfNull(extraPrice),
            isDefault: Value.absentIfNull(isDefault)));
  }

  Future<void> deleteComboItem(int id) =>
      (update(comboItems)..where((i) => i.id.equals(id)))
          .write(ComboItemsCompanion(deletedAt: Value(DateTime.now())));

  Future<List<ComboSetupGroup>> comboSetupOf(int productId) async {
    final groups = [
      for (final g in await _comboGroups(productId))
        if (g.deletedAt == null) g,
    ];
    if (groups.isEmpty) return const [];
    final rows = await (select(comboItems).join([
      innerJoin(products, products.id.equalsExp(comboItems.componentProductId)),
    ])
          ..where(comboItems.groupId.isIn([for (final g in groups) g.id]) &
              comboItems.deletedAt.isNull())
          ..orderBy([
            OrderingTerm.asc(comboItems.sortOrder),
            OrderingTerm.asc(comboItems.id),
          ]))
        .get();
    return [
      for (final g in groups)
        ComboSetupGroup(
          id: g.id,
          name: g.name,
          minSelect: g.minSelect,
          maxSelect: g.maxSelect,
          items: [
            for (final row in rows)
              if (row.readTable(comboItems) case final item
                  when item.groupId == g.id)
                ComboSetupItem(
                  id: item.id,
                  productId: item.componentProductId,
                  name: row.readTable(products).name,
                  quantity: item.quantity,
                  extraPrice: item.extraPrice,
                  isDefault: item.isDefault,
                  salePrice: row.readTable(products).salePrice,
                ),
          ],
        ),
    ];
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

  /// ما يُختار منه الآن: العاملُ من المجموعات والبنود. `null` لصنفٍ عاديّ.
  Future<ComboMenu?> comboMenuOf(int productId) async {
    final groups = [
      for (final g in await _comboGroups(productId))
        if (g.isActive && g.deletedAt == null) g,
    ];
    if (groups.isEmpty) return null;
    final rows = await (select(comboItems).join([
      innerJoin(products, products.id.equalsExp(comboItems.componentProductId)),
    ])
          ..where(comboItems.groupId.isIn([for (final g in groups) g.id]) &
              comboItems.isActive.equals(true) &
              comboItems.deletedAt.isNull())
          ..orderBy([
            OrderingTerm.asc(comboItems.sortOrder),
            OrderingTerm.asc(comboItems.id),
          ]))
        .get();
    return ComboMenu([
      for (final g in groups)
        ComboMenuGroup(
          name: g.name,
          minSelect: g.minSelect,
          maxSelect: g.maxSelect,
          choices: [
            for (final row in rows)
              if (row.readTable(comboItems) case final item
                  when item.groupId == g.id && item.globalId != null)
                ComboChoice(
                  gid: item.globalId!,
                  name: row.readTable(products).name,
                  quantity: item.quantity,
                  extraPrice: item.extraPrice,
                  isDefault: item.isDefault,
                ),
          ],
        ),
    ]);
  }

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
    final weights = [
      for (final (_, item) in chosen)
        products[item.componentProductId]!.salePrice * item.quantity,
    ];
    final shares = allocateCombo(package < 0 ? 0 : package, weights);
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
          weight: weights[index],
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
