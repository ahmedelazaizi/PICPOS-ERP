// بوّابةُ صلاحيات البيع في طبقة الخدمة (DEFECT-001 / DEFECT-002 / DEFECT-006 /
// DEFECT-007).
//
// الحارسُ كان في الواجهة وحدَها (`picpos_cart_permissions.dart`)، فأيُّ عميلٍ
// لا يمرّ بها — واجهةٌ أخرى، استدعاءٌ برمجيّ، مسارُ مزامنةٍ — يبيع بخصمٍ أو
// بسعرٍ معدَّلٍ بلا صلاحية. و[SalePermissionGate] تُنادى من القمع الواحد
// (`SalesTransactionOrchestrator.completeSalesTransaction`) فتفرض **نفسَ
// الأكواد** التي تفرضها الواجهة:
//
//  * خصمُ سطرٍ أو فاتورة (نسبةً أو مبلغاً) ⇒ `pos_discount`.
//  * سعرُ سطرٍ يخالف سعرَ الكتالوج (أيَّ مستوى سعرٍ للصنف أو سعرَ وحدةٍ له)
//    ⇒ `pos_price_edit`. وليس تعديلاً يدوياً: سعرُ عرضٍ ساري (يُعاد حسابُه من
//    القاعدة في `offer_price_verifier.dart`؛ الملاحظةُ لا تُصدَّق)، وإضافاتُ
//    المعدِّلات، وأسعارُ عرض السعر المحوَّل، وسعرٌ أقرّه الرئيسي على طلب الطاولة
//    (`table_order_prices.dart`). وسطرٌ حسمته قائمةُ قناةٍ يُقاس عليها وحدَها
//    (`channel_line_prices.dart`)، كما يحكم الرئيسي.
//  * مرتجعٌ بلا فاتورة (saleType=return) ⇒ `pos_return` أو `pos_exchange`
//    (شقُّ مردودِ الاستبدال بلا فاتورة يمرّ من هنا بصلاحية الاستبدال).
//
// موافقةُ المسؤول تُغني عن صلاحية الطالب نفسِه — بأحد بابَين:
//  1. `SaleRequest.approverUserId`: يتحقّق الخادمُ أنّ المسؤولَ فعلاً يملك
//     الكودَ وأنّه ليس الطالب.
//  2. [ManagerApprovalLedger]: موافقةٌ نجحت في `ManagerApprovalDialog` على هذا
//     الجهاز للطالب نفسِه (التفصيل في الملف).
//
// مدير النظام يتجاوز كما في كلّ فحصٍ شقيق (`userHasPermission`).
import 'package:drift/drift.dart';

import '../../core/permissions/permission_codes.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/repositories/sales_repository.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../../services/manager_approval_ledger.dart';
import '../../services/tables_net/table_wire.dart' show kTableSaleType;
import '../database/database.dart';
import 'channel_line_prices.dart';
import 'line_price_loader.dart';
import 'offer_price_verifier.dart';
import 'table_order_prices.dart';

/// رمزُ الخطأ الموحَّد لرفض الصلاحية في طبقة الخدمة.
const String kPermissionDeniedCode = 'permission_denied';

/// يُرجع كودَ الصلاحية من رسالة فشلٍ مبدوءةٍ بـ`permission_denied:<code>`
/// (`null` إن لم تكن رسالةَ رفضِ صلاحية).
String? permissionDeniedCodeOf(String? error) {
  if (error == null || !error.startsWith('$kPermissionDeniedCode:')) {
    return null;
  }
  final rest = error.substring(kPermissionDeniedCode.length + 1);
  final end = rest.indexOf(RegExp(r'[\s—|]'));
  return end < 0 ? rest : rest.substring(0, end);
}

const double _priceTolerance = 0.011;

class SalePermissionGate {
  SalePermissionGate(this._db);
  final AppDatabase _db;

  /// يُرجع استثناءَ الرفض الأوّل، أو `null` إن كان الطلبُ مأذوناً.
  Future<PermissionDeniedException?> check(SaleRequest r) async {
    if (r.permissionsPreVerified) return null;

    if (r.isReturn || r.saleType == 'return') {
      final ok = await _holdsAny(r, const [
        PermissionCodes.posReturn,
        PermissionCodes.posExchange,
      ]);
      return ok ? null : _denied(PermissionCodes.posReturn, 'إجراء مرتجع');
    }

    // استبدالُ نقاط الولاء خصمُ فاتورةٍ قبل الضريبة ⇒ نفسُ صلاحية الخصم (ولا كودَ
    // ولاءٍ مخصَّصاً للصرف في POS) ومعها موافقةُ المسؤول كسائر الخصومات.
    if ((r.loyaltyRedeemValue > 0 || await _hasDiscount(r)) &&
        !await _holds(r, PermissionCodes.posDiscount)) {
      return _denied(PermissionCodes.posDiscount, 'تطبيق خصم');
    }
    if (await _hasCustomPrice(r) &&
        !await _holds(r, PermissionCodes.posPriceEdit)) {
      return _denied(PermissionCodes.posPriceEdit, 'تعديل سعر الصنف');
    }
    // Missing-customer validation belongs to the transaction layer and should
    // retain its established error code; gate only actionable credit sales.
    final paymentMethod = r.paymentMethod.trim().toLowerCase();
    if (r.customerId != null &&
        paymentMethod == 'credit' &&
        !await _holds(r, PermissionCodes.posPaymentCredit)) {
      return _denied(PermissionCodes.posPaymentCredit, 'البيع الآجل');
    }
    return null;
  }

  PermissionDeniedException _denied(String code, String what) =>
      PermissionDeniedException(
        code,
        '$kPermissionDeniedCode:$code — ليس لديك صلاحية $what ($code)',
      );

  Future<bool> _holds(SaleRequest r, String code) =>
      _holdsCode(r.userId, r.approverUserId, code);

  Future<bool> _holdsCode(int userId, int? approver, String code) async {
    if (userId > 0 && await _db.userHasPermission(userId, code)) {
      return true;
    }
    if (approver != null &&
        approver > 0 &&
        approver != userId &&
        await _db.userHasPermission(approver, code)) {
      return true;
    }
    return userId > 0 &&
        ManagerApprovalLedger.instance.approverFor(code, requesterId: userId) !=
            null;
  }

  Future<bool> _holdsAny(SaleRequest r, List<String> codes) async {
    for (final c in codes) {
      if (await _holds(r, c)) return true;
    }
    return false;
  }

  /// يرمي [PermissionDeniedException] ما لم يملك [userId] (أو مسؤولٌ وافق له)
  /// أحدَ [anyOf] — لمسارات المرتجع/الاستبدال (DEFECT-006/007).
  /// `permissionsPreVerified` يتجاوز الفحصَ لمساراتٍ خادميةٍ داخلية.
  Future<void> requireAny({
    required int userId,
    required List<String> anyOf,
    required String what,
    int? approverUserId,
    bool permissionsPreVerified = false,
  }) async {
    if (permissionsPreVerified) return;
    for (final c in anyOf) {
      if (await _holdsCode(userId, approverUserId, c)) return;
    }
    throw _denied(anyOf.first, what);
  }

  // ── خصم ─────────────────────────────────────────────────────────────────
  Future<bool> _hasDiscount(SaleRequest r) async {
    var lineDiscount = r.items.any((i) => i.discountPercent > 0);
    var invoiceDiscount =
        r.discountPercent > 0 || (r.invoiceDiscountAmount ?? 0) > 0;
    if (!lineDiscount && !invoiceDiscount) return false;
    final qid = r.quotationId;
    if (qid == null) return true;
    // عرضُ سعرٍ محوَّل: خصومُه أُقرَّت عند إنشاء العرض، فلا تُعدّ تعديلاً هنا
    // ما دامت لا تتجاوز ما سُجِّل فيه.
    final q = await _db.getQuotationById(qid);
    if (q == null) return true;
    final qItems = await _db.getQuotationItems(qid);
    var qLineTotal = 0.0;
    for (final i in qItems) {
      qLineTotal += i.unitPrice * i.quantity * (i.discount / 100);
    }
    if (lineDiscount) {
      lineDiscount = r.items.any((i) {
        if (i.discountPercent <= 0) return false;
        return !qItems.any(
          (qi) =>
              qi.productId == i.productId &&
              i.discountPercent <= qi.discount + 0.05,
        );
      });
    }
    if (invoiceDiscount) {
      final allowedInvoice = (q.discount - qLineTotal).clamp(0.0, q.discount);
      invoiceDiscount =
          r.discountPercent > 0 ||
          (r.invoiceDiscountAmount ?? 0) > allowedInvoice + _priceTolerance;
    }
    return lineDiscount || invoiceDiscount;
  }

  // ── سعر ─────────────────────────────────────────────────────────────────
  Future<bool> _hasCustomPrice(SaleRequest r) async {
    List<QuotationItem> quotationItems = const [];
    final qid = r.quotationId;
    if (qid != null) quotationItems = await _db.getQuotationItems(qid);
    // الوجبةُ تُقاس سطراً واحداً بسعرها؛ مكوّناتُها تحتها، وحصصُها يفحصها الحفظ.
    final lines = [
      for (final i in r.items)
        if (i.combo case final meal?)
          OfferSaleLine.ofCart(i.copyWith(customPrice: meal.price))
        else
          OfferSaleLine.ofCart(i),
    ];
    final offers = await verifyOfferLines(_db, lines);
    final ordered = await orderedPriceLines(_db, r.tablePaymentGids, lines);
    final listed = await _channelPrices(r, offers.verified);
    var inMeal = false;
    for (final (index, item) in r.items.indexed) {
      if (item.combo != null) {
        inMeal = true;
      } else if (item.comboPortion && inMeal) {
        continue;
      } else {
        inMeal = false;
      }
      if (listed[index] case final list?) {
        final price = item.combo?.price ?? item.effectivePrice;
        final quoted = quotationItems.any((q) =>
            q.productId == item.productId &&
            (q.unitPrice - price).abs() <= _priceTolerance);
        if (!quoted && !list.accepts(price)) return true;
        continue;
      }
      if (offers.verified.contains(index)) continue; // سعرُ عرضٍ ساري.
      if (ordered.contains(index)) continue;
      // الوجبةُ تُقاس على سعر باقتها: ثمنُ البديل فوقه لا يُسقَط بلا صلاحية.
      final meal = item.combo;
      if (await _isCustom(
          meal == null
              ? item
              : item.copyWith(customPrice: meal.price - meal.extras),
          quotationItems)) {
        return true;
      }
    }
    return false;
  }

  /// أسعارُ قائمة القناة لسطور [r]، بقاعدة الرئيسي (`server_channel_price.dart`).
  Future<Map<int, ChannelLinePrice>> _channelPrices(
      SaleRequest r, Set<int> offerVerified) async {
    final now = DateTime.now();
    if (!await _db.hasLiveChannelPriceList(now)) return const {};
    final isTable = r.saleType == kTableSaleType;
    if (isTable && r.tablePaymentGids.isEmpty) return const {};
    final facts = await _db.loadLinePriceFacts(
        {for (final i in r.items) i.productId},
        at: now, enforceUsageLimit: false);
    final lines = [for (final i in r.items) PricedSaleLine.ofCart(i)];
    return facts.channelPrices(
      lines,
      channel: priceChannelOf(r.saleType, isTable: isTable),
      // فاتورة A4 لا تذكر فرعاً: فرعُها فرعُ مخزنها، وبه تُحفظ.
      branchId: r.branchId ??
          (await _db.getWarehouseById(r.warehouseId))?.branchId,
      offerVerified: offerVerified,
      ordered: isTable
          ? orderedAtTheirPrice(
              await _db.tableOrderRows(r.tablePaymentGids), lines)
          : const {},
    );
  }

  Future<bool> _isCustom(
    CartItemEntity item,
    List<QuotationItem> quotationItems,
  ) async {
    final price = item.customPrice ?? item.unitPrice;
    final product = await _db.getProductById(item.productId);
    if (product == null) return false; // صنفٌ مجهول: يرفضه مسارُ البيع نفسُه.
    final factor = item.quantityInBase > 0 ? item.quantityInBase : 1.0;
    final surcharge = item.modifiers.fold<double>(
      0,
      (s, m) => s + m.extraPrice,
    );
    // مستوىً غيرُ مضبوطٍ (0) ليس سعرَ كتالوج: بدونه يمرّ كلُّ صنفٍ بسعر صفر.
    final base = <double>[
      product.salePrice,
      for (final level in [
        product.wholesalePrice,
        product.priceTalabat,
        product.priceCareem,
        product.priceAshyae,
      ])
        if (level > 0) level,
    ];
    final candidates = <double>[
      for (final b in base) b * factor,
      for (final b in base) b,
    ];
    for (final u in await _unitPrices(item.productId)) {
      if (u > 0) candidates.add(u);
    }
    for (final qi in quotationItems) {
      if (qi.productId == item.productId) candidates.add(qi.unitPrice);
    }
    return !candidates.any(
      (c) =>
          (c - price).abs() <= _priceTolerance ||
          (surcharge > 0 && (c + surcharge - price).abs() <= _priceTolerance),
    );
  }

  Future<List<double>> _unitPrices(int productId) async {
    final units =
        await (_db.select(_db.productUnits)..where(
              (u) => u.productId.equals(productId) & u.deletedAt.isNull(),
            ))
            .get();
    return [for (final u in units) u.salePrice];
  }
}
