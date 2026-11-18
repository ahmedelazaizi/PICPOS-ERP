// إغلاق القاعدة قبل إنهاء العملية (تحقيق H3 + M4: .agents/qa/db_corruption_bulk_invoices.md).
//
// `exit(0)` و`windowManager.destroy()` كانا يقتلان العملية أثناء معاملة جارية
// (فاتورة كبيرة) دون إغلاق: تضيع الفاتورة الجارية ولا يُنفَّذ checkpoint لـWAL.
// هنا: إيقاف قبول الطلبات الجديدة (الهواتف)، انتظار المعاملات الجارية بمهلة، ثم
// `close()` بمهلة. لا يرمي أبداً.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/database/database.dart';

/// M4: المهلتان قابلتان للضبط (يضبطهما المنادي أو الإعدادات عند الإقلاع).
///
/// 45s لا 15s: فاتورةُ 2000 سطر قِيست ≈17.5s (p50) وp95 ≈18s على هذا الجهاز، وأبطأ على
/// قرصٍ/عتادٍ أضعف؛ مهلةٌ أقصر تقطع المعاملة وسطها فتضيع الفاتورة الجارية (بالتراجع الذرّي).
class ShutdownConfig {
  ShutdownConfig._();
  static Duration txWait = const Duration(seconds: 45);
  static Duration closeTimeout = const Duration(seconds: 10);
}

/// `true` طوال انتظار المعاملات الجارية عند الإغلاق — تعرضه الواجهة كمؤشر
/// «جارٍ حفظ البيانات…» فلا يظنّ المستخدم أن البرنامج معلَّق فيقتله من مدير المهام.
final ValueNotifier<bool> shutdownSavingNotifier = ValueNotifier<bool>(false);

/// يعيد `true` إن انتهت المعاملات وأُغلقت القاعدة في المهلة، و`false` إن
/// انتهت إحدى المهلتين أو فشل الإغلاق (يتابع المنادي الخروج في الحالتين).
///
/// [stopIncoming]: يُنادى **أولاً** لإيقاف قبول طلبات جديدة (خادم API للهواتف) — بدونه
/// تفتح الهواتف معاملاتٍ جديدة أثناء الانتظار فقد يبقى `isInTransaction` صحيحاً حتى المهلة.
/// الهاتف الذي يُقطع يعيد الإرسال بالـ`globalId` نفسه فلا تكرار (H7).
Future<bool> closeDatabaseForExit(
  AppDatabase db, {
  Duration? txWait,
  Duration? closeTimeout,
  Duration poll = const Duration(milliseconds: 50),
  Future<void> Function()? stopIncoming,
}) async {
  final wait = txWait ?? ShutdownConfig.txWait;
  final closeWait = closeTimeout ?? ShutdownConfig.closeTimeout;
  var clean = true;
  if (stopIncoming != null) {
    try {
      await stopIncoming();
    } catch (e) {
      debugPrint('[Shutdown] stopIncoming: $e');
    }
  }
  final sw = Stopwatch()..start();
  final mustWait = db.isInTransaction;
  if (mustWait) shutdownSavingNotifier.value = true;
  try {
    while (db.isInTransaction) {
      if (sw.elapsed >= wait) {
        clean = false;
        debugPrint('[Shutdown] معاملة جارية بعد ${wait.inMilliseconds}ms — إغلاق قسري');
        break;
      }
      await Future<void>.delayed(poll);
    }
    if (clean) {
      // معاملةٌ تنتظر دورها في طابور الاتصال الوحيد لا يعدّها `isInTransaction`؛ استعلامٌ
      // صغير يدخل الطابور خلفها فلا يُغلق الاتصال وهي على وشك البدء (M4 #3).
      final left = wait - sw.elapsed;
      try {
        await db
            .customSelect('SELECT 1')
            .get()
            .timeout(left > const Duration(seconds: 1) ? left : const Duration(seconds: 1));
      } catch (e) {
        clean = false;
        debugPrint('[Shutdown] طابور الاتصال لم يُفرَّغ في المهلة: $e');
      }
    }
  } finally {
    if (mustWait) shutdownSavingNotifier.value = false;
  }
  try {
    await db.close().timeout(closeWait);
  } catch (e) {
    clean = false;
    debugPrint('[Shutdown] db.close: $e');
  }
  return clean;
}
