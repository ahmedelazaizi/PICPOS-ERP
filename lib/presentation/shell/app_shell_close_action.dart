import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/domain/models/app_close_cart_gate.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/cart_not_empty_close_dialog.dart';

/// فشلُ النسخة الاحتياطية عند الإغلاق (سببٌ نصّي للمستخدم). يرميه [backup] ليسأل
/// [runCloseAppAction] عن «البقاء / إغلاق بدون نسخة» بدل خروجٍ صامتٍ بلا نسخة.
class CloseBackupFailed implements Exception {
  const CloseBackupFailed(this.reason);
  final String reason;
  @override
  String toString() => 'CloseBackupFailed: $reason';
}

/// M3: ينسخ **فعلاً** قبل الإغلاق بمسار النسخ الآمن ([createBackup] = `createBackup` للمستودع:
/// لقطة مفحوصة) مع مؤشر تقدّم ومهلة معقولة. كان `backup()` السابق ينسخ
/// `Directory.current/database.sqlite` (ملفٌّ غير موجود) فلا يفعل شيئاً والحوار يَعِد بنسخة.
///
/// يرمي [CloseBackupFailed] عند الفشل/`null`/انتهاء المهلة. عند المهلة يستمرّ النسخ في isolate
/// خلفي إلى أن تنتهي العملية؛ أسوأ ما يبقى ملف `.partial` يُنظَّف في أول نسخة لاحقة، ولا نسخة
/// ناقصة تُعتمَد (الاعتماد بـrename بعد الفحص).
Future<void> backupBeforeExit(
  BuildContext context, {
  required Future<String?> Function() createBackup,
  String? Function()? failureReason,
  Duration timeout = const Duration(seconds: 90),
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var progressOpen = false;
  if (context.mounted) {
    progressOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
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
              Flexible(child: Text(tr('جارٍ أخذ نسخة احتياطية…'))),
            ],
          ),
        ),
      ),
    );
  }
  try {
    final path = await createBackup().timeout(timeout);
    if (path == null) {
      throw CloseBackupFailed(failureReason?.call() ?? tr('سبب غير معروف'));
    }
  } on CloseBackupFailed {
    rethrow;
  } on TimeoutException {
    throw CloseBackupFailed(
      tr('انتهت مهلة النسخ ({p0} ثانية)', {'p0': timeout.inSeconds}),
    );
  } catch (e) {
    throw CloseBackupFailed(e.toString());
  } finally {
    if (progressOpen) navigator.pop();
  }
}

Future<bool> _backupOrAskToProceed(
  BuildContext context,
  Future<void> Function() backup,
) async {
  try {
    await backup();
    return true;
  } on CloseBackupFailed catch (e) {
    if (!context.mounted) return false;
    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تعذّر النسخ الاحتياطي')),
        content: Text(
          tr('لم تُؤخذ نسخة احتياطية قبل الإغلاق: {p0}', {'p0': e.reason}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('البقاء')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('إغلاق بدون نسخة')),
          ),
        ],
      ),
    );
    return proceed == true;
  }
}

/// زرّ «إغلاق البرنامج» اليدويّ في الشريط الجانبيّ.
///
/// الترتيب: (١) سلّةُ بيعٍ غير فارغة ⇒ منعٌ. (٢) شاشاتٌ متّسخة في
/// [registry] ⇒ تسألُ كلٌّ منها عن إسقاط ما لم يُحفَظ، ورفضُ واحدةٍ يُبقي
/// البرنامج. (٣) حوارُ تأكيد الإغلاق، ثم [backup] (نسخةٌ حقيقية؛ يرمي
/// [CloseBackupFailed] عند الفشل فيُسأل المستخدم) ثم [exitApp].
///
/// هذا الزرّ ينتهي بـ`exitApp` مباشرةً بلا مرورٍ بـ`onWindowClose`، فحارسُ
/// النافذة وحده لا يغطّيه — لذا يستشير السجلَّ هنا أيضاً.
Future<void> runCloseAppAction({
  required BuildContext context,
  required int cartItemCount,
  required DirtyScreensRegistry registry,
  required Future<void> Function() backup,
  required VoidCallback exitApp,
}) async {
  if (shouldBlockAppCloseForCart(cartItemCount)) {
    await showCartNotEmptyCloseBlockedDialog(context);
    return;
  }
  if (!await registry.confirmCloseAll()) return;
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Directionality(
      textDirection: Directionality.of(dialogContext),
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(PhosphorIconsBold.power, color: AppColors.error),
            const SizedBox(width: 8),
            Text(tr('إغلاق البرنامج')),
          ],
        ),
        content: Text(
          tr('هل تريد إغلاق البرنامج بالكامل؟ سيتم عمل نسخة احتياطية تلقائياً.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('إلغاء')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(dialogContext);
              // M3: نسخة حقيقية (نفس مسار «نسخ الآن»: لقطة مفحوصة) قبل الخروج؛ فشلُها لا يُبتلع.
              if (!await _backupOrAskToProceed(context, backup)) return;
              exitApp();
            },
            child: Text(tr('إغلاق وبالنسخ الاحتياطي')),
          ),
        ],
      ),
    ),
  );
}
