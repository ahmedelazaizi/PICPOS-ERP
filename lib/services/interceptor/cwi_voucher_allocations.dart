part of '../client_write_interceptor.dart';

/// LAN-1 — توزيعُ السند كما يسافر من جهاز العميل إلى المضيف: كلُّ فاتورةٍ بمعرّفها
/// العامّ. الرقمُ المحلّيّ لا يُرسَل؛ فاتورةٌ أنشأها هذا الجهاز رقمُها هناك غيرُه.
/// يقرؤها `ClientVoucherAllocations` ويحكم عليها من قاعدته هو.
class ClientAllocationWire {
  ClientAllocationWire._();

  static Future<List<Map<String, dynamic>>> rows(
      AppDatabase db, List<VoucherAllocationGuardRow> allocations) async {
    final wire = <Map<String, dynamic>>[];
    for (final a in allocations) {
      final row = await db.customSelect(
        'SELECT global_id, invoice_number '
        'FROM ${a.invoiceType == 'purchase' ? 'purchase_invoices' : 'sales_invoices'} '
        'WHERE id = ?',
        variables: [Variable<int>(a.invoiceId)],
      ).getSingleOrNull();
      wire.add({
        'invoiceType': a.invoiceType,
        'invoiceGlobalId': row?.data['global_id'],
        'invoiceNumber': row?.data['invoice_number'],
        'amount': a.amount,
      });
    }
    return wire;
  }

  /// هل بين [rows] فاتورةٌ ما زالت في الصندوق الصادر؟ سندٌ يسبقها إلى المضيف لا
  /// يجدها فيبقى كلُّه على الحساب، فيُصَفّ خلفها.
  static Future<bool> awaitsInvoice(
      AppDatabase db, List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      final gid = row['invoiceGlobalId'];
      if (gid is! String || gid.isEmpty) continue;
      final queued = await (db.select(db.syncOutbox)
            ..where((o) =>
                o.status.equals('pending') &
                o.targetTable.isIn(const [
                  'sales',
                  'sales_exchanges',
                  'purchases',
                  'purchase_invoices',
                ]) &
                o.payload.contains(gid))
            ..limit(1))
          .getSingleOrNull();
      if (queued != null) return true;
    }
    return false;
  }
}
