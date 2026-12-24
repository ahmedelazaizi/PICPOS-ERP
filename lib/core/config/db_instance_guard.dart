// حارس نسخة واحدة على ملف القاعدة المحلي (H4: .agents/qa/db_corruption_bulk_invoices.md).
//
// قفل ملف حصري غير حاجب على `<dbPath>.instance.lock`. يحرّره النظام تلقائياً
// عند موت العملية (حتى القتل القسري)، فلا قفل يتيم. Dart فقط (لا C++).
// يُستدعى من `main()` فقط، فلا تتأثر الاختبارات (لا تمر بـmain).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

/// اسم ملف القفل بجوار القاعدة.
String dbInstanceLockPath(String dbPath) => '$dbPath.instance.lock';

RandomAccessFile? _held;

/// M6: هل [os] يعني «القفل ممسوك من عملية أخرى» (تنازع) لا «النظام لا يدعم الأقفال»؟
///  - ويندوز: ERROR_SHARING_VIOLATION=32 وERROR_LOCK_VIOLATION=33.
///  - POSIX: EAGAIN/EWOULDBLOCK (11 لينكس، 35 ماك) وEACCES=13 (ما يعيده fcntl عند التنازع).
///  - أي رمز آخر (ENOSYS=38، ENOTSUP=95، ERROR_NOT_SUPPORTED=50، ERROR_INVALID_FUNCTION=1…)
///    = نظام ملفات بلا أقفال مدى (بعض SMB/NAS/مجلدات معاد توجيهها) ⇒ ليس «نسخة أخرى تعمل».
///  - بلا رمز: غامض ⇒ نعدّه تنازعاً حفاظاً على الحماية (السلوك السابق).
bool isLockContention(OSError? os, {bool? windows}) {
  if (os == null) return true;
  final code = os.errorCode;
  if (windows ?? Platform.isWindows) return code == 32 || code == 33;
  return code == 11 || code == 35 || code == 13;
}

/// يحاول أخذ القفل. يعيد `null` إن كانت نسخة أخرى تمسكه، وغير ذلك مقبضاً
/// يجب إبقاؤه مفتوحاً (يُحرَّر بـ`close()` أو بانتهاء العملية).
/// أي خطأ غير متوقع في فتح الملف (مجلد للقراءة فقط…) **أو فشل القفل لسبب غير التنازع**
/// (نظام ملفات بلا أقفال) ⇒ يُعدّ الحارس غير متاح ويُسمح بالمتابعة (`true` في
/// [unavailable]) ولا يُمنع التشغيل. [debugLock] للاختبارات (يحاكي فشل `lock`).
Future<({RandomAccessFile? handle, bool heldByOther, bool unavailable})>
    tryLockDbInstance(
  String dbPath, {
  Future<void> Function(RandomAccessFile raf)? debugLock,
}) async {
  RandomAccessFile raf;
  try {
    raf = await File(dbInstanceLockPath(dbPath)).open(mode: FileMode.append);
  } catch (_) {
    return (handle: null, heldByOther: false, unavailable: true);
  }
  try {
    await (debugLock ?? (r) => r.lock(FileLock.exclusive))(raf);
    return (handle: raf, heldByOther: false, unavailable: false);
  } on FileSystemException catch (e) {
    await raf.close();
    if (isLockContention(e.osError)) {
      return (handle: null, heldByOther: true, unavailable: false);
    }
    debugPrint('[STARTUP] ⚠️ single-instance lock unsupported here '
        '(os error ${e.osError?.errorCode}: ${e.osError?.message}) — continuing without the guard');
    return (handle: null, heldByOther: false, unavailable: true);
  }
}

/// يأخذ القفل لهذه العملية (يُحفظ المقبض). `true` = يُسمح بالمتابعة،
/// `false` = نسخة أخرى تعمل على القاعدة نفسها. يعيد المحاولة قليلاً لأن
/// نسخة سابقة قد تكون تُغلق للتوّ (إعادة تشغيل).
Future<bool> claimDbInstance(
  String dbPath, {
  int attempts = 5,
  Duration retryDelay = const Duration(milliseconds: 400),
  Future<void> Function(RandomAccessFile raf)? debugLock,
}) async {
  for (var i = 0; i < attempts; i++) {
    final r = await tryLockDbInstance(dbPath, debugLock: debugLock);
    if (r.unavailable) return true;
    if (r.handle != null) {
      _held = r.handle;
      return true;
    }
    if (i < attempts - 1) await Future<void>.delayed(retryDelay);
  }
  return false;
}

/// يحرّر القفل الذي أخذته [claimDbInstance] والعمليةُ ما زالت حية، ولا يرمي.
/// لإعادة التشغيل: بعد إغلاق القاعدة وقبل تشغيل النسخة الجديدة، كي لا تنتظر
/// الجديدةُ خروجَ القديمة. `unlock` صريحٌ قبل `close`: ويندوز قد يؤخّر تحرير
/// قفلٍ أُغلق مقبضُه بلا فكّ.
Future<void> releaseDbInstance() async {
  final h = _held;
  _held = null;
  if (h == null) return;
  try {
    try {
      await h.unlock();
    } finally {
      await h.close();
    }
  } on FileSystemException catch (e) {
    debugPrint('[SingleInstance] release failed: $e');
  }
}
