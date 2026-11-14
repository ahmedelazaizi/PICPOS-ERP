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
import '../database.dart';

/// رجلٌ مخزنيّة واحدة في قيدٍ: غرضٌ، حسابُه، ومبلغُه.
class InventoryLeg {
  final String purpose;
  final Account account;
  final double amount;
  const InventoryLeg(this.purpose, this.account, this.amount);
}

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
