// نسخةُ الطاولات على الجهاز الفرعي: للقراءة فقط، يكتبها السحبُ وحدَه.
//
// السحبُ ينقل الإضافةَ والتعديل، والرئيسي **يحذف فعلياً** بنداً نقص من الطلب
// وحجزاً حُرِّر؛ فتبقى هنا صفوفٌ ميتةٌ تفسد الإجماليّ. لذلك يُشذَّب ما غاب عن عرض
// الطلب على الرئيسي (`TableOrderView`: قوائمُه حصرية).
import 'dart:async';

import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';
import '../../data/database/sync_interceptor.dart';
import '../../domain/models/table_status.dart';
import '../delta_pull_service.dart';
import '../sync_event_bus.dart';
import '../write_router.dart';
import 'remote_table_apis.dart';
import 'table_wire.dart';

/// بندٌ أو دفعةٌ على طلبٍ حيٍّ في النسخة المحلية.
typedef ReplicaRow = ({String orderGid, String gid});

/// الفاعلُ كما تطلبه واجهاتُ العقد على الفرعي؛ لا يسافر على السلك.
TableActor branchTableActor() => TableActor(
      userId: SyncInterceptor.currentUserId ?? 0,
      userName: '',
      origin: TableOrigin.branch,
    );

class TableReplicaSync {
  TableReplicaSync(this._db,
      {TableCommandsApi commands = const RemoteTableCommands()})
      : _commands = commands;

  final AppDatabase _db;
  final TableCommandsApi _commands;

  /// جداولُ الطاولات بترتيب مفاتيحها، ومعها الفواتير: دفعةٌ مثبَّتةٌ تشير إلى
  /// فاتورتها، وتُسقَط إن سُحبت قبلها.
  static const List<String> _pullOrder = [
    'restaurant_tables',
    'table_orders',
    'work_orders',
    'table_order_items',
    'sales_invoices',
    'table_order_payments',
    'work_order_items',
    'table_bookings',
  ];

  Future<void> pull() async {
    if (WriteRouter.isWebClient) return; // يقرأ قاعدةَ الرئيسي مباشرةً
    await DeltaPullService.instance.pullMultiple(_pullOrder);
  }

  /// الفواتيرُ وأسطرُها: منها يُعرَف ما لم يُفوتَر من طلبٍ دُفع منه جزء.
  static Future<void> pullBilledLines() async {
    if (WriteRouter.isWebClient) return;
    await DeltaPullService.instance
        .pullMultiple(const ['sales_invoices', 'sales_invoice_items']);
  }

  /// سحبٌ ثم تشذيبٌ من اللقطة الحيّة. لا يرمي: النسخةُ تلحق عند السحب التالي.
  Future<void> refresh() => whileCommanding(() async {
        await pull();
        await pruneFromLive();
      });

  Future<void> pruneFromLive() async {
    if (WriteRouter.isWebClient || SyncInterceptor.isMirrorMode) return;
    try {
      // تُقرأ قبل اللقطة: صفٌّ يصل بعدها ليس ميتاً وإن غاب عنها.
      final before = await rows();
      final snapshot = await _commands.live(branchTableActor(),
          alsoOrderGids: {for (final r in before) r.orderGid}.toList());
      await prune(before, snapshot.orders);
    } catch (e) {
      await DiagnosticLogger.log('TABLE-REPLICA', 'prune skipped: $e');
    }
  }

  /// بنودُ الطلبات الحيّة هنا ودفعاتُها الآن.
  Future<Set<ReplicaRow>> rows() async {
    final live = kLiveTableOrderStatuses.map((s) => "'$s'").join(', ');
    return {
      for (final table in const ['table_order_items', 'table_order_payments'])
        for (final r in await _db
            .customSelect('SELECT o.global_id AS order_gid, r.global_id AS gid '
                'FROM $table r JOIN table_orders o ON o.id = r.table_order_id '
                'WHERE o.status IN ($live) AND o.global_id IS NOT NULL '
                'AND r.global_id IS NOT NULL')
            .get())
          (
            orderGid: r.read<String>('order_gid'),
            gid: r.read<String>('gid'),
          ),
    };
  }

  /// يحذف من [before] ما لم يعد على طلبه في [orders].
  ///
  /// [before] تُقرأ **قبل** أن يُنتج الرئيسي [orders]. وبندٌ انتقل إلى طلبٍ آخر
  /// حيٌّ هناك، فيحدّثه السحبُ ولا يُحذف.
  Future<void> prune(
      Set<ReplicaRow> before, Iterable<TableOrderView> orders) async {
    final covered = {for (final o in orders) o.gid};
    final alive = {
      for (final o in orders) ...[
        for (final i in o.items) i.gid,
        for (final p in o.payments) p.paymentGid,
      ],
    };
    final dead = [
      for (final r in before)
        if (covered.contains(r.orderGid) && !alive.contains(r.gid)) r.gid,
    ];
    if (dead.isEmpty || WriteRouter.isWebClient) return;
    await _db.transaction(() async {
      await (_db.delete(_db.tableOrderItems)
            ..where((i) => i.globalId.isIn(dead)))
          .go();
      await (_db.delete(_db.tableOrderPayments)
            ..where((p) => p.globalId.isIn(dead)))
          .go();
    });
  }

  // ── التشذيبُ بعد أيّ سحب ──────────────────────────────────────────────────

  static StreamSubscription<SyncEvent>? _events;
  static TableReplicaSync? _attached;
  static Timer? _pending;
  static int _commanding = 0;

  /// يربط التشذيبَ بسحوبات الجهاز (البثّ، والاستطلاع، وإعادة الاتصال). كلُّ حذفٍ
  /// على الرئيسي يعدّل صفَّ الطلب معه، فوصولُ `table_orders` هو الإشارة.
  static void attach(AppDatabase db) {
    _attached = TableReplicaSync(db);
    _events ??= SyncEventBus.instance.stream.listen((event) {
      if (event is! SyncTablePulled ||
          event.table != 'table_orders' ||
          !SyncInterceptor.isClientMode) {
        return;
      }
      _schedule();
    });
  }

  static void _schedule() {
    _pending?.cancel();
    _pending = Timer(
        const Duration(milliseconds: 300),
        () => _commanding > 0
            ? _schedule()
            : unawaited(_attached!.pruneFromLive()));
  }

  /// أمرٌ جارٍ يسحب ويشذّب بنفسه؛ والتشذيبُ العامّ ينتظره ولا يزاحمه على الشبكة.
  static Future<T> whileCommanding<T>(Future<T> Function() body) async {
    _commanding++;
    try {
      return await body();
    } finally {
      _commanding--;
    }
  }
}
