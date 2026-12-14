// م-ح-49 (أ)+(ب) / ج2-06 + ج2-07 — جلسة الجرد تحمل المخزن المختار، ومعاينة
// الفروق بالقيمة قبل الاعتماد.
//
// لا مخطط جديد: `stock_audits.warehouse_id` عمودٌ قائم يقرؤه `finalizeAudit`
// (ويسوّي به مخزن الجلسة وحده)، لكن `createStockAudit` لم يكن يكتبه فكان
// الاعتماد يسوّي المخزن الافتراضي دائماً. هنا تُنشأ الجلسة بمخزنها، ويُرفض
// مخزنٌ خارج نطاق المستخدم بالمنطق نفسه الذي اعتمدته SEC-3/4
// (`StockReadGuard.warehouseOutOfScope` ← `getUserAccessibleBranchIds` و
// `getWarehouseScopeForUser`).
import 'package:drift/drift.dart';

import '../../services/api/stock_read_guard.dart';
import 'database.dart';

/// مخزنٌ خارج فروع/مستودعات المستخدم المخوَّلة.
class StockAuditWarehouseOutOfScope implements Exception {
  StockAuditWarehouseOutOfScope(this.warehouseName);
  final String warehouseName;

  @override
  String toString() => 'Exception: لا يمكنك إجراء جرد على المخزن "$warehouseName": '
      'خارج المخازن المخوَّلة لك. اختر مخزناً من مخازن فرعك.';
}

/// فرقُ صنفٍ واحد في المعاينة.
class StockAuditDiffLine {
  const StockAuditDiffLine({
    required this.productId,
    required this.productName,
    required this.systemQuantity,
    required this.countedQuantity,
    required this.unitCost,
  });
  final int productId;
  final String productName;

  /// رصيد المخزن المجرود لحظة المعاينة (لا لقطة العدّ).
  final double systemQuantity;
  final double countedQuantity;
  final double unitCost;

  double get difference => countedQuantity - systemQuantity;

  /// قيمة الفرق = الكمية × التكلفة (سالبة للعجز).
  double get value => difference * unitCost;
}

class StockAuditPreview {
  const StockAuditPreview({
    required this.auditId,
    required this.warehouseId,
    required this.warehouseName,
    required this.lines,
    required this.computedAt,
  });
  final int auditId;
  final int warehouseId;
  final String warehouseName;
  final List<StockAuditDiffLine> lines;

  /// الفرق يُحسب لحظة الاعتماد؛ هذه معاينة لحظة [computedAt] فقط.
  final DateTime computedAt;

  double get shrinkageValue => lines
      .where((l) => l.difference < 0)
      .fold(0.0, (s, l) => s + l.value.abs());
  double get surplusValue =>
      lines.where((l) => l.difference > 0).fold(0.0, (s, l) => s + l.value);
  double get netValue => surplusValue - shrinkageValue;
}

/// فرق بند الجرد وقت الترحيل: قراءة طازجة من رصيد المخزن المجرود.
/// جلسةٌ بمخزن صريح بلا صفّ رصيد ⇒ رصيدها صفر (لا لقطة عدٍّ عامّة).
double stockAuditDelta({
  required double actualQuantity,
  required double snapshotDifference,
  required double? balanceQuantity,
  required bool explicitWarehouse,
}) {
  if (balanceQuantity != null) return actualQuantity - balanceQuantity;
  return explicitWarehouse ? actualQuantity : snapshotDifference;
}

extension StockAuditWarehouse on AppDatabase {
  /// يُنشئ جلسة جرد مفتوحة على [warehouseId]. يرفض مخزناً غير موجود أو خارج
  /// نطاق [userId] (بلا [userId] لا فحص، كسلوك SEC-3 لما قبل الهوية).
  Future<int> createStockAuditForWarehouse({
    required int warehouseId,
    int? userId,
    String? notes,
    bool enforceScope = true,
  }) async {
    final wh = await getWarehouseById(warehouseId);
    if (wh == null) {
      throw Exception('المخزن المختار للجرد غير موجود.');
    }
    if (enforceScope &&
        await StockReadGuard.warehouseOutOfScope(
          this,
          userId: userId,
          warehouseId: warehouseId,
        )) {
      throw StockAuditWarehouseOutOfScope(wh.name);
    }
    return into(stockAudits).insert(
      StockAuditsCompanion.insert(
        auditDate: Value(DateTime.now()),
        status: const Value('open'),
        notes: Value(notes),
        createdBy: Value(userId),
        warehouseId: Value(warehouseId),
      ),
    );
  }

  /// اعتماد الجرد بعد التحقق أن مخزن الجلسة ضمن نطاق [userId].
  Future<void> finalizeStockAuditForUser(
    int auditId, {
    required int userId,
    Map<int, double>? surplusUnitCosts,
  }) async {
    final audit = await (select(stockAudits)..where((a) => a.id.equals(auditId)))
        .getSingleOrNull();
    final warehouseId = audit?.warehouseId;
    if (warehouseId != null &&
        await StockReadGuard.warehouseOutOfScope(
          this,
          userId: userId,
          warehouseId: warehouseId,
        )) {
      final wh = await getWarehouseById(warehouseId);
      throw StockAuditWarehouseOutOfScope(wh?.name ?? '#$warehouseId');
    }
    await finalizeAudit(auditId, surplusUnitCosts: surplusUnitCosts);
  }

  /// معاينة فروق الجرد (كمية وقيمة) قبل الاعتماد — لا تكتب شيئاً. القيمة =
  /// الفرق × تكلفة الصنف الحالية (الفائض يدخل عند الاعتماد بتكلفة الفائض
  /// المحدّدة وقتها، فقد تختلف قيمته الفعلية إن حُدّدت تكلفة غير تكلفة الصنف).
  Future<StockAuditPreview> previewStockAudit(int auditId) async {
    final audit = await (select(stockAudits)..where((a) => a.id.equals(auditId)))
        .getSingleOrNull();
    if (audit == null) throw Exception('جلسة الجرد غير موجودة.');
    final Warehouse? wh = audit.warehouseId != null
        ? await getWarehouseById(audit.warehouseId!)
        : await getDefaultWarehouse();
    if (wh == null) throw Exception('لا يوجد مخزن للجرد.');

    final items = await getAuditItems(auditId);
    final productMap = await getProductsByIds(items.map((i) => i.productId).toList());
    final lines = <StockAuditDiffLine>[];
    for (final item in items) {
      final bal = await (select(inventoryBalances)
            ..where((b) => b.productId.equals(item.productId) & b.warehouseId.equals(wh.id))
            ..limit(1))
          .getSingleOrNull();
      final delta = stockAuditDelta(
        actualQuantity: item.actualQuantity,
        snapshotDifference: item.difference,
        balanceQuantity: bal?.quantity,
        explicitWarehouse: audit.warehouseId != null,
      );
      final product = productMap[item.productId];
      lines.add(StockAuditDiffLine(
        productId: item.productId,
        productName: product?.name ?? '#${item.productId}',
        systemQuantity: item.actualQuantity - delta,
        countedQuantity: item.actualQuantity,
        unitCost: product?.costPrice ?? 0,
      ));
    }
    return StockAuditPreview(
      auditId: auditId,
      warehouseId: wh.id,
      warehouseName: wh.name,
      lines: lines,
      computedAt: DateTime.now(),
    );
  }
}
