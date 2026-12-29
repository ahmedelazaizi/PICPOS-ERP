// WP3b — حساب المخزون حسب نوع الصنف: نقطةُ دخولٍ واحدة لمساعدات الترحيل
// المخزنية (شراء، تصنيع، سندات، تسوية/جرد، تحويل) خارج ملفات المبيعات.
//
// المحلّل الوحيد لنوع الصنف ← غرض هو `inventoryPurposeKeyForProductType`
// (account_purpose_registry.dart). ملفاتُ المبيعات (COGS) لم تُغيَّر في WP3b؛
// تستطيع استدعاء هذه الدوال نفسها في WP4/5.
import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/logging/diagnostic_logger.dart';
import '../../../core/utils/financial_utils.dart' show FinancialUtils;
import '../../../domain/entities/accounting_entities.dart' show JournalLine;
import '../database.dart';

/// رجلٌ مخزنيّة واحدة في قيدٍ: غرضٌ، حسابُه، ومبلغُه.
class InventoryLeg {
  final String purpose;
  final Account account;
  final double amount;
  const InventoryLeg(this.purpose, this.account, this.amount);
}

/// مبلغُ الطرف المقابل لأرجل المخزون: Σ الأرجل كما يقرّبها كاتبُ القيود (كلَّ
/// سطرٍ وحدَه)، فيتوازن القيدُ بالبناء. تقريبُ المجموع الخام قد يخالفها بوحدة.
double inventoryLegsTotal(Iterable<InventoryLeg> legs) =>
    FinancialUtils.fromMinorUnits(legs.fold(
        0, (s, l) => s + FinancialUtils.writerMinorUnits(l.amount)));

extension InventoryAccountResolver on AppDatabase {
  /// غرض المخزون لصنفٍ بمعرّفه (صنفٌ مجهول/بلا نوع ← `inventory`).
  Future<String> inventoryPurposeForProductId(int? productId) async {
    if (productId == null) return 'inventory';
    final p = await getProductById(productId);
    return inventoryPurposeForPosting(p?.productType);
  }

  /// حساب غرض مخزنيّ. إن لم يُحلّ حسابٌ لغرضٍ غير `inventory` (دليلٌ معدَّل)
  /// يسقط إلى حساب `inventory` مع تحذير، كي لا يتعطّل الترحيل.
  Future<Account?> inventoryAccountForPurpose(String purpose) async {
    final acc = await getAccountByPurpose(purpose);
    if (acc != null || purpose == 'inventory') return acc;
    unawaited(DiagnosticLogger.log(
      'ACCT-WARN',
      'inventory purpose "$purpose" has no account — falling back to inventory',
    ));
    return getAccountByPurpose('inventory');
  }

  /// حساب المخزون لنوع صنف.
  Future<Account?> inventoryAccountForProductType(String? productType) =>
      inventoryAccountForPurpose(inventoryPurposeForPosting(productType));

  /// حساب المخزون لصنفٍ بمعرّفه.
  Future<Account?> inventoryAccountForProductId(int? productId) async =>
      inventoryAccountForPurpose(await inventoryPurposeForProductId(productId));

  /// يوزّع [amount] (مدين المخزون في إعادة ترحيل فاتورة شراء) على أغراض المخزون
  /// غير التجارية بحسب نوع كلّ سطر (الوزن = الكمية × تكلفة الوحدة الصافية).
  /// الباقي (تجاري/غير محدَّد) يبقى للمنادي = `amount − Σ legs`.
  Future<List<InventoryLeg>> purchaseInvoiceTypeLegs(
    int invoiceId,
    double amount,
  ) async {
    if (amount <= 0) return const [];
    final items = await (select(purchaseInvoiceItems)
          ..where((i) => i.invoiceId.equals(invoiceId) & i.deletedAt.isNull()))
        .get();
    var totalWeight = 0.0;
    final weightByPurpose = <String, double>{};
    for (final it in items) {
      final w = (it.quantity * it.unitCost).abs();
      totalWeight += w;
      final pk = await inventoryPurposeForProductId(it.productId);
      if (pk != 'inventory') {
        weightByPurpose[pk] = (weightByPurpose[pk] ?? 0) + w;
      }
    }
    if (totalWeight <= 0 || weightByPurpose.isEmpty) return const [];
    var remaining = amount;
    final byPurpose = <String, double>{};
    for (final e in weightByPurpose.entries) {
      final share = FinancialUtils.round(amount * e.value / totalWeight);
      final capped = share > remaining ? remaining : share;
      byPurpose[e.key] = capped;
      remaining -= capped;
    }
    return inventoryLegsFor(byPurpose);
  }

  /// كـ[inventoryLegsFor] لكن يرمي إن سقط جزءٌ من المبلغ بلا حساب (يُترك
  /// القيدُ غير متوازن لولا هذا). [what] وصفٌ للرسالة.
  Future<List<InventoryLeg>> requireInventoryLegs(
    Map<String, double> amountByPurpose,
    String what,
  ) async {
    final legs = await inventoryLegsFor(amountByPurpose);
    final want = amountByPurpose.values.where((v) => v > 0).fold(0.0, (a, b) => a + b);
    final got = legs.fold(0.0, (a, l) => a + l.amount);
    if ((want - got).abs() > 0.000001) {
      throw StateError('$what: حساب المخزون غير معرَّف في دليل الحسابات — '
          'راجع إعدادات الحسابات ← ربط الحسابات.');
    }
    return legs;
  }

  // ── DEFECT-096 / DEFECT-028 المرحلة B: تكلفة المبيعات بحساب نوع الصنف ──────
  //
  // قيد COGS ومرتجع الشراء كانا يدائنان `inventory` (1136) لكل الأنواع بينما
  // الشراء يقيّد الخام على 1131 والتام على 1134. الآن يُقيَّد كل صنف على حساب
  // مخزون نوعه (الثابت R11). القيود المرحَّلة سابقاً لا تُمَسّ.

  /// يجمع تكلفةَ أسطرٍ (صنف، تكلفة) حسب غرض مخزون نوع الصنف.
  Future<Map<String, double>> costByInventoryPurpose(
    Iterable<({int productId, double cost})> lines,
  ) async {
    final out = <String, double>{};
    final cache = <int, String>{};
    for (final l in lines) {
      if (l.cost == 0) continue;
      final pk = cache[l.productId] ??=
          await inventoryPurposeForProductId(l.productId);
      out[pk] = (out[pk] ?? 0) + l.cost;
    }
    return out;
  }

  /// تكلفةُ بيعٍ مُرحَّل حسب غرض المخزون: أسطرُ الفاتورة العاديّة (بلا ما
  /// تغطّيه صفوفُ استهلاك الوصفة) بحسب نوع كل صنف + خاماتُ الوصفة المستهلَكة
  /// بحسب نوع كل خامة. نفسُ الصيغة التي كانت تُجمَع إجمالاً (SAL-1).
  Future<Map<String, double>> saleCogsByPurpose(int saleId) async {
    final out = <String, double>{};
    void add(String? type, num? v) {
      final amount = v?.toDouble() ?? 0.0;
      if (amount == 0) return;
      final pk = inventoryPurposeForPosting(type);
      out[pk] = (out[pk] ?? 0) + amount;
    }

    final lineRows = await customSelect(
      'SELECT p.product_type AS pt, '
      'SUM(sii.quantity * sii.quantity_in_base * sii.cost_price) AS total '
      'FROM sales_invoice_items sii '
      'LEFT JOIN products p ON p.id = sii.product_id '
      'WHERE sii.invoice_id = ? AND sii.id NOT IN ('
      '  SELECT sale_invoice_item_id FROM sale_bom_consumptions '
      '  WHERE sale_invoice_id = ? AND reversed_by_return_id IS NULL) '
      'GROUP BY p.product_type',
      variables: [Variable(saleId), Variable(saleId)],
      readsFrom: {salesInvoiceItems, saleBomConsumptions, products},
    ).get();
    for (final r in lineRows) {
      add(r.data['pt'] as String?, r.data['total'] as num?);
    }
    final matRows = await customSelect(
      'SELECT p.product_type AS pt, '
      'SUM(c.consumed_qty * c.unit_cost_at_sale) AS total '
      'FROM sale_bom_consumptions c '
      'LEFT JOIN products p ON p.id = c.raw_material_id '
      'WHERE c.sale_invoice_id = ? AND c.reversed_by_return_id IS NULL '
      'GROUP BY p.product_type',
      variables: [Variable(saleId)],
      readsFrom: {saleBomConsumptions, products},
    ).get();
    for (final r in matRows) {
      add(r.data['pt'] as String?, r.data['total'] as num?);
    }
    // ب4: أصنافُ الإضافات المرتبطة، بحساب نوع كلٍّ منها فوق تكلفة السطر.
    final addOnRows = await customSelect(
      'SELECT p.product_type AS pt, '
      'SUM(-m.quantity * m.unit_cost) AS total '
      'FROM stock_movements m '
      'LEFT JOIN products p ON p.id = m.product_id '
      "WHERE m.reference_type = 'sales_invoice' AND m.reference_id = ? "
      'AND m.source_line_global_id IS NOT NULL AND m.deleted_at IS NULL '
      'GROUP BY p.product_type',
      variables: [Variable(saleId)],
      readsFrom: {stockMovements, products},
    ).get();
    for (final r in addOnRows) {
      add(r.data['pt'] as String?, r.data['total'] as num?);
    }
    return out;
  }

  /// يحوّل تكلفةً حسب الغرض (+ أسطرَ [CogsLine] بحسابها الصريح) إلى مبالغَ
  /// لكل حساب مخزون، كلُّ مبلغٍ مقرَّبٌ لثلاث خانات؛ [total] = Σ المقرَّب فيتوازن
  /// القيدُ مع مدين COGS بالبناء. غرضٌ بلا حسابٍ يُسقَط (كما كان القيدُ كلُّه
  /// يُتخطّى عند غياب حساب المخزون).
  Future<({Map<int, double> byAccount, double total})> cogsInventoryAmounts(
    Map<String, double> byPurpose, {
    Iterable<CogsLine> extra = const [],
  }) async {
    final byAccount = <int, double>{};
    for (final leg in await inventoryLegsFor(byPurpose)) {
      byAccount[leg.account.id] = (byAccount[leg.account.id] ?? 0) + leg.amount;
    }
    for (final l in extra) {
      if (l.totalCost <= 0) continue;
      byAccount[l.inventoryAccountId] =
          (byAccount[l.inventoryAccountId] ?? 0) + l.totalCost;
    }
    var total = 0.0;
    final rounded = <int, double>{};
    for (final e in byAccount.entries) {
      final v = FinancialUtils.round(e.value);
      if (v <= 0) continue;
      rounded[e.key] = v;
      total += v;
    }
    return (byAccount: rounded, total: FinancialUtils.round(total));
  }

  /// أسطرُ قيد تكلفة جاهزة: مدين/دائن COGS بالمجموع الواحد، والمخزونُ بساقٍ لكل
  /// حساب نوع. [reverse] = مرتجع بيع (مدين مخزون / دائن COGS). فارغةٌ إن لم
  /// يُحلّ حسابُ COGS أو لم تكن تكلفةٌ موجبة.
  Future<List<JournalLine>> cogsJournalLines(
    Map<String, double> byPurpose, {
    Iterable<CogsLine> extra = const [],
    bool reverse = false,
  }) async {
    final amounts = await cogsInventoryAmounts(byPurpose, extra: extra);
    if (amounts.total <= 0.001) return const [];
    final cogsAccount = await accountingDao.getAccountByCode(
      await accountingDao.getMappedAccountCode(
        'cogs',
        AccountingDao.accountPurposes['cogs']!,
      ),
    );
    if (cogsAccount == null) return const [];
    final inv = [
      for (final e in amounts.byAccount.entries)
        JournalLine(
          accountId: e.key,
          debit: reverse ? e.value : 0,
          credit: reverse ? 0 : e.value,
          description: reverse ? 'إرجاع مخزون' : 'تخفيض مخزون',
        ),
    ];
    final cogs = JournalLine(
      accountId: cogsAccount.id,
      debit: reverse ? 0 : amounts.total,
      credit: reverse ? amounts.total : 0,
      description: reverse ? 'عكس تكلفة بضاعة' : 'تكلفة بضاعة مباعة',
    );
    return reverse ? [...inv, cogs] : [cogs, ...inv];
  }

  /// أوزانُ قيمة أسطر فاتورة شراء لكل صنف (الكمية × تكلفة الوحدة).
  Future<Map<int, double>> purchaseItemAmountWeights(int invoiceId) async {
    final out = <int, double>{};
    for (final i in await (select(purchaseInvoiceItems)
          ..where((i) => i.invoiceId.equals(invoiceId) & i.deletedAt.isNull()))
        .get()) {
      out[i.productId] = (out[i.productId] ?? 0) + (i.quantity * i.unitCost).abs();
    }
    return out;
  }

  /// أوزانُ تكلفة أسطر فاتورة بيع لكل صنف (الكمية × عامل الأساس × التكلفة).
  Future<Map<int, double>> saleItemCostWeights(int invoiceId) async {
    final out = <int, double>{};
    for (final i in await (select(salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(invoiceId)))
        .get()) {
      out[i.productId] =
          (out[i.productId] ?? 0) + i.costPrice * i.quantity * i.quantityInBase;
    }
    return out;
  }

  /// يوزّع مبلغاً (مرتجع شراء) على أغراض المخزون بأوزان [amountByProduct]
  /// (قيمة كل صنف مرتجَع). بلا أوزانٍ يُرجع `{inventory: amount}`.
  Future<Map<String, double>> splitAmountByProductTypes(
    double amount,
    Map<int, double> amountByProduct,
  ) async {
    final weights = <String, double>{};
    var totalW = 0.0;
    for (final e in amountByProduct.entries) {
      final w = e.value.abs();
      if (w <= 0) continue;
      final pk = await inventoryPurposeForProductId(e.key);
      weights[pk] = (weights[pk] ?? 0) + w;
      totalW += w;
    }
    if (totalW <= 0) return {'inventory': amount};
    final out = <String, double>{};
    var remaining = amount;
    final keys = weights.keys.toList();
    for (var i = 0; i < keys.length; i++) {
      final isLast = i == keys.length - 1;
      final share = isLast
          ? remaining
          : FinancialUtils.round(amount * weights[keys[i]]! / totalW);
      out[keys[i]] = share;
      remaining = FinancialUtils.round(remaining - share);
    }
    return out;
  }

  /// يجمع مبالغَ مخزنيّة حسب الغرض ويحلّ حساب كلّ غرض. المبالغُ غير
  /// الموجبة تُسقَط. ترتيبُ الأرجل = ترتيب [kInventoryPurposeKeys] (ثابت).
  Future<List<InventoryLeg>> inventoryLegsFor(
    Map<String, double> amountByPurpose,
  ) async {
    final legs = <InventoryLeg>[];
    for (final purpose in kInventoryPurposeKeys) {
      final amount = amountByPurpose[purpose] ?? 0;
      if (amount <= 0) continue;
      final acc = await inventoryAccountForPurpose(purpose);
      if (acc != null) legs.add(InventoryLeg(purpose, acc, amount));
    }
    return legs;
  }
}

/// ترحيل قيد تسوية جرد بكميات فعلية (`applyStockAdjustment`) — DEFECT-106.
/// عجز: مدين «عجز المخزون» / دائن حساب مخزون كل نوع صنف؛ فائض: مدين حساب مخزون
/// كل نوع / دائن «فائض المخزون». حسابٌ غير مربوط يرمي (فتتراجع معاملة التسوية).
extension StockAdjustmentPosting on AppDatabase {
  Future<void> postStockAdjustmentJournal({
    required int warehouseId,
    required Map<String, double> shortageByPurpose,
    required Map<String, double> surplusByPurpose,
    String? auditNotes,
  }) async {
    double sum(Map<String, double> m) => m.values.fold(0.0, (a, b) => a + b);
    final hasShortage = sum(shortageByPurpose) > 0;
    final hasSurplus = sum(surplusByPurpose) > 0;
    if (!hasShortage && !hasSurplus) return;
    const what = 'ترحيل قيد تسوية الجرد';
    final lines = <JournalLine>[];
    if (hasShortage) {
      final shrinkage = await accountingDao.getAccountByCode(await accountingDao.getMappedAccountCode(
          'inventory_shrinkage', AccountingDao.accountPurposes['inventory_shrinkage']!));
      if (shrinkage == null) {
        throw StateError('تعذّر ترحيل قيد عجز الجرد: حساب عجز المخزون (inventory_shrinkage) غير موجود في الدليل المحاسبي.');
      }
      final legs = await requireInventoryLegs(shortageByPurpose, what);
      lines.add(JournalLine(accountId: shrinkage.id, debit: inventoryLegsTotal(legs), description: 'عجز جرد'));
      for (final leg in legs) {
        lines.add(JournalLine(accountId: leg.account.id, credit: leg.amount, description: 'تخفيض مخزون — عجز'));
      }
    }
    if (hasSurplus) {
      final surplus = await accountingDao.getAccountByCode(await accountingDao.getMappedAccountCode(
          'inventory_surplus', AccountingDao.accountPurposes['inventory_surplus']!));
      if (surplus == null) {
        throw StateError('تعذّر ترحيل قيد فائض الجرد: حساب فائض المخزون (inventory_surplus) غير موجود في الدليل المحاسبي.');
      }
      final legs = await requireInventoryLegs(surplusByPurpose, what);
      for (final leg in legs) {
        lines.add(JournalLine(accountId: leg.account.id, debit: leg.amount, description: 'زيادة مخزون — فائض'));
      }
      lines.add(JournalLine(accountId: surplus.id, credit: inventoryLegsTotal(legs), description: 'إيرادات فائض جرد'));
    }
    // مفتاح القيد (inventory_audit، warehouseId) كان يبتلع كل تسوية بعد الأولى على المستودع نفسه (حارس التكرار في
    // createJournalEntry) ويصادم قيد completeStockAudit المفتاح بـstock_audits.id؛ فلكل تسوية صفّ جرد مكتمل
    // يُستعمل رقمه مفتاحاً فريداً للحدث.
    final auditId = await into(stockAudits).insert(StockAuditsCompanion.insert(
      auditDate: Value(DateTime.now()),
      status: const Value('completed'),
      notes: Value(auditNotes),
      warehouseId: Value(warehouseId),
    ));
    await accountingDao.createJournalEntry(
      description: 'قيد تسوية جرد مستودع #$warehouseId — ${auditNotes ?? ""}',
      date: DateTime.now(),
      lines: lines,
      referenceType: 'inventory_audit',
      referenceId: auditId,
      isAutoPosted: true,
      branchId: (await getWarehouseById(warehouseId))?.branchId,
    );
  }
}
