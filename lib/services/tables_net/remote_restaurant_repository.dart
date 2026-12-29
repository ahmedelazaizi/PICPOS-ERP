// مستودعُ المطعم على كلّ جهاز: الكتابةُ على الفرعي أمرٌ إلى الرئيسي، والقراءةُ من
// النسخة المحلية. الرئيسي والمستقلّ كما كانا (`super`).
import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/database/sync_interceptor.dart';
import '../../data/repositories/restaurant_repository_impl.dart';
import '../../domain/models/table_status.dart';
import '../table_session_service.dart';
import 'branch_table_gateway.dart';
import 'remote_table_session_service.dart';
import 'table_wire.dart';

class RemoteRestaurantRepository extends RestaurantRepositoryImpl {
  // ignore: use_super_parameters
  RemoteRestaurantRepository(AppDatabase db)
      : _db = db,
        _gateway = BranchTableGateway(db),
        _session = RemoteTableSessionService(db),
        super(db);

  final AppDatabase _db;
  final BranchTableGateway _gateway;
  final TableSessionService _session;

  bool get _remote => BranchTableGateway.isBranch;
  int? get _userId => SyncInterceptor.currentUserId;

  /// طاولةٌ تُنشأ أو تُعدَّل هنا لا تصل الرئيسي، فلا يُفتح عليها طلب.
  static Never _hostOnly() => throw TableTransitionException(
      tr('إضافة الطاولات وتعديلها من الجهاز الرئيسي فقط.'));

  @override
  Future<int> createTable({
    required String name,
    required int capacity,
    required int sectionId,
  }) async =>
      _remote
          ? _hostOnly()
          : super.createTable(
              name: name, capacity: capacity, sectionId: sectionId);

  @override
  Future<bool> updateTable({
    required int id,
    required String name,
    required int capacity,
    required int sectionId,
  }) async =>
      _remote
          ? _hostOnly()
          : super.updateTable(
              id: id, name: name, capacity: capacity, sectionId: sectionId);

  @override
  Future<void> deleteTable(int id) async =>
      _remote ? _hostOnly() : super.deleteTable(id);

  @override
  Future<void> updateTablePosition(int id, double x, double y) async =>
      _remote ? _hostOnly() : super.updateTablePosition(id, x, y);

  /// الشاشاتُ تنادي هذه بثلاثة معانٍ: الخروجُ بسلّةٍ فارغة (`available` وعلى
  /// الطاولة طلب) يصير `discardEmptyOrder`؛ و`occupied` بعد إرسال السلّة كتبها
  /// أمرُ السلّة؛ وما عداهما تغييرُ حالةٍ صريح.
  @override
  Future<void> updateTableStatus(int id, String status) async {
    if (!_remote) return super.updateTableStatus(id, status);
    final order = await _db.getActiveOrderForTable(id);
    if (order != null) {
      if (status == TableStatus.available) await clearTableOrderItems(order.id);
      return;
    }
    final table = await (_db.select(_db.restaurantTables)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    if (table.status == status) return;
    await _session.setTableStatus(
        tableId: id, status: status, userId: _userId, userName: '');
  }

  /// على الرئيسي يمسح البنودَ ويلغي الطلبَ ويحرّر الطاولةَ معاً، ويرفض إن وصل
  /// المطبخَ منه شيء.
  @override
  Future<void> clearTableOrderItems(int orderId) async {
    if (!_remote) {
      // صدرت فاتورةٌ بأصنافه: مسحُها يترك مالاً بلا أصنافٍ على طاولةٍ «متاحة».
      final order = await (_db.select(_db.tableOrders)
            ..where((o) => o.id.equals(orderId)))
          .getSingle();
      if (order.paidAmount > 0) {
        throw TableTransitionException(tr('لا يُمسح طلب دُفع منه شيء.'));
      }
      return super.clearTableOrderItems(orderId);
    }
    final command = DiscardEmptyOrderCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
    );
    await _gateway.command(
        () => _gateway.commands.discardEmptyOrder(_gateway.actor, command));
  }

  @override
  Future<int> createTableOrder(int tableId,
          {int? userId, double taxRate = 0}) =>
      _remote
          ? _session.openTable(
              tableId: tableId,
              guestCount: 1,
              userId: userId ?? _userId,
              userName: '',
              waiterId: userId,
              taxRate: taxRate,
            )
          : super.createTableOrder(tableId, userId: userId, taxRate: taxRate);

  @override
  Future<void> transferTableOrder(int sourceTableId, int targetTableId) =>
      _remote
          ? _session.transferOrder(
              fromTableId: sourceTableId,
              toTableId: targetTableId,
              userId: _userId,
              userName: '',
            )
          : super.transferTableOrder(sourceTableId, targetTableId);

  @override
  Future<void> partialTransferTableOrder({
    required int sourceTableId,
    required int targetTableId,
    required Map<int, double> itemQuantities,
  }) =>
      _remote
          ? _session.partialTransferOrder(
              fromTableId: sourceTableId,
              toTableId: targetTableId,
              itemQuantities: itemQuantities,
              userId: _userId,
              userName: '',
            )
          : super.partialTransferTableOrder(
              sourceTableId: sourceTableId,
              targetTableId: targetTableId,
              itemQuantities: itemQuantities,
            );

  @override
  Future<void> mergeTableOrders(int sourceTableId, int targetTableId) async =>
      _remote
          ? await _session.mergeOrders(
              sourceTableId: sourceTableId,
              targetTableId: targetTableId,
              userId: _userId,
              userName: '',
            )
          : await super.mergeTableOrders(sourceTableId, targetTableId);

  /// السلّةُ على الفرعي حالةٌ كاملةٌ بأمرٍ واحد: `submitCart`.
  @override
  Future<void> addOrUpdateTableOrderItem({
    required int orderId,
    required int productId,
    required double quantity,
    required double unitPrice,
    double taxRate = 0,
  }) async =>
      _remote
          ? throw UnsupportedError(
              'use tableKitchenDispatchProvider.submitCart on a branch')
          : await super.addOrUpdateTableOrderItem(
              orderId: orderId,
              productId: productId,
              quantity: quantity,
              unitPrice: unitPrice,
              taxRate: taxRate,
            );
}
