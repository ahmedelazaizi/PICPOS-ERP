part of 'picpos_payment_panel.dart';

/// «العميل والطلب»: العميل ونقاطُه، عميلٌ جديد/اسمٌ نصّي، نوعُ الطلب، الخصمُ
/// والضريبة، والسندُ المالي.
class _CustomerSection extends ConsumerWidget {
  final PicPosPaymentPanel panel;
  final double scale;
  final double btnHeight;
  final double btnFont;
  final bool compact;

  const _CustomerSection({
    required this.panel,
    required this.scale,
    required this.btnHeight,
    required this.btnFont,
    required this.compact,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showCustomer = ref.watch(showAddCustomerInPOSProvider).value ?? true;
    final showAdhoc =
        showCustomer &&
        (ref.watch(showAdhocCustomerInPOSProvider).value ?? true);
    final showOrderType = ref.watch(showOrderTypeInPOSProvider).value ?? true;
    final showTax = ref.watch(showTaxButtonInPOSProvider).value ?? true;
    final showDiscount =
        ref.watch(showDiscountButtonInPOSProvider).value ?? true;
    final cart = ref.watch(cartControllerProvider);
    final cashId = ref.watch(posCashCustomerIdProvider).value;
    final returning = ref.watch(posReturnModeProvider) != null;
    final gap = (compact ? 2 : 4) * scale;

    final customerButtons = <Widget>[
      if (showCustomer && panel.onNewCustomer != null)
        _QsButton(
          key: const Key('qs_new_customer'),
          label: tr('+ عميل جديد'),
          icon: PhosphorIconsBold.userPlus,
          onTap: panel.onNewCustomer,
          hint: tr('إضافة عميل واختياره لهذه الفاتورة'),
          height: btnHeight,
          font: btnFont,
          active: true,
        ),
      if (showAdhoc)
        _QsButton(
          key: const Key('qs_adhoc_name'),
          label: tr('اسم نصي'),
          icon: PhosphorIconsBold.pencilSimple,
          // الاسمُ النصّيُّ للبيع النقديّ وحده: لا يغيّر اسمَ عميلٍ مسجَّل.
          onTap: picPosTakesOneTimeName(cart, cashId)
              ? () async {
                  await editPicPosOneTimeCustomer(context, ref);
                  panel.onDialogClosed?.call();
                }
              : null,
          hint: tr('اسم يُطبع على الفاتورة دون إنشاء حساب'),
          height: btnHeight,
          font: btnFont,
        ),
    ];

    final amountButtons = <Widget>[
      if (showDiscount)
        _QsButton(
          label: cart.hasInvoiceDiscount
              ? tr('خصم {p0}', {
                  'p0': cart.invoiceDiscountAmount != null
                      ? _money(cart.totals.invoiceDiscount)
                      : NumberUtils.formatPercent(cart.discountPercent),
                })
              : tr('الخصم'),
          icon: PhosphorIconsBold.tag,
          onTap: panel.onEditDiscount,
          hint: tr('خصم على الفاتورة كلها'),
          shortcut: 'F8',
          active: cart.hasInvoiceDiscount,
          height: btnHeight,
          font: btnFont,
        ),
      if (showTax)
        _QsButton(
          label: tr('الضريبة %'),
          icon: PhosphorIconsBold.receipt,
          // محروسٌ بـ`pos_tax_toggle`: يغيّر ما يدفعه العميلُ وما يُرحَّل ضريبة.
          onTap: () async {
            if (!await ensureTaxTogglePermission(ref, context)) return;
            ref
                .read(cartControllerProvider.notifier)
                .toggleTax(!cart.taxEnabled);
          },
          hint: cart.taxEnabled
              ? tr('إيقاف الضريبة على هذه الفاتورة')
              : tr('تفعيل الضريبة على هذه الفاتورة'),
          active: cart.taxEnabled,
          height: btnHeight,
          font: btnFont,
        ),
    ];

    final voucher =
        showPicPosCustomerVoucher(
          ref.watch(currentUserPermissionsProvider).value ?? const <String>[],
        )
        ? panel.onCustomerVoucher
        : null;
    final voucherButton = voucher == null
        ? null
        : _QsButton(
            key: const Key('qs_customer_voucher'),
            label: tr('سند مالي'),
            icon: PhosphorIconsBold.swap,
            onTap: voucher,
            hint: tr('سند مستقل لحساب العميل دون تغيير الفاتورة'),
            shortcut: 'Alt+V',
            active: true,
            height: compact ? btnHeight : btnHeight + 4,
            font: btnFont,
          );
    // النافذةُ القصيرة: السندُ بجوار «داخلي/توصيل» فيبقى صفُّ «فتح الدرج /
    // مصاريف» فوق الطيّة.
    final voucherBesideOrder = compact && showOrderType;
    final orderType = _OrderTypeRow(
      cart: cart,
      height: btnHeight,
      font: btnFont,
    );
    // بطاقةُ العميل للاختيار؛ وحين يُخفي الإعدادُ الزرَّ تبقى للعرض وحده إن كان
    // على الفاتورة عميلٌ أو اسمٌ (F5 لا يتبع هذا الإعداد).
    final hasCustomer =
        !picPosTakesOneTimeName(cart, cashId) ||
        (cart.adhocCustomerName?.trim().isNotEmpty ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact && (showCustomer || showOrderType))
          _SectionTitle(tr('العميل والطلب'), scale: scale),
        if (showCustomer || hasCustomer) ...[
          _CustomerCard(
            key: Key(showCustomer ? 'qs_customer_card' : 'qs_customer_readonly'),
            onTap: showCustomer ? panel.onPickCustomer : null,
            scale: scale,
            compact: compact,
          ),
        ],
        // لا يشغل مكاناً حين لا عميل أو لا برنامجَ نقاط.
        // غيرُ ثابتٍ: النسخةُ الثابتةُ لا يُعاد بناؤها عند تبديل اللغة.
        // ignore: prefer_const_constructors
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          // ignore: prefer_const_constructors
          child: PicPosPointsSegment(),
        ),
        if (showCustomer || hasCustomer) SizedBox(height: gap),
        _PairGrid(gap: gap, children: customerButtons),
        if (showOrderType)
          Padding(
            padding: EdgeInsets.only(bottom: gap),
            child: voucherBesideOrder && voucherButton != null
                ? Row(
                    children: [
                      Expanded(child: orderType),
                      SizedBox(width: gap),
                      Expanded(child: voucherButton),
                    ],
                  )
                : orderType,
          ),
        if (!returning) _PairGrid(gap: gap, children: amountButtons),
        if (!voucherBesideOrder && voucherButton != null)
          Padding(
            padding: EdgeInsets.only(bottom: gap),
            child: voucherButton,
          ),
      ],
    );
  }
}

/// بطاقةُ العميل: الاسمُ وتحته حالتُه (نقديٌّ بلا حساب، أو رصيدُ المسجَّل).
class _CustomerCard extends ConsumerWidget {
  /// `null` ⇒ للعرض وحده.
  final VoidCallback? onTap;
  final double scale;
  final bool compact;

  const _CustomerCard({
    super.key,
    required this.onTap,
    required this.scale,
    required this.compact,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = QsTokens.of(context);
    final cart = ref.watch(cartControllerProvider);
    // S4.4 — على العميل النقديّ (أو بلا عميل) يُعرض الاسمُ الحرّ إن كُتب.
    final cashId = ref.watch(posCashCustomerIdProvider).value;
    final registered = !picPosTakesOneTimeName(cart, cashId);
    final typed = cart.adhocCustomerName?.trim() ?? '';
    final adhoc = !registered && typed.isNotEmpty;
    final title = registered
        ? cart.selectedCustomerName ?? '#${cart.selectedCustomerId}'
        : adhoc
        ? tr('عميل نقدي: {p0}', {'p0': typed})
        : tr('عميل نقدي');
    final highlighted = registered || adhoc;
    final bg = highlighted
        ? Color.alphaBlend(t.blue.withValues(alpha: 0.08), t.card)
        : t.card;
    final accent = PicPosText.readableOn(context, t.blue, on: bg);
    // نفسُ عمود `parties.balance` الذي يقرؤه كشفُ الحساب: مدينٌ أحمر ودائنٌ أخضر.
    final balance = registered
        ? ref
              .watch(allCustomersProvider)
              .value
              ?.where((p) => p.id == cart.selectedCustomerId)
              .firstOrNull
              ?.balance
        : null;
    final subtitle = registered
        ? balance == null
              ? tr('عميل مسجل')
              : tr('الرصيد: {p0}', {'p0': _money(balance)})
        : adhoc
        ? tr('اسم نصي · بلا حساب')
        : tr('نقدي افتراضي · بلا حساب');
    final subtitleStyle = PicPosText.l(context, FontScale.micro * scale);

    final card = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 8,
            vertical: compact ? 0 : 4 * scale,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: highlighted ? accent : t.hairline),
          ),
          child: Row(
            children: [
              Icon(
                PhosphorIconsBold.user,
                size: IconScale.action,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PicPosText.v(
                        context,
                        FontScale.bodySmall * scale,
                        color: highlighted ? accent : t.ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: balance == null || balance == 0
                          ? subtitleStyle
                          : subtitleStyle.copyWith(
                              color: PicPosText.readableOn(
                                context,
                                balance > 0 ? t.red : t.green,
                                on: bg,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                QsKeyChip('F5', ink: PicPosText.labelOf(context)),
            ],
          ),
        ),
    );
    if (onTap == null) return card;
    return Tooltip(
      message: '${tr('ابحث عن عميل بالاسم أو الهاتف')} · F5',
      child: card,
    );
  }
}

/// «داخلي / توصيل» مفتاحٌ واحدٌ بشطرين.
class _OrderTypeRow extends ConsumerWidget {
  final CartState cart;
  final double height;
  final double font;

  const _OrderTypeRow({
    required this.cart,
    required this.height,
    required this.font,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = QsTokens.of(context);
    final controller = ref.read(cartControllerProvider.notifier);
    final showDelivery = ref.watch(showDeliveryButtonProvider).value ?? true;
    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: t.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: t.hairline),
      ),
      child: Row(
        children: [
          // «داخلي» بلا حراسةٍ عن قصد: الرجوعُ إلى الوضع الافتراضيّ ليس فعلاً
          // يُراقَب، وحراستُه كانت تحبس الكاشيرَ في «توصيل» بعد لمسةٍ خاطئة.
          Expanded(
            child: _OrderTypeHalf(
              label: tr('داخلي'),
              icon: PhosphorIconsBold.storefront,
              selected: cart.orderType == 'internal',
              onTap: () => controller.setOrderType('internal'),
              font: font,
            ),
          ),
          if (showDelivery)
            Expanded(
              child: _OrderTypeHalf(
                label: tr('توصيل'),
                icon: PhosphorIconsBold.moped,
                selected: cart.orderType == 'delivery',
                // `pos_delivery` — قرارُ المالك 2026-08-13.
                onTap: () async {
                  if (!await ensureDeliveryPermission(ref, context)) return;
                  controller.setOrderType('delivery');
                },
                font: font,
              ),
            ),
        ],
      ),
    );
  }
}

class _OrderTypeHalf extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final double font;

  const _OrderTypeHalf({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.font,
  });

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    final ink = selected
        ? PicPosText.readableOn(context, t.blue)
        : PicPosText.labelOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: double.infinity,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: selected
            ? BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: t.hairline),
              )
            : null,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            children: [
              Icon(icon, size: IconScale.compact, color: ink),
              const SizedBox(width: 5),
              Text(
                label,
                style: PicPosText.v(context, font, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
