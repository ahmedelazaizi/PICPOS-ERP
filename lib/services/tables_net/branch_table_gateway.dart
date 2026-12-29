// ما تشترك فيه الخدماتُ البعيدة على الفرعي: المعرّفُ المحلّي ← العامّ، وإرسالُ
// الأمر مع إعادته بمفتاحه، ثم تحديثُ النسخة المحلية.
import 'package:drift/drift.dart';

import '../../data/database/database.dart';
import '../../data/database/sync_interceptor.dart';
import 'remote_table_apis.dart';
import 'table_replica_sync.dart';
import 'table_wire.dart';

class BranchTableGateway {
  BranchTableGateway(this._db) : _replica = TableReplicaSync(_db);

  final AppDatabase _db;
  final TableReplicaSync _replica;

  final TableCommandsApi commands = const RemoteTableCommands();
  final TablePaymentApi payments = const RemoteTablePayments();
  final TableKitchenApi kitchen = const RemoteTableKitchen();

  /// يُسأل عند **كلِّ نداء** لا عند بناء المزوّد: الوضعُ يتبدّل والتطبيقُ يعمل،
  /// ومزوّدٌ بُني قبل ربط الجهاز كان سيبقى يكتب محلياً بصمت.
  static bool get isBranch => SyncInterceptor.isClientMode;

  TableActor get actor => branchTableActor();

  Future<String> tableGid(int id) => _gid('restaurant_tables', id);
  Future<String> orderGid(int id) => _gid('table_orders', id);
  Future<String> itemGid(int id) => _gid('table_order_items', id);
  Future<String> paymentGid(int id) => _gid('table_order_payments', id);
  Future<String> workOrderGid(int id) => _gid('work_orders', id);
  Future<String> invoiceGid(int id) => _gid('sales_invoices', id);
  Future<String> partyGid(int id) => _gid('parties', id);
  Future<String> bookingGid(int id) => _gid('table_bookings', id);

  Future<String> liveOrderGidOn(int tableId) async {
    final order = await _db.getActiveOrderForTable(tableId);
    if (order == null) throw TableApiException(TableErrorCode.notFound);
    return orderGid(order.id);
  }

  /// صفٌّ بلا معرّفٍ عامّ لا يعرفه الرئيسي (طلبٌ محلّيٌّ من إصدارٍ أقدم).
  Future<String> _gid(String table, int id) async {
    final row = await _db.customSelect(
      'SELECT global_id FROM $table WHERE id = ?',
      variables: [Variable.withInt(id)],
    ).getSingleOrNull();
    final gid = row?.read<String?>('global_id');
    if (gid == null || gid.isEmpty) {
      throw TableApiException(TableErrorCode.notFound);
    }
    return gid;
  }

  /// معرّفُ الصنف على الرئيسي (يختلف لصنفٍ أنشأه هذا الجهازُ وهو منقطع).
  Future<int> hostProductId(int localId) async {
    final row = await _db.customSelect(
      'SELECT remote_id FROM remote_id_mappings '
      "WHERE table_name = 'products' AND local_id = ? LIMIT 1",
      variables: [Variable.withInt(localId)],
    ).getSingleOrNull();
    return row?.read<int?>('remote_id') ?? localId;
  }

  /// أمرُ طاولة: يُرسَل ثم تُحدَّث النسخةُ المحلية من نتيجته.
  Future<TableCommandResult> command(
          Future<TableCommandResult> Function() send) =>
      run(send, (result) => result.orders);

  /// [ordersOf] عروضُ الطلبات في النتيجة، يُشذَّب منها.
  Future<T> run<T>(Future<T> Function() send,
          Iterable<TableOrderView> Function(T result) ordersOf) =>
      TableReplicaSync.whileCommanding(() async {
        final before = await _replica.rows();
        final T result;
        try {
          result = await resendUntilAnswered(send);
        } on TableApiException catch (e) {
          // رُفض لأن الحالةَ على الرئيسي غيرُ ما يعرضه هذا الجهاز.
          if (e.code.status == 409 || e.code.status == 404) await refresh();
          rethrow;
        }
        await _replica.pull();
        await _replica.prune(before, ordersOf(result));
        return result;
      });

  Future<void> refresh() => _replica.refresh();
}
