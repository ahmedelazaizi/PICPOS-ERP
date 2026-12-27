// مستودعُ المطبخ على كلّ جهاز: حالةُ التذكرة على الفرعي أمرٌ إلى الرئيسي، والقراءةُ
// من النسخة المحلية. الرئيسي والمستقلّ كما كانا (`super`).
import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/repositories/kitchen_repository_impl.dart';
import '../table_session_service.dart' show TableTransitionException;
import 'branch_table_gateway.dart';
import 'table_wire.dart';

class RemoteKitchenRepository extends KitchenRepositoryImpl {
  // ignore: use_super_parameters
  RemoteKitchenRepository(AppDatabase db)
      : _gateway = BranchTableGateway(db),
        super(db);

  final BranchTableGateway _gateway;

  bool get _remote => BranchTableGateway.isBranch;

  @override
  Future<void> updateWorkOrderStatus(int orderId, String newStatus) async {
    if (!_remote) return super.updateWorkOrderStatus(orderId, newStatus);
    final command = SetWorkOrderStatusCommand(
      idempotencyKey: newTableCommandKey(),
      workOrderGid: await _gateway.workOrderGid(orderId),
      status: newStatus,
    );
    await _gateway.run(
        () => _gateway.kitchen.setStatus(_gateway.actor, command),
        (_) => const []);
  }

  // ── التذاكرُ ينشئها الرئيسي ويطبعها داخل أمر السلّة ───────────────────────

  static Never _madeByHost() => throw TableTransitionException(tr(
      'تذاكر المطبخ ينشئها الجهاز الرئيسي. أرسل الطلب من شاشة الطاولة.'));

  @override
  Future<String> generateWorkOrderNumber() async =>
      _remote ? _madeByHost() : super.generateWorkOrderNumber();

  @override
  Future<int> createWorkOrder({
    required String orderNumber,
    required List<WorkOrderItemData> items,
    String station = 'kitchen',
    String priority = 'normal',
    int? tableOrderId,
    int? invoiceId,
    String? customerName,
    String? notes,
    int? createdBy,
  }) async =>
      _remote
          ? _madeByHost()
          : super.createWorkOrder(
              orderNumber: orderNumber,
              items: items,
              station: station,
              priority: priority,
              tableOrderId: tableOrderId,
              invoiceId: invoiceId,
              customerName: customerName,
              notes: notes,
              createdBy: createdBy,
            );

  // ── لا أمرَ في العقد لحالة صنفٍ واحد ──────────────────────────────────────

  static Never _wholeTicketOnly() => throw TableTransitionException(tr(
      'تعليم صنف واحد متاح على الجهاز الرئيسي فقط. غيّر حالة التذكرة كلها.'));

  @override
  Future<void> markItemReady(int itemId) async =>
      _remote ? _wholeTicketOnly() : super.markItemReady(itemId);

  @override
  Future<void> startPreparing(int itemId, {int? assignedTo}) async => _remote
      ? _wholeTicketOnly()
      : super.startPreparing(itemId, assignedTo: assignedTo);
}
