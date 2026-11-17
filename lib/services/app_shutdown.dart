// إغلاق القاعدة قبل إنهاء العملية (تحقيق H3: .agents/qa/db_corruption_bulk_invoices.md).
//
// `exit(0)` و`windowManager.destroy()` كانا يقتلان العملية أثناء معاملة جارية
// (فاتورة كبيرة) دون إغلاق: تضيع الفاتورة الجارية ولا يُنفَّذ checkpoint لـWAL.
// هنا: انتظار المعاملات الجارية بمهلة، ثم `close()` بمهلة. لا يرمي أبداً.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/database/database.dart';

/// يعيد `true` إن انتهت المعاملات وأُغلقت القاعدة في المهلة، و`false` إن
/// انتهت إحدى المهلتين أو فشل الإغلاق (يتابع المنادي الخروج في الحالتين).
Future<bool> closeDatabaseForExit(
  AppDatabase db, {
  Duration txWait = const Duration(seconds: 15),
  Duration closeTimeout = const Duration(seconds: 10),
  Duration poll = const Duration(milliseconds: 50),
}) async {
  var clean = true;
  final sw = Stopwatch()..start();
  while (db.isInTransaction) {
    if (sw.elapsed >= txWait) {
      clean = false;
      debugPrint('[Shutdown] معاملة جارية بعد ${txWait.inMilliseconds}ms — إغلاق قسري');
      break;
    }
    await Future<void>.delayed(poll);
  }
  try {
    await db.close().timeout(closeTimeout);
  } catch (e) {
    clean = false;
    debugPrint('[Shutdown] db.close: $e');
  }
  return clean;
}
