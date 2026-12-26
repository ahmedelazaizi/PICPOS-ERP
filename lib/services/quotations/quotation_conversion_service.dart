// تحويل عرض السعر إلى فاتورة بيع — ذرّيّ وآمن التكرار (QA بند ١).
//
// ما كان: الفاتورةُ تُحفَظ أولاً ثم «قلبُ حالة العرض» محاولةٌ منفصلةٌ تبتلع
// أيَّ فشل (مهلة 5ث + catch صامت) فيبقى العرضُ «مسودة» وفاتورتُه موجودة،
// وقائمةُ العروض لا تُحدَّث (`loadQuotations()` بلا refresh)، فيضغط المستخدمُ
// «تحويل» ثانيةً فتُنشأ فاتورةٌ مكرَّرة. ولا فحصَ لانتهاء الصلاحية ولا لصنفٍ
// محذوفٍ/موقوف.
//
// ما صار: بابٌ واحدٌ يفحص ثم يحفظ الفاتورةَ ويختم العرضَ «converted» ويربطه
// بالفاتورة **في معاملةٍ واحدة** (محلّياً). وفي وضع العميل لا تُفتح معاملةٌ
// حول مكالمةٍ شبكيّة (تجمّد القاعدة)؛ يُختَم العرضُ محلّياً أولاً ثم يُرفَع.
import 'dart:async';

import 'package:drift/drift.dart';

import '../../core/utils/sale_rejection_text.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/repositories/sales_repository.dart';
import '../../data/database/sync_interceptor.dart';

/// رفضٌ واضحٌ يُعرَض للمستخدم كما هو.
class QuotationConversionException implements Exception {
  QuotationConversionException(this.message);
  final String message;
  @override
  String toString() => message;
}

class QuotationConversionResult {
  const QuotationConversionResult({
    required this.invoiceId,
    required this.alreadyConverted,
    this.invoiceNumber,
  });
  final int invoiceId;
  final String? invoiceNumber;

  /// `true` = العرضُ كان محوَّلاً من قبل؛ أُعيدت فاتورتُه نفسُها ولم تُنشأ جديدة.
  final bool alreadyConverted;
}

typedef SaleExecutor = Future<SaleResult> Function(SaleRequest request);

class QuotationConversionService {
  QuotationConversionService(this._db, this._executeSale);

  final AppDatabase _db;
  final SaleExecutor _executeSale;

  /// ضغطةٌ مزدوجةٌ/تحويلٌ متزامن لنفس العرض.
  static final Set<int> _inFlight = <int>{};

  /// تحويلٌ بضغطةٍ واحدة: الطلبُ يُبنى من أسطر العرض نفسِها (أسعار/خصوم/ضريبة).
  Future<QuotationConversionResult> convertDirect({
    required int quotationId,
    required int userId,
    required int warehouseId,
    String paymentMethod = 'cash',
    double? paid,
    double systemTaxPercent = SaleRequest.kDefaultTaxPercent,
    bool allowExpired = false,
  }) async {
    final q = await _db.getQuotationById(quotationId);
    if (q == null) {
      throw QuotationConversionException('عرض السعر غير موجود');
    }
    final items = await _db.getQuotationItems(quotationId);
    final cart = <CartItemEntity>[];
    var itemDiscounts = 0.0;
    for (final i in items) {
      final p = await _db.getProductById(i.productId);
      cart.add(CartItemEntity(
        productId: i.productId,
        productName: p?.name ?? '#${i.productId}',
        productCode: p?.code ?? '',
        barcode: p?.barcode,
        quantity: i.quantity,
        unitPrice: i.unitPrice,
        discountPercent: i.discount,
        taxRate: i.taxRate,
        taxAmount: i.taxAmount,
        note: i.note,
      ));
      itemDiscounts += FinancialUtils.round(
          i.unitPrice * i.quantity * (i.discount / 100));
    }
    // خصمُ الرأس في العرض = إجمالي الخصم (أسطر + فاتورة) ⇒ خصمُ الفاتورة
    // وحدَه هو الباقي بعد خصوم الأسطر.
    final invoiceDiscount =
        FinancialUtils.round((q.discount - itemDiscounts).clamp(0.0, q.discount));
    final request = SaleRequest(
      items: cart,
      customerId: q.customerId,
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: paymentMethod,
      paidAmount: paid ?? (paymentMethod == 'credit' ? 0 : q.total),
      invoiceDiscountAmount: invoiceDiscount > 0 ? invoiceDiscount : null,
      taxEnabled: q.tax > 0,
      taxPercent: systemTaxPercent,
      notes: q.notes,
      quotationId: quotationId,
    );
    return convertWithRequest(
      quotationId: quotationId,
      request: request,
      allowExpired: allowExpired,
    );
  }

  /// يحفظ [request] فاتورةً ويختم العرضَ محوَّلاً — أو يعيد فاتورتَه إن كان
  /// محوَّلاً سلفاً. أيُّ فشلٍ يترك العرضَ «مسودة» وبلا فاتورة.
  Future<QuotationConversionResult> convertWithRequest({
    required int quotationId,
    required SaleRequest request,
    bool allowExpired = false,
  }) async {
    if (!_inFlight.add(quotationId)) {
      throw QuotationConversionException(
          'تحويل عرض السعر قيد التنفيذ — انتظر اكتمال العملية');
    }
    try {
      final q = await _db.getQuotationById(quotationId);
      if (q == null) {
        throw QuotationConversionException('عرض السعر غير موجود');
      }
      if (q.status == 'converted') {
        final existing = q.convertedToInvoiceId;
        if (existing == null) {
          throw QuotationConversionException(
              'عرض السعر محوَّل سابقاً لكن رقم الفاتورة غير مسجَّل');
        }
        final inv = await (_db.select(_db.salesInvoices)
              ..where((t) => t.id.equals(existing)))
            .getSingleOrNull();
        return QuotationConversionResult(
          invoiceId: existing,
          invoiceNumber: inv?.invoiceNumber,
          alreadyConverted: true,
        );
      }
      // P3-ج2: «معتمد» يُحوَّل (القرار س-3)؛ الملغى والمحوَّل جزئياً لا.
      if (q.status != 'draft' && q.status != 'approved') {
        throw QuotationConversionException(
            'لا يمكن تحويل عرض سعر حالته «${q.status}»');
      }
      final partial = (await _db.getQuotationItems(quotationId))
          .any((i) => i.convertedQty > 1e-9);
      if (partial) {
        throw QuotationConversionException(
            'عرض السعر محوَّل جزئياً إلى طلب بيع — لا تحويل مباشر إلى فاتورة');
      }
      final validity = q.validityDate;
      if (!allowExpired && validity != null) {
        final today = DateTime.now();
        final endOfValidity =
            DateTime(validity.year, validity.month, validity.day, 23, 59, 59);
        if (endOfValidity.isBefore(today)) {
          throw QuotationConversionException(
              'انتهت صلاحية عرض السعر — حدِّث تاريخ الصلاحية أو أعد إصداره');
        }
      }
      if (request.items.isEmpty) {
        throw QuotationConversionException('عرض السعر بلا أصناف');
      }
      for (final item in request.items) {
        final p = await _db.getProductById(item.productId);
        if (p == null || p.deletedAt != null || !p.isActive) {
          throw QuotationConversionException(
              'الصنف «${item.productName}» محذوف أو موقوف — عدِّل العرض قبل التحويل');
        }
      }

      if (SyncInterceptor.isClientMode) {
        // لا معاملةَ قاعدةٍ حول الشبكة: الفاتورةُ ثم ختمُ العرض محلّياً فوراً.
        final r = await _executeSale(request);
        if (!r.isSuccess) {
          throw QuotationConversionException(
              saleRejectionText(r.errorMessage ?? 'فشل التحويل'));
        }
        final id = r.invoiceId!;
        await (_db.update(_db.quotations)..where((t) => t.id.equals(quotationId)))
            .write(QuotationsCompanion(
          status: const Value('converted'),
          convertedToInvoiceId: Value(id),
        ));
        unawaited(_pushStatus(quotationId, id));
        await _log(request.userId, quotationId, q.quotationNumber, id);
        return QuotationConversionResult(invoiceId: id, alreadyConverted: false);
      }

      late final QuotationConversionResult result;
      await _db.transaction(() async {
        final r = await _executeSale(request);
        if (!r.isSuccess) {
          // رميٌ لإلغاء المعاملة بكاملها (قد تكون الفاتورةُ كُتبت جزئياً).
          throw QuotationConversionException(
              saleRejectionText(r.errorMessage ?? 'فشل التحويل'));
        }
        final id = r.invoiceId!;
        await (_db.update(_db.quotations)
              ..where((t) => t.id.equals(quotationId)))
            .write(QuotationsCompanion(
          status: const Value('converted'),
          convertedToInvoiceId: Value(id),
        ));
        result = QuotationConversionResult(
          invoiceId: id,
          invoiceNumber: (r as SaleSuccess).invoiceNumber,
          alreadyConverted: false,
        );
      });
      await _log(request.userId, quotationId, q.quotationNumber, result.invoiceId);
      return result;
    } finally {
      _inFlight.remove(quotationId);
    }
  }

  Future<void> _pushStatus(int quotationId, int invoiceId) async {
    try {
      await SyncInterceptor.instance
          ?.updateQuotationStatus(quotationId, 'converted',
              convertedInvoiceId: invoiceId)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // الختمُ المحلّيّ تمّ؛ المزامنةُ تُعاد لاحقاً — لا تُجمِّد الواجهة.
    }
  }

  Future<void> _log(int userId, int qid, String number, int invoiceId) async {
    try {
      await _db.logActivity(
        userId: userId,
        userName: 'System',
        action: 'convert_quotation',
        entityType: 'quotation',
        entityId: qid,
        description: 'تحويل عرض السعر $number إلى فاتورة #$invoiceId',
      );
    } catch (_) {}
  }
}
