// تنبيه «لم يُسلَّم النقد إلى الصندوق الرئيسي» بعد إقفال الوردية (DEFECT-371).
// ملفٌّ مستقلٌّ حتى لا يكبر حوارُ الإقفال الكبير (سقف حجم الملفات).
import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../services/client_write_interceptor.dart';

/// LAN-3: سنداتٌ من درج الورديّة [shiftId] لم تصل المضيفَ تمنع إقفالَها، والحوارُ
/// يسردها قبل أيّ سؤالٍ عن الفرق. الحارسُ نفسُه في `ClientWriteInterceptor.closeShift`.
Future<bool> stopForUnsentVouchers(BuildContext context, int? shiftId) async {
  if (shiftId == null) return false;
  try {
    await UnsentVoucher.beforeClose(shiftId);
    return false;
  } on ShiftCloseAwaitsVouchers catch (e) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('سندات لم تصل إلى الجهاز الرئيسي')),
          content: SingleChildScrollView(child: Text('$e')),
          actions: [
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx), child: Text(tr('حسناً'))),
          ],
        ),
      );
    }
    return true;
  }
}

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