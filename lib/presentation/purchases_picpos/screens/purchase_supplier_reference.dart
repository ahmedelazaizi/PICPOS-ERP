import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/providers/providers.dart';

/// رقمُ فاتورة المورد المرجعيّ: `null` حين فارغ — لا يُستبدل بالرقم الداخلي
/// (`PINV-n`) الذي له عمودُه المستقلّ.
String? supplierRefOrNull(String raw) {
  final v = raw.trim();
  return v.isEmpty ? null : v;
}

/// يتحقّق من تكرار رقم فاتورة المورد لنفس المورد، ويطلب تأكيد المستخدم.
///
/// يُرجع `false` إذا رفض المستخدم أو أُغلقت الشاشة؛ و`true` للمتابعة.
Future<bool> supplierRefOk(
  ConsumerState state,
  int? partyId,
  String supplierInvoiceNumber,
  int? editInvoiceId,
) async {
  final ref = supplierRefOrNull(supplierInvoiceNumber);
  if (partyId == null || ref == null) return true;
  final db = state.ref.read(databaseProvider);
  final duplicates =
      await (db.select(db.purchaseInvoices)
            ..where(
              (p) =>
                  p.supplierId.equals(partyId) &
                  p.supplierInvoiceNumber.equals(ref) &
                  p.isDeleted.equals(false),
            )
            ..limit(2))
          .get();
  if (!duplicates.any((p) => p.id != editInvoiceId)) return true;
  if (!state.mounted) return false;
  final proceed = await showDialog<bool>(
    context: state.context,
    builder: (context) => AlertDialog(
      title: Text(tr('رقم فاتورة المورد مستخدم مسبقاً')),
      content: Text(
        tr('سبق استخدام رقم فاتورة المورد {p0} لهذا المورد. هل تريد المتابعة؟', {
          'p0': ref,
        }),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('متابعة')),
        ),
      ],
    ),
  );
  return proceed == true;
}