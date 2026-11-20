// الكتالوج والأطراف: تصنيفات (هرمية)، أصناف بباركودات ووحدات متعددة، عملاء وموردون.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:picpos_erp/data/database/database.dart';

import 'sd_core.dart';
import 'sd_names.dart';
import 'sd_state.dart';
import 'sd_world.dart';

Future<void> seedCatalog(SynthWorld w, SynthState s) async {
  final db = w.db;
  final rng = s.rng.fork('catalog');
  final p = s.profile;

  // ── التصنيفات: الجذور من catSpecs ثم فروع موزّعة دورياً ───────────────
  final top = p.categories < catSpecs.length ? p.categories : catSpecs.length;
  final topIds = <int>[];
  for (var i = 0; i < top; i++) {
    topIds.add(await db.insertCategory(CategoriesCompanion.insert(name: catSpecs[i].name, sortOrder: Value(i))));
  }
  final catOfSpec = <int, List<int>>{for (var i = 0; i < top; i++) i: [topIds[i]]};
  for (var k = 0; k < p.categories - top; k++) {
    final parent = k % top;
    final id = await db.insertCategory(CategoriesCompanion.insert(
      name: '${catSpecs[parent].name} - فرعي ${k ~/ top + 1}',
      parentId: Value(topIds[parent]),
      sortOrder: Value(100 + k),
    ));
    catOfSpec[parent]!.add(id);
  }
  s.categoryIds.addAll(topIds);

  // ── الأصناف ─────────────────────────────────────────────────────────
  final specWeights = [for (var i = 0; i < top; i++) catSpecs[i].bases.length.toDouble() + (i < 4 ? 4 : 0)];
  final specIdx = List<int>.generate(top, (i) => i);
  final unitRows = await db.select(db.units).get();
  final defaultUnitId = unitRows.firstWhere((u) => u.name == 'قطعة', orElse: () => unitRows.first).id;
  final kiloId = unitRows.firstWhere((u) => u.name == 'كيلو', orElse: () => unitRows.first).id;
  final usedNames = <String>{};
  for (var i = 0; i < p.products; i++) {
    final si = rng.weighted(specIdx, specWeights);
    final spec = catSpecs[si];
    var name = productName(rng, spec, i);
    if (!usedNames.add(name)) {
      name = '$name #${i + 1}';
      usedNames.add(name);
    }
    final price = Rng.roundTo(spec.minPrice + (spec.maxPrice - spec.minPrice) * rng.nextDouble() * rng.nextDouble(), 0.05).clamp(0.1, 1e6).toDouble();
    final margin = 0.12 + rng.nextDouble() * 0.28; // هامش 12%..40% على السعر
    final cost = r3(price * (1 - margin));
    final raw = spec.name == 'مواد خام تصنيع';
    final code = 'P${(i + 1).toString().padLeft(5, '0')}';
    final ean = fakeEan13(i + 1);
    final catId = rng.pick(catOfSpec[si]!);
    final neg = !spec.byWeight && rng.chance(0.012);
    final taxRate = spec.taxExempt ? 0.0 : 14.0;
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: name,
      barcode: Value(ean),
      categoryId: Value(catId),
      unitId: Value(spec.byWeight ? kiloId : defaultUnitId),
      salePrice: Value(price),
      costPrice: Value(cost),
      wholesalePrice: Value(r3(price * 0.93)),
      minStock: Value(spec.byWeight ? 10 : (rng.range(3, 12)).toDouble()),
      reorderPoint: Value((rng.range(6, 24)).toDouble()),
      brand: Value(spec.brands.isEmpty ? null : rng.pick(spec.brands)),
      taxRate: Value(taxRate),
      isSoldByWeight: Value(spec.byWeight),
      allowNegativeSale: Value(neg),
      productType: Value(raw ? 'raw_material' : 'general'),
      trackInventory: const Value(true),
    ));
    final sp = SProduct(
      id: id,
      code: code,
      name: name,
      cat: catId,
      price: price,
      cost: cost,
      pop: (1 + rng.skewed(20)).toDouble(),
      byWeight: spec.byWeight,
      taxExempt: spec.taxExempt,
      allowNeg: neg,
      rawMaterial: raw,
    );
    s.products.add(sp);
    await db.insertProductBarcode(id, ean, isPrimary: true);
    if (rng.chance(0.18)) await db.insertProductBarcode(id, fakeEan13(900000 + i), isPrimary: false);
    // وحدة كرتونة لـ25% (غير الموزون): 6/12/24 قطعة بسعر مخفّض قليلاً
    if (!spec.byWeight && rng.chance(0.25)) {
      final q = rng.pick([6.0, 12.0, 24.0]);
      await db.insertProductUnit(ProductUnitsCompanion.insert(
        productId: id,
        unitName: 'كرتونة',
        barcode: Value(fakeEan13(500000 + i)),
        quantityInBase: Value(q),
        salePrice: Value(r3(price * q * 0.95)),
        costPrice: Value(r3(cost * q)),
        isDefaultPurchase: const Value(true),
        sortOrder: const Value(1),
      ));
      sp.units.add(SUnit('كرتونة', q, r3(price * q * 0.95)));
      s.bump('units');
    }
  }

  // ── العملاء ─────────────────────────────────────────────────────────
  final kinds = ['retail', 'credit', 'vip', 'late', 'dormant'];
  final kindW = [0.55, 0.25, 0.10, 0.06, 0.04];
  for (var i = 0; i < p.customers; i++) {
    final kind = rng.weighted(kinds, kindW);
    final limit = switch (kind) {
      'credit' => rng.range(2, 100) * 50.0,
      'vip' => rng.range(20, 60) * 100.0,
      'late' => rng.range(10, 30) * 50.0,
      _ => 0.0,
    };
    final name = personName(rng);
    final id = await db.insertParty(PartiesCompanion.insert(
      name: name,
      isCustomer: const Value(true),
      phone: Value(fakePhone(rng)),
      address: Value(rng.chance(0.5) ? fakeAddress(rng) : null),
      creditLimit: Value(limit),
      paymentTermsDays: Value(kind == 'retail' ? 0 : rng.pick([15, 30, 45])),
      fixedDiscount: Value(kind == 'vip' ? rng.pick([3.0, 5.0]) : 0),
    ));
    s.customers.add(SCustomer(id, name, kind, limit));
  }
  // ── الموردون ────────────────────────────────────────────────────────
  for (var i = 0; i < p.suppliers; i++) {
    final name = companyName(rng);
    final id = await db.insertParty(PartiesCompanion.insert(
      name: name,
      isCustomer: const Value(false),
      isSupplier: const Value(true),
      phone: Value(fakePhone(rng)),
      address: Value(fakeAddress(rng)),
      creditLimit: Value(rng.chance(0.75) ? 0.0 : rng.range(300, 900) * 100.0),
      paymentTermsDays: Value(rng.pick([15, 30, 60])),
    ));
    s.suppliers.add(SSupplier(id, name));
  }
  // كل صنف يُنسب لمورد أو اثنين (للتوريد لاحقاً).
  // حالات شاذة مقصودة: أصناف لا تُشترى أبداً (مخزون صفري)، ومنها ما يُسمح ببيعه بالسالب فيهبط تحت الصفر.
  for (final pr in s.products) {
    final sup = s.suppliers[rng.nextInt(s.suppliers.length)];
    if (rng.chance(0.02) || (pr.allowNeg && rng.chance(0.5))) {
      s.bump('never_stocked_products');
      continue;
    }
    sup.products.add(pr.id);
  }
  s.bump('products', s.products.length);
  s.bump('customers', s.customers.length);
  s.bump('suppliers', s.suppliers.length);
}

