import 'package:drift/drift.dart';

import 'database.dart';
// database.dart already imports this file; re-exporting the canonical barcode
// resolver here gives the DAO part files access without growing database.dart
// (file-size ratchet).
export 'barcode_resolver.dart';
// Same trick for the loyalty-redeem ledger reads (see that file's header).
export 'loyalty_redeem_ledger.dart';
// Loyalty phase 3 (pending / expiry / reports) — same no-growth trick.
export '../../domain/models/loyalty_points_rules.dart';
export 'loyalty_points_ledger.dart';
export 'created_return_loyalty.dart';
export 'loyalty_points_reports.dart';
export '../../domain/models/sales_return_refund_split.dart';
// DEFECT-028 C: resolver + butchery costing visible to DAO part files.
export 'cost_basis_resolver.dart';
export 'butchery_costing.dart';
export 'inventory_surplus_costing.dart';
export 'opening_stock_posting.dart';
export 'inventory_balance_backfill.dart';
export 'stock_audit_warehouse.dart';
export 'cash_customer_balance_guard.dart';
export 'commercial_paper_endorse_balance.dart';
export 'vat_reconciliation_error.dart';
export 'fiscal_year_overlap.dart';
// DEL-1: the product delete rule, called by product_crud_dao.dart.
export 'product_deletion.dart';

/// الافتراضي الموحَّد لـ `zero_cost_policy` عند غياب المفتاح (قرار موثَّق).
///
/// قرار المالك والمحاسب (2026-11-20، DEFECT-028 المرحلة A): الافتراضي `block`.
/// لا يُتم النظام بيعاً ولا صرفاً لصنف تكلفته صفرية إلا بعد إدخال فاتورة شراء
/// أو تسوية جردية، ما لم يضبط المستخدم `warn`/`allow` صراحةً. وهو افتراضي
/// البذر (`database_seeder.dart`) وكل مسارات القراءة؛ القيمة المضبوطة صراحةً
/// تُحترم ولا يُكتب فوقها. عند `block` يُرمى [CostRequiredException] فتسأل
/// الواجهة عن التكلفة ثم تعيد المحاولة.
const String kDefaultZeroCostPolicy = 'block';

/// مصدر التكلفة المعتمدة لسطر بيع.
enum SaleCostSource {
  /// لقطة السطر نفسه (أو تكلفة مؤقتة أدخلها المسؤول).
  item,

  /// `products.costPrice` (متوسط التكلفة المرجّح الجاري).
  productCost,

  /// متوسط سعر الشراء من فواتير المشتريات غير المحذوفة.
  purchaseAverage,

  /// لا تكلفة معروفة.
  none,
}

class ResolvedSaleCost {
  const ResolvedSaleCost(this.cost, this.source);
  final double cost;
  final SaleCostSource source;
  bool get isKnown => cost > 0;
}

/// تُرمى حين لا توجد تكلفة معروفة والسياسة `block`: الواجهة تلتقطها وتسأل
/// الكاشير/المسؤول عن تكلفة الصنف ثم تعيد الحفظ بـ `costPrice` في السطر.
/// ترث [Exception] فيبقى أي `catch`/`throwsA(isA<Exception>())` قائماً يعمل.
class CostRequiredException implements Exception {
  CostRequiredException(this.productId, this.productName);
  final int productId;
  final String productName;

  @override
  String toString() => 'Exception: تعذّر حفظ الفاتورة: الصنف "$productName" '
      'متعقّب للمخزون وتكلفته غير محددة (صفر)، ولا يُباع صنف بتكلفة صفرية. '
      'أدخل فاتورة شراء للصنف أو سجّل تسوية جردية بتكلفة له أولاً ثم أعد المحاولة.';
}

/// نقطة واحدة لحل تكلفة البيع. الترتيب:
/// 1) تكلفة السطر (> 0) — تشمل التكلفة المؤقتة التي أدخلها المسؤول.
/// 2) `products.costPrice` (> 0).
/// 3) متوسط الشراء من `purchase_invoice_items`.
/// 4) لا شيء ⇒ [SaleCostSource.none] والمستدعي يطبّق السياسة/السؤال.
/// لا يُستخدم سعر البيع كتكلفة أبداً.
class SaleCostResolver {
  SaleCostResolver(this._db);
  final AppDatabase _db;

  Future<ResolvedSaleCost> resolve({
    required int productId,
    double? itemCost,
    double? productCost,
  }) async {
    if (itemCost != null && itemCost > 0) {
      return ResolvedSaleCost(itemCost, SaleCostSource.item);
    }
    final pc = productCost ?? (await _db.getProductById(productId))?.costPrice;
    if (pc != null && pc > 0) {
      return ResolvedSaleCost(pc, SaleCostSource.productCost);
    }
    final avg = await purchaseAverageCost(productId);
    if (avg > 0) return ResolvedSaleCost(avg, SaleCostSource.purchaseAverage);
    return const ResolvedSaleCost(0, SaleCostSource.none);
  }

  /// أنواع الحركات الواردة التي تُعدّ «تسوية جردية بتكلفة» (مصدر تكلفة فعلي).
  /// المرتجع/التحويل الوارد/عكس الإلغاء والتعديل تنقل تكلفة موجودة أصلاً ولا
  /// تُنشئ تكلفة، فلا تُنقذ بيعاً ممنوعاً بسياسة `block`.
  static const Set<String> costBearingInflowTypes = {
    'opening_stock',
    'adjustment',
    'cycle_count',
    'bond_in',
    'purchase',
  };

  /// متوسط تكلفة الصنف في المستودع (`inventory_balances.average_cost`)؛ 0 إن
  /// لم يوجد أو لم يكن مصدره تسوية جردية/شراء بتكلفة فعلية (وارد
  /// [costBearingInflowTypes] بـ`unit_cost > 0`). تسوية جردية بتكلفة تُحدّثه دون
  /// `products.cost_price`، فيُنقذ بيعاً كان سيُمنع بسياسة `block` فقط (كحارس
  /// الصفر في `CostBasisResolver`)؛ ولا يغيّر تكلفة اللقطة تحت `warn`/`allow`.
  Future<double> warehouseAverageCost(int productId, int warehouseId) async {
    final balance = await (_db.select(_db.inventoryBalances)
          ..where((b) => b.productId.equals(productId))
          ..where((b) => b.warehouseId.equals(warehouseId)))
        .getSingleOrNull();
    if (balance == null || balance.averageCost <= 0) return 0;
    final source = await (_db.select(_db.stockMovements)
          ..where((m) =>
              m.productId.equals(productId) &
              m.warehouseId.equals(warehouseId) &
              m.movementType.isIn(costBearingInflowTypes) &
              m.quantity.isBiggerThanValue(0) &
              m.unitCost.isBiggerThanValue(0))
          ..limit(1))
        .getSingleOrNull();
    return source != null ? balance.averageCost : 0;
  }

  /// متوسط مرجّح للتكلفة بوحدة الأساس؛ 0 إن لم يُشترَ الصنف قط.
  /// `quantity` و`unit_cost` مخزّنان أصلاً بوحدة الأساس في كل مسارات إدراج
  /// سطور الشراء (`quantity_in_base` معامل الوحدة للعرض فقط) فلا يدخل في المقام.
  Future<double> purchaseAverageCost(int productId) async {
    final row = await _db.customSelect(
      'SELECT SUM(i.quantity * i.unit_cost) AS amt, '
      'SUM(i.quantity) AS qty '
      'FROM purchase_invoice_items i '
      'JOIN purchase_invoices p ON p.id = i.invoice_id '
      'WHERE i.product_id = ? AND i.deleted_at IS NULL '
      'AND p.is_deleted = 0 AND i.unit_cost > 0 AND i.quantity > 0',
      variables: [Variable.withInt(productId)],
    ).getSingle();
    final qty = row.read<double?>('qty') ?? 0;
    final amt = row.read<double?>('amt') ?? 0;
    return qty > 0 ? amt / qty : 0;
  }

  /// السياسة الفعلية (مع الافتراضي الموحّد).
  Future<String> policy() async =>
      (await _db.getSettingValue('zero_cost_policy')) ?? kDefaultZeroCostPolicy;

  /// تسجيل التكلفة المؤقتة على الصنف إن كان بلا تكلفة (يُصحَّحها الشراء
  /// التالي عبر WAC لأن الرصيد سالب/صفر). لا تُستبدل تكلفة موجودة.
  Future<void> recordProvisionalCost(int productId, double cost) async {
    if (cost <= 0) return;
    await (_db.update(_db.products)
          ..where((p) => p.id.equals(productId) & p.costPrice.equals(0)))
        .write(ProductsCompanion(costPrice: Value(cost)));
  }
}
