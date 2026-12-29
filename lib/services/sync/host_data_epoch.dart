// خ-1: هوية بيانات الرئيسي.
//
// الجهاز الذي أرسل مبيعاته لا يعيدها، فاستعادة نسخة على الرئيسي كانت تُسقط ما
// أُرسل بعدها بلا أثر. للبيانات هنا هوية تتبدل عند الاستعادة، ويقارنها الرئيسي
// بما يعرفه الجهاز مع كل طلب.
//
// كيف تُعرف الاستعادة، حتى لو جرت من خارج البرنامج:
//  * PostgreSQL: مع الهوية بصمة مكانها (رقم الخادم والقاعدة والجدول). أرقام
//    الجداول يعطيها الخادم عند إنشائها، فـ`pg_restore` ينقل البصمة القديمة
//    صفّاً في الإعدادات إلى جدول رقمُه جديد، فلا تطابقه.
//  * SQLite: الاستعادة تستبدل الملف، و`PendingRestore` يترك بجانبه علامة.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

import '../../core/i18n/tr.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';
import '../../data/database/pending_restore.dart' show PendingRestore;
import '../../data/database/pg_config.dart';
import 'host_epoch_wire.dart';

class HostDataEpoch {
  const HostDataEpoch({required this.id, this.mark = '', this.dataPoint});

  final String id;

  /// بصمة المكان على PostgreSQL؛ فارغة على SQLite.
  final String mark;

  /// أحدث وقت في البيانات حين أُنشئت الهوية (ثوانٍ بساعة الرئيسي): ما أُرسل بعده
  /// ليس فيها. `null` = لم تُستعَد نسخة، أو لا مستندات بعد.
  final int? dataPoint;

  /// تخطٍّ في أرقام الصفوف بعد كل استعادة. أرقام ما بعد النسخة محفوظة على
  /// الأجهزة، فإعادة استعمالها تجعل رقماً واحداً لفاتورتين.
  static const int idGap = 1000000;
  static const int _hostIdCeiling = 1000000000; // `IdNamespaceService`

  /// 2026-12-01 UTC، قبل أول إصدار يكتب الهوية.
  static const int _firstIdentityClock = 1796083200;

  /// قاعدة بلا هوية قد تكون نسخة أقدم من هذا الإصدار، أعطى فوقها أرقاماً بتخطٍّ
  /// كهذا قبل أن تُستعاد. لا شيء فيها يقول ذلك، فيزيد التخطي رقماً كل ثانية:
  /// اللاحق منه فوق ما أعطاه السابق.
  static int _gapWithoutIdentity() =>
      idGap +
      math.max(0,
          DateTime.now().millisecondsSinceEpoch ~/ 1000 - _firstIdentityClock);

  /// النسخة نفسها قد تُستعاد مرتين، فتخطٍّ ثابت يعيد أرقام ما بين الاستعادتين.
  /// يزيد التخطي رقماً لكل ثانية من عمر الهوية التي تحملها النسخة (UUIDv7 يبدأ
  /// بوقت إنشائه): اللاحقة أبعد من السابقة بما مضى بينهما.
  static int _gapAfter(String restoredId) {
    final ms = int.tryParse(
        restoredId.replaceAll('-', '').padRight(12, 'x').substring(0, 12),
        radix: 16);
    if (ms == null) return _gapWithoutIdentity();
    return idGap +
        math.max(0, (DateTime.now().millisecondsSinceEpoch - ms) ~/ 1000);
  }

  static final Expando<Future<HostDataEpoch>> _current = Expando();
  static AppDatabase? _db;

  /// يناديه منشئ `ApiHandler` (كـ`MirrorConsole.configure`).
  static void configure(AppDatabase db) => _db = db;

  /// هوية [db]، وتُنشأ أو تُبدَّل هنا. تُحسب مرة لكل اتصال: الاستعادة تستلزم
  /// إغلاق البرنامج، ففتحُه بعدها اتصال جديد.
  static Future<HostDataEpoch> current(AppDatabase db) {
    final known = _current[db];
    if (known != null) return known;
    final resolving = _resolve(db);
    _current[db] = resolving;
    resolving.then<void>((_) {}, onError: (Object _) => _current[db] = null);
    return resolving;
  }

  /// إقلاع الرئيسي، قبل الخادم والواجهة: بيعٌ من الرئيسي نفسه قبل عودة أول جهاز
  /// كان يأخذ رقم صف فاتورة ضائعة. الفشل لا يمنع الإقلاع؛ يُعاد عند أول طلب.
  static Future<void> resolveAtStart(AppDatabase db) async {
    await advertised(db);
  }

  @visibleForTesting
  static void debugForget(AppDatabase db) => _current[db] = null;

  /// ما يُعلن في `/api/health`. في وضع SQLite البديل (PostgreSQL منقطع)
  /// لا هوية تُعلن ولا تُقارن: ليست بيانات الرئيسي.
  static Future<String?> advertised(AppDatabase db) async {
    if (PostgresConfig.isOfflineFallback) return null;
    try {
      return (await current(db)).id;
    } catch (e, st) {
      await DiagnosticLogger.logError('HOST-EPOCH', 'identity unreadable', e, st);
      return null;
    }
  }

  /// يرفض كتابة وسحب جهاز يعرف هوية أخرى. جهاز بلا الترويسة (إصدار أقدم، هاتف) يمرّ
  /// كما كان.
  static Future<Response> guard(Request request, Handler inner) async {
    final db = _db;
    final known = request.headers[kHostEpochHeader];
    final path = '/${request.url.path}';
    // القراءة لا تُضيّع ولا تكرر، والدخول يحتاجها (المستخدمون وفروعهم)؛ عدا سحب
    // الدلتا، فعلامته على الجهاز تتبع البيانات القديمة.
    if ((request.method == 'GET' && path != '/api/sync/pull') ||
        db == null ||
        known == null ||
        known.isEmpty ||
        const {kHostEpochReviewPath, '/api/sync/heartbeat', '/api/sync/time'}
            .contains(path) ||
        path.startsWith('/api/auth/')) {
      return inner(request);
    }
    final id = await advertised(db);
    if (id == null || id == known) return inner(request);
    return Response(
      kHostDataRestoredStatus,
      body: jsonEncode({
        'error': kHostDataRestoredCode,
        'code': kHostDataRestoredCode,
        'message': tr(
            'استُعيدت نسخة احتياطية على الجهاز الرئيسي. أُوقفت المزامنة على هذا الجهاز حتى يراجعها المدير.'),
        'dataEpoch': id,
      }),
      headers: const {'content-type': 'application/json'},
    );
  }

  static Future<HostDataEpoch> _resolve(AppDatabase db) async {
    final stored = _parse(await db.getSettingValue(kHostDataEpochSettingKey));
    final mark = await _placeOf(db);
    final marker = await _restoreMarker(db);
    if (stored != null && marker == null && _samePlace(stored.mark, mark)) {
      return stored;
    }
    final known = stored != null || marker != null;
    // ن7: على PostgreSQL لا علامة بجانب القاعدة، ونسخة من قبل هذا الإصدار بلا
    // هوية. فقاعدة فيها مستندات تُعامل كمستعادة؛ وفي أول ترقية عادية لا يعرف جهاز
    // هوية بعد، فلا يراجع أحد شيئاً.
    final newest = known || db.isPostgres ? await _newestRow(db) : 0;
    final restored = known || newest > 0;
    final next = HostDataEpoch(
      id: const Uuid().v7(),
      mark: mark,
      dataPoint: restored ? newest : null,
    );
    await db.transaction(() async {
      if (restored) {
        await _skipUsedIds(db,
            stored == null ? _gapWithoutIdentity() : _gapAfter(stored.id));
      }
      await db.setSetting(kHostDataEpochSettingKey, next._encode());
    });
    if (marker != null) await marker.delete();
    if (restored) {
      await DiagnosticLogger.log(
          'HOST-EPOCH',
          '${known ? 'restored data' : 'data without identity'}: '
              '${stored?.id ?? '-'} -> ${next.id} '
              'dataPoint=${next.dataPoint}');
    }
    return next;
  }

  String _encode() =>
      jsonEncode({'id': id, 'mark': mark, 'dataPoint': ?dataPoint});

  static HostDataEpoch? _parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return HostDataEpoch(
          id: m['id'] as String,
          mark: m['mark'] as String? ?? '',
          dataPoint: m['dataPoint'] as int?);
    } catch (_) {
      return null; // صف تالف: هوية جديدة، والأجهزة تراجع
    }
  }

  static Future<String> _placeOf(AppDatabase db) async {
    if (!db.isPostgres) return '';
    var server = '';
    try {
      server = '${(await db.customSelect('SELECT system_identifier::text AS s '
              'FROM pg_control_system()').getSingle()).data['s']}';
    } catch (_) {
      // المستخدم بلا صلاحية الدالة: يكفي رقم القاعدة والجدول.
    }
    final here = await db.customSelect("SELECT (SELECT oid::text FROM "
        "pg_database WHERE datname = current_database()) || ':' || "
        "('sales_invoices'::regclass::oid)::text AS p").getSingle();
    return '$server/${here.data['p']}';
  }

  /// رقم الخادم يُقارن حين عُرف في المرتين فقط.
  static bool _samePlace(String a, String b) {
    if (a.isEmpty || b.isEmpty) return a == b;
    final x = a.split('/'), y = b.split('/');
    return x.last == y.last &&
        (x.first.isEmpty || y.first.isEmpty || x.first == y.first);
  }

  static Future<File?> _restoreMarker(AppDatabase db) async {
    if (db.isPostgres) return null;
    final main = (await db.customSelect('PRAGMA database_list').get())
        .where((r) => r.data['name'] == 'main')
        .firstOrNull;
    final path = main?.data['file'] as String? ?? '';
    if (path.isEmpty) return null;
    final marker = File('$path${PendingRestore.restoredMarkSuffix}');
    return await marker.exists() ? marker : null;
  }

  /// أوقات إدراج فقط: الإقلاع بعد الاستعادة قد يعدّل صفوفاً قديمة.
  static Future<int> _newestRow(AppDatabase db) async {
    var newest = 0;
    for (final table in const [
      'sales_invoices',
      'journal_entries',
      'stock_movements',
    ]) {
      try {
        final r = await db
            .customSelect('SELECT MAX(created_at) AS t FROM $table')
            .getSingle();
        final t = r.data['t'];
        final s = t is num ? t.toInt() : 0;
        if (s > newest) newest = s;
      } catch (e) {
        await DiagnosticLogger.log('HOST-EPOCH', 'newest row of $table: $e');
      }
    }
    return newest;
  }

  static Future<void> _skipUsedIds(AppDatabase db, int gap) async {
    if (db.isPostgres) {
      await db.customSelect(
        "SELECT setval((quote_ident(schemaname) || '.' || "
        'quote_ident(sequencename))::regclass, '
        'COALESCE(last_value, 0) + $gap) AS v FROM pg_sequences '
        "WHERE schemaname = 'public' AND COALESCE(last_value, 0) + $gap < "
        'LEAST(max_value, $_hostIdCeiling)',
      ).get();
      return;
    }
    await db.customUpdate(
      'UPDATE sqlite_sequence SET seq = seq + ? WHERE seq + ? < ?',
      variables: [
        Variable.withInt(gap),
        Variable.withInt(gap),
        Variable.withInt(_hostIdCeiling),
      ],
    );
  }
}
