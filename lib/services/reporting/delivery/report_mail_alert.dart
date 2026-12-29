import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../data/database/database.dart';

/// إشعار لمديري النظام بأن حساب البريد مرفوض. تعذره لا يغيّر نتيجة الإرسال.
Future<void> alertReportMailAccount(AppDatabase db) async {
  try {
    for (final user in await db.select(db.users).get()) {
      if (!user.isActive || !await db.isFullBranchAccessUser(user.id)) {
        continue;
      }
      await db.createNotification(
        userId: user.id,
        title: tr('حساب البريد مرفوض'),
        body: tr('خادم البريد رفض حساب المنشأة. راجع «حساب البريد» في الإعدادات.'),
        type: 'error',
        relatedEntityType: 'mail_account',
      );
    }
  } catch (error, stack) {
    AppLogger.instance.error('تعذر التنبيه عن حساب البريد', error, stack);
  }
}
