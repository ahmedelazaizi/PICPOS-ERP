// خ-1: جانب الجهاز من هوية بيانات الرئيسي (`host_data_epoch.dart`).
//
// تغيّرُ الهوية يعني أن بيانات الرئيسي رجعت إلى وقت أقدم. الجهاز يوقف الإرسال
// والسحب ويُنبّه، والبيع مستمر ويُحفظ في الصادر. بعد موافقة المدير يسأل
// [recover] الرئيسيَّ أيّ ما أُرسل غائب، فيعيد إلى الصادر ما يفحص الرئيسي
// `global_id` له، ويضع الباقي أمام المدير في شاشة المزامنة.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/i18n/tr.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';
import '../delta_pull_service.dart';
import '../id_namespace_service.dart';
import '../network_service.dart';
import '../offline_sync_worker.dart';
import '../server_proxy.dart';
import 'host_epoch_wire.dart';
import 'sent_ledger.dart';

/// لم يُرسل المستند: المزامنة موقوفة حتى يراجعها المدير. من فئة أعطال الشبكة،
/// فيُحفظ في الصادر كأي بيع بلا اتصال.
class HostDataRestoredException extends http.ClientException {
  HostDataRestoredException()
      : super(tr(
            'استُعيدت نسخة احتياطية على الجهاز الرئيسي. أُوقفت المزامنة على هذا الجهاز حتى يراجعها المدير.'));

  @override
  String toString() => message;
}

/// ما فعلته المراجعة.
class HostRestoreReport {
  const HostRestoreReport(
      {this.resent = 0, this.toReview = 0, this.older = 0, this.kept = 0});

  /// أُعيدت إلى الصادر.
  final int resent;

  /// وُضعت أمام المدير في شاشة المزامنة.
  final int toReview;

  /// غائبة عن الرئيسي لكنها أُرسلت قبل النسخة بوقت طويل: حُذفت هناك، لا ضاعت.
  final int older;

  /// موجودة على الرئيسي.
  final int kept;
}

class HostEpochFollow {
  HostEpochFollow._();
  static final HostEpochFollow instance = HostEpochFollow._();

  /// هامش حول نقطة النسخة: طلب كان في الطريق وقت أخذها.
  static const int _marginSeconds = 600;
  static const int _reviewBackSeconds = 48 * 3600;
  static const int _askChunk = 400;

  AppDatabase? _db;
  Future<void>? _loading;
  String? _known;
  DateTime? _askedAt;
  DateTime? _prunedAt;
  bool _recovering = false;

  /// الهوية التي تنتظر موافقة المدير؛ `null` = المزامنة تعمل.
  final ValueNotifier<String?> pending = ValueNotifier(null);

  /// ترويسة الطلبات (`ServerProxy`). جهاز يُربط من جديد ليس عميلاً بعد: هوية
  /// رئيسيه السابق لا تخص الذي يُربط به.
  String? get header => _networked ? _known : null;

  /// بلا قراءة هنا: يُنادى قبل فتح القاعدة، وفتحها يخص الإقلاع.
  void attach(AppDatabase db) {
    if (identical(_db, db)) return;
    _db = db;
    _known = null;
    _askedAt = null;
    _prunedAt = null;
    pending.value = null;
    _loading = null;
  }

  Future<void> get _loaded {
    final db = _db;
    return db == null ? Future.value() : _loading ??= _load(db);
  }

  Future<void> _load(AppDatabase db) async {
    try {
      final known = await db.getSettingValue(kKnownHostEpochSettingKey);
      final waiting = await db.getSettingValue(kPendingHostEpochSettingKey);
      if (!identical(_db, db)) return;
      _known = (known ?? '').isEmpty ? null : known;
      pending.value = (waiting ?? '').isEmpty ? null : waiting;
    } catch (e, st) {
      await DiagnosticLogger.logError('HOST-EPOCH', 'state not read', e, st);
    }
  }

  static bool get _networked =>
      NetworkService.instance.isClient || NetworkService.instance.isMirror;

  /// لا إرسال ولا سحب الآن.
  Future<bool> halted() async {
    await _loaded;
    return pending.value != null;
  }

  /// الصادر ينتظر أيضاً نهاية [recover]: يُرسل بعد أن تُبنى الأرقام من جديد.
  Future<bool> holdsOutbox() async => await halted() || _recovering;

  Future<void> refuseWhileHalted() async {
    if (await halted()) throw HostDataRestoredException();
  }

  /// أول كل سحب وتصريف: يحفظ هوية الرئيسي إن لم تُعرف بعد (رئيسي أقدم لا
  /// يعلنها، فلا شيء يتغير)، ويقلّم سجل المُرسل مرة في اليوم.
  Future<void> beforeSync() async {
    await _loaded;
    if (pending.value != null || !_networked) return;
    final now = DateTime.now();
    await _pruneDaily(now);
    if (_known != null) return;
    final last = _askedAt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _askedAt = now;
    final id = (await ServerProxy.instance.hostHealth())?['dataEpoch'];
    if (id is! String || id.isEmpty || _known != null) return;
    await _db?.setSetting(kKnownHostEpochSettingKey, id);
    _known = id;
  }

  Future<void> _pruneDaily(DateTime now) async {
    final db = _db, last = _prunedAt;
    if (db == null) return;
    if (last != null && now.difference(last) < const Duration(days: 1)) return;
    _prunedAt = now;
    try {
      await SentLedger.prune(db);
    } catch (e, st) {
      await DiagnosticLogger.logError('HOST-EPOCH', 'ledger not pruned', e, st);
    }
  }

  /// `true` = الردّ يقول إن بيانات الرئيسي استُبدلت، والمزامنة أُوقفت.
  Future<bool> observeError(Object error) => observeBody('$error');

  Future<bool> observeBody(String body) async {
    if (!body.contains(kHostDataRestoredCode)) return false;
    final id = RegExp(r'"dataEpoch"\s*:\s*"([^"]+)"').firstMatch(body)?[1];
    if (id == null || id == _known) return false;
    if (pending.value == id) return true;
    await _db?.setSetting(kPendingHostEpochSettingKey, id);
    pending.value = id;
    await DiagnosticLogger.log('HOST-EPOCH',
        'main data replaced: known=$_known now=$id; sync stopped');
    return true;
  }

  /// ربط الجهاز بالرئيسي من جديد: من لم يرسل شيئاً لا يراجع شيئاً. ومن أرسل
  /// يُسأل، فقد يكون الرئيسي نفسه بعد استعادة على حاسوب آخر.
  static Future<void> forgetIfNothingSent(AppDatabase db) async {
    if ((await SentLedger.sent(db)).isNotEmpty) return;
    await db.setSetting(kKnownHostEpochSettingKey, '');
    await db.setSetting(kPendingHostEpochSettingKey, '');
    if (!identical(instance._db, db)) return;
    instance._known = null;
    instance._askedAt = null;
    instance.pending.value = null;
  }

  /// موافقة المدير. يرمي إن لم يجب الرئيسي، ولا يتغير شيء حينها. [resend]
  /// `false`: هذا رئيسي آخر؛ تُتبع بياناته ولا يُعاد إليه شيء.
  Future<HostRestoreReport> recover({bool resend = true}) async {
    final db = _db;
    if (db == null || _recovering || !await halted()) {
      return const HostRestoreReport();
    }
    _recovering = true;
    try {
      final sent = await SentLedger.sent(db);
      final mine = await _identitiesInOutbox(db);
      final own = await _ownInvoicesNotIn(db, mine);
      final review = await _ask(sent, own);
      final report = await db.transaction(
          () => _apply(db, sent, own, mine, review, resend: resend));
      _known = review.epoch;
      pending.value = null;
      await DiagnosticLogger.log(
          'HOST-EPOCH',
          'reviewed ${review.epoch}: resent=${report.resent} '
              'review=${report.toReview} older=${report.older} '
              'kept=${report.kept} resend=$resend');
      await DeltaPullService.instance.pullAll();
      return report;
    } finally {
      _recovering = false;
      unawaited(OfflineSyncWorker.instance.drainOutbox(force: true));
    }
  }

  /// فواتير أصدرها هذا الجهاز بلا حمولة محفوظة (أُرسلت قبل هذا الإصدار).
  static Future<List<QueryRow>> _ownInvoicesNotIn(
      AppDatabase db, Set<String> inOutbox) async {
    final rows = await db.customSelect(
      'SELECT id, global_id, invoice_number, total, created_at '
      'FROM sales_invoices WHERE id >= ? AND global_id IS NOT NULL '
      'AND created_at >= ?',
      variables: [
        Variable.withInt(IdNamespaceService.clientIdFloor),
        Variable.withInt(
            DateTime.now().subtract(SentLedger.kept).millisecondsSinceEpoch ~/
                1000),
      ],
    ).get();
    return [
      for (final r in rows)
        if (!inOutbox.contains(r.read<String>('global_id'))) r,
    ];
  }

  /// هويات كل ما مرّ بالصادر، مُرسلاً كان أو منتظراً: مستندات هذا الجهاز.
  static Future<Set<String>> _identitiesInOutbox(AppDatabase db) async {
    final gid = RegExp(r'"global(?:Id|_id)"\s*:\s*"([^"]+)"');
    final rows = await db.customSelect('SELECT payload FROM sync_outbox').get();
    return {
      for (final r in rows)
        for (final m in gid.allMatches(r.read<String>('payload'))) m[1]!,
    };
  }

  Future<_Review> _ask(List<SyncOutboxItem> sent, List<QueryRow> own) async {
    final items = <Map<String, Object?>>[
      for (final row in sent)
        {
          'ref': 'o${row.id}',
          'globalId': SentLedger.identityOf(row.targetTable, row.operation,
              jsonDecode(row.payload) as Map<String, dynamic>),
          'key': row.idempotencyKey ??
              (jsonDecode(row.payload) as Map)['idempotency_key'],
          'sentAt': SentLedger.sentAt(row).millisecondsSinceEpoch ~/ 1000,
        },
      for (final r in own)
        {
          'ref': 'i${r.read<int>('id')}',
          'globalId': r.read<String>('global_id'),
          'sentAt': r.read<int>('created_at'),
        },
    ];
    String? epoch;
    int? point;
    final missing = <String, int>{};
    for (var i = 0; i == 0 || i < items.length; i += _askChunk) {
      final body = await ServerProxy.instance.post(kHostEpochReviewPath, {
        'clientNow': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'items': items.skip(i).take(_askChunk).toList(),
      });
      final id = body['dataEpoch'] as String;
      if (epoch != null && epoch != id) {
        throw StateError('the main data changed during the review');
      }
      epoch = id;
      point = (body['dataPoint'] as num?)?.toInt();
      for (final m in (body['missing'] as List).cast<Map<String, dynamic>>()) {
        missing[m['ref'] as String] = (m['age'] as num).toInt();
      }
    }
    return _Review(epoch!, point, missing);
  }

  /// في معاملة واحدة: انقطاعٌ في منتصفها يبقي المراجعة معلقة كما كانت.
  static Future<HostRestoreReport> _apply(AppDatabase db,
      List<SyncOutboxItem> sent, List<QueryRow> own, Set<String> mine,
      _Review review, {required bool resend}) async {
    var resent = 0, toReview = 0, older = 0, kept = 0;
    for (final row in sent) {
      final age = review.missing['o${row.id}'];
      if (age == null) {
        kept++;
        continue;
      }
      final payload = jsonDecode(row.payload) as Map<String, dynamic>;
      final canResend =
          SentLedger.resendIsSafe(row.targetTable, row.operation, payload);
      if (age < -_marginSeconds) {
        // أُرسل قبل النسخة ومع ذلك غائب: ما له هوية وقريبٌ منها يُراجع (ساعة
        // جهاز كانت خاطئة)، والأقدم حُذف على الرئيسي نفسه.
        final identified = canResend &&
            SentLedger.identityOf(row.targetTable, row.operation, payload) !=
                null;
        if (!identified || age < -_reviewBackSeconds) {
          if (identified) older++;
          continue;
        }
      }
      if (!resend) {
        await _logForReview(db, row.targetTable, row.recordId, row.payload,
            resolution: 'skipped');
        continue;
      }
      final again = canResend && age >= -_marginSeconds;
      again ? resent++ : toReview++;
      await (db.update(db.syncOutbox)..where((o) => o.id.equals(row.id)))
          .write(SyncOutboxCompanion(
        status: Value(again ? 'pending' : 'dead_letter'),
        attempts: const Value(0),
        lastError: Value(again ? null : 'DEAD_LETTER: ${_reviewReason()}'),
      ));
    }
    for (final r in own) {
      final age = review.missing['i${r.read<int>('id')}'];
      if (age == null || age < -_reviewBackSeconds) continue;
      toReview++;
      await _logForReview(db, 'sales_invoices', '${r.read<int>('id')}',
          jsonEncode(r.data),
          resolution: 'pending_review');
    }
    if (review.point case final point?) {
      await _dropWhatTheMainLost(db, point - _marginSeconds, mine);
    }
    for (final table in DeltaPullService.pullTables) {
      final key = '_watermark__$table';
      if ((await db.getSettingValue(key) ?? '').isEmpty) continue;
      await db.setSetting(key, '');
    }
    await db.setSetting(kKnownHostEpochSettingKey, review.epoch);
    await db.setSetting(kPendingHostEpochSettingKey, '');
    return HostRestoreReport(
        resent: resent, toReview: toReview, older: older, kept: kept);
  }

  static String _reviewReason() => tr(
      'أُرسلت إلى الرئيسي بعد النسخة المستعادة ولم تعد فيه، ولا يستطيع الرئيسي أن يمنع تكرارها. قارنها ببياناته ثم أعد المحاولة أو احذفها.');

  static Future<void> _logForReview(
          AppDatabase db, String table, String recordId, String payload,
          {required String resolution}) =>
      db.into(db.syncConflictLog).insert(SyncConflictLogCompanion.insert(
            conflictTable: table,
            recordId: recordId,
            resolution: resolution,
            clientPayload: payload,
            reason: Value(tr(
                'أُرسلت إلى الرئيسي بعد النسخة المستعادة ولم تعد فيه. أدخلها على الرئيسي يدوياً إن لزم.')),
          ));

  /// صفوف سُحبت من الرئيسي بعد نقطة النسخة. بقاؤها يكرر القيود والحركات حين
  /// يعيد الرئيسي إنشاءها من المستندات المعادة. الموجود منها يعيده السحب الكامل،
  /// ومستندات هذا الجهاز (رقمها من [IdNamespaceService.clientIdFloor]، أو هويتها
  /// في [mine]) لا تُمس.
  static Future<void> _dropWhatTheMainLost(
      AppDatabase db, int since, Set<String> mine) async {
    final vars = [
      Variable.withInt(IdNamespaceService.clientIdFloor),
      Variable.withInt(since),
    ];
    const fromMain = 'id < ? AND last_modified_at >= ?';
    final accounts = await db.customSelect(
      'SELECT DISTINCT account_id FROM journal_entry_lines WHERE entry_id IN '
      '(SELECT id FROM journal_entries WHERE $fromMain)',
      variables: vars,
    ).get();
    await db.customUpdate(
        'DELETE FROM journal_entry_lines WHERE entry_id IN '
        '(SELECT id FROM journal_entries WHERE $fromMain)',
        variables: vars);
    for (final table in const [
      'payment_allocations',
      'payments',
      'journal_entries',
      'safe_transactions',
      'stock_movements',
      'sales_invoices',
      'purchase_invoices',
    ]) {
      final lines = const {
        'sales_invoices': 'sales_invoice_items',
        'purchase_invoices': 'purchase_invoice_items',
      }[table];
      final rows = await db
          .customSelect('SELECT id, global_id FROM $table WHERE $fromMain',
              variables: vars)
          .get();
      for (final r in rows) {
        if (mine.contains(r.data['global_id'])) continue;
        final id = [Variable.withInt(r.read<int>('id'))];
        try {
          await db.transaction(() async {
            if (lines != null) {
              await db.customUpdate('DELETE FROM $lines WHERE invoice_id = ?',
                  variables: id);
            }
            await db.customUpdate('DELETE FROM $table WHERE id = ?',
                variables: id);
          });
        } catch (e) {
          // صف يشير إليه مستند باقٍ: يبقى، والسحب الكامل يصححه إن وُجد هناك.
          await DiagnosticLogger.log(
              'HOST-EPOCH', 'kept $table #${r.read<int>('id')}: $e');
        }
      }
    }
    await db.customUpdate('DELETE FROM remote_id_mappings WHERE created_at >= ?',
        variables: [Variable.withInt(since)]);
    if (accounts.isNotEmpty) {
      await db.recomputeAccountBalances(
          {for (final a in accounts) a.read<int>('account_id')});
    }
  }
}

class _Review {
  const _Review(this.epoch, this.point, this.missing);
  final String epoch;

  /// نقطة النسخة؛ `null` = قاعدة أخرى لا نسخة مستعادة.
  final int? point;

  /// مرجع الحركة ← ثوانٍ بين إرسالها ونقطة النسخة.
  final Map<String, int> missing;
}
