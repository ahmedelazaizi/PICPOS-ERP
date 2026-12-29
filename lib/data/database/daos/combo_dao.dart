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

/// سطرٌ للفوترة: سعرُه وخصمُه قبل الضريبة، وضريبتُه وإجماليُّه من الفاتورة،
/// و[meal] اسمُ وجبته يسبق اسمَه.
typedef EInvoiceLine = ({
  SalesInvoiceItem item,
  String meal,
  double unitPrice,
  double discount,
  double tax,
  double total,
});

extension ComboDao on AppDatabase {
  /// أسطرُ [sale] كما تُقدَّم للفوترة الإلكترونية: صافيها وضريبتُها يساويان
  /// الفاتورةَ بالفلس (بلا رسوم التوصيل) مهما كان الخصمُ وشمولُ السعر، والأسعارُ
  /// قبل الضريبة. لا يُقرأ `discount` السطر: الخادمُ يحفظ فيه نسبةً وغيرُه
  /// مبلغاً أو لا شيء. وسطرٌ بلا قيمة (أبُ الوجبة أو مجّانيّ) لا يُرسَل، لأنّ
  /// البوّابةَ ترفض سعرَ الصفر؛ ومكوّناتُ الوجبة تحمل اسمَها.
  Future<List<EInvoiceLine>> eInvoiceLinesOf(
      SalesInvoiceData sale, List<SalesInvoiceItem> items) async {
    int units(double money) => FinancialUtils.toMinorUnits(money);
    int unitsOf(Iterable<double> money) =>
        money.fold<int>(0, (s, v) => s + units(v));
    double gross(SalesInvoiceItem i) =>
        FinancialUtils.calculateLineSubtotal(i.quantity, i.unitPrice);
    final valued = [
      for (final i in items)
        if (units(gross(i)) != 0 || units(i.total) != 0) i,
    ];
    final lines = valued.isEmpty ? items : valued;

    final parents = {for (final i in items) ?i.parentLineGlobalId};
    final names = await getProductsByIds([
      for (final i in items)
        if (parents.contains(i.globalId)) i.productId,
    ]);
    final mealOf = {
      for (final i in items)
        if (parents.contains(i.globalId))
          i.globalId: '${names[i.productId]?.name} - ',
    };

    final goods = sale.total - sale.deliveryFee;
    var taxes = [for (final i in lines) i.taxAmount];
    if (unitsOf(taxes) != units(sale.tax)) {
      taxes = allocateCombo(sale.tax, taxes);
    }
    // `total` السطر بضريبته من البيع، وبدونها من مستند المرتجع، وغيرُ ذلك
    // (صفٌّ قديم) يوزَّع عليه صافي الفاتورة بقيمة السطر.
    final totals = unitsOf([for (final i in lines) i.total]);
    final List<double> nets;
    if (totals == units(goods)) {
      nets = [
        for (final (n, i) in lines.indexed)
          FinancialUtils.round(i.total - taxes[n]),
      ];
    } else if (totals == units(goods - sale.tax)) {
      nets = [for (final i in lines) i.total];
    } else {
      nets = allocateCombo(goods - sale.tax, [for (final i in lines) gross(i)]);
    }
    final inclusive = sale.tax > 0 &&
        (unitsOf(items.map(gross)) - units(sale.discount) - units(goods))
                .abs() <=
            1;

    EInvoiceLine line(int index, SalesInvoiceItem i) {
      final net = nets[index], tax = taxes[index];
      final rate = 1 + i.taxRate / 100;
      // صافٍ بدقّةٍ دون الفلس (الإجماليّ ÷ النسبة): يُقرَّب إلى [net] نفسِه،
      // ومَن يحسب الضريبةَ من النسبة (فاحص الأردن وETA) يبلغ الإجماليَّ بالفلس.
      final whole = (net + tax) / rate;
      final exact = tax > 0 && (whole - net).abs() < 0.0005 ? whole : net;
      final price = inclusive ? i.unitPrice / rate : i.unitPrice;
      final off = i.quantity * price - exact;
      final discounted = off > 0.0005;
      return (
        item: i,
        meal: i.parentLineGlobalId == null
            ? ''
            : mealOf[i.parentLineGlobalId] ?? '',
        unitPrice: discounted || i.quantity == 0 ? price : exact / i.quantity,
        discount: discounted ? off : 0.0,
        tax: tax,
        total: FinancialUtils.round(net + tax),
      );
    }

    return [for (final (index, i) in lines.indexed) line(index, i)];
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
            maxSelect: Value(maxSelect),
            lastModifiedAt: Value(DateTime.now())));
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
            isDefault: Value.absentIfNull(isDefault),
            lastModifiedAt: Value(DateTime.now())));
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
  /// وبيعٌ تمّ عند [at] يعرف الوجبةَ ولو أُوقفت بعده.
  Future<ComboSaleLines> comboSaleLines(
      List<SalesInvoiceItemsCompanion> items, String? invoiceGid,
      {DateTime? at}) async {
    final sold = {for (final i in items) i.productId.value};
    final combos = {
      ...await comboProductIds(sold),
      if (at != null)
        for (final g in await (select(comboGroups)
              ..where((g) =>
                  g.productId.isIn(sold) &
                  (g.lastModifiedAt.isBiggerThanValue(at) |
                      g.deletedAt.isBiggerThanValue(at))))
            .get())
          g.productId,
    };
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
  /// والبيعُ الذي تمّ عند [at] تُطرح إضافاتُه كما بيعت.
  Future<ComboMealPrices> comboMealPrices(
      List<SalesInvoiceItemsCompanion> items, String? invoiceGid,
      {DateTime? at}) async {
    final lines = await comboSaleLines(items, invoiceGid, at: at);
    final meals = <int, ({double price, double package})>{};
    for (final MapEntry(key: index, value: children) in lines.meals.entries) {
      final choices = _choicesOf(items[index]);
      if (children.isEmpty || choices.isEmpty) continue; // يرفضه حفظُ الفاتورة.
      final price =
          children.fold<double>(0, (s, i) => s + items[i].unitPrice.value);
      final portions = [for (final i in children) items[i]];
      final asSold = at == null || await _isTodaysMeal(items[index], portions, choices)
          ? null
          : await _comboMealAsSold(items[index], portions, at);
      final meal = asSold ??
          await comboMeal(items[index].productId.value, choices, price);
      meals[index] = (price: price, package: price - meal.extras);
    }
    return (meals: meals, portions: lines.portions);
  }

  /// كلُّ صنف كومبو على بيعٍ: أبٌ بصفر، ومكوّناتُه بالحصص التي تحسبها هذه
  /// القاعدة من سعر الوجبة (مجموع حصصها). وبيعٌ تمّ عند [at] يُقبل أيضاً بحصص
  /// وقته (ق-م4)، ويُترك للمراجعة. يرجع أرقامَ أسطر الوجبات.
  Future<Set<int>> requireComboLines(
      List<SalesInvoiceItemsCompanion> items, String? invoiceGid,
      {DateTime? at}) async {
    final lines = await comboSaleLines(items, invoiceGid, at: at);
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
      final choices = _choicesOf(meal);
      if (children.isEmpty ||
          choices.isEmpty ||
          meal.unitPrice.value.abs() > _comboTolerance) {
        throw ComboException(
            kItemNeedsUpgradeCode, tr('هذا الصنف يحتاج تحديث التطبيق'));
      }
      final portions = [for (final i in children) items[i]];
      if (!await _isTodaysMeal(meal, portions, choices) &&
          (at == null || await _comboMealAsSold(meal, portions, at) == null)) {
        throw ComboException(kComboMismatchCode,
            tr('حصصُ مكوّنات الوجبة لا تطابق حسابَ هذا الجهاز.'));
      }
    }
    return lines.meals.keys.toSet();
  }

  /// الوجبةُ كما تُحسب لبيعٍ تمّ عند [at] ووصل بعد أن تغيّر شيء، أو `null` إن لم
  /// تكن حصصُ [children] حصصَها حينها. أسعارُ المكوّنات من سجلّ تغيّرها؛ وما عُدِّل
  /// من التعريف بعد [at] لا سجلَّ له، فتُؤخذ كميّةُ بنده وإضافتُه كما بيعا (`q`
  /// و`x`)، ثم تُحسب الحصصُ كلُّها هنا وتُقارن.
  Future<ComboMeal?> _comboMealAsSold(SalesInvoiceItemsCompanion meal,
      List<SalesInvoiceItemsCompanion> children, DateTime at) async {
    bool changed(DateTime? modified, DateTime? deleted) =>
        (modified?.isAfter(at) ?? false) || (deleted?.isAfter(at) ?? false);
    final sent = [
      for (final c in LineConfig.parse(
                  meal.configJson.present ? meal.configJson.value : null)
              ?.combo ??
          const <Object?>[])
        if (c is Map && c['i'] is String) c,
    ];
    final groups = await _comboGroups(meal.productId.value);
    final items = {
      for (final i in await (select(comboItems)
            ..where((i) => i.groupId.isIn([for (final g in groups) g.id])))
          .get())
        i.globalId: i,
    };
    final counts = <int, int>{};
    final portions = <ComboPortion>[];
    var extras = 0.0;
    for (final choice in sent) {
      final item = items[choice['i']];
      if (item == null) return null;
      counts.update(item.groupId, (n) => n + 1, ifAbsent: () => 1);
      final edited = changed(item.lastModifiedAt, item.deletedAt);
      double was(String key, double now) => switch (choice[key]) {
            final num v when edited && v.isFinite && v >= 0 => v.toDouble(),
            _ => now,
          };
      final product = await getProductById(item.componentProductId);
      final quantity = was('q', item.quantity);
      if (product == null || quantity <= 0) return null;
      final extra = was('x', item.extraPrice);
      extras += extra;
      portions.add(ComboPortion(
        groupGid: '',
        itemGid: item.globalId!,
        name: product.name,
        productId: product.id,
        quantity: quantity,
        extra: extra,
        share: 0,
        taxRate: 0,
        taxExempt: false,
        weight: await _salePriceAt(product, at) * quantity,
      ));
    }
    final withinLimits = groups.every((g) {
      final count = counts[g.id] ?? 0;
      return !g.isActive ||
          g.deletedAt != null ||
          changed(g.lastModifiedAt, g.deletedAt) ||
          (count >= g.minSelect && count <= g.maxSelect);
    });
    final price = children.fold<double>(0, (s, c) => s + c.unitPrice.value);
    if (portions.isEmpty || !withinLimits || price - extras < -_comboTolerance) {
      return null;
    }
    final sold = ComboMeal(price, portions).at(price);
    return _sameComboLines(meal, children, sold) ? sold : null;
  }

  Future<double> _salePriceAt(Product product, DateTime at) async {
    final next = await (select(fieldAuditLogs)
          ..where((a) =>
              a.entityType.equals('product') &
              a.entityId.equals(product.id) &
              a.fieldKey.equals('sale_price') &
              a.createdAt.isBiggerThanValue(at))
          ..orderBy([
            (a) => OrderingTerm.asc(a.createdAt),
            (a) => OrderingTerm.asc(a.id),
          ])
          ..limit(1))
        .getSingleOrNull();
    return double.tryParse(next?.oldValue ?? '') ?? product.salePrice;
  }

  bool _sameComboLines(SalesInvoiceItemsCompanion meal,
      List<SalesInvoiceItemsCompanion> children, ComboMeal expected) {
    if (expected.portions.length != children.length) return false;
    for (final (n, portion) in expected.portions.indexed) {
      final line = children[n];
      final factor =
          line.quantityInBase.present ? line.quantityInBase.value : 1.0;
      if (line.productId.value != portion.productId ||
          (line.quantity.value - meal.quantity.value).abs() >= 1e-9 ||
          (factor - portion.quantity).abs() >= 1e-9 ||
          (line.unitPrice.value - portion.share).abs() > _comboTolerance) {
        return false;
      }
    }
    return true;
  }

  /// حصصُ الأسطر بتعريف اليوم وأسعاره؟
  Future<bool> _isTodaysMeal(SalesInvoiceItemsCompanion meal,
      List<SalesInvoiceItemsCompanion> children, List<String> choices) async {
    final price = children.fold<double>(0, (s, c) => s + c.unitPrice.value);
    try {
      return _sameComboLines(meal, children,
          await comboMeal(meal.productId.value, choices, price));
    } on ComboException {
      return false;
    }
  }

  /// أرقامُ أسطر الوجبات التي قُبلت بما كانت عليه عند [at] لا بما هي الآن.
  Future<Set<int>> comboMealsOfTheirTime(List<SalesInvoiceItemsCompanion> items,
      String? invoiceGid, DateTime at) async {
    final lines = await comboSaleLines(items, invoiceGid, at: at);
    return {
      for (final MapEntry(key: index, value: children) in lines.meals.entries)
        if (children.isNotEmpty &&
            !await _isTodaysMeal(items[index],
                [for (final i in children) items[i]], _choicesOf(items[index])))
          index,
    };
  }

  List<String> _choicesOf(SalesInvoiceItemsCompanion meal) =>
      comboChoicesOf(LineConfig.parse(
                  meal.configJson.present ? meal.configJson.value : null)
              ?.combo ??
          const []);
}
