import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';

/// تنبيهٌ لا منع (A4): الصرفُ يجعل رصيدَ الخزينة سالباً. `true` = المتابعة.
Future<bool> confirmSafeShortfall(BuildContext context,
    {required double balance, required double amount}) async {
  final proceed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(PhosphorIconsBold.warning, color: Colors.orange),
          const SizedBox(width: 8),
          Text(tr('تنبيه: رصيد الخزينة لا يكفي')),
        ],
      ),
      content: Text(
        tr('رصيد الخزينة الحالي: {p0}\nالمبلغ المطلوب: {p1}\n\nسيصبح الرصيد سالباً. هل تريد المتابعة؟', {'p0': balance.toStringAsFixed(AppConstants.decimalPlaces), 'p1': amount.toStringAsFixed(AppConstants.decimalPlaces)}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('إلغاء')),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('متابعة')),
        ),
      ],
    ),
  );
  return proceed == true;
}
