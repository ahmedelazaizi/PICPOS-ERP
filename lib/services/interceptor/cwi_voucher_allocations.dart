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

  static const _invoiceTables = [
    'sales',
    'sales_exchanges',
    'purchases',
    'purchase_invoices',
  ];

  /// حمولاتُ فواتيرَ خرجت إلى المضيف ولم يأتِ ردُّها: ليست في الصندوق الصادر بعد.
  static final _sending = <Map<String, dynamic>>{};

  static void sending(String table, Map<String, dynamic> payload) {
    if (_invoiceTables.contains(table)) _sending.add(payload);
  }

  static void answered(Map<String, dynamic> payload) =>
      _sending.remove(payload);

  /// هل بين [rows] فاتورةٌ لم تصل المضيفَ بعد؟ سندٌ يسبقها إليه لا يجدها فيبقى
  /// كلُّه على الحساب، ولا شيء يوزّعه لاحقاً. فاتورةٌ رُفضت أو استنفدت محاولاتها
  /// ما زالت تُنتظر: إعادةُ محاولتها أو حذفُها من شاشة المزامنة يُطلق السند.
  static Future<bool> awaitsInvoice(AppDatabase db, List<Object?> rows) async {
    for (final row in rows.whereType<Map>()) {
      final gid = row['invoiceGlobalId'];
      if (gid is! String || gid.isEmpty) continue;
      if (_sending.any((p) => '$p'.contains(gid))) return true;
      final queued = await (db.select(db.syncOutbox)
            ..where((o) =>
                o.status.equals('synced').not() &
                o.targetTable.isIn(_invoiceTables) &
                o.payload.contains(gid))
            ..limit(1))
          .getSingleOrNull();
      if (queued != null) return true;
    }
    return false;
  }

  /// قبل إرسال [item] من الصندوق الصادر: `true` = سندٌ أو شيكٌ ينتظر فاتورتَه،
  /// فيبقى معلَّقاً ولا تُحسب عليه محاولة، والسببُ على صفّه في شاشة المزامنة.
  static Future<bool> holdsBack(AppDatabase db, SyncOutboxItem item) async {
    if (!const [kVoucherOutboxTable, 'commercial_papers']
        .contains(item.targetTable)) {
      return false;
    }
    final rows =
        (jsonDecode(item.payload) as Map<String, dynamic>)['allocations'];
    if (rows is! List || !await awaitsInvoice(db, rows)) return false;
    final why = tr('ينتظر وصول فاتورته إلى الجهاز الرئيسي.');
    // كتابةُ الصفّ توقظ العاملَ ثانيةً، فمرّةً واحدة.
    if (item.lastError != why) {
      await (db.update(db.syncOutbox)..where((o) => o.id.equals(item.id)))
          .write(SyncOutboxCompanion(lastError: Value(why)));
    }
    return true;
  }
}

/// ليس عطلاً: هذه الكتابةُ تُصَفّ خلف فاتورتها ولا تُرسَل الآن.
class _BehindItsInvoice implements Exception {
  const _BehindItsInvoice();
}
