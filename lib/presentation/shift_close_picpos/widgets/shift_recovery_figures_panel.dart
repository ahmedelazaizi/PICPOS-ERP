import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/shift_recovery_provider.dart';

/// Opening balance, receipts, payments and expected cash of the shift being
/// force-closed, with a coloured warning when the expected cash is negative.
class ShiftRecoveryFiguresPanel extends ConsumerWidget {
  const ShiftRecoveryFiguresPanel({super.key, required this.shiftId});
  final int shiftId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(shiftRecoveryFiguresProvider(shiftId))
      .when(
        loading: () => const LinearProgressIndicator(),
        error: (error, _) => Text('$error'),
        data: (figures) {
          final scheme = Theme.of(context).colorScheme;
          String money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
          Widget row(String key, String label, double value, {Color? color}) =>
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: Text(label)),
                    Text(
                      money(value),
                      key: Key(key),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ],
                ),
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row('recovery_opening', tr('الرصيد الافتتاحي'), figures.opening),
              row('recovery_receipts', tr('المقبوضات'), figures.receipts),
              row('recovery_payments', tr('المدفوعات'), figures.payments),
              row(
                'recovery_expected',
                tr('المتوقع'),
                figures.expected,
                color: figures.expectedNegative ? scheme.error : null,
              ),
              if (figures.expectedNegative)
                Container(
                  key: const Key('recovery_negative_warning'),
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tr(
                      'المتوقع سالب: مرتجعات نقدية فاقت المقبوض في هذه الوردية؛ راجع قبل العدّ',
                    ),
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          );
        },
      );
}
