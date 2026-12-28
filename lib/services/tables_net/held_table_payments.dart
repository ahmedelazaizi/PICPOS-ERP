// «دفعةٌ معلّقة» على طلب: من حجزها ومتى، وحسمُها بيد مسؤول.
//
// حجزٌ أطفئ جهازُه بينه وبين فاتورته لا يعرفه أحدٌ بعد إعادة التشغيل، وتحته كلُّ
// أمرٍ على الطاولة مرفوض. لا يُحرَّر بالوقت: إنسانٌ يحسمه، بصلاحيةٍ وسطرٍ في
// السجلّ. وتحريرُه آمن: الفاتورةُ تثبّت حجزَها في معاملتها، فحجزٌ معلّقٌ لا فاتورةَ
// له، وفاتورةٌ تصل بعد تحريره تُرفض.
//
// يعمل على كلّ جهاز: الفرعي يسأل الرئيسي ويرسل إليه، والرئيسي والمستقلّ على
// قاعدتهما.
import 'package:drift/drift.dart';

import '../../data/database/database.dart';
import '../table_session_service.dart';
import 'branch_table_gateway.dart';
import 'table_payment_commands.dart';
import 'table_views.dart';
import 'table_wire.dart';

class HeldTablePayments {
  HeldTablePayments(this._db)
      : _gateway = BranchTableGateway(_db),
        _here = TablePaymentCommands(_db);

  final AppDatabase _db;
  final BranchTableGateway _gateway;
  final TablePaymentApi _here;

  static bool get _remote => BranchTableGateway.isBranch;

  /// الحجوزُ المعلّقةُ على الطلب كما هي **على الرئيسي** الآن؛ فارغةٌ إن حُسمت.
  ///
  /// عدّةُ عناصرَ تعني حصصَ فاتورةٍ واحدة، وتُحسم معاً بنداءٍ واحد.
  Future<List<TablePaymentState>> on(int orderId) async {
    final remote = _remote;
    // قد يكون حُجز أو حُسم من جهازٍ آخر ولم تصل نسختُه إلى هنا.
    if (remote) await _gateway.refresh();
    final held = <TablePaymentState>[];
    for (final gid in await _pendingGids(orderId, remote)) {
      final state = await (remote
          ? _gateway.payments.status(_gateway.actor, gid)
          : _here.status(_gateway.actor, gid));
      if (state.status == TablePaymentStatus.pending) held.add(state);
    }
    return held;
  }

  /// يحرّر حجوزَ الطلب المعلّقة فيعود مبلغُها إلى المتبقّي.
  ///
  /// يرمي [TableApiException]: `permission_denied`، و`table_payment_already_settled`
  /// إن صدرت فاتورتُها، و`table_transition_rejected` إن وُجدت فاتورةٌ بمبلغها لم
  /// تُربط ([TablePaymentState.unlinkedInvoiceGid]): تُربط بـ[link].
  Future<void> release({
    required int orderId,
    required String reason,
    required int userId,
    required String userName,
  }) =>
      _resolve(orderId, userId, userName, reason: reason);

  /// يثبّت حجوزَ الطلب المعلّقة على فاتورتها [invoiceGlobalId].
  Future<void> link({
    required int orderId,
    required String invoiceGlobalId,
    required int userId,
    required String userName,
  }) =>
      _resolve(orderId, userId, userName,
          reason: 'ربطٌ بفاتورتها', invoiceGlobalId: invoiceGlobalId);

  Future<void> _resolve(int orderId, int userId, String userName,
      {required String reason, String? invoiceGlobalId}) async {
    final remote = _remote;
    final gid = (await _pendingGids(orderId, remote)).firstOrNull;
    if (gid == null) throw TableApiException(TableErrorCode.paymentNotReserved);
    final command = ResolvePaymentCommand(
      idempotencyKey: newTableCommandKey(),
      paymentGid: gid,
      reason: reason,
      invoiceGlobalId: invoiceGlobalId,
    );
    if (remote) {
      await _gateway.run(
          () => _gateway.payments.resolve(_gateway.actor, command),
          (result) => [?result.order]);
      return;
    }
    await _requirePermission(userId);
    await _here.resolve(
        TableActor(
            userId: userId, userName: userName, origin: TableOrigin.host),
        command);
  }

  /// على الفرعي يفحصها المسارُ على الرئيسي؛ وهنا لا مسارَ بين الشاشة والقاعدة.
  Future<void> _requirePermission(int userId) async {
    final code = TableOp.resolvePayment.permission;
    try {
      await _db.permissionEnforcer.requireCode(
          userId: userId, code: code, what: 'تحرير دفعة معلّقة');
    } on PermissionDeniedException {
      throw TableApiException(TableErrorCode.permissionDenied,
          permission: code);
    }
  }

  Future<List<String>> _pendingGids(int orderId, bool remote) async {
    // حجزٌ من إصدارٍ أقدم قد يكون بلا معرّفٍ عامّ: قراءةُ العرض تختمه.
    if (!remote) {
      await TableViewLoader(_db, TableSessionService(_db)).orders([orderId]);
    }
    return [
      for (final p in await (_db.select(_db.tableOrderPayments)
            ..where((p) =>
                p.tableOrderId.equals(orderId) & p.status.equals('pending'))
            ..orderBy([(p) => OrderingTerm.asc(p.id)]))
          .get())
        ?p.globalId,
    ];
  }
}
