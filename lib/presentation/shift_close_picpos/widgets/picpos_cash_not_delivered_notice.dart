// تنبيه «لم يُسلَّم النقد إلى الصندوق الرئيسي» بعد إقفال الوردية (DEFECT-371).
// ملفٌّ مستقلٌّ حتى لا يكبر حوارُ الإقفال الكبير (سقف حجم الملفات).
import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';

Future<void> showCashNotDeliveredNotice(
  BuildContext context,
  double amount,
  String? reason,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('تحذير محاسبي')),
      content: Text(tr(
          'لم يُسلَّم النقد ({p0}) إلى الصندوق الرئيسي ويبقى في الدرج: السبب {p1}',
          {'p0': amount.toStringAsFixed(AppConstants.decimalPlaces), 'p1': tr(reason ?? '')})),
      actions: [
        ElevatedButton(
            onPressed: () => Navigator.pop(ctx), child: Text(tr('حسناً'))),
      ],
    ),
  );
}