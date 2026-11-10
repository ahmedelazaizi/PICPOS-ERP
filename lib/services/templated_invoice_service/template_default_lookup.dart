// TemplatedInvoiceService - existence check of the template a print would resolve.
part of '../templated_invoice_service.dart';

/// Default-template gate of [TemplatedInvoiceService.hasDefaultTemplate].
abstract final class _TemplatedDefaultLookup {
  /// التحقق من وجود قالب افتراضي لنوع معين (مع فئة اختيارية)
  static Future<bool> hasDefaultTemplate(
    AppDatabase db,
    String type, {
    String? category,
    String? documentType,
    int? branchId,
    int? printerId,
    String locale = 'ar',
  }) async {
    // القالبُ الفعّال = ما تحسمه الطباعةُ فعلاً: الروابطُ (`template_bindings`)
    // أولاً ثم `is_default`. بدون هذا يُطبع بالمولّد الثابت صامتاً لمن ربط
    // قالباً بنوع مستندٍ ولا افتراضيَّ له بالفئة. `locale` افتراضُه كـ
    // `printWithTemplate` كي يتطابق الحسمان. لا نستنتج طابعةً إلا لفئات
    // المسارات المباشرة التي تستخدمها فعلاً؛ فالمعاينات والكشوف قد لا تختار
    // جهازاً بعد.
    final printerPurpose = category == 'kitchen'
        ? 'kitchen'
        : (category == 'receipt' ||
              category == 'sales_return' ||
              category == 'shift_closing')
        ? 'pos_receipt'
        : null;
    final effectivePrinterId =
        printerId ??
        (printerPurpose == null
            ? null
            : (await db.getActivePrinterByPurpose(printerPurpose))?.id);
    if (documentType != null) {
      final bound = await _TemplatedInvoiceResolution.resolveBound(
        db: db,
        type: type,
        category: category ?? type,
        documentType: documentType,
        branchId: branchId,
        printerId: effectivePrinterId,
        locale: locale,
      );
      if (bound != null) return true;
    }
    if (category != null) {
      // When a specific category is requested, only check that category.
      // Do NOT fall back to any thermal template — kitchen ≠ receipt.
      final template = await db.getDefaultTemplateByCategory(type, category);
      return template != null;
    }
    final template = await db.getDefaultTemplate(type);
    return template != null;
  }
}
