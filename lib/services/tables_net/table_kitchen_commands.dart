// السلّةُ والمطبخُ على الرئيسي: مطابقةُ الطلب وتذاكرُه في معاملةٍ واحدة، ثم
// الطباعةُ بعد الالتزام بنتيجةٍ لكلِّ تذكرة.
//
// حسابُ الفرق في `TableKitchenDispatch`، والمالُ في `TableSessionService`؛ وهنا
// ما يخصّ السلك: المعرّفُ العامّ ← الصفّ، وأكوادُ الرفض، ومفتاحُ التكرار
// ([TableCommandRunner]).
//
// التذكرةُ تلتزم قبل طباعتها وتُخزَّن `printed: false`: انقطاعٌ بينهما يترك
// تذكرةً على شاشة المطبخ وتحذيراً على الجهاز، لا ورقةً بلا تذكرة.
//
// ⚠️ لا يفحص صلاحيةً: المسارُ يفحص `TableOp.permission` قبل النداء. ويُستثنى
// إنقاصُ ما وصل المطبخ: لا يُعرَف إلا من الطلب المقفول ([TableActor.mayReduceSent]).
import 'dart:async';

import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../data/repositories/line_price_loader.dart';
import '../../domain/models/line_config.dart';
import '../../domain/models/line_extras.dart';
import '../../domain/models/table_status.dart';
import '../../domain/pricing/line_price_resolver.dart' show PriceChannel;
import '../api/m1_pos_catalog_tax.dart';
import '../table_billing.dart';
import '../table_kitchen_dispatch.dart';
import '../table_line_settlement.dart';
import '../table_session_service.dart';
import '../templated_invoice_service.dart' show TemplatePrintException;
import 'table_command_runner.dart';
import 'table_hold_info.dart';
import 'table_kitchen_printer.dart';
import 'table_locks.dart';
import 'table_views.dart';
import 'table_wire.dart';

/// طابعةٌ لا تجيب لا تحبس الأمر: بعدها التذكرةُ «لم تتأكّد طباعتُها».
const Duration _printTimeout = Duration(seconds: 20);

class TableKitchenCommands implements TableKitchenApi {
  TableKitchenCommands(
    this._db, {
    void Function(List<String> tables)? onCommitted,
  })  : _session = TableSessionService(_db),
        _dispatch = TableKitchenDispatch(_db),
        _runner = TableCommandRunner(_db, onCommitted: onCommitted),
        _reprints = TableCommandRunner(_db);

  final AppDatabase _db;
  final TableSessionService _session;
  final TableKitchenDispatch _dispatch;
  final TableCommandRunner _runner;

  /// بلا بثّ: إعادةُ الطباعة لا تغيّر جدولاً.
  final TableCommandRunner _reprints;
  late final TableViewLoader _views = TableViewLoader(_db, _session);

  static int _units(double amount) => FinancialUtils.toMinorUnits(amount);

  @override
  Future<TableCartResult> submitCart(
          TableActor actor, SubmitTableCartCommand command) =>
      _oneAtATime(command, () async {
        var created = const <int>[];
        final stored = TableCartResult.fromJson(
            await _runner.run(command, () async {
          final order = await _lockOrder(command.orderGid);
          created = await _applyCart(actor, command, order);
          return TableCartResult(
            order: (await _views.orders([order.id])).single,
            tickets: [
              for (final wo in await _workOrders(created)) _unprinted(wo),
            ],
          ).toJson();
        }));
        if (created.isEmpty) return stored;
        final printed = TableCartResult(order: stored.order, tickets: [
          for (final (i, id) in created.indexed)
            await _print(actor, id, stored.tickets[i],
                orderType: command.orderType),
        ]);
        await _runner.amend(command, printed.toJson());
        return printed;
      });

  @override
  Future<KitchenTicketResult> reprint(
          TableActor actor, ReprintWorkOrderCommand command) =>
      _oneAtATime(command, () async {
        int? id;
        final stored = KitchenTicketResult.fromJson(
            await _reprints.run(command, () async {
          final wo = await _workOrder(command.workOrderGid);
          await _log(actor, 'kitchen_ticket_reprint', await _tableIdOf(wo),
              'إعادةُ طباعة تذكرة المطبخ ${wo.orderNumber}');
          id = wo.id;
          return _unprinted(wo).toJson();
        }));
        final fresh = id;
        if (fresh == null) return stored;
        final printed = await _print(actor, fresh, stored);
        await _reprints.amend(command, printed.toJson());
        return printed;
      });

  @override
  Future<WorkOrderState> setStatus(
      TableActor actor, SetWorkOrderStatusCommand command) async {
    if (!const {'preparing', 'ready', 'served', 'cancelled'}
        .contains(command.status)) {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    return WorkOrderState.fromJson(await _runner.run(command, () async {
      final wo = await _workOrder(command.workOrderGid);
      try {
        await _db.updateWorkOrderStatus(wo.id, command.status,
            userId: actor.userId, userName: actor.userName);
      } on StateError {
        throw TableTransitionException(tr(
            'لا يصح نقل التذكرة إلى هذه الحالة الآن. حدّث شاشة المطبخ.'));
      }
      return WorkOrderState(
              workOrderGid: command.workOrderGid, status: command.status)
          .toJson();
    }));
  }

  // ── السلّة ────────────────────────────────────────────────────────────────

  /// يطابق [order] المقفولَ بالسلّة، ويعيد معرّفاتِ التذاكر التي أنشأها.
  Future<List<int>> _applyCart(
      TableActor actor, SubmitTableCartCommand command, TableOrder order) async {
    final itemsBefore = await _dispatch.savedLines(order.id);
    final byLine = command.baseLines != null;
    final resolved = await _resolveLines(
        actor, command.lines, byLine ? itemsBefore : const [], itemsBefore);
    int onHost(int id) => resolved.hostIds[id] ?? id;
    _requireBase(itemsBefore, command, onHost);
    await _requireMayReduceSent(actor, order.id, itemsBefore, resolved.lines,
        byUnit: byLine);
    // حارسُ `tables_dao` يرفض الحجزَ المعلّقَ أيضاً؛ وهنا يأخذ كودَه على السلك.
    final held = (await _session.pendingReservations(order.id)).firstOrNull;
    if (held != null) throw await _db.tablePaymentInProgress(held);

    final before = (await _session.totalsFor(order.id)).total;
    final billed = await TableBilling.of(_db, order);
    await _dispatch.syncOrderToCart(order.id, resolved.lines,
        byConfiguration: byLine, branchId: actor.branchId);
    final items =
        await _dispatch.savedLines(order.id, named: resolved.lines);
    final after = (await _session.totalsFor(order.id)).total;
    final table = await _table(order.tableId);
    if (after < before && _units(after) < _units(order.paidAmount)) {
      throw TableApiException(TableErrorCode.totalBelowPaid);
    }
    if ((await TableBilling.of(_db, order)).losesBilledSince(billed)) {
      throw TableTransitionException(
          tr('صدرت فاتورة بهذا الصنف، فلا ينقص عن الكمية المفوترة.'));
    }
    if (after > before && table.status == TableStatus.paid) {
      throw TableTransitionException(tr(
          'سُدِّد هذا الطلب كاملاً. افتح طلباً جديداً على الطاولة لإضافة أصناف.'));
    }
    // الخروجُ من الشاشة بسلّةٍ فارغة يقلب الطاولةَ «متاحة» ويُبقي طلبَها.
    if (command.lines.isNotEmpty && table.status == TableStatus.available) {
      await _db.updateTableStatus(table.id, TableStatus.occupied);
    }
    if (!sameLines(_byLine(itemsBefore), _byLine(items))) {
      await _log(actor, 'table_items', table.id,
          'تعديلُ أصناف الطلب #${order.id} على ${table.name}',
          oldValue: '$before', newValue: '$after');
    }
    if (!command.sendToKitchen) return const [];
    return _createTickets(actor, command, order, table, items);
  }

  /// أسطرُ السلّة بمعرّفات الرئيسي، وبسعره وضريبته لأمرِ الهاتف: سطرٌ من [saved]
  /// أعاده الهاتفُ كما هو يبقى بسعر طلبه، والجديدُ يُسعَّر. [hostIds] ما أرسله
  /// الجهازُ ← معرّفُ الرئيسي، حيث اختلفا.
  Future<({List<KitchenCartLine> lines, Map<int, int> hostIds})> _resolveLines(
      TableActor actor,
      List<TableCartLine> cart,
      List<KitchenCartLine> saved,
      List<KitchenCartLine> ordered) async {
    final products = await (_db.select(_db.products)
          ..where((p) =>
              p.id.isIn({for (final l in cart) l.productId}) |
              p.globalId.isIn({for (final l in cart) ?l.productGid})))
        .get();
    final byId = {for (final p in products) p.id: p};
    final byGid = {for (final p in products) ?p.globalId: p};
    final rates = actor.repricesOnHost
        ? await m1PosCatalogTaxRates(
            _db, products, await _db.getTaxExemptProductIds([...byId.keys]))
        : const <int, double>{};
    final prices = actor.repricesOnHost
        ? await _db.loadLinePriceFacts({...byId.keys}, at: DateTime.now())
        : null;

    final lines = <KitchenCartLine>[];
    final hostIds = <int, int>{};
    for (final l in cart) {
      final product =
          l.productGid == null ? byId[l.productId] : byGid[l.productGid];
      if (product == null) throw _unavailable(l.productName);
      if (product.id != l.productId) hostIds[l.productId] = product.id;
      final line = KitchenCartLine(
        productId: product.id,
        productName: l.productName.isEmpty ? product.name : l.productName,
        quantity: l.quantity,
        unitPrice: l.unitPrice,
        taxRate: l.taxRate,
        note: l.note,
        extras: l.extras,
      );
      lines.add(prices == null
          ? line
          : await _pricedHere(line, product, rates[product.id]!, prices,
              saved, actor.branchId));
    }
    await _requireAvailable(actor, lines, ordered);
    return (lines: lines, hostIds: hostIds);
  }

  /// صنفٌ مُنع عن الطاولات لا يُطلب من جديد؛ وما طُلب قبل المنع يبقى.
  Future<void> _requireAvailable(TableActor actor, List<KitchenCartLine> lines,
      List<KitchenCartLine> saved) async {
    final ordered = {for (final s in saved) s.productId};
    final fresh = {
      for (final l in lines)
        if (!ordered.contains(l.productId)) l.productId: l.productName,
    };
    final blocked = await _db.unavailableProductIds(
        branchId: actor.branchId,
        channel: PriceChannel.tables,
        productIds: fresh.keys);
    if (blocked.isNotEmpty) throw _unavailable(fresh[blocked.first]!);
  }

  static TableApiException _unavailable(String productName) =>
      TableApiException(TableErrorCode.validationFailed,
          serverMessage: tr('الصنف «{p0}» غير متاح على الجهاز الرئيسي.',
              {'p0': productName}));

  /// سطرُ الهاتف: سعرُه من الرئيسي، بقائمة الطاولات إن سرت، ولا عرضَ عليه.
  Future<KitchenCartLine> _pricedHere(
      KitchenCartLine line,
      Product product,
      double taxRate,
      LinePriceFacts prices,
      List<KitchenCartLine> saved,
      int? branchId) async {
    final kept = saved.where((s) => s.orderKey == line.orderKey).firstOrNull;
    if (kept == null && !product.isActive) throw _unavailable(product.name);
    // الهاتفُ لا يختار مكوّنات وجبة، وسعرُه هنا بلا إضافات بدائلها.
    if (kept == null && await _db.isComboProduct(product.id)) {
      throw TableApiException(TableErrorCode.validationFailed,
          serverMessage: tr('هذا الصنف يحتاج تحديث التطبيق'));
    }
    final unit =
        kept == null ? hostUnitOf(prices, product.id, line.extras) : null;
    final config = kept == null
        ? await hostConfigOf(_db, line.extras.config, saved)
        : null;
    final price = kept?.unitPrice ??
        prices
            .quote(
              productId: product.id,
              channel: PriceChannel.tables,
              branchId: branchId,
              unitId: unit?.id,
              quantity: line.quantity,
              offerIds: const {},
              addOns: config?.addOnsPrice ?? 0,
            )
            ?.price;
    if (price == null) {
      throw TableApiException(TableErrorCode.validationFailed,
          serverMessage: tr(
              'لا يوجد سعر لوحدة «{p0}» — عرّف سعرها في بطاقة الصنف «{p1}» قبل بيعها',
              {'p0': unit?.unitName ?? '', 'p1': product.name}));
    }
    return KitchenCartLine(
      productId: product.id,
      productName: product.name,
      quantity: line.quantity,
      unitPrice: price,
      taxRate: kept?.taxRate ?? taxRate,
      note: line.note,
      extras: kept?.extras ??
          LineExtras(
            unitName: unit?.unitName,
            quantityInBase: unit?.quantityInBase ?? 1,
            config: config?.encode(),
          ),
    );
  }

  /// السلّةُ حالةٌ كاملة: إن غيّر جهازٌ آخر الطلبَ منذ حُمِّلت حذفت ما أضافه.
  static void _requireBase(List<KitchenCartLine> saved,
      SubmitTableCartCommand command, int Function(int id) onHost) {
    final lines = command.baseLines;
    final unchanged = lines == null
        ? sameLines(
            sumLines([for (final l in saved) (l.productId, l.quantity)]),
            sumLines([
              for (final e in command.base.entries) (onHost(e.key), e.value),
            ]))
        : sameLines(
            _byLine(saved),
            sumLines([
              for (final l in lines)
                (
                  orderLineKey(onHost(l.productId), l.unitPrice, l.note,
                      l.extras.unit),
                  l.quantity,
                ),
            ]));
    if (!unchanged) throw TableApiException(TableErrorCode.orderChanged);
  }

  /// ما وصل المطبخَ لا ينقص إلا بصلاحية الإلغاء: وإلا أفرغت سلّةٌ فارغةٌ الطلبَ
  /// بتذاكر إلغاءٍ ثم مُسح كأنه لم يكن. وما أُنقص بإذنٍ وبقي تصحيحُه غيرَ مرسَلٍ
  /// لا يحبس من يضيف بعده: المقياسُ ما يُنقصه **هذا** الأمر. [byUnit]: الحبّةُ لا
  /// تعوّض كرتونة؛ وجهازٌ من إصدارٍ سابقٍ لا يعرف الوحدات فيُقاس بالصنف وحدَه.
  Future<void> _requireMayReduceSent(TableActor actor, int orderId,
      List<KitchenCartLine> saved, List<KitchenCartLine> cart,
      {required bool byUnit}) async {
    if (actor.mayReduceSent) return;
    (int, String) packOf(KitchenLineKey key) =>
        (key.productId, byUnit ? key.unit : '');
    Map<(int, String), double> byPack(List<KitchenCartLine> of) =>
        sumLines([for (final l in of) (packOf(l.kitchenKey), l.quantity)]);
    final (before, after) = (byPack(saved), byPack(cart));
    final lines = (await _dispatch.sentLinesOf([orderId]))[orderId]!;
    for (final sent
        in sumLines([for (final e in lines.entries) (packOf(e.key), e.value)])
            .entries) {
      final had = before[sent.key] ?? 0;
      final floor = had < sent.value ? had : sent.value;
      if ((after[sent.key] ?? 0) >= floor - 1e-9) continue;
      throw TableApiException(TableErrorCode.permissionDenied,
          permission: PermissionCodes.tablesCancel,
          serverMessage: tr(
              'إنقاص صنف وصل المطبخ يحتاج صلاحية «إلغاء طلب الطاولة».'));
    }
  }

  static Map<OrderLineKey, double> _byLine(List<KitchenCartLine> lines) =>
      sumLines([for (final l in lines) (l.orderKey, l.quantity)]);

  // ── التذاكر ───────────────────────────────────────────────────────────────

  /// تذكرةٌ لكلِّ تصنيفٍ (ولكلِّ محطّةٍ خاصّةٍ فيه) مما لم يصل المطبخَ بعد، وتذكرةُ إلغاءٍ لما نقص.
  Future<List<int>> _createTickets(
      TableActor actor,
      SubmitTableCartCommand command,
      TableOrder order,
      RestaurantTable table,
      List<KitchenCartLine> lines) async {
    final plan = await _dispatch.plan(order.id, lines);
    if (plan.isEmpty) return const [];
    final deltas = [...plan.toSend, ...plan.toCancel];
    final products = {
      for (final p in await (_db.select(_db.products)
            ..where((p) => p.id.isIn({for (final d in deltas) d.productId})))
          .get())
        p.id: p,
    };

    // محطّةُ الصنف الخاصّةُ قبل محطّة تصنيفه.
    final own = await _db.ownStationsOf({for (final d in deltas) d.productId});

    Future<int> ticket(int? categoryId, String? station,
        List<KitchenDelta> group, {required bool cancel}) async {
      final number = await _db.generateWorkOrderNumber();
      return _db.createWorkOrder(
        orderNumber: cancel ? '$kKitchenCancelPrefix$number' : number,
        station: station ??
            (categoryId == null
                ? 'kitchen'
                : await _db.getStationForCategory(categoryId)),
        tableOrderId: order.id,
        customerName: table.name,
        // ملاحظةُ الطلب تبقى على التذكرة لتظهر في إعادة طباعتها.
        notes: cancel ? tr('إلغاء') : command.orderNote,
        createdBy: actor.userId,
        items: [
          for (final d in group)
            WorkOrderItemData(
              productId: d.productId,
              productName: d.productName.isNotEmpty
                  ? d.productName
                  : products[d.productId]?.name ?? '',
              quantity: d.quantity,
              notes: [
                if (cancel) tr('إلغاء') else if (d.isIncrease) tr('زيادة'),
                ?d.note,
              ].join(kKitchenMarkSeparator).nullIfEmpty,
            ),
        ],
      );
    }

    final created = <int>[];
    for (final (group, cancel) in [
      (plan.toSend, false),
      (plan.toCancel, true),
    ]) {
      final bySection = <(int?, String?), List<KitchenDelta>>{};
      for (final d in group) {
        (bySection[(
          products[d.productId]?.categoryId,
          own[d.productId]?.code,
        )] ??= [])
            .add(d);
      }
      for (final MapEntry(key: (category, station), value: lines)
          in bySection.entries) {
        created.add(await ticket(category, station, lines, cancel: cancel));
      }
    }
    await _log(
        actor,
        'send_to_kitchen',
        table.id,
        tr('إرسال طلب للمطبخ: {p0} ({p1} أصناف)',
            {'p0': table.name, 'p1': deltas.length}));
    return created;
  }

  static bool _isCancel(WorkOrder wo) =>
      wo.orderNumber.startsWith(kKitchenCancelPrefix);

  static KitchenTicketResult _unprinted(WorkOrder wo) => KitchenTicketResult(
        workOrderGid: wo.globalId!,
        orderNumber: wo.orderNumber,
        station: wo.station,
        isCancel: _isCancel(wo),
        printed: false,
      );

  /// يطبع تذكرةً التزمت. لا يرمي: الفشلُ نتيجةٌ على التذكرة وسطرٌ في السجلّ.
  Future<KitchenTicketResult> _print(
      TableActor actor, int workOrderId, KitchenTicketResult ticket,
      {String? orderType}) async {
    String? error;
    try {
      final (job, printerId) = await _printJob(workOrderId, ticket, orderType);
      final fake = debugKitchenTicketPrinter;
      await (fake != null
              ? fake(job)
              : printKitchenTicket(_db, job, categoryPrinterId: printerId))
          .timeout(_printTimeout);
    } catch (e) {
      error = e is TemplatePrintException
          ? e.message
          : tr('تعذّرت طباعة تذكرة المطبخ على الجهاز الرئيسي.');
      await _reportFailure(actor, workOrderId, ticket, error, e);
    }
    return KitchenTicketResult(
      workOrderGid: ticket.workOrderGid,
      orderNumber: ticket.orderNumber,
      station: ticket.station,
      isCancel: ticket.isCancel,
      printed: error == null,
      printError: error,
    );
  }

  Future<void> _reportFailure(TableActor actor, int workOrderId,
      KitchenTicketResult ticket, String reason, Object cause) async {
    await DiagnosticLogger.log(
        'TABLE-CMD', 'kitchen ticket ${ticket.orderNumber} not printed: $cause');
    try {
      final wo = (await _workOrders([workOrderId])).single;
      await _log(actor, 'kitchen_print_failed', await _tableIdOf(wo),
          'لم تُطبع تذكرةُ المطبخ ${ticket.orderNumber}: $reason');
    } catch (e) {
      await DiagnosticLogger.log(
          'TABLE-CMD', 'kitchen print failure not logged: $e');
    }
  }

  /// من صفوف التذكرة وحدَها، فإعادةُ الطباعة تُخرج الورقةَ نفسَها. ومعها
  /// طابعةُ تصنيف أصنافها (التذكرةُ الواحدةُ تصنيفٌ واحد).
  Future<(KitchenTicketPrintJob, int?)> _printJob(
      int workOrderId, KitchenTicketResult ticket, String? orderType) async {
    final wo = (await _workOrders([workOrderId])).single;
    final items = await (_db.select(_db.workOrderItems)
          ..where((i) => i.workOrderId.equals(workOrderId))
          ..orderBy([(i) => OrderingTerm.asc(i.id)]))
        .get();
    final category = await (_db.select(_db.categories).join([
      innerJoin(_db.products, _db.products.categoryId.equalsExp(_db.categories.id)),
    ])
          ..where(_db.products.id.equals(items.first.productId)))
        .map((row) => row.readTable(_db.categories))
        .getSingleOrNull();
    final section = category?.name ?? tr('غير مصنف');
    return (
      KitchenTicketPrintJob(
        ticket: ticket,
        tableName: wo.customerName ?? '',
        categoryName:
            ticket.isCancel ? tr('إلغاء — {p0}', {'p0': section}) : section,
        orderType: orderType,
        orderNote: ticket.isCancel ? null : wo.notes,
        lines: [
          for (final i in items)
            (name: i.productName, quantity: i.quantity, note: i.notes),
        ],
      ),
      category?.printerId,
    );
  }

  // ── الغلاف والقراءة ───────────────────────────────────────────────────────

  static final Map<String, Future<void>> _running = {};

  /// أمران بالمفتاح نفسِه يتتابعان **حتى نهاية الطباعة**: إعادةٌ وصلت أثناءها
  /// تعود بنتيجتها لا بـ`printed: false` فيُعيد النادلُ الطباعةَ بلا داعٍ.
  static Future<T> _oneAtATime<T>(
      TableCommand command, Future<T> Function() body) async {
    final key = command.idempotencyKey;
    while (_running[key] != null) {
      await _running[key];
    }
    final done = Completer<void>();
    _running[key] = done.future;
    try {
      return await body();
    } finally {
      _running.remove(key);
      done.complete();
    }
  }

  /// الطلبُ الحيُّ كما صار بعد قفله.
  Future<TableOrder> _lockOrder(String gid) async {
    final row = await (_db.select(_db.tableOrders)
          ..where((o) => o.globalId.equals(gid)))
        .getSingleOrNull();
    if (row == null) throw TableApiException(TableErrorCode.notFound);
    final order = await _db.lockTableOrder(row.id);
    if (!kLiveTableOrderStatuses.contains(order.status)) {
      throw TableTransitionException(
          tr('أُغلق هذا الطلب أو أُلغي من جهاز آخر.'));
    }
    return order;
  }

  Future<RestaurantTable> _table(int id) => (_db.select(_db.restaurantTables)
        ..where((t) => t.id.equals(id)))
      .getSingle();

  Future<WorkOrder> _workOrder(String gid) async =>
      await (_db.select(_db.workOrders)..where((w) => w.globalId.equals(gid)))
          .getSingleOrNull() ??
      (throw TableApiException(TableErrorCode.notFound));

  Future<List<WorkOrder>> _workOrders(List<int> ids) =>
      (_db.select(_db.workOrders)
            ..where((w) => w.id.isIn(ids))
            ..orderBy([(w) => OrderingTerm.asc(w.id)]))
          .get();

  Future<int?> _tableIdOf(WorkOrder wo) async {
    final orderId = wo.tableOrderId;
    if (orderId == null) return null;
    return (await (_db.select(_db.tableOrders)
              ..where((o) => o.id.equals(orderId)))
            .getSingleOrNull())
        ?.tableId;
  }

  Future<void> _log(
          TableActor actor, String action, int? tableId, String description,
          {String? oldValue, String? newValue}) =>
      _db.logActivity(
        userId: actor.userId > 0 ? actor.userId : null,
        userName: actor.userName,
        action: action,
        entityType: 'table',
        entityId: tableId,
        description: description,
        oldValue: oldValue,
        newValue: newValue,
      );
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
