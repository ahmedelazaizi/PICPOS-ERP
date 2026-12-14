// م-ح-47 (أ) / ج2-01 — قيد رصيد الصنف الافتتاحي لا يُتخطّى بصمت.
//
// كان القيد (مدين المخزون / دائن «الأرصدة الافتتاحية») يُنفَّذ داخل
// `runNonFatal` ويُتخطّى إن غاب أحد الحسابين أو كانت التكلفة صفراً، فيُحفظ
// رصيد مخزني بلا قيد ويختلّ تطابق المخزون مع الأستاذ من اليوم الأول.
//
// الآن: في المسار المحلي (strict) غيابُ أي حساب أو فشلُ القيد يُفشل الحركة كلها
// (المعاملة الأم تتراجع)، والتكلفة الصفرية تمرّ بـ`zero_cost_policy`.
// في مسار الاستقبال من الأجهزة العميلة/المزامنة (strict=false) يبقى السلوك
// القديم حرفياً كي لا ينكسر دفع الرصيد من جهاز لخادمٍ ناقص الربط.
import 'package:flutter/foundation.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../domain/entities/accounting_entities.dart' show JournalLine;
import 'database.dart';
import 'non_fatal_transaction.dart';
import 'sale_cost_resolver.dart';

/// تُرمى حين يتعذّر قيد رصيد صنف افتتاحي (حساب غير مربوط).
class OpeningStockPostingException implements Exception {
  OpeningStockPostingException(this.message);
  final String message;

  @override
  String toString() => 'Exception: $message';
}

/// تُرمى حين يكون الرصيد الافتتاحي بتكلفة صفرية والسياسة `block`.
class OpeningStockCostRequiredException extends CostRequiredException {
  OpeningStockCostRequiredException(super.productId, super.productName);

  @override
  String toString() => 'Exception: تعذّر تسجيل الرصيد الافتتاحي: الصنف '
      '"$productName" تكلفته صفرية، ولا يُحفظ رصيد مخزون بلا قيمة ولا قيد. '
      'أدخل تكلفة الصنف أولاً ثم أعد المحاولة، أو غيّر إعداد «سياسة التكلفة '
      'الصفرية» إن كان ذلك مقصوداً.';
}

extension OpeningStockPosting on AppDatabase {
  /// يرحّل قيد رصيد الصنف الافتتاحي: مدين المخزون / دائن الأرصدة الافتتاحية.
  /// يُستدعى داخل معاملة `adjustStock`. [strict] = false للمسار الوارد.
  Future<void> postOpeningStockEntry({
    required Product product,
    required double quantity,
    required double unitCost,
    required DateTime date,
    required int? branchId,
    required bool strict,
  }) async {
    final productId = product.id;
    if (unitCost <= 0) {
      if (!strict) return;
      final policy = await SaleCostResolver(this).policy();
      if (policy == 'block') {
        throw OpeningStockCostRequiredException(productId, product.name);
      }
      if (policy == 'warn') {
        await DiagnosticLogger.log(
          'ZERO-COST',
          'opening_stock productId=$productId qty=$quantity saved at zero '
              'cost under warn policy (no journal entry: zero value)',
        );
      }
      return;
    }

    final value = quantity * unitCost;
    Future<void> post() async {
      final invAcc = await inventoryAccountForProductType(product.productType);
      final equityAcc = await accountingDao.getAccountByPurpose('opening_equity');
      if (invAcc == null || equityAcc == null) {
        if (strict) {
          throw OpeningStockPostingException(
            'تعذّر تسجيل الرصيد الافتتاحي للصنف "${product.name}": '
            '${invAcc == null ? 'حساب المخزون غير مربوط' : 'حساب «الأرصدة الافتتاحية» غير مربوط'}'
            '. اربط الحساب من إعدادات الحسابات ثم أعد المحاولة '
            '(لا يُحفظ رصيد مخزون بلا قيد).',
          );
        }
        debugPrint('[P0-06] Opening stock JE skipped for #$productId — '
            'inventory=${invAcc?.id} openingEquity=${equityAcc?.id}');
        return;
      }
      await accountingDao.createJournalEntry(
        description: 'رصيد مخزون افتتاحي — منتج #$productId',
        date: date,
        lines: [
          JournalLine(
            accountId: invAcc.id,
            debit: value,
            description: 'رصيد مخزون افتتاحي',
          ),
          JournalLine(
            accountId: equityAcc.id,
            credit: value,
            description: 'رصيد افتتاحي مقابل',
          ),
        ],
        referenceType: 'opening_balance',
        referenceId: productId,
        isAutoPosted: true,
        branchId: branchId,
      );
    }

    if (strict) {
      await post();
    } else {
      await runNonFatal(this, 'opening stock posting #$productId', post);
    }
  }
}
