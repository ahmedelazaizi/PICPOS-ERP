part of 'loyalty_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// LOYALTY REPORTS TAB — ملخّصُ الولاء (المصدَر/المستبدَل/المنتهي/القائم) وقيمةُ
// الالتزام مقابل رصيد حساب 2136، وكشفُ نقاط عميل (يُفتح بالنقر على صفّه).
// التصديرُ: نسخُ CSV إلى الحافظة (لا إطارَ تصديرٍ عامّاً للتقارير).
// ═══════════════════════════════════════════════════════════════════════════

class _LoyaltyReportsTab extends StatelessWidget {
  final WidgetRef ref;
  const _LoyaltyReportsTab({required this.ref});

  @override
  Widget build(BuildContext context) {
    final summary =
        ref.watch(loyaltySummaryProvider((from: null, to: null)));
    return summary.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (s) {
        final dp = AppConstants.decimalPlaces;
        Widget row(String label, String value, {Color? color, Key? key}) =>
            ListTile(
              dense: true,
              title: Text(label),
              trailing: Text(value,
                  key: key,
                  style: TextStyle(fontWeight: FontWeight.bold, color: color)),
            );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _ExpirySettingCard(ref: ref),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(tr('ملخّص نقاط الولاء'),
                    style: const TextStyle(
                        fontSize: FontScale.section, fontWeight: FontWeight.bold)),
                const Spacer(),
                TextButton.icon(
                  key: const Key('loyalty_report_copy_csv'),
                  icon: const Icon(PhosphorIconsBold.copy, size: IconScale.small),
                  label: Text(tr('نسخ CSV')),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: s.toCsv()));
                    if (context.mounted) {
                      AppToast.show(context, tr('تم نسخ التقرير'));
                    }
                  },
                ),
              ],
            ),
            Card(
              child: Column(children: [
                row(tr('نقاط مصدَرة'), '${s.issued}', color: Colors.green),
                row(tr('نقاط مستبدَلة'), '${s.redeemed}', color: Colors.orange),
                row(tr('نقاط منتهية'), '${s.expired}', color: AppColors.error),
                row(tr('نقاط معكوسة'), '${s.reversed}'),
                row(tr('تعديلات يدوية'), '${s.adjusted}'),
              ]),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(children: [
                row(tr('متاح'), '${s.availableOutstanding}',
                    color: AppColors.primary,
                    key: const Key('loyalty_report_available')),
                row(tr('معلّق'), '${s.pendingOutstanding}',
                    key: const Key('loyalty_report_pending')),
                row(tr('قيمة الالتزام (النقاط × قيمة النقطة)'),
                    s.liabilityValue.toStringAsFixed(dp),
                    key: const Key('loyalty_report_liability')),
                row(tr('رصيد حساب التزام الولاء 2136'),
                    s.ledgerBalance.toStringAsFixed(dp),
                    key: const Key('loyalty_report_ledger')),
                row(tr('الفرق'), s.difference.toStringAsFixed(dp),
                    color: s.difference.abs() < 0.005
                        ? Colors.green
                        : AppColors.error,
                    key: const Key('loyalty_report_difference')),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('الفرق المشروع: تعديلات يدوية بلا قيد، تغيّر قيمة النقطة بعد الكسب، كسور التقريب، أو بيانات سابقة لتفعيل القيود. لكشف عميل: انقر صفّه في «أرصدة العملاء».'),
                style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// كشفُ نقاط عميل: افتتاحيّ، مكتسب، مستبدَل، منتهٍ، معكوس، معلّق، ختاميّ.
Future<void> showLoyaltyStatementDialog(
  BuildContext context,
  WidgetRef ref,
  int customerId,
  String customerName,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Consumer(builder: (ctx, ref, _) {
      final st = ref.watch(loyaltyStatementProvider(
          (customerId: customerId, from: null, to: null)));
      return AlertDialog(
        title: Text(tr('كشف نقاط: {p0}', {'p0': customerName})),
        content: SizedBox(
          width: 420,
          child: st.when(
            loading: () => const SizedBox(
                height: 80, child: Center(child: CircularProgressIndicator())),
            error: (e, _) => Text('$e'),
            data: (s) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final e in <(String, int)>[
                  (tr('افتتاحي'), s.opening),
                  (tr('مكتسب'), s.earned),
                  (tr('مستبدَل'), s.redeemed),
                  (tr('منتهٍ'), s.expired),
                  (tr('معكوس'), s.reversed),
                  (tr('معلّق'), s.pendingAtEnd),
                  (tr('ختاميّ (متاح)'), s.closing),
                ])
                  ListTile(
                    dense: true,
                    title: Text(e.$1),
                    trailing: Text('${e.$2}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: st.value == null
                ? null
                : () => Clipboard.setData(ClipboardData(text: st.value!.toCsv())),
            child: Text(tr('نسخ CSV')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('إغلاق')),
          ),
        ],
      );
    }),
  );
}

/// إعدادُ مدّة صلاحية النقاط بالأشهر (0 = لا تنتهي، الافتراضيّ 12). الحفظُ
/// بصلاحية `loyalty_manage`؛ تُطبَّق على المهمة اليومية على الخادم.
class _ExpirySettingCard extends StatefulWidget {
  final WidgetRef ref;
  const _ExpirySettingCard({required this.ref});
  @override
  State<_ExpirySettingCard> createState() => _ExpirySettingCardState();
}

class _ExpirySettingCardState extends State<_ExpirySettingCard> {
  final _c = TextEditingController();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.ref.read(databaseProvider).loyaltyExpiryMonths().then((m) {
      if (!mounted) return;
      setState(() {
        _c.text = '$m';
        _loaded = true;
      });
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perms = widget.ref.watch(currentUserPermissionsProvider).asData?.value ??
        const <String>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('loyalty_expiry_months_field'),
                controller: _c,
                enabled: _loaded,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('مدة صلاحية النقاط بالأشهر (0 = لا تنتهي)'),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              key: const Key('loyalty_expiry_months_save'),
              onPressed: !_loaded
                  ? null
                  : () async {
                      if (!canAdjustLoyaltyPoints(perms)) {
                        AppToast.show(
                            context, tr('ليس لديك صلاحية تعديل نقاط الولاء'),
                            type: ToastType.error);
                        return;
                      }
                      final v = int.tryParse(_c.text.trim());
                      if (v == null || v < 0) {
                        AppToast.show(context, tr('أدخل عدداً صحيحاً ≥ 0'),
                            type: ToastType.error);
                        return;
                      }
                      await widget.ref
                          .read(databaseProvider)
                          .setSetting(kLoyaltyExpiryMonthsKey, '$v');
                      if (context.mounted) {
                        AppToast.show(context, tr('تم الحفظ'));
                      }
                    },
              child: Text(tr('حفظ')),
            ),
          ],
        ),
      ),
    );
  }
}