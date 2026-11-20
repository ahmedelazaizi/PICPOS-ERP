// تصنيع/موارد بشرية/أصول/عروض/ولاء.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/extensions/hr_extensions.dart';
import 'package:picpos_erp/data/database/extensions/loyalty_dao.dart';

import 'sd_core.dart';
import 'sd_names.dart';
import 'sd_state.dart';
import 'sd_world.dart';

// ───────────────────────── التصنيع ─────────────────────────
Future<void> seedManufacturing(SynthWorld w, SynthState s) async {
  final rng = s.rng.fork('mfg');
  final raws = s.products.where((p) => p.rawMaterial && !p.byWeight).toList();
  if (raws.length < 4) return;
  const finishedNames = ['كعك بالسمسم مصنّع', 'معمول بالتمر', 'بسكويت زبدة مصنّع', 'خبز توست معبّأ', 'حلاوة طحينية معبّأة', 'مخلل مشكّل معبّأ', 'سمبوسك مجمّد', 'كيك سادة'];
  final nBoms = s.profile.name == 'small' ? 3 : (s.profile.name == 'medium' ? 5 : 8);
  for (var i = 0; i < nBoms; i++) {
    final price = r2(2 + rng.nextDouble() * 6);
    final id = await w.db.insertProduct(ProductsCompanion.insert(
      code: 'F${(i + 1).toString().padLeft(3, '0')}',
      name: finishedNames[i % finishedNames.length] + (i >= finishedNames.length ? ' ${i + 1}' : ''),
      barcode: Value(fakeEan13(700000 + i)),
      salePrice: Value(price),
      costPrice: Value(r3(price * 0.55)),
      productType: const Value('finished_goods'),
      trackInventory: const Value(true),
      taxRate: const Value(14),
    ));
    await w.db.insertProductBarcode(id, fakeEan13(700000 + i), isPrimary: true);
    final fin = SProduct(id: id, code: 'F${(i + 1).toString().padLeft(3, '0')}', name: 'finished', cat: 0, price: price, cost: price * 0.55, pop: 6);
    final comps = <(SProduct, double)>[];
    final used = <int>{};
    for (var k = 0; k < rng.range(2, 4); k++) {
      final r = rng.pick(raws);
      if (!used.add(r.id)) continue;
      comps.add((r, rng.range(1, 4).toDouble()));
    }
    final bomId = await w.db.createBOM(
      finishedProductId: id,
      bomCode: 'BOM-${(i + 1).toString().padLeft(3, '0')}',
      expectedQuantity: 10,
      notes: 'وصفة اصطناعية',
      components: [for (final (r, q) in comps) {'rawMaterialId': r.id, 'quantity': q}],
      overheadPercent: 5,
    );
    s.products.add(fin);
    s.boms.add(SBom(bomId, fin, comps, 10));
  }
  s.bump('boms', s.boms.length);
}

Future<void> produce(SynthWorld w, SynthState s, Rng rng, DateTime day) async {
  if (s.boms.isEmpty) return;
  final b = s.branches.first;
  final batches = rng.range(1, 6);
  final feasible = [
    for (final x in s.boms)
      if (x.comps.every((c) => (c.$1.stock[b.warehouseId] ?? 0) >= c.$2 * batches + 2)) x,
  ];
  if (feasible.isEmpty) {
    s.bump('production_skipped_no_raw_stock');
    return;
  }
  final bom = rng.pick(feasible);
  final qty = bom.expectedQty * batches;
  try {
    final id = await w.db.createManufacturingOrder(bomId: bom.id, orderedQty: qty, warehouseId: b.warehouseId, startDate: day, notes: 'أمر إنتاج اصطناعي');
    await w.db.startProduction(id);
    final actual = (qty * (0.94 + rng.nextDouble() * 0.06)).floorToDouble();
    await w.db.completeProduction(id, actualProducedQty: actual);
    for (final (r, q) in bom.comps) {
      r.stock[b.warehouseId] = (r.stock[b.warehouseId] ?? 0) - q * batches;
    }
    bom.finished.stock[b.warehouseId] = (bom.finished.stock[b.warehouseId] ?? 0) + actual;
    s.bump('production_orders');
  } catch (e) {
    s.fail('production', e);
  }
}

// ───────────────────────── موارد بشرية وأصول ─────────────────────────
Future<void> seedHrAndAssets(SynthWorld w, SynthState s) async {
  final rng = s.rng.fork('hr');
  final roles = ['كاشير', 'مخزني', 'محاسب', 'سائق توصيل', 'مشرف مبيعات', 'عامل نظافة', 'بائع', 'مدير فرع'];
  for (var i = 0; i < s.profile.employees; i++) {
    final role = roles[i % roles.length];
    final salary = switch (role) {
      'مدير فرع' => 900.0 + rng.range(0, 6) * 50,
      'محاسب' => 600.0 + rng.range(0, 6) * 25,
      _ => 300.0 + rng.range(0, 12) * 20,
    };
    try {
      final id = await w.db.addEmployee(
        name: personName(rng),
        phone: fakePhone(rng),
        role: role,
        salary: salary,
        branchId: s.branches[i % s.branches.length].id,
      );
      s.employeeIds.add(id);
    } catch (e) {
      s.fail('employee', e);
    }
  }
  s.bump('employees', s.employeeIds.length);

  // فئات الأصول (حسابات الأصل من 1211..1217؛ مجمع الإهلاك 1218/1219).
  Future<int?> acct(String code) async => (await w.db.getAccountByCode(code))?.id;
  final dep = await acct('1218');
  final specs = [('أثاث ومفروشات', '1215', 8.0), ('أجهزة حاسب وأنظمة', '1216', 4.0), ('آلات ومعدات', '1217', 10.0), ('مركبات', '1214', 6.0)];
  for (final (name, code, life) in specs) {
    final a = await acct(code);
    if (a == null || dep == null) continue;
    try {
      s.assetCategoryIds.add(await w.db.createAssetCategory(name: name, defaultUsefulLife: life, accountId: a, depreciationAccountId: dep));
    } catch (e) {
      s.fail('asset_category', e);
    }
  }
  s.assetsToBuy = s.profile.assets;
}

Future<void> buyAsset(SynthWorld w, SynthState s, Rng rng, DateTime day) async {
  if (s.assetCategoryIds.isEmpty) return;
  s.assetsToBuy--;
  s.assetSerial++;
  final cat = rng.pick(s.assetCategoryIds);
  final price = r2(rng.range(3, 300) * 100.0);
  try {
    await w.db.createFixedAsset(
      code: 'FA-${s.assetSerial.toString().padLeft(4, '0')}',
      name: rng.pick(['رفّ عرض', 'كاونتر محاسبة', 'حاسب مكتبي', 'طابعة فواتير', 'ثلاجة عرض', 'فرن صناعي', 'ميزان رقمي', 'شاحنة صغيرة', 'ماكينة تغليف']),
      categoryId: cat,
      purchasePrice: price,
      purchaseDate: DateTime(day.year, day.month, day.day, 11),
      usefulLifeYears: rng.pick([3.0, 4.0, 5.0, 8.0, 10.0]),
      salvageValue: r2(price * 0.05),
      location: rng.pick(s.branches).id == s.branches.first.id ? 'الفرع الرئيسي' : 'فرع المدينة',
    );
    s.bump('fixed_assets');
  } catch (e) {
    s.fail('fixed_asset', e);
  }
}

Future<void> runDepreciation(SynthWorld w, SynthState s, DateTime day) async {
  if ((s.counts['fixed_assets'] ?? 0) == 0) return;
  try {
    final failures = <String>[];
    final n = await w.db.runMonthlyDepreciation(DateTime(day.year, day.month, day.day, 23, 0), failures: failures);
    s.bump('depreciation_rows', n);
    s.bump('depreciation_runs');
    for (final f in failures) {
      s.fail('depreciation', f);
    }
  } catch (e) {
    s.fail('depreciation', e);
  }
}

Future<void> employeeAdvance(SynthWorld w, SynthState s, Rng rng) async {
  if (s.employeeIds.isEmpty) return;
  try {
    await w.db.createEmployeeAdvance(
      employeeId: rng.pick(s.employeeIds),
      amount: r2(rng.range(5, 40) * 10.0),
      safeId: s.centralSafe,
      installments: rng.pick([1, 2, 3]),
      userId: s.adminId,
      notes: 'سلفة (اصطناعي)',
    );
    s.bump('employee_advances');
  } catch (e) {
    s.fail('employee_advance', e);
  }
}

Future<void> runPayroll(SynthWorld w, SynthState s, Rng rng, DateTime day) async {
  if (s.employeeIds.isEmpty) return;
  try {
    final run = await w.db.createPayrollRun(year: day.year, month: day.month, userId: s.adminId);
    await w.db.reviewPayrollRun(run, userId: s.adminId);
    await w.db.approvePayrollRun(run, userId: s.adminId);
    await w.db.postPayrollRun(run, userId: s.adminId);
    await w.db.payPayrollRun(run, safeId: s.branches.first.bankSafe, bulk: true, userId: s.adminId);
    s.bump('payroll_runs');
  } catch (e) {
    s.fail('payroll', e);
  }
}

// ───────────────────────── عروض وولاء ─────────────────────────
Future<void> seedOffersAndLoyalty(SynthWorld w, SynthState s) async {
  final rng = s.rng.fork('offers');
  final pool = s.products.where((p) => !p.byWeight && !p.rawMaterial && p.cat != 0 && p.pop > 4).toList();
  final nOffers = s.profile.name == 'small' ? 3 : 10;
  for (var i = 0; i < nOffers && pool.length >= 3; i++) {
    final picks = <SProduct>[];
    while (picks.length < rng.range(2, 3)) {
      final p = rng.pick(pool);
      if (!picks.contains(p)) picks.add(p);
    }
    final normal = picks.fold<double>(0, (a, p) => a + p.price);
    final offerPrice = r2(normal * 0.88);
    try {
      final id = await w.db.createOfferWithItems(
        OffersCompanion.insert(
          name: 'عرض حزمة ${i + 1}: ${picks.map((p) => p.code).join('+')}',
          offerPrice: offerPrice,
          offerType: const Value('bundle'),
          barcode: Value('OFR-${(i + 1).toString().padLeft(3, '0')}'),
        ),
        [for (final p in picks) OfferItemsCompanion.insert(offerId: 0, productId: p.id, quantity: 1)],
      );
      s.offers.add(SOffer(id, [for (final p in picks) (p, 1.0)]));
    } catch (e) {
      s.fail('offer', e);
    }
  }
  s.bump('offers', s.offers.length);
  try {
    await w.db.createLoyaltyProgram(LoyaltyProgramsCompanion.insert(
      name: 'برنامج نقاط الولاء (اصطناعي)',
      pointsPerUnit: 1.0,
      redemptionRate: 0.05,
      minRedeemPoints: const Value(100),
    ));
    s.loyaltyActive = true;
  } catch (e) {
    s.fail('loyalty_program', e);
  }
}


