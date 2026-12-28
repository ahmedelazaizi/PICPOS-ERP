part of 'picpos_payment_panel.dart';

/// «عمليات الفاتورة»: كلُّ زرٍّ خلف إعداد إظهاره في «أزرار نقطة البيع»، ومعه
/// صلاحيتُه حيث يُخفى الزرُّ عمّن لا يملكها.
class _OperationsSection extends ConsumerWidget {
  final PicPosPaymentPanel panel;
  final double scale;
  final double btnHeight;
  final double btnFont;

  /// لا شيءَ يُحفَظ أو يُعلَّق ([_saveBlocked]).
  final bool isEmpty;
  final bool compact;

  const _OperationsSection({
    required this.panel,
    required this.scale,
    required this.btnHeight,
    required this.btnFont,
    required this.isEmpty,
    required this.compact,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool shown(FutureProvider<bool> p) => ref.watch(p).value ?? true;
    final showSaveOnly = shown(showSaveOnlyInPOSProvider);
    final showLastInvoice = shown(showLastInvoiceButtonProvider);
    final showPrevious = shown(showPreviousInvoicesButtonProvider);
    final showHold = shown(showHoldButtonInPOSProvider);
    final showDrawer = shown(showDrawerButtonInPOSProvider);
    final showExpense = shown(showExpenseButtonInPOSProvider);
    // CON-U (قرار المالك 2026-12-16): الزرّان يُخفَيان عمّن لا يملك المنحة
    // (`pos_return` / `pos_exchange`)؛ وأثناء تحميل الصلاحيات يبقيان مخفيَّين.
    final perms =
        ref.watch(currentUserPermissionsProvider).asData?.value ??
        const <String>[];
    final showReturn =
        shown(showReturnButtonInPOSProvider) &&
        showQuickReturnButtonCodes(perms);
    final showExchange =
        shown(showExchangeButtonInPOSProvider) &&
        showExchangeButtonCodes(perms);
    final heldCount = showHold
        ? ref.watch(heldOrdersProvider).value?.length ?? 0
        : 0;

    // كلُّ وضعٍ (مرتجع/استبدال) يعطّل الآخرَ والنفسَ: فتحُ الثاني فوق الأوّل
    // كان يستبدل اختياراً ضُبط بعناية بلا تأكيد. ويعطّل «المعلقة»: استرجاعُ
    // الطلب يحذفه من القاعدة، ثم يمحو حفظُ المرتجع السلّةَ فيضيع نهائياً.
    final inMode =
        ref.watch(posReturnModeProvider) != null ||
        ref.watch(posExchangeModeProvider) != null;

    _QsButton button(
      String label,
      IconData icon,
      VoidCallback? onTap, {
      required String hint,
      String? shortcut,
      bool active = false,
    }) => _QsButton(
      label: label,
      icon: icon,
      onTap: onTap,
      hint: hint,
      shortcut: shortcut,
      active: active,
      height: btnHeight,
      font: btnFont,
    );

    final returns = <Widget>[
      if (showReturn)
        button(
          tr('مرتجع سريع'),
          PhosphorIconsBold.arrowUUpLeft,
          inMode ? null : panel.onQuickReturn,
          hint: tr('إرجاع أصناف من فاتورة سابقة'),
          shortcut: 'F10',
        ),
      if (showExchange)
        button(
          tr('استبدال'),
          PhosphorIconsBold.arrowsLeftRight,
          inMode ? null : panel.onExchange,
          hint: tr('استبدال أصناف من فاتورة سابقة واحتساب الفرق'),
        ),
    ];
    final pairs = <Widget>[
      // غيرُ معطَّلةٍ على السلّة الفارغة: هي وقتُ استعمالها (البيعةُ خلصت
      // والعميلُ رجع يطلب الإيصال).
      if (showLastInvoice)
        button(
          tr('الفاتورة السابقة'),
          PhosphorIconsBold.receipt,
          panel.onLastInvoice,
          hint: tr('عرض آخر فاتورة أو إعادة طباعتها'),
          shortcut: 'F3',
        ),
      if (showPrevious)
        button(
          tr('الفواتير'),
          PhosphorIconsBold.files,
          panel.onPreviousInvoices,
          hint: tr('البحث في الفواتير السابقة'),
        ),
      if (!compact) ...returns,
      if (showHold)
        button(
          tr('تعليق الفاتورة'),
          PhosphorIconsBold.pauseCircle,
          isEmpty || inMode ? null : panel.onHold,
          hint: tr('حفظ مؤقت بلا رقم ولا قيد ولا خصم مخزون'),
          shortcut: 'F6',
        ),
      if (showHold)
        button(
          tr('المعلقة ({count})', {'count': heldCount}),
          PhosphorIconsBold.clock,
          inMode ? null : panel.onHeldOrders,
          hint: tr('استعادة فاتورة معلقة'),
          shortcut: 'F7',
        ),
      // في النافذة القصيرة قد ينزل آخرُ صفٍّ تحت الطيّة، فالتعليقُ والمعلقة قبله.
      if (compact) ...returns,
      if (showDrawer)
        button(
          tr('فتح الدرج'),
          PhosphorIconsBold.lockKey,
          panel.onOpenDrawer,
          hint: tr('فتح درج النقد بلا بيع'),
        ),
      if (showExpense)
        button(
          tr('مصاريف'),
          PhosphorIconsBold.wallet,
          panel.onExpense,
          hint: tr('تسجيل مصروف من الصندوق'),
        ),
    ];
    if (!showSaveOnly && pairs.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact)
          Divider(height: 7 * scale, thickness: 1, color: QsTokens.of(context).hairline)
        else
          _SectionTitle(tr('عمليات الفاتورة'), scale: scale),
        if (showSaveOnly)
          Padding(
            padding: EdgeInsets.only(bottom: (compact ? 2 : 4) * scale),
            child: button(
              tr('حفظ الفاتورة'),
              PhosphorIconsBold.floppyDisk,
              isEmpty ? null : panel.onSave,
              hint: tr('يعتمد الفاتورة ويرحّلها دون طباعة'),
              shortcut: 'F2',
              active: true,
            ),
          ),
        _PairGrid(gap: (compact ? 2 : 4) * scale, children: pairs),
      ],
    );
  }
}
