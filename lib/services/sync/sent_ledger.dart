import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';
import '../write_router.dart';
import 'host_epoch_follow.dart';

/// خ-1: ما قبله الرئيسي من هذا الجهاز، بحمولته.
///
/// البيع المرسل مباشرة لم يكن يترك صفّاً في الصادر، فلا شيء يُعاد منه بعد
/// استعادة نسخة على الرئيسي. يُحفظ هنا في `sync_outbox` بحالة `synced`، كما
/// يبقى فيه ما أُرسل من الطابور.
class SentLedger {
  SentLedger._();

  /// أبعد استعادة يُعاد بعدها الإرسال من الجهاز.
  static const Duration kept = Duration(days: 90);

  /// سقف العدد: عدّاد الصادر يمر على الجدول كله بعد كل كتابة فيه.
  static const int maxRows = 5000;

  /// يفحص الرئيسي `globalId` هذه المستندات قبل الكتابة، فإعادتها لا تكرر.
  static const Map<String, Set<String>> resendable = {
    'sales': {'insert', 'payment', 'void'},
    'sales_returns': {'insert'},
    'sales_exchanges': {'insert'},
    'purchases': {'insert'},
    'purchase_invoices': {'insert', 'payment', 'void'},
    'purchase_returns': {'insert'},
    'expenses': {'insert'},
    'receipts': {'insert'},
    'vouchers': {'insert'},
    'cheque_receipts': {'insert'},
    'pos_receipts': {'insert'},
    'pos_payments': {'insert'},
    'safe_transactions': {'insert'},
    'journal_entries': {'insert'},
    'commercial_papers': {'insert'},
    'inventory_bonds': {'insert'},
    'stock_transfers': {'insert'},
    'parties': {'insert'},
    'products': {'insert'},
    'shifts': {'open', 'close'},
    'quotations': {'insert'},
    'sales_orders': {'insert'},
    'purchase_orders': {'insert'},
  };

  /// حركات بلا هوية يفحصها الرئيسي: لا تُعاد إلا بيد المدير.
  static const Map<String, Set<String>> reviewOnly = {
    'sales': {'update', 'delete'},
    'purchases': {'update', 'delete'},
    'purchase_returns': {'edit'},
    'expenses': {'delete'},
    'safes': {'close'},
    'safe_transfers': {'insert'},
    'inventory': {'adjust'},
    'commercial_papers': {
      'update_status', 'renew', 'endorse', 'deposit', 'reissue', //
    },
    'op_expenses': {'insert'},
    'fixed_assets': {'insert'},
    'asset_depreciations': {'run'},
    'landed_cost_sheets': {'apply'},
    'manufacturing_orders': {'action'},
    'bookings': {'apply_deposit'},
    'parties': {'update'},
    'products': {'update'},
    'quotations': {'update', 'delete'},
    'sales_orders': {'update', 'delete'},
    'purchase_orders': {'update', 'delete'},
  };

  static bool canResend(String table, String operation) =>
      resendable[table]?.contains(operation) ?? false;

  /// هل يمنع الرئيسي تكرار [payload] إن كانت عنده؟ بهويتها، أو بحالة مستندها:
  /// الملغى لا يُلغى ثانية، والمقفلة لا تُقفل ثانية. وما عداها يراجعه المدير (ن3).
  static bool resendIsSafe(
          String table, String operation, Map<String, dynamic> payload) =>
      canResend(table, operation) &&
      (const {'void', 'close'}.contains(operation) ||
          identityOf(table, operation, payload) != null);

  static bool tracks(String table, String operation) =>
      canResend(table, operation) ||
      (reviewOnly[table]?.contains(operation) ?? false);

  /// هوية المستند عند الرئيسي. `null` لما لا يدل وجود هويته على وصوله
  /// (إقفال وردية مفتوحة هناك أصلاً، إلغاء فاتورة قائمة، تعديل).
  static String? identityOf(
      String table, String operation, Map<String, dynamic> payload) {
    if (!const {'insert', 'open', 'payment'}.contains(operation)) return null;
    // سند الشيك يصير ورقة تجارية، ولا يحفظ الرئيسي هوية السند.
    if (const {'expenses', 'receipts'}.contains(table) &&
        '${payload['paperType'] ?? ''}'.isNotEmpty) {
      return null;
    }
    final holder = table == 'sales_exchanges' && payload['sale'] is Map
        ? payload['sale'] as Map
        : payload;
    final gid = holder['globalId'] ?? holder['global_id'];
    return gid is String && gid.isNotEmpty ? gid : null;
  }

  /// يرسل عبر [call] ثم يحفظ ما قُبل. متوقفٌ بانتظار المراجعة ⇒ لا اتصال.
  static Future<T> send<T>(
    AppDatabase? db,
    String table,
    String operation,
    Map<String, dynamic> payload,
    String key,
    Future<T> Function() call,
  ) async {
    final follow = HostEpochFollow.instance;
    await follow.refuseWhileHalted();
    final T result;
    try {
      result = await call();
    } catch (error) {
      if (await follow.observeError(error)) throw HostDataRestoredException();
      rethrow;
    }
    if (db != null && !WriteRouter.isWebClient && tracks(table, operation)) {
      await _keep(db, table, operation, payload, key);
    }
    return result;
  }

  static Future<void> _keep(AppDatabase db, String table, String operation,
      Map<String, dynamic> payload, String key) async {
    try {
      final now = DateTime.now();
      await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
            targetTable: table,
            recordId: '${payload['id'] ?? payload['globalId'] ?? '0'}',
            operation: operation,
            payload: jsonEncode(payload),
            idempotencyKey: Value(key),
            status: const Value('synced'),
            createdAt: Value(now),
            lastAttemptAt: Value(now),
          ));
    } catch (e, st) {
      // الرئيسي قبل المستند: لا يصير نجاحُه فشلاً عند الكاشير.
      await DiagnosticLogger.logError(
          'HOST-EPOCH', 'sent $table/$operation not kept', e, st);
    }
  }

  static DateTime sentAt(SyncOutboxItem row) => row.lastAttemptAt ?? row.createdAt;

  static Future<List<SyncOutboxItem>> sent(AppDatabase db) async {
    final rows = await (db.select(db.syncOutbox)
          ..where((o) => o.status.equals('synced'))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    return [for (final r in rows) if (tracks(r.targetTable, r.operation)) r];
  }

  /// يحذف من المُرسل ما تجاوز [kept] أو [maxRows]، بوقت إرساله لا بوقت إنشائه.
  /// ما لم يُرسل لا يُمس.
  static Future<int> prune(AppDatabase db) {
    const sentAt = 'COALESCE(last_attempt_at, created_at)';
    return db.customUpdate(
      "DELETE FROM sync_outbox WHERE status = 'synced' AND ($sentAt < ? "
      "OR id IN (SELECT id FROM sync_outbox WHERE status = 'synced' "
      'ORDER BY $sentAt DESC, id DESC LIMIT -1 OFFSET ?))',
      variables: [
        Variable.withInt(
            DateTime.now().subtract(kept).millisecondsSinceEpoch ~/ 1000),
        Variable.withInt(maxRows),
      ],
      updates: {db.syncOutbox},
      updateKind: UpdateKind.delete,
    );
  }
}
