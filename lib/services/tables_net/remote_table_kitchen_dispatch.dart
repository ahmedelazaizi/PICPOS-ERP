// السلّةُ والمطبخُ من شاشة الطاولة، على كلّ جهاز.
//
// [submitCart] أمرٌ واحد: يطابق الطلبَ بالسلّة، وإن طُلب ينشئ التذاكرَ ويطبعها على
// الرئيسي ويعيد نتيجةَ كلِّ تذكرة. على الفرعي يُرسَل؛ وعلى الرئيسي والمستقلّ ينفّذه
// `TableKitchenCommands` في مكانه.
import '../../data/database/database.dart';
import '../../data/repositories/line_config_loader.dart';
import '../../domain/models/line_config.dart';
import '../../domain/models/line_extras.dart';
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

  /// `طلب ← سطورُه` كما حُمِّلت السلّةُ منه.
  final Map<int, List<KitchenCartLine>> _loaded = {};

  /// تُنادى حين تُملأ السلّةُ من الطلب. السلّةُ حالةٌ كاملة، فسلّةٌ حُمِّلت قبل أن
  /// يضيف جهازٌ آخر صنفاً كانت ستحذفه؛ وبهذا الأساس يرفضها الرئيسي
  /// (`table_order_changed`).
  void cartLoaded(int orderId, List<TableOrderItem> items) =>
      _loaded[orderId] = [
        for (final i in items)
          KitchenCartLine(
            productId: i.productId,
            productName: '',
            quantity: i.quantity,
            unitPrice: i.unitPrice,
            note: i.notes,
            extras: i.extras,
          ),
      ];

  /// أوّلُ خطوةٍ في التحصيل، وطلبٌ عليه حجزٌ يرفض السلّة: دفعةٌ تركها انقطاعٌ على
  /// هذا الجهاز تُحسَم قبلها، وإلا وقف التحصيلُ هنا ولم يبلغ حسمَها أبداً.
  ///
  /// بأمر السلّة نفسِه على الرئيسي والمستقلّ أيضاً: شاشتُه تُملأ مرّةً عند فتحها،
  /// ومطابقةُ الطلب بها مباشرةً كانت تحذف ما أضافه جهازٌ آخر بعدها.
  @override
  Future<void> syncOrderToCart(int orderId, List<KitchenCartLine> cart,
      {bool byConfiguration = true,
      int? branchId,
      int? userId,
      String? userName}) async {
    await _resolveLeftOvers?.call(orderId);
    final loaded = _loaded[orderId] ?? await savedLines(orderId);
    try {
      await submitCart(
        orderId: orderId,
        lines: cart,
        sendToKitchen: false,
        userId: userId ?? _gateway.actor.userId,
        userName: userName ?? _gateway.actor.userName,
      );
    } on TableApiException catch (e) {
      // م-11: من يحصّل ولا يضيف أصنافاً يُرفَض أمرُ السلّة منه. وما دام لم يغيّرها
      // فلا شيءَ يُرسَل: الحجزُ بعدها يقارن إجماليَّ الطلب على الرئيسي بما يعرضه هنا.
      final notAllowed = e.code == TableErrorCode.permissionDenied ||
          e.code == TableErrorCode.approvalRequired;
      if (!notAllowed || !sameLines(_quantities(loaded), _quantities(cart))) {
        rethrow;
      }
    }
  }

  static Map<OrderLineKey, double> _quantities(List<KitchenCartLine> lines) =>
      sumLines([for (final l in lines) (l.orderKey, l.quantity)]);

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
    final base = _loaded[orderId] ?? await savedLines(orderId);
    final gids = await _productGids({for (final l in lines) l.productId});
    Future<List<TableCartLine>> wire(List<KitchenCartLine> of) async => [
          for (final l in of)
            TableCartLine(
              productId: await _hostId(l.productId),
              productGid: gids[l.productId],
              productName: l.productName,
              quantity: l.quantity,
              unitPrice: l.unitPrice,
              taxRate: l.taxRate,
              note: l.note,
              extras: await _wireExtras(l),
            ),
        ];
    final command = SubmitTableCartCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
      base: {
        for (final e in sumLines([
          for (final l in base) (l.productId, l.quantity),
        ]).entries)
          await _hostId(e.key): e.value,
      },
      baseLines: await wire(base),
      lines: await wire(lines),
      sendToKitchen: sendToKitchen,
      orderType: orderType,
      orderNote: orderNote,
    );
    if (_remote) {
      final result = await _gateway.run(
          () => _gateway.kitchen.submitCart(_gateway.actor, command),
          (r) => [r.order]);
      _loaded[orderId] = lines;
      return result;
    }
    final result = await _here.submitCart(_hostActor(userId, userName), command);
    // كما حُفظت لا كما أُرسلت: التسويةُ قد تكتب وحدةَ السطر من بطاقته.
    _loaded[orderId] = [
      for (final i in result.order.items)
        KitchenCartLine(
          productId: i.productId,
          productName: i.productName,
          quantity: i.quantity,
          unitPrice: i.unitPrice,
          note: i.notes,
          extras: i.extras,
        ),
    ];
    return result;
  }

  Future<LineExtras> _wireExtras(KitchenCartLine line) async => LineExtras(
        unitName: line.extras.unitName,
        quantityInBase: line.extras.quantityInBase,
        config: line.extras.config ??
            (await _db.lineConfigOf(line.modifiers))?.encode(),
        offerId: line.extras.offerId,
      );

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
