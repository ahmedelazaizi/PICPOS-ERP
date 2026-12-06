// تدقيقُ مخالفة نسبة الضريبة على سطر فاتورة المبيعات الحيّة (سجلُّ النشاط القائم).
//
// دالّةٌ حرّةٌ: `sales_invoice_save_edit.dart` تحت سقف حجمه.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/providers.dart';
import '../../../domain/repositories/sales_repository.dart';
import '../../../services/line_tax_rate_audit.dart';

/// يسجّل السطورَ التي خالفت نسبتُها نسبةَ صنفها بعد نجاح الحفظ.
Future<void> auditSalesLineTax(
  ProviderContainer container,
  SaleResult result,
  List<Map<String, dynamic>> items,
) async {
  final id = result.invoiceId ?? 0;
  final user = container.read(authProvider).user;
  await logLineTaxRateOverrides(
    repo: container.read(activityLogRepositoryProvider),
    userId: user?.id,
    userName: user?.displayName ?? '',
    entityType: 'sales_invoice',
    entityId: id,
    invoiceRef: result is SaleSuccess ? result.invoiceNumber : '#$id',
    items: items,
  );
}
