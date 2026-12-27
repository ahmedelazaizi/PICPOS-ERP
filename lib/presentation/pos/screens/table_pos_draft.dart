part of 'pos_table_service_screen.dart';

// الطلبُ مسوّدةً: ما على الشاشة مقابل المحفوظ، وحفظُه بلا إرسالٍ ولا دفع،
// والخروجُ من الشاشة، وتعديلُ ما وصل المطبخ.

mixin _TablePosDraftMixin
    on
        ConsumerState<TablePosScreen>,
        _TablePosOperationsMixin,
        _TablePosKitchenMixin {
  /// كمّيّاتُ الطلب كما حُمِّلت أو حُفظت.
  Map<int, double> _saved = const {};

  Map<int, double> _onScreen() {
    final out = <int, double>{};
    for (final i in ref.read(cartControllerProvider).items) {
      out[i.productId] = (out[i.productId] ?? 0) + i.quantity;
    }
    return out;
  }

  @override
  void _markSaved() => _saved = _onScreen();

  bool get _dirty {
    final now = _onScreen();
    return {...now.keys, ..._saved.keys}
        .any((id) => ((now[id] ?? 0) - (_saved[id] ?? 0)).abs() > 1e-9);
  }

  TableSessionSnapshot? get _session =>
      ref.read(liveTableSessionsProvider).value?[widget.tableId];

  List<OrderCartRow> _rowsOf(CartState cart, TableSessionSnapshot? session) =>
      orderCartRows(
        items: cart.items,
        sent: session?.sent ?? const {},
        states: session?.states ?? const {},
        names: session?.kitchenNames ?? const {},
      );

  @override
  bool get _awaitsCorrection => _rowsOf(ref.read(cartControllerProvider),
      _session).any((r) => r.kind == OrderRowKind.cancelled);

  /// إجماليُّ ما على الشاشة بخصم الطلب وضريبته: `TableOrderTotals`، المحرّكُ الذي
  /// يُحصَّل به. عرضٌ وحدَه؛ والتحصيلُ يعيد القراءةَ من الطلب.
  TableOrderTotals _totalsOf(CartState cart, TableSessionSnapshot? session) =>
      TableOrderTotals.compute(
        lines: [
          for (final i in cart.items)
            TableOrderLine(
              quantity: i.quantity,
              unitPrice: i.effectivePrice,
              taxRate: i.taxRate,
              taxExempt: i.taxExempt,
            ),
        ],
        discountType: session?.discountType,
        discountValue: session?.discountValue ?? 0,
        taxEnabled: cart.taxEnabled,
        taxPercent: TableOrderTotals.taxPercentFromRate(cart.taxRate),
        pricesIncludeTax: cart.pricesIncludeTax,
      );

  /// يحفظ ما على الشاشة على الطلب بلا إرسالٍ ولا دفع. الرئيسي يرفضه إن غيّر
  /// جهازٌ آخر الطلبَ منذ فُتحت الشاشة.
  Future<bool> _saveDraft() async {
    final orderId = ref.read(posControllerProvider).orderId;
    final live = _session?.orderId;
    // تعذّر تحميلُ الطلب يُبقي معرّفَ طلبٍ سابق: لا يُكتب عليه.
    if (orderId == null || (live != null && live != orderId)) {
      AppToast.show(context, tr('لا يوجد طلب مفتوح لهذه الطاولة'),
          type: ToastType.warning);
      return false;
    }
    final user = ref.read(authProvider).user;
    try {
      await ref.read(tableKitchenDispatchProvider).submitCart(
            orderId: orderId,
            lines: _kitchenCartLinesOf(ref),
            sendToKitchen: false,
            userId: user?.id ?? 0,
            userName: user?.displayName ?? tr('مجهول'),
          );
    } on TableTransitionException catch (e) {
      if (mounted) await showTableHostMessage(context, e.message);
      return false;
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('تعذّر حفظ الطلب: {e}', {'e': e}),
            type: ToastType.error);
      }
      return false;
    }
    _markSaved();
    return mounted;
  }

  void _leave() {
    // السلّةُ نفسُها للبيع السريع: لا تبقى عليها أصنافُ الطاولة ولا ضريبتُها.
    ref.read(cartControllerProvider.notifier).clearCart();
    Navigator.of(context).pop();
  }

  /// «حفظ ورجوع».
  Future<void> _saveAndBack() async {
    final cart = ref.read(cartControllerProvider);
    if (cart.items.isEmpty && _awaitsCorrection) {
      await showTableHostMessage(context,
          tr('حُذفت أصناف وصلت المطبخ. أرسل التصحيح للمطبخ أولاً.'));
      return;
    }
    if (_dirty) {
      final notes = _rowsOf(cart, _session).any((r) =>
          r.kind == OrderRowKind.fresh && (r.note?.trim().isNotEmpty ?? false));
      if (notes && !await _confirmNotesLost()) return;
      if (!mounted || !await _saveDraft()) return;
    }
    if (!mounted) return;
    if (cart.items.isEmpty) return _leaveEmpty();
    AppToast.show(context, tr('حُفظ الطلب. لم يُرسل للمطبخ ولم يُحصَّل.'),
        type: ToastType.success);
    _leave();
  }

  /// ملاحظةُ الصنف وإضافاتُه تنتقل إلى تذكرة المطبخ عند الإرسال، ولا تُحفظ على
  /// الطلب قبله.
  Future<bool> _confirmNotesLost() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(tr('ملاحظات لم تُرسل')),
            content: Text(tr(
                'ملاحظات الأصناف الجديدة وإضافاتها تُحفظ مع أمر المطبخ عند الإرسال فقط. إن حفظت الآن بلا إرسال بقيت الأصناف وضاعت ملاحظاتها.')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('متابعة الطلب')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('حفظ بلا ملاحظات')),
              ),
            ],
          ),
        ),
      ) ??
      false;

  /// الرجوع: بلا تغييرٍ يخرج، ومع تغييرٍ يسأل.
  Future<void> _handleBack() async {
    if (!_dirty) {
      if (ref.read(cartControllerProvider).items.isEmpty) return _leaveEmpty();
      _leave();
      return;
    }
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('الطلب فيه تغييرات لم تُحفظ')),
          content: Text(
              tr('احفظها على الطلب دون إرسالها للمطبخ، أو اخرج دون حفظها.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('متابعة الطلب')),
            ),
            TextButton(
              key: const Key('leave_without_saving'),
              onPressed: () => Navigator.pop(ctx, false),
              style: TextButton.styleFrom(
                  foregroundColor: ctx.restaurantRedInk),
              child: Text(tr('خروج دون حفظ')),
            ),
            ElevatedButton(
              key: const Key('leave_and_save'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('حفظ ورجوع')),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    choice ? await _saveAndBack() : _leave();
  }

  /// طلبٌ بلا أصناف: تعود الطاولةُ متاحة.
  Future<void> _leaveEmpty() async {
    final repo = ref.read(restaurantRepositoryProvider);
    ref.read(cartControllerProvider.notifier).clearCart();
    try {
      await repo.updateTableStatus(widget.tableId, 'available');
    } on TableTransitionException catch (e) {
      // الرفضُ يُعرَض ولا يحبس الكاشيرَ في الشاشة.
      if (mounted) {
        AppToast.show(context, e.message, type: ToastType.error);
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// حسابُ الضيف يُطبع من الطلب المحفوظ، فيُحفظ ما على الشاشة قبله.
  Future<void> _printBill() async {
    if (_dirty && !await _saveDraft()) return;
    if (mounted) await widget.onPrintBill?.call(context);
  }

  /// «إفراغ الجديد»: يحذف ما لم يُرسَل وحدَه.
  Future<void> _clearFresh(List<OrderCartRow> rows) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('إفراغ الجديد')),
          content: Text(
              tr('ستُحذف الأصناف التي لم تُرسل للمطبخ. المرسل يبقى كما هو.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('إلغاء')),
            ),
            ElevatedButton(
              key: const Key('confirm_clear_fresh'),
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantColors.red),
              child: Text(tr('حذف الجديد')),
            ),
          ],
        ),
      ),
    );
    if (sure != true || !mounted) return;
    final cart = ref.read(cartControllerProvider.notifier);
    final fresh = [
      for (final r in rows)
        if (r.kind == OrderRowKind.fresh) r,
    ]..sort((a, b) => b.cartIndex!.compareTo(a.cartIndex!));
    // من الآخر: الحذفُ لا يزيح موضعَ ما لم يُعالَج بعد.
    for (final r in fresh) {
      r.sentPart > 0
          ? cart.updateQuantity(r.cartIndex!, r.sentPart)
          : cart.removeFromCart(r.cartIndex!);
    }
  }

  /// إنقاصُ صنفٍ وصل المطبخ: بصلاحيةٍ وسبب، ثم تذكرةُ إلغاءٍ بالفرق عند الإرسال.
  Future<void> _correctSent(OrderCartRow row) async {
    if (!await ensureTableAction(ref, context, PermissionCodes.tablesCancel,
            tr('تعديل صنف مرسل للمطبخ')) ||
        !mounted) {
      return;
    }
    final result = await showDialog<({double quantity, String reason})>(
      context: context,
      builder: (_) => _CorrectSentDialog(row: row),
    );
    if (result == null || !mounted) return;
    final items = ref.read(cartControllerProvider).items;
    final index = row.cartIndex!;
    if (index >= items.length || items[index].productId != row.productId) {
      return;
    }
    final quantity =
        items[index].quantity - (row.quantity - result.quantity);
    final cart = ref.read(cartControllerProvider.notifier);
    quantity <= 1e-9
        ? cart.removeFromCart(index)
        : cart.updateQuantity(index, quantity);
    final user = ref.read(authProvider).user;
    try {
      await ref.read(activityLogRepositoryProvider).logActivity(
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
            action: 'table_items',
            entityType: 'table',
            entityId: widget.tableId,
            description: tr(
                'تعديل صنف مرسل على {p0}: {p1} من {p2} إلى {p3} — السبب: {p4}', {
              'p0': widget.tableName,
              'p1': row.name,
              'p2': quantityText(row.quantity),
              'p3': quantityText(result.quantity),
              'p4': result.reason,
            }),
          );
    } catch (e) {
      AppLogger.instance.warning('Sent item change not logged: $e');
    }
  }
}

class _CorrectSentDialog extends StatefulWidget {
  const _CorrectSentDialog({required this.row});
  final OrderCartRow row;

  @override
  State<_CorrectSentDialog> createState() => _CorrectSentDialogState();
}

class _CorrectSentDialogState extends State<_CorrectSentDialog> {
  final _reason = TextEditingController();
  late double _quantity = widget.row.quantity > 1 ? widget.row.quantity - 1 : 0;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final ready = _reason.text.trim().isNotEmpty && _quantity < row.quantity;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('تعديل صنف مرسل')),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('{p0}: وصل المطبخ منه {p1}. الكمية الصحيحة:',
                  {'p0': row.name, 'p1': quantityText(row.quantity)})),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: const Key('correct_plus'),
                    onPressed: _quantity + 1 < row.quantity
                        ? () => setState(() => _quantity += 1)
                        : null,
                    icon: const Icon(PhosphorIconsBold.plus),
                  ),
                  Text(quantityText(_quantity),
                      style: const TextStyle(
                          fontSize: FontScale.section,
                          fontWeight: FontWeight.w800)),
                  IconButton(
                    key: const Key('correct_minus'),
                    onPressed: _quantity > 0
                        ? () => setState(
                            () => _quantity = _quantity > 1 ? _quantity - 1 : 0)
                        : null,
                    icon: const Icon(PhosphorIconsBold.minus),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('correct_reason'),
                controller: _reason,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration:
                    InputDecoration(labelText: tr('سبب التعديل (إلزامي)')),
              ),
              const SizedBox(height: 8),
              Text(
                tr('يصل المطبخ تذكرة إلغاء بالفرق عند «إرسال التصحيح للمطبخ».'),
                style: TextStyle(
                    fontSize: FontScale.caption, color: context.picposMuted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
          ElevatedButton(
            key: const Key('correct_confirm'),
            onPressed: ready
                ? () => Navigator.pop(context,
                    (quantity: _quantity, reason: _reason.text.trim()))
                : null,
            child: Text(tr('اعتماد التعديل')),
          ),
        ],
      ),
    );
  }
}
