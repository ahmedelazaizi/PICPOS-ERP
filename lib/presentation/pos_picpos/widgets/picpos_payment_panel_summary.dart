part of 'picpos_payment_panel.dart';

/// حجمُ رقم الإجمالي — القسم ١٥ من الوثيقة: بين 43 و52.
const double _kTotalFont = 44;

/// «ملخص الفاتورة»: قبل الخصم، خصمُ السطور، خصمُ الفاتورة، الضريبة، التوصيل،
/// ثم الإجمالي في كتلةٍ كحليّة. كلُّ رقمٍ من `CartState.totals`.
class _SummarySection extends ConsumerWidget {
  final double scale;
  final bool compact;

  const _SummarySection({required this.scale, required this.compact});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = QsTokens.of(context);
    final cart = ref.watch(cartControllerProvider);
    final returnMode = ref.watch(posReturnModeProvider);
    final showSubtotal = ref.watch(showSubtotalInPOSProvider).value ?? true;
    final showTax = ref.watch(showTaxButtonInPOSProvider).value ?? true;
    final totals = cart.totals;
    final green = PicPosText.readableOn(context, t.green);

    Widget line(String key, String label, double value, {bool minus = false}) =>
        _SummaryLine(
          key: ValueKey('qs_summary_$key'),
          label: label,
          value: '${minus ? '−' : ''}${_money(value)}',
          scale: scale,
          color: minus && value > 0 ? green : null,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (returnMode == null) ...[
          if (showSubtotal)
            line('subtotal', tr('المجموع قبل الخصم'), totals.subtotal),
          if (totals.itemDiscounts > 0)
            line(
              'line_discount',
              tr('خصم السطور'),
              totals.itemDiscounts,
              minus: true,
            ),
          if (totals.invoiceDiscount > 0)
            line(
              'invoice_discount',
              tr('خصم الفاتورة'),
              totals.invoiceDiscount,
              minus: true,
            ),
          // المشمولةُ داخلَ الأسعار فلا تُجمع على ما فوقها، والمضافةُ تُجمع.
          if (showTax && cart.taxEnabled)
            line(
              'tax',
              cart.pricesIncludeTax
                  ? tr('الضريبة (مشمولة في الأسعار)')
                  : tr('الضريبة المضافة'),
              totals.taxAmount,
            ),
          if (cart.deliveryFee > 0)
            line('delivery', tr('رسوم التوصيل'), cart.deliveryFee),
          SizedBox(height: 3 * scale),
        ],
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: (compact ? 2 : 4) * scale,
          ),
          decoration: BoxDecoration(
            // ردٌّ للعميل (مرتجع أو صافٍ سالب) يُميَّز عن البيع.
            color: returnMode != null || cart.signedTotal < 0 ? t.red : t.navy,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _FitLabel(
                      returnMode == null
                          ? tr('الإجمالي المطلوب دفعه')
                          : tr('المبلغ المسترد'),
                      style: PicPosText.v(
                        context,
                        FontScale.micro * scale,
                        color: QsTokens.onFill,
                      ),
                    ),
                  ),
                  if (returnMode == null)
                    Text(
                      tr('{p0} سطور', {'p0': cartLinesShown(cart.items).length}),
                      style: PicPosText.v(
                        context,
                        FontScale.micro * scale,
                        color: QsTokens.onFill,
                      ),
                    ),
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Row(
                  textDirection: TextDirection.ltr,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      _paymentPanelTotal(cart, returnMode),
                      key: const ValueKey('picpos_payment_panel_total'),
                      textDirection: TextDirection.ltr,
                      style: PicPosText.v(
                        context,
                        _kTotalFont * scale,
                        color: QsTokens.onFill,
                      ).copyWith(
                        height: compact ? 1 : 1.15,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      // رمزُ العملة الواحد على الشاشة، كبطاقات الأصناف.
                      AppConstants.currencySymbolEn,
                      style: PicPosText.v(
                        context,
                        FontScale.title * scale,
                        color: QsTokens.onFill,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryLine extends StatelessWidget {
  final String label;
  final String value;
  final double scale;
  final Color? color;

  const _SummaryLine({
    super.key,
    required this.label,
    required this.value,
    required this.scale,
    this.color,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _FitLabel(
          label,
          style: PicPosText.l(context, FontScale.caption * scale),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        value,
        textDirection: TextDirection.ltr,
        style: PicPosText.v(
          context,
          FontScale.bodySmall * scale,
          color: color,
        ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    ],
  );
}

/// «متابعة الدفع» وتحته الطرقُ المختصرة: كلُّها تفتح حوارَ الدفع نفسَه.
class _PaySection extends ConsumerWidget {
  final PicPosPaymentPanel panel;
  final double scale;
  final double btnHeight;
  final double btnFont;
  final bool isEmpty;
  final bool compact;

  const _PaySection({
    required this.panel,
    required this.scale,
    required this.btnHeight,
    required this.btnFont,
    required this.isEmpty,
    required this.compact,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = QsTokens.of(context);
    final returnMode = ref.watch(posReturnModeProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tooltip(
          message: returnMode == null
              ? '${tr('حفظ الفاتورة وطباعتها وفتح الدرج')} · F4'
              : tr('حفظ المرتجع وردّ المبلغ'),
          child: SizedBox(
            height: btnHeight + (compact ? 12 : 14),
            child: ElevatedButton(
              key: const Key('qs_pay'),
              onPressed: isEmpty ? null : panel.onCheckout,
              style: ElevatedButton.styleFrom(
                backgroundColor: t.green,
                foregroundColor: QsTokens.onFill,
                disabledBackgroundColor: context.picposHairline,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Icon(PhosphorIconsBold.money, size: btnFont + 8),
                    const SizedBox(width: 8),
                    Text(
                      _paymentCheckoutLabel(returnMode),
                      style: TextStyle(
                        fontSize: btnFont + 5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (returnMode == null && !isEmpty) ...[
                      const SizedBox(width: 8),
                      const QsKeyChip('F4', ink: QsTokens.onFill),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (panel.onPayWith != null) _methods(context, ref, panel.onPayWith!),
      ],
    );
  }

  Widget _methods(
    BuildContext context,
    WidgetRef ref,
    ValueChanged<String> payWith,
  ) {
    final cart = ref.watch(cartControllerProvider);
    final cashId = ref.watch(posCashCustomerIdProvider).value;
    // نفسُ قرار حوار الدفع (`resolveAllowedPaymentMethods`): طريقةٌ لا يملكها
    // الكاشيرُ أو أطفأها الإعدادُ لا يظهر زرُّها.
    final allowed = resolveAllowedPaymentMethods(
      permissions: ref.watch(currentUserPermissionsProvider).value,
      enabledBySetting: ref.watch(posEnabledPaymentMethodsProvider).value,
      isPlatformCustomer: const [
        'talabat',
        'careem',
        'ashyae',
      ].contains(cart.priceLevel),
    );
    // في المرتجع والاستبدال وصافي النقد لا يُسأل عن طريقة.
    final blocked =
        isEmpty ||
        cart.hasReturnLines ||
        ref.watch(posReturnModeProvider) != null ||
        ref.watch(posExchangeModeProvider) != null;
    final registered = !picPosTakesOneTimeName(cart, cashId);

    final methods = [
      ('cash', tr('نقدي'), PhosphorIconsBold.money, tr('دفع نقدي واحتساب الباقي')),
      ('card', tr('بطاقة'), PhosphorIconsBold.creditCard, tr('دفع ببطاقة بنكية')),
      (
        'multiple',
        tr('مختلط'),
        PhosphorIconsBold.splitVertical,
        tr('تقسيم المبلغ بين النقد والبنك'),
      ),
      (
        'credit',
        tr('على الحساب'),
        PhosphorIconsBold.userCircle,
        registered
            ? tr('تسجيل الفاتورة على حساب العميل')
            : tr('اختر عميلاً مسجلاً للبيع على الحساب'),
      ),
    ].where((m) => allowed.contains(m.$1)).toList();
    if (methods.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: (compact ? 3 : 5) * scale),
      child: Row(
        children: [
          for (final (index, (id, label, icon, hint)) in methods.indexed) ...[
            if (index > 0) SizedBox(width: 4 * scale),
            Expanded(
              child: _PayMethodButton(
                key: Key('qs_pay_$id'),
                label: label,
                icon: icon,
                hint: hint,
                onTap: blocked || (id == 'credit' && !registered)
                    ? null
                    : () => payWith(id),
                height: btnHeight + (compact ? 6 : 12),
                font: btnFont - 1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
