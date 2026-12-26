// تنبيه «لم يُسلَّم النقد إلى الصندوق الرئيسي» بعد إقفال الوردية (DEFECT-371).
// ملفٌّ مستقلٌّ حتى لا يكبر حوارُ الإقفال الكبير (سقف حجم الملفات).
import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../services/client_write_interceptor.dart';
import '../../../services/offline_sync_worker.dart';
import '../../widgets/sync_management_dialog.dart';

/// LAN-3 وBLK-1: نقدٌ من درج الورديّة [shiftId] لم يصل المضيفَ يمنع إقفالَها، والحوارُ
/// يسرده قبل أيّ سؤالٍ عن الفرق. الحارسُ نفسُه في `ClientWriteInterceptor.closeShift`.
/// وما ينتظر دورَه وحسب يُعرض: يُرسَل الآن، أو يُصَفّ الإقفالُ خلفه.
Future<bool> stopForUnsentVouchers(BuildContext context, int? shiftId) async {
  if (shiftId == null) return false;
  while (true) {
    try {
      if (!await UnsentVoucher.beforeClose(shiftId)) return false;
      final waiting = await UnsentVoucher.waitingTitles(shiftId);
      if (waiting.isEmpty) return false;
      if (!context.mounted) return true;
      switch (await _askAboutWaiting(context, waiting)) {
        case _Waiting.sendNow:
          await OfflineSyncWorker.instance.drainOutbox(force: true);
          if (!context.mounted) return true;
        case _Waiting.closeBehind:
          return false;
        case null:
          return true;
      }
    } on ShiftCloseAwaitsVouchers catch (e) {
      if (context.mounted) await _showRefused(context, '$e');
      return true;
    }
  }
}

enum _Waiting { sendNow, closeBehind }

Future<_Waiting?> _askAboutWaiting(BuildContext context, List<String> rows) =>
    showDialog<_Waiting>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('نقد لم يصل إلى الجهاز الرئيسي')),
        content: SingleChildScrollView(
          child: Text(tr(
              'هذه الحركات ما زالت تنتظر الإرسال:\n{p0}\nأرسلها الآن، أو أقفل الوردية ويصل الإقفال إلى الجهاز الرئيسي بعدها. إن رُفضت إحداها بقي الإقفال معلقاً في شاشة المزامنة.',
              {'p0': rows.map((r) => '• $r').join('\n')})),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء'))),
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx, _Waiting.closeBehind),
              child: Text(tr('إقفال بعد وصولها'))),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, _Waiting.sendNow),
              child: Text(tr('إرسال الآن'))),
        ],
      ),
    );

Future<void> _showRefused(BuildContext context, String message) async {
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('نقد لم يصل إلى الجهاز الرئيسي')),
      content: SingleChildScrollView(child: Text(message)),
      actions: [
        OutlinedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('شاشة المزامنة'))),
        ElevatedButton(
            onPressed: () => Navigator.pop(ctx), child: Text(tr('حسناً'))),
      ],
    ),
  );
  if (open == true && context.mounted) await SyncManagementDialog.show(context);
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