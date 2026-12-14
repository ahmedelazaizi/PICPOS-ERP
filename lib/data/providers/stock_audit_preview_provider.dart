// م-ح-49 (ب) / ج2-07 — مزوّد معاينة فروق الجرد (الكمية × التكلفة) قبل الاعتماد.
// الطبقة غير المجمَّدة فقط؛ تستهلكه شاشة الجرد حين تُفتح للتعديل. لا يكتب شيئاً.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/stock_audit_warehouse.dart';
import 'providers.dart';

/// معاينة جلسة الجرد [auditId]: الفرق بالكمية والقيمة لكل صنف ومجموع العجز
/// والفائض. الفرق يُحسب لحظة الاعتماد؛ المعاينة لحظة [StockAuditPreview.computedAt].
final stockAuditPreviewProvider = FutureProvider.autoDispose
    .family<StockAuditPreview, int>(
      (ref, auditId) => ref.watch(databaseProvider).previewStockAudit(auditId),
    );
