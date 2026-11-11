// T2: the DESKTOP view of counts submitted from the warehouse phones. Built on
// the same WhCountService the phone API uses (state machine, recount, approval
// via finalizeCycleCountTask) — no accounting is duplicated here. Approval
// itself stays `CycleCountRepositoryImpl.finalizeCycleCountTask` →
// `WhCountService.approveFromDesk`.
import '../../../core/permissions/warehouse_permission_codes.dart';
import '../../../data/database/database.dart';
import '../../../domain/models/phone_count_models.dart';
import 'wh_count_service.dart';
import 'wh_doc_store.dart';
import 'wh_http.dart' show WhError;

class WhCountDesk {
  WhCountDesk(this.db) : store = WhDocStore(db) {
    counts = WhCountService(db, store);
  }
  final AppDatabase db;
  final WhDocStore store;
  late final WhCountService counts;

  Future<void> _requireApprover(int userId) async {
    if (!await db.userHasPermission(userId, WarehousePermissionCodes.stockAdjustApprove)) {
      throw WhError('permission_denied', 403);
    }
  }

  /// Tasks with at least one SUBMITTED phone pass, newest first.
  Future<List<PhoneCountSummary>> pending(int userId) async {
    await _requireApprover(userId);
    final docs = await store.list(kind: 'count_submission', states: ['submitted'], refType: 'cycle_count_task', limit: 500);
    final taskIds = <int>{for (final d in docs) if (int.tryParse(d.refId ?? '') != null) int.parse(d.refId!)};
    final out = <PhoneCountSummary>[];
    for (final id in taskIds) {
      final s = await counts.state('$id');
      if (s.submitted.isEmpty || s.task.status == 'completed') continue;
      out.add((await _review(s)).summary);
    }
    out.sort((a, b) => (b.submittedAt ?? b.taskDate).compareTo(a.submittedAt ?? a.taskDate));
    return out;
  }

  Future<int> pendingCount(int userId) async => (await pending(userId)).length;

  Future<PhoneCountReview> review(int userId, int taskId) async {
    await _requireApprover(userId);
    final s = await counts.state('$taskId');
    // WH-009: whoever counted (or started to) never reads the system numbers.
    if (await counts.countedBy(userId, s)) throw WhError('self_approval', 403);
    return _review(s);
  }

  Future<PhoneCountReview> _review(WhCountTaskState s) async {
    final m = await counts.managerReview(s);
    final items = await db.getCycleCountItems(s.task.id);
    final products = await db.getProductsByIds([for (final i in items) i.productId]);
    final rows = (m['items'] as List).cast<Map<String, Object?>>();
    final lines = <PhoneCountLine>[
      for (final r in rows)
        PhoneCountLine(
          productId: r['productId'] as int,
          name: '${r['name'] ?? ''}',
          expected: double.parse('${r['expected']}'),
          counted: r['counted'] == null ? null : double.parse('${r['counted']}'),
          unitCost: products[r['productId'] as int]?.costPrice ?? 0,
          movementsSinceCount: (r['movementsSinceCount'] as num?)?.toInt() ?? 0,
        ),
    ];
    var qty = 0.0, value = 0.0, absValue = 0.0;
    for (final l in lines) {
      final v = l.variance;
      if (v == null) continue;
      qty += v;
      value += v * l.unitCost;
      absValue += (v * l.unitCost).abs();
    }
    final wh = await db.getWarehouseById(s.warehouseId);
    final names = <String>[];
    for (final uid in s.counters) {
      final u = await db.getUserByIdRaw(uid);
      names.add(u?.displayName ?? '#$uid');
    }
    return PhoneCountReview(
      PhoneCountSummary(
        taskId: s.task.id,
        ref: s.ref,
        warehouseId: s.warehouseId,
        warehouseName: wh?.name ?? '#${s.warehouseId}',
        taskDate: s.task.taskDate,
        submittedAt: s.submitted.isEmpty ? null : s.submitted.last.createdAt,
        counterNames: names,
        passes: s.submitted.length,
        lineCount: lines.length,
        varianceQty: qty,
        varianceValue: value,
        absVarianceValue: absValue,
        recountNeeded: s.recountNeeded,
        readyForApproval: s.readyForApproval,
      ),
      lines,
    );
  }

  /// Sends every submitted pass back to the counters (whole task).
  Future<int> recount(int userId, int taskId, {String? reason}) async {
    await _requireApprover(userId);
    final s = await counts.state('$taskId');
    if (await counts.countedBy(userId, s)) throw WhError('self_approval', 403);
    return counts.recount(s, userId, reason: reason);
  }
}
