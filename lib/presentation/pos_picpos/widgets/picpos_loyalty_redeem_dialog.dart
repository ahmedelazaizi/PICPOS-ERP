import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../core/utils/number_utils.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/loyalty_redeem_rules.dart';
import '../../../services/network_service.dart';
import '../../pos/providers/cart_controller.dart';

/// «استخدام النقاط» في POS — خصمُ فاتورةٍ **قبل الضريبة** (قرار المحاسب):
/// يُدخل الكاشيرُ قيمةً أو نسبةً أو نقاطاً، فتُحوَّل بقيمة النقطة في البرنامج
/// وتُطبَّق على خصم الفاتورة (فتنقص الضريبةُ مع الوعاء). تُعرض المعاينةُ
/// (الخصم، النقاط المستهلَكة، الإجمالي الجديد) والأخطاءُ بالعربية.
Future<void> showPicPosLoyaltyRedeemDialog(
  BuildContext context,
  WidgetRef ref,
  int customerId,
) async {
  final db = ref.read(databaseProvider);
  final terms = await db.loyaltyRedeemTermsFor(customerId);
  if (!context.mounted) return;
  if (terms == null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(loyaltyNoProgramMessage())));
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _RedeemDialog(terms: terms),
  );
}

class _RedeemDialog extends ConsumerStatefulWidget {
  const _RedeemDialog({required this.terms});
  final LoyaltyRedeemTerms terms;

  @override
  ConsumerState<_RedeemDialog> createState() => _RedeemDialogState();
}

class _RedeemDialogState extends ConsumerState<_RedeemDialog> {
  final _ctrl = TextEditingController();
  LoyaltyRedeemMode _mode = LoyaltyRedeemMode.value;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// الحالةُ بلا استبدالٍ سابق، ليُحسب الصافي بعد الخصم اليدويّ فقط.
  CartState get _base =>
      ref.read(cartControllerProvider).copyWith(loyaltyRedeemValue: 0);

  double get _net {
    final t = _base.totals;
    return FinancialUtils.round(t.subtotal - t.itemDiscounts - t.invoiceDiscount);
  }

  LoyaltyRedeemResult? _resolve() {
    final amount = NumberUtils.tryParseLocale(_ctrl.text.trim());
    if (amount == null || amount <= 0) return null;
    return resolveLoyaltyRedeem(
      spec: LoyaltyRedeemSpec(_mode, amount),
      terms: widget.terms,
      net: _net,
    );
  }

  String _money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  @override
  Widget build(BuildContext context) {
    final r = _resolve();
    final plan = r?.plan;
    final base = _base;
    final newTotal =
        plan == null ? null : base.copyWith(loyaltyRedeemValue: plan.value).total;
    final maxValue = resolveLoyaltyRedeem(
      spec: const LoyaltyRedeemSpec(LoyaltyRedeemMode.value, 1),
      terms: widget.terms,
      net: _net,
    ).maxValue;
    final isClient = NetworkService.instance.isClient ||
        NetworkService.instance.isMirror;
    final current = ref.watch(cartControllerProvider).loyaltyRedeemValue;

    return AlertDialog(
      title: Text(tr('استخدام النقاط')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(
                'الرصيد: {p0} نقطة (النقطة = {p1})',
                {'p0': widget.terms.balance, 'p1': widget.terms.valuePerPoint},
              )),
              const SizedBox(height: 4),
              Text(
                tr(
                  'الخصم بالنقاط يُحسب قبل الضريبة. الحد الأقصى المتاح الآن: {p0}',
                  {'p0': _money(maxValue)},
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (isClient)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    tr('يتطلب اتصالاً بالخادم لحظة إتمام البيع.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final m in LoyaltyRedeemMode.values)
                    ChoiceChip(
                      label: Text(m == LoyaltyRedeemMode.value
                          ? tr('قيمة')
                          : m == LoyaltyRedeemMode.percent
                              ? tr('نسبة %')
                              : tr('نقاط')),
                      selected: _mode == m,
                      onSelected: (_) => setState(() => _mode = m),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('loyalty_redeem_amount'),
                controller: _ctrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫،]')),
                ],
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: tr('المقدار'),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              if (r?.error != null)
                Text(r!.error!,
                    key: const Key('loyalty_redeem_error'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error))
              else if (plan != null) ...[
                Text(tr('الخصم: {p0}', {'p0': _money(plan.value)}),
                    key: const Key('loyalty_redeem_preview_discount')),
                Text(tr('النقاط المستهلكة: {p0}', {'p0': plan.points})),
                Text(
                  tr('الإجمالي بعد الخصم: {p0}', {'p0': _money(newTotal!)}),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
              if (current > 0) ...[
                const SizedBox(height: 8),
                Text(tr('المطبَّق حالياً: {p0}', {'p0': _money(current)})),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (current > 0)
          TextButton(
            onPressed: () {
              ref.read(cartControllerProvider.notifier).setLoyaltyRedeemValue(0);
              Navigator.pop(context);
            },
            child: Text(tr('إلغاء الاستخدام')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إغلاق')),
        ),
        FilledButton(
          key: const Key('loyalty_redeem_apply'),
          onPressed: plan == null
              ? null
              : () {
                  ref
                      .read(cartControllerProvider.notifier)
                      .setLoyaltyRedeemValue(plan.value);
                  Navigator.pop(context);
                },
          child: Text(tr('تطبيق')),
        ),
      ],
    );
  }
}
