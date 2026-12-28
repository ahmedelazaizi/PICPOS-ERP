import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/split_plan.dart';
import '../../../domain/repositories/restaurant_repository.dart';
import '../../../services/split_settlement_runner.dart';
import '../../../services/table_bill_split_service.dart';
import '../../pos/providers/cart_controller.dart';
import '../../pos/providers/checkout_controller.dart';
import '../../pos/widgets/payment_sheet.dart';

/// «تقسيم الفاتورة» بين أشخاص: عددُ الأشخاص (٢..١٢) وأسماؤهم الاختياريّة،
/// وشبكةُ أصنافٍ × أشخاصٍ بمُحرِّكات كميّة (جزءٌ من البند مسموح: ١ من ٢)،
/// وزرُّ «توزيع بالتساوي» وتحذيرُ غير المُسنَد. لكلّ شخصٍ مجموعُه (بنوده +
/// نصيبُه من الخصم والضريبة، والباقي الكسريُّ على آخر شخصٍ) فيجتمع المجموعُ
/// على إجماليّ الطاولة بالضبط. التأكيدُ يُصدر **فاتورةَ بيعٍ حقيقيّةً لكلّ
/// شخص** عبر حلقة [SplitSettlementRunner] نفسِها (حجز ← ترحيل ← تثبيت) —
/// ويُطبع لكلٍّ إيصالُه المنفصل بعد تسويته.
class SplitBillPersonsDialog extends ConsumerStatefulWidget {
  const SplitBillPersonsDialog({
    super.key,
    required this.sourceTable,
    required this.restaurantRepo,
  });

  final RestaurantTable sourceTable;
  final IRestaurantRepository restaurantRepo;

  @override
  ConsumerState<SplitBillPersonsDialog> createState() =>
      _SplitBillPersonsDialogState();
}

class _SplitBillPersonsDialogState
    extends ConsumerState<SplitBillPersonsDialog> {
  bool _loading = true;
  bool _processing = false;
  int? _orderId;
  List<BillSplitLine> _lines = const [];
  int _persons = 2;
  final List<TextEditingController> _names = [];
  final Map<int, Map<int, double>> _assign = {};
  double _paidSoFar = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _names) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final order = await widget.restaurantRepo
        .getActiveOrderForTable(widget.sourceTable.id);
    if (order == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final lines = await _freshLines(order.id);
    if (!mounted) return;
    setState(() {
      _orderId = order.id;
      _lines = lines;
      _paidSoFar = order.paidAmount;
      _persons = order.guestCount.clamp(2, 12);
      _resizeNames();
      _loading = false;
    });
  }

  /// بنودُ التقسيم المفصَّلةُ من الحالة الحيّة للطلب (نقطةُ الحساب الوحيدة
  /// `TableSessionService`).
  Future<List<BillSplitLine>> _freshLines(int orderId) async {
    final session = ref.read(tableSessionServiceProvider);
    final items = await widget.restaurantRepo.getTableOrderItems(orderId);
    final totals = await session.totalsFor(orderId);
    final shares = await session.lineShares(orderId);
    final productRepo = ref.read(productRepositoryProvider);
    final named = <({int itemId, String name, double quantity, double unitPrice})>[];
    for (final i in items) {
      final p = await productRepo.getProductById(i.productId);
      named.add((
        itemId: i.id,
        name: p?.name ?? '#${i.productId}',
        quantity: i.quantity,
        unitPrice: i.unitPrice,
      ));
    }
    return TableBillSplitService.buildLines(
      items: named,
      lineTotals: shares.totals,
      includedTaxes: shares.includedTaxes,
      discountTotal: totals.discount,
    );
  }

  void _resizeNames() {
    while (_names.length < _persons) {
      _names.add(TextEditingController());
    }
    while (_names.length > _persons) {
      _names.removeLast().dispose();
    }
  }

  List<String> get _nameList => [for (final c in _names) c.text];

  BillSplitResult get _result => TableBillSplitService.compute(
        lines: _lines,
        personCount: _persons,
        assignments: _assign,
        names: _nameList,
      );

  void _setPersons(int n) {
    if (n < 2 || n > 12 || _processing) return;
    setState(() {
      _persons = n;
      _resizeNames();
      for (final m in _assign.values) {
        m.removeWhere((p, _) => p >= n);
      }
    });
  }

  double _assignedOf(int itemId) =>
      (_assign[itemId] ?? const <int, double>{}).values.fold(0.0, (a, b) => a + b);

  void _bump(BillSplitLine line, int person, double delta) {
    if (_processing) return;
    final cur = _assign[line.itemId]?[person] ?? 0;
    var next = cur + delta;
    final free = line.quantity - _assignedOf(line.itemId);
    if (delta > 0 && delta > free + 1e-9) {
      // لا يتجاوز المتبقّي: يأخذ ما بقي (قد يكون كسراً).
      if (free <= 1e-9) return;
      next = cur + free;
    }
    if (next < 0) next = 0;
    setState(() {
      final m = _assign.putIfAbsent(line.itemId, () => {});
      if (next <= 1e-9) {
        m.remove(person);
      } else {
        m[person] = double.parse(next.toStringAsFixed(3));
      }
    });
  }

  String _fmt(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
  String _q(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Future<void> _confirm(BillSplitResult preview) async {
    final orderId = _orderId;
    if (orderId == null || _processing || !preview.isReady) return;
    final previewSum = TableBillSplitService.fromUnits(preview.tableTotalUnits);
    setState(() => _processing = true);
    final port = SplitBillCheckoutPort(
      ref: ref,
      context: () => context,
      table: widget.sourceTable,
      restaurantRepo: widget.restaurantRepo,
      orderId: orderId,
      planBuilder: () async {
        final lines = await _freshLines(orderId);
        return TableBillSplitService.toPlan(TableBillSplitService.compute(
          lines: lines,
          personCount: _persons,
          assignments: _assign,
          names: _nameList,
        ));
      },
      onSettled: (amount) {
        if (mounted) setState(() => _paidSoFar += amount);
      },
    );
    try {
      final r = await SplitSettlementRunner(port).run(previewSum: previewSum);
      if (!mounted) return;
      switch (r.status) {
        case SplitRunStatus.success:
        case SplitRunStatus.alreadyComplete:
          AppToast.show(context, tr('تم تقسيم الفاتورة بنجاح'),
              type: ToastType.success);
          Navigator.pop(context, true);
        case SplitRunStatus.aborted:
          AppToast.show(context, r.message ?? tr('تعذّر إتمام التقسيم'),
              type: ToastType.error);
          setState(() => _processing = false);
        case SplitRunStatus.reconcileNeeded:
          AppToast.show(
            context,
            tr('⚠️ فاتورة #{p0} صدرت ورُحِّلت لكن لم تُسجَّل على {p1} — راجع الطاولةَ يدويّاً',
                {'p0': r.orphanInvoiceId, 'p1': widget.sourceTable.name}),
            type: ToastType.error,
          );
          setState(() => _processing = false);
      }
    } on StateError catch (e) {
      if (mounted) {
        AppToast.show(context, e.message, type: ToastType.error);
        setState(() => _processing = false);
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('تعذّر إتمام التقسيم: {e}', {'e': e}),
            type: ToastType.error);
        setState(() => _processing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(children: [
          const Icon(PhosphorIconsBold.usersThree, color: AppColors.info),
          const SizedBox(width: 8),
          Expanded(
              child: Text(tr('تقسيم الفاتورة — {p0}',
                  {'p0': widget.sourceTable.name}))),
        ]),
        content: SizedBox(
          width: 900,
          height: 620,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _orderId == null
                  ? Center(child: Text(tr('لا يوجد طلبٌ نشطٌ على هذه الطاولة')))
                  : _body(),
        ),
        actions: _actions(),
      ),
    );
  }

  Widget _body() {
    final result = _result;
    return Stack(children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _header(),
        const SizedBox(height: 8),
        if (result.hasUnassigned) _unassignedBanner(result),
        Expanded(child: _grid(result)),
        const Divider(height: 12),
        _totalsRow(result),
      ]),
      if (_processing) _overlay(result),
    ]);
  }

  Widget _header() {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(tr('عدد الأشخاص'),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        IconButton.outlined(
          key: const Key('split_persons_minus'),
          onPressed: _persons > 2 ? () => _setPersons(_persons - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        Text('$_persons',
            key: const Key('split_persons_count'),
            style: const TextStyle(fontSize: FontScale.section, fontWeight: FontWeight.w800)),
        IconButton.outlined(
          key: const Key('split_persons_plus'),
          onPressed: _persons < 12 ? () => _setPersons(_persons + 1) : null,
          icon: const Icon(Icons.add),
        ),
        OutlinedButton.icon(
          key: const Key('split_distribute_evenly'),
          onPressed: _processing
              ? null
              : () => setState(() {
                    _assign
                      ..clear()
                      ..addAll(TableBillSplitService.distributeEvenly(
                          lines: _lines, personCount: _persons));
                  }),
          icon: const Icon(PhosphorIconsBold.equals),
          label: Text(tr('توزيع بالتساوي')),
        ),
        TextButton(
          onPressed: _processing ? null : () => setState(_assign.clear),
          child: Text(tr('مسح التوزيع')),
        ),
      ],
    );
  }

  Widget _unassignedBanner(BillSplitResult r) {
    final names = [
      for (final l in _lines)
        if (r.unassigned.containsKey(l.itemId))
          '${l.name} (${_q(r.unassigned[l.itemId]!)})',
    ].join('، ');
    return Container(
      key: const Key('split_unassigned_warning'),
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warning),
      ),
      child: Row(children: [
        const Icon(PhosphorIconsBold.warning, color: AppColors.warning),
        const SizedBox(width: 8),
        Expanded(
            child: Text(tr('أصنافٌ غيرُ مُسنَدة: {p0}', {'p0': names}),
                style: const TextStyle(fontSize: FontScale.bodySmall))),
      ]),
    );
  }

  Widget _grid(BillSplitResult result) {
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 12,
          dataRowMinHeight: 52,
          dataRowMaxHeight: 60,
          columns: [
            DataColumn(label: Text(tr('الصنف'))),
            DataColumn(label: Text(tr('الكمية'))),
            for (var p = 0; p < _persons; p++)
              DataColumn(
                label: SizedBox(
                  width: 120,
                  child: TextField(
                    key: Key('split_name_$p'),
                    controller: _names[p],
                    enabled: !_processing,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: splitPartLabel(p),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
          ],
          rows: [
            for (final l in _lines)
              DataRow(cells: [
                DataCell(ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(l.name, overflow: TextOverflow.ellipsis))),
                DataCell(Text(_q(l.quantity))),
                for (var p = 0; p < _persons; p++) DataCell(_stepper(l, p)),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _stepper(BillSplitLine l, int p) {
    final v = _assign[l.itemId]?[p] ?? 0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 36,
        height: 40,
        child: IconButton(
          key: Key('split_dec_${l.itemId}_$p'),
          padding: EdgeInsets.zero,
          onPressed: v > 0 ? () => _bump(l, p, -1) : null,
          icon: const Icon(Icons.remove_circle_outline, size: 22),
        ),
      ),
      SizedBox(
        width: 28,
        child: Text(_q(v),
            key: Key('split_qty_${l.itemId}_$p'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontWeight: v > 0 ? FontWeight.w800 : FontWeight.w400)),
      ),
      SizedBox(
        width: 36,
        height: 40,
        child: IconButton(
          key: Key('split_inc_${l.itemId}_$p'),
          padding: EdgeInsets.zero,
          onPressed: () => _bump(l, p, 1),
          icon: const Icon(Icons.add_circle_outline, size: 22),
        ),
      ),
    ]);
  }

  Widget _totalsRow(BillSplitResult r) {
    return SizedBox(
      height: 144,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final p in r.persons)
            Container(
              key: Key('split_person_total_${p.index}'),
              width: 150,
              margin: const EdgeInsetsDirectional.only(end: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.info.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(tr('المجموع الفرعي {p0}', {'p0': _fmt(p.subtotal)}),
                      style: const TextStyle(fontSize: FontScale.micro)),
                  Text(
                      tr('خصم {p0} · ضريبة {p1}',
                          {'p0': _fmt(p.discount), 'p1': _fmt(p.tax)}),
                      style: const TextStyle(fontSize: FontScale.micro)),
                  const Spacer(),
                  Text(_fmt(p.total),
                      key: Key('split_total_value_${p.index}'),
                      style: const TextStyle(
                          fontSize: FontScale.title, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          Container(
            width: 170,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (r.reconciles ? AppColors.success : AppColors.warning)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('إجمالي الطاولة'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(_fmt(TableBillSplitService.fromUnits(r.tableTotalUnits)),
                    key: const Key('split_table_total'),
                    style: const TextStyle(
                        fontSize: FontScale.title, fontWeight: FontWeight.w800)),
                const Spacer(),
                Text(
                    r.reconciles
                        ? tr('المجموع مطابق ✓')
                        : tr('بانتظار إسناد كل الأصناف'),
                    style: const TextStyle(fontSize: FontScale.micro)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _overlay(BillSplitResult r) {
    final total = TableBillSplitService.fromUnits(r.tableTotalUnits);
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 300,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              LinearProgressIndicator(
                  value: total > 0 ? (_paidSoFar / total).clamp(0.0, 1.0) : 0),
              const SizedBox(height: 12),
              Text(tr('دُفع {p0} من {p1}',
                  {'p0': _fmt(_paidSoFar), 'p1': _fmt(total)})),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _actions() {
    if (_loading || _orderId == null) {
      return [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('إغلاق')))
      ];
    }
    final result = _result;
    return [
      TextButton(
        onPressed: _processing ? null : () => Navigator.pop(context),
        child: Text(tr('إلغاء')),
      ),
      ElevatedButton.icon(
        key: const Key('split_confirm'),
        onPressed:
            result.isReady && !_processing ? () => _confirm(result) : null,
        icon: const Icon(PhosphorIconsBold.checkCircle),
        label: Text(tr('تأكيد التقسيم والدفع')),
      ),
    ];
  }
}

/// وصلُ الحلقة بالعالم لتقسيم الأشخاص: الخطّةُ من [buildPlan]، والسلّةُ
/// وورقةُ الدفع (طريقةُ دفعٍ **مستقلّةٌ لكلّ شخص**: نقد/بطاقة/…، وجزئيٌّ مع
/// عميلٍ آجلٍ للمتبقّي) ثم ترحيلُ فاتورةٍ حقيقيّةٍ بمسار البيع نفسِه، وطباعةُ
/// إيصال الشخص `sales_receipt` بعد تسويته. لا منطقَ قرارٍ هنا.
class SplitBillCheckoutPort implements SplitSettlementPort {
  SplitBillCheckoutPort({
    required this.ref,
    required this.context,
    required this.table,
    required this.restaurantRepo,
    required this.orderId,
    required this.planBuilder,
    required this.onSettled,
  });

  final WidgetRef ref;
  final BuildContext Function() context;
  final RestaurantTable table;
  final IRestaurantRepository restaurantRepo;
  final int orderId;
  final Future<SplitPlan> Function() planBuilder;
  final void Function(double amount) onSettled;

  int? _lastInvoiceId;

  @override
  Future<SplitPlan> buildPlan() => planBuilder();

  @override
  Future<List<SplitPart>> unsettledParts(SplitPlan plan) => ref
      .read(tableCheckoutCoordinatorProvider)
      .unsettledParts(orderId: orderId, plan: plan);

  @override
  Future<int?> settledInvoiceId() =>
      ref.read(tableCheckoutCoordinatorProvider).settledInvoiceId(orderId);

  @override
  Future<int> reservePart(SplitPart part) async {
    return ref
        .read(tableCheckoutCoordinatorProvider)
        .reservePart(orderId: orderId, part: part);
  }

  @override
  Future<List<int>> reserveParts(List<SplitPart> parts) => ref
      .read(tableCheckoutCoordinatorProvider)
      .reserveParts(orderId: orderId, parts: parts);

  @override
  Future<void> confirmPart(int reservationId, int invoiceId) => ref
      .read(tableCheckoutCoordinatorProvider)
      .confirmPart(reservationId: reservationId, invoiceId: invoiceId);

  @override
  Future<void> releaseReservations(List<int> reservationIds) => ref
      .read(tableCheckoutCoordinatorProvider)
      .releaseReservations(reservationIds);

  @override
  Future<double> fillCart(Map<int, double>? itemQuantities) async {
    final cart = ref.read(cartControllerProvider.notifier);
    cart.clearCart();
    await cart.refreshPricesIncludeTax();
    final order = await restaurantRepo.getActiveOrderForTable(table.id);
    cart.useOrderTax(
        enabled: order?.taxEnabled ?? false,
        rate: order?.taxRate ?? ref.read(cartControllerProvider).taxRate);
    final items = await restaurantRepo.getTableOrderItems(orderId);
    final productRepo = ref.read(productRepositoryProvider);
    for (final item in items) {
      if (itemQuantities != null && !itemQuantities.containsKey(item.id)) {
        continue;
      }
      final qty = itemQuantities?[item.id] ?? item.quantity;
      final product = await productRepo.getProductById(item.productId);
      if (product == null) continue;
      cart.addItem(product,
          quantity: qty,
          customPrice: item.unitPrice,
          taxRate: item.taxRate,
          forceNewEntry: true);
    }
    if (order != null && order.discountValue > 0) {
      final gross = items.fold<double>(
          0, (sum, i) => sum + i.quantity * i.unitPrice);
      if (order.discountType == 'percent') {
        cart.setDiscount(order.discountValue);
      } else if (order.discountType == 'amount' && gross > 0) {
        cart.setDiscount(order.discountValue / gross * 100);
      }
    }
    return ref.read(cartControllerProvider).total;
  }

  @override
  Future<SplitCharge?> choosePayment(double chargeTotal) async {
    final ctx = context();
    if (!ctx.mounted) return null;
    final cartState = ref.read(cartControllerProvider);
    final result = await showModalBottomSheet<PaymentResult>(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: PaymentSheet(
          total: chargeTotal,
          subtotal: cartState.netSubtotal,
          discount: cartState.totals.totalDiscount,
          tax: cartState.totals.taxAmount,
          onConfirm: (r) => Navigator.pop(c, r),
          onCancel: () => Navigator.pop(c),
        ),
      ),
    );
    // إلغاءُ الدفع ⇒ null ⇒ لا حجزَ ولا ترحيل.
    if (result == null) return null;
    return () => _chargeFilledCart(chargeTotal, result);
  }

  Future<int> _chargeFilledCart(double chargeTotal, PaymentResult result) async {
    if (!context().mounted) {
      throw SplitSaleRejected(tr('تعذّر إتمام التقسيم'));
    }
    final checkout = ref.read(checkoutControllerProvider.notifier);
    final ok = await checkout.processPayment(
      method: result.method,
      total: chargeTotal,
      cashAmount: result.cashAmount,
      bankAmount: result.bankAmount,
      clickAmount: result.clickAmount,
      bankSafeId: ref.read(cartControllerProvider).bankSafeId,
      customerId: result.customerId,
      saleType: 'table',
    );
    if (!ok) {
      throw SplitSaleRejected(
          ref.read(checkoutControllerProvider).error ?? 'فشل الدفع');
    }
    final id = ref.read(checkoutControllerProvider).lastInvoiceId;
    if (id == null) throw Exception('تعذّر الحصول على رقم الفاتورة');
    _lastInvoiceId = id;
    return id;
  }

  @override
  void onPartSettled(SplitPart part) {
    onSettled(part.amount);
    final invoiceId = _lastInvoiceId;
    if (invoiceId == null) return;
    // إيصالٌ مستقلٌّ لكلّ شخص عبر مسار قالب `sales_receipt` المعتاد. فشلُ
    // الطباعة لا يُبطل تسويةً رُحِّلت؛ يُبلَّغ فقط.
    () async {
      try {
        final ok = await ref.read(printingServiceProvider).printReceipt(invoiceId);
        final ctx = context();
        if (!ok && ctx.mounted) {
          AppToast.show(
              ctx,
              tr('تعذّرت طباعة إيصال {p0} — أعد الطباعة من الفواتير',
                  {'p0': part.displayName ?? part.label}),
              type: ToastType.warning);
        }
      } catch (_) {}
    }();
  }
}
