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

  static void sending(
      String table, String operation, Map<String, dynamic> payload) {
    if (operation == 'insert' && _invoiceTables.contains(table)) {
      _sending.add(payload);
    }
  }

  static void answered(Map<String, dynamic> payload) =>
      _sending.remove(payload);

  /// هل [payload] إنشاءُ الفاتورة [gid] نفسِها؟ والاستبدالُ يحمل أيضاً معرّفَ
  /// الفاتورة الأصليّة، وهي على المضيف من قبل.
  static bool _creates(Map<String, dynamic> payload, String gid) {
    final sale = payload['sale'];
    return payload['globalId'] == gid ||
        (sale is Map && sale['globalId'] == gid);
  }

  /// هل بين [rows] فاتورةٌ لم تصل المضيفَ بعد؟ سندٌ يسبقها إليه لا يجدها فيبقى
  /// كلُّه على الحساب، ولا شيء يوزّعه لاحقاً. فاتورةٌ رُفضت أو استنفدت محاولاتها
  /// ما زالت تُنتظر: إعادةُ محاولتها أو حذفُها من شاشة المزامنة يُطلق السند.
  /// العبرةُ بعمليّة **إنشائها** وحدَها (LAN-3): إلغاءٌ أو تحصيلٌ أو تعديلٌ فاشلٌ
  /// يعني أنّها هناك.
  static Future<bool> awaitsInvoice(AppDatabase db, List<Object?> rows) async {
    for (final row in rows.whereType<Map>()) {
      final gid = row['invoiceGlobalId'];
      if (gid is! String || gid.isEmpty) continue;
      if (_sending.any((p) => _creates(p, gid))) return true;
      final queued = await (db.select(db.syncOutbox)
            ..where((o) =>
                o.status.equals('synced').not() &
                o.operation.equals('insert') &
                o.targetTable.isIn(_invoiceTables) &
                o.payload.contains(gid)))
          .get();
      if (queued.any((o) =>
          _creates(jsonDecode(o.payload) as Map<String, dynamic>, gid))) {
        return true;
      }
    }
    return false;
  }

  /// سببُ انتظار السند، على صفّه في شاشة المزامنة.
  static String get waitingReason =>
      tr('ينتظر وصول فاتورته إلى الجهاز الرئيسي.');

  /// سببُ انتظار إقفال الورديّة، على صفّه هناك.
  static String get closeWaitingReason =>
      tr('ينتظر وصول حركة نقدية سابقة من درج الوردية.');

  /// هل [reason] انتظارٌ لا خطأ؟
  static bool isWaiting(String? reason) =>
      reason == waitingReason || reason == closeWaitingReason;

  /// سندٌ بلا صندوقٍ صادر (قبضٌ بشيك، قبضُ البيع السريع) لا ينتظر: يُرفَض قبل
  /// إرساله ولا يُكتب شيء، والحوارُ يبقى مفتوحاً. `null` = لا مانع.
  static Future<String?> refusalBeforeInvoice(
      AppDatabase db, Object? rows) async {
    if (WriteRouter.isMirrorActive ||
        WriteRouter.isWebClient ||
        rows is! List ||
        !await awaitsInvoice(db, rows)) {
      return null;
    }
    return tr('الفاتورة لم تصل إلى الجهاز الرئيسي بعد. أرسلها من شاشة المزامنة ثم أعد الحفظ.');
  }

  static Future<void> _explain(AppDatabase db, int outboxId, String why) =>
      (db.update(db.syncOutbox)..where((o) => o.id.equals(outboxId)))
          .write(SyncOutboxCompanion(lastError: Value(why)));

  /// قبل إرسال [item] من الصندوق الصادر: `true` = سندٌ أو شيكٌ ينتظر فاتورتَه،
  /// فيبقى معلَّقاً ولا تُحسب عليه محاولة، والسببُ على صفّه في شاشة المزامنة.
  /// وكذلك إقفالُ ورديّةٍ قبله نقدٌ من درجها لم يصل (LAN-3، BLK-1).
  static Future<bool> holdsBack(AppDatabase db, SyncOutboxItem item) async {
    final String why;
    if (item.targetTable == 'shifts' && item.operation == 'close') {
      if (!await UnsentVoucher.precede(db, item)) return false;
      why = closeWaitingReason;
    } else {
      if (!const [kVoucherOutboxTable, 'commercial_papers']
          .contains(item.targetTable)) {
        return false;
      }
      final rows =
          (jsonDecode(item.payload) as Map<String, dynamic>)['allocations'];
      if (rows is! List || !await awaitsInvoice(db, rows)) return false;
      why = waitingReason;
    }
    // كتابةُ الصفّ توقظ العاملَ ثانيةً، فمرّةً واحدة.
    if (item.lastError != why) await _explain(db, item.id, why);
    return true;
  }
}

/// ليس عطلاً: هذه الكتابةُ تُصَفّ خلف فاتورتها ولا تُرسَل الآن.
class _BehindItsInvoice implements Exception {
  const _BehindItsInvoice();
}
