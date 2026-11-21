// DEFECT-028 المرحلة C — تكلفة التشفية وقيدها بحساب نوع الصنف.
//
// قرار المالك والمحاسب: المتوسط المرجّح للمنشأة `products.cost_price` هو أساس
// كل صرف، بلا تعدد طرق تقييم. لذلك:
//  • الذبيحة تخرج بتكلفة [CostBasisResolver] (cost_price ← متوسط المستودع ←
//    متوسط الشراء)؛ ما يكتبه المستخدم لا يُعتمد إلا حين لا تُعرف تكلفة إطلاقاً،
//    وإن بقيت صفراً فـ`zero_cost_policy` (block يمنع، warn يسجّل، allow صامت).
//  • التوزيع على النواتج (بالوزن أو بقيمة البيع) هو الآلية القائمة في
//    `_allocateButcheryCost` بلا تغيير؛ هنا فقط تقريب كل قيمة لثلاث خانات
//    وإلحاق الباقي بأكبر ناتج كي يساوي مجموعُ النواتج + الهالك تكلفةَ الذبيحة.
//  • القيد: دائن مخزون نوع الذبيحة، مدين مخزون نوع كل ناتج، مدين خسائر
//    المخزون للهالك — نفس `inventoryPurposeForPosting` المعتمد في المرحلة B.
import 'dart:async';

import '../../core/logging/diagnostic_logger.dart';
import '../../core/utils/financial_utils.dart' show FinancialUtils;
import '../../core/utils/journal_entry_gid.dart';
import '../../domain/entities/accounting_entities.dart' show JournalLine;
import 'cost_basis_resolver.dart';
import 'database.dart';
import 'sale_cost_resolver.dart';

/// تكلفة ذبيحة محسومة ومصدرها.
class CarcassCost {
  const CarcassCost(this.totalCost, this.source);
  final double totalCost;

  /// `productWac` | `warehouseAverage` | `purchaseAverage` | `manual` | `zero`.
  final String source;
}

/// يقرّب [raw] لثلاث خانات ويُلحق فرق التقريب بأكبر عنصر ليساوي المجموع
/// [target] (المقرَّب) تماماً.
List<double> roundAllocationsTo(List<double> raw, double target) {
  final out = [for (final v in raw) FinancialUtils.round(v)];
  if (out.isEmpty) return out;
  final residue = FinancialUtils.round(target - out.fold<double>(0, (a, b) => a + b));
  if (residue.abs() < 0.0005) return out;
  var big = 0;
  for (var i = 1; i < out.length; i++) {
    if (out[i] > out[big]) big = i;
  }
  out[big] = FinancialUtils.round(out[big] + residue);
  return out;
}

extension ButcheryCosting on AppDatabase {
  /// تكلفة الذبيحة الكلية لأمر تشفية. [manualTotal] ما كُتب في الأمر (قد يكون 0).
  Future<CarcassCost> resolveCarcassCost({
    required int productId,
    required int warehouseId,
    required double quantity,
    required double manualTotal,
    required String reference,
  }) async {
    final product = await getProductById(productId);
    if (product == null) throw Exception('صنف الذبيحة غير موجود');
    final resolver = CostBasisResolver(this);
    final r = await resolver.resolveOutbound(
      product: product,
      warehouseId: warehouseId,
    );
    if (r.isKnown) {
      final total = FinancialUtils.round(quantity * r.cost);
      if (manualTotal > 0 && (manualTotal - total).abs() > 0.001) {
        unawaited(DiagnosticLogger.log(
          'BUTCHERY-COST',
          '$reference carcass productId=$productId manual=$manualTotal '
              'overridden by ${r.source.name}=$total',
        ));
      }
      return CarcassCost(total, r.source.name);
    }
    if (manualTotal > 0) {
      return CarcassCost(FinancialUtils.round(manualTotal), 'manual');
    }
    // لا تكلفة معروفة ولا مدخلة: السياسة (block يرمي، warn يسجّل، allow صامت).
    await resolver.resolveForIssue(
      product: product,
      warehouseId: warehouseId,
      quantity: quantity,
      reference: reference,
    );
    return const CarcassCost(0, 'zero');
  }

  Future<Account> _butcheryAccount(String purpose, String what) async {
    final acc = await inventoryAccountForPurpose(purpose);
    if (acc == null) {
      throw Exception('حساب $what غير مُعرَّف — تعذّر ترحيل التشفية');
    }
    return acc;
  }

  /// قيد ترحيل التشفية: مدين مخزون نوع كل ناتج + مدين خسائر المخزون للهالك،
  /// دائن مخزون نوع الذبيحة. [allocation] مقرَّبة ومجموعها + [lossCost] =
  /// [carcassTotal] تماماً فيتوازن القيد بالبناء.
  Future<void> postButcheryJournalByType({
    required int orderId,
    required String orderNumber,
    required int carcassProductId,
    required List<int> outputProductIds,
    required List<double> allocation,
    required double lossCost,
    required int? branchId,
  }) async {
    final lines = <JournalLine>[];
    final outByAccount = <int, double>{};
    for (var i = 0; i < outputProductIds.length; i++) {
      if (allocation[i] <= 0) continue;
      final acc = await _butcheryAccount(
        await inventoryPurposeForProductId(outputProductIds[i]),
        'المخزون',
      );
      outByAccount[acc.id] = (outByAccount[acc.id] ?? 0) + allocation[i];
    }
    for (final e in outByAccount.entries) {
      lines.add(JournalLine(
          accountId: e.key,
          debit: FinancialUtils.round(e.value),
          credit: 0,
          description: 'ناتج تشفية'));
    }
    if (lossCost > 0) {
      final loss = await accountingDao.getAccountByPurpose('inventory_shrinkage');
      if (loss == null) throw Exception('حساب خسائر المخزون غير مُعرَّف — تعذّر ترحيل التشفية');
      lines.add(JournalLine(
          accountId: loss.id, debit: lossCost, credit: 0, description: 'فاقد تشفية'));
    }
    final carcassAcc = await _butcheryAccount(
      await inventoryPurposeForProductId(carcassProductId),
      'المخزون',
    );
    final debitTotal = lines.fold<double>(0, (a, l) => a + l.debit);
    if (debitTotal <= 0) return;
    lines.add(JournalLine(
        accountId: carcassAcc.id,
        debit: 0,
        credit: FinancialUtils.round(debitTotal),
        description: 'صرف الذبيحة'));
    await accountingDao.createJournalEntry(
      date: DateTime.now(),
      description: 'ترحيل أمر تشفية $orderNumber',
      lines: lines,
      referenceType: 'butchery_order',
      referenceId: orderId,
      isAutoPosted: true,
      branchId: branchId,
      globalId: JournalEntryGid.compute(
          sourceType: 'butchery', sourceGid: 'order$orderId', verb: 'post'),
    );
  }

  /// عكس [postButcheryJournalByType] من القيم المخزّنة في سطور الأمر.
  Future<void> postButcheryReversalJournalByType({
    required int orderId,
    required String orderNumber,
    required int carcassProductId,
    required double carcassTotal,
    required List<int> outputProductIds,
    required List<double> allocation,
    required int? branchId,
  }) async {
    final outByAccount = <int, double>{};
    var outputCost = 0.0;
    for (var i = 0; i < outputProductIds.length; i++) {
      if (allocation[i] <= 0) continue;
      final acc = await _butcheryAccount(
        await inventoryPurposeForProductId(outputProductIds[i]),
        'المخزون',
      );
      outByAccount[acc.id] = (outByAccount[acc.id] ?? 0) + allocation[i];
      outputCost += allocation[i];
    }
    final lossCost = FinancialUtils.round(carcassTotal - outputCost);
    final carcassAcc = await _butcheryAccount(
      await inventoryPurposeForProductId(carcassProductId),
      'المخزون',
    );
    final lines = <JournalLine>[
      for (final e in outByAccount.entries)
        JournalLine(
            accountId: e.key,
            debit: 0,
            credit: FinancialUtils.round(e.value),
            description: 'عكس نواتج التشفية'),
    ];
    if (lossCost > 0) {
      final loss = await accountingDao.getAccountByPurpose('inventory_shrinkage');
      if (loss == null) throw Exception('حساب خسائر المخزون غير مُعرَّف — تعذّر ترحيل التشفية');
      lines.add(JournalLine(
          accountId: loss.id, debit: 0, credit: lossCost, description: 'عكس فاقد التشفية'));
    }
    final creditTotal = lines.fold<double>(0, (a, l) => a + l.credit);
    if (creditTotal <= 0) return;
    lines.add(JournalLine(
        accountId: carcassAcc.id,
        debit: FinancialUtils.round(creditTotal),
        credit: 0,
        description: 'استرجاع الذبيحة'));
    await accountingDao.createJournalEntry(
      date: DateTime.now(),
      description: 'عكس أمر تشفية $orderNumber',
      lines: lines,
      referenceType: 'butchery_reverse',
      referenceId: orderId,
      isAutoPosted: true,
      branchId: branchId,
      globalId: JournalEntryGid.compute(
          sourceType: 'butchery', sourceGid: 'order$orderId', verb: 'reverse'),
    );
  }
}
