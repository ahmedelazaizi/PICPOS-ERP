import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/app_shutdown.dart';
import 'package:picpos_erp/services/network_service.dart';

/// M4: يغلق القاعدة قبل الخروج مع إيقاف قبول طلبات الهواتف، ويعرض حواراً غير قابل للإغلاق
/// «جارٍ حفظ البيانات…» طوال انتظار المعاملات الجارية فقط (لا يومض إن لم تكن هناك معاملة).
/// بدونه كانت النافذة تبقى حتى 25 ثانية بلا أي استجابة فيلجأ المستخدم إلى مدير المهام.
Future<bool> closeDatabaseWithProgress(BuildContext context, AppDatabase db) async {
  var dialogOpen = false;
  final navigator = Navigator.of(context, rootNavigator: true);
  void sync() {
    final saving = shutdownSavingNotifier.value;
    if (saving && !dialogOpen && context.mounted) {
      dialogOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(tr('جارٍ حفظ البيانات… لا تُغلق البرنامج حتى ينتهي.')),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (!saving && dialogOpen) {
      dialogOpen = false;
      navigator.pop();
    }
  }

  shutdownSavingNotifier.addListener(sync);
  try {
    return await closeDatabaseForExit(
      db,
      stopIncoming: NetworkService.instance.stopAcceptingRequests,
    );
  } finally {
    shutdownSavingNotifier.removeListener(sync);
    if (dialogOpen) {
      dialogOpen = false;
      navigator.pop();
    }
  }
}
