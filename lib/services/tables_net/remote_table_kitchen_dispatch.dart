// السلّةُ والمطبخُ من شاشة الطاولة، على كلّ جهاز.
//
// [submitCart] أمرٌ واحد: يطابق الطلبَ بالسلّة، وإن طُلب ينشئ التذاكرَ ويطبعها على
// الرئيسي ويعيد نتيجةَ كلِّ تذكرة. على الفرعي يُرسَل؛ وعلى الرئيسي والمستقلّ ينفّذه
// `TableKitchenCommands` في مكانه.
import '../../data/database/database.dart';
import '../table_kitchen_dispatch.dart';
import 'branch_table_gateway.dart';
import 'table_kitchen_commands.dart';
import 'table_wire.dart';

class RemoteTableKitchenDispatch extends TableKitchenDispatch {
  // ignore: use_super_parameters
  RemoteTableKitchenDispatch(AppDatabase db,
      {Future<void> Function(int orderId)? resolveLeftOvers})
      : _db = db,
        _resolveLeftOvers = resolveLeftOvers,
        _gateway = BranchTableGateway(db),
        _here = TableKitchenCommands(db),
        super(db);

  final AppDatabase _db;
  final BranchTableGateway _gateway;
  final TableKitchenApi _here;

  /// `TableSessionService.resolveLeftOvers`: الحجوزُ عند خدمة الجلسة وحدَها.
  final Future<void> Function(int orderId)? _resolveLeftOvers;

  bool get _remote => BranchTableGateway.isBranch;

  /// `طلب ← (صنف ← كمّية)` كما حُمِّلت السلّةُ منه.
  final Map<int, Map<int, double>> _loaded = {};

  /// تُنادى حين تُملأ السلّةُ من الطلب. السلّةُ حالةٌ كاملة، فسلّةٌ حُمِّلت قبل أن
  /// يضيف جهازٌ آخر صنفاً كانت ستحذفه؛ وبهذا الأساس يرفضها الرئيسي
  /// (`table_order_changed`).
  void cartLoaded(int orderId, List<TableOrderItem> items) =>
      _loaded[orderId] = _sum([
        for (final i in items) (i.productId, i.quantity),
      ]);

  static Map<int, double> _sum(Iterable<(int, double)> lines) {
    final out = <int, double>{};
    for (final (id, quantity) in lines) {
      out[id] = (out[id] ?? 0) + quantity;
    }
    return out;
  }

  /// أوّلُ خطوةٍ في التحصيل، وطلبٌ عليه حجزٌ يرفض السلّة: دفعةٌ تركها انقطاعٌ على
  /// هذا الجهاز تُحسَم قبلها، وإلا وقف التحصيلُ هنا ولم يبلغ حسمَها أبداً.
  @override
  Future<void> syncOrderToCart(int orderId, List<KitchenCartLine> cart) async {
    final remote = _remote;
    await _resolveLeftOvers?.call(orderId);
    if (!remote) return super.syncOrderToCart(orderId, cart);
    await submitCart(
      orderId: orderId,
      lines: cart,
      sendToKitchen: false,
      userId: _gateway.actor.userId,
      userName: _gateway.actor.userName,
    );
  }

  /// `result.allPrinted == false` ⇒ تحذيرٌ وزرُّ إعادة طباعة ([reprint])، لا «تم».
  /// [userId] و[userName] لسجلّ الرئيسي حين يعمل عليه الكاشيرُ نفسُه؛ وأمرُ الفرعي
  /// يُنسَب إلى جلسته.
  Future<TableCartResult> submitCart({
    required int orderId,
    required List<KitchenCartLine> lines,
    required bool sendToKitchen,
    String? orderType,
    String? orderNote,
    required int userId,
    required String userName,
  }) async {
    final base = _loaded[orderId] ??
        _sum([
          for (final i in await _db.getTableOrderItems(orderId))
            (i.productId, i.quantity),
        ]);
    final gids = await _productGids({for (final l in lines) l.productId});
    final command = SubmitTableCartCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
      base: {
        for (final e in base.entries) await _hostId(e.key): e.value,
      },
      lines: [
        for (final l in lines)
          TableCartLine(
            productId: await _hostId(l.productId),
            productGid: gids[l.productId],
            productName: l.productName,
            quantity: l.quantity,
            unitPrice: l.unitPrice,
            taxRate: l.taxRate,
            note: l.note,
          ),
      ],
      sendToKitchen: sendToKitchen,
      orderType: orderType,
      orderNote: orderNote,
    );
    final result = _remote
        ? await _gateway.run(
            () => _gateway.kitchen.submitCart(_gateway.actor, command),
            (r) => [r.order])
        : await _here.submitCart(_hostActor(userId, userName), command);
    _loaded[orderId] = _sum([for (final l in lines) (l.productId, l.quantity)]);
    return result;
  }

  Future<KitchenTicketResult> reprint(String workOrderGid,
      {required int userId, required String userName}) async {
    final command = ReprintWorkOrderCommand(
        idempotencyKey: newTableCommandKey(), workOrderGid: workOrderGid);
    return _remote
        ? _gateway.run(() => _gateway.kitchen.reprint(_gateway.actor, command),
            (_) => const [])
        : _here.reprint(_hostActor(userId, userName), command);
  }

  static TableActor _hostActor(int userId, String userName) => TableActor(
      userId: userId, userName: userName, origin: TableOrigin.host);

  Future<int> _hostId(int localId) async =>
      _remote ? await _gateway.hostProductId(localId) : localId;

  Future<Map<int, String>> _productGids(Set<int> ids) async => {
        for (final p in await (_db.select(_db.products)
              ..where((p) => p.id.isIn(ids)))
            .get())
          p.id: ?p.globalId,
      };
}
