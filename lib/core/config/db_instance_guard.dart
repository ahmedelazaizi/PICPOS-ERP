// حارس نسخة واحدة على ملف القاعدة المحلي (H4: .agents/qa/db_corruption_bulk_invoices.md).
//
// قفل ملف حصري غير حاجب على `<dbPath>.instance.lock`. يحرّره النظام تلقائياً
// عند موت العملية (حتى القتل القسري)، فلا قفل يتيم. Dart فقط (لا C++).
// يُستدعى من `main()` فقط، فلا تتأثر الاختبارات (لا تمر بـmain).
import 'dart:async';
import 'dart:io';

/// اسم ملف القفل بجوار القاعدة.
String dbInstanceLockPath(String dbPath) => '$dbPath.instance.lock';

RandomAccessFile? _held;

/// يحاول أخذ القفل. يعيد `null` إن كانت نسخة أخرى تمسكه، وغير ذلك مقبضاً
/// يجب إبقاؤه مفتوحاً (يُحرَّر بـ`close()` أو بانتهاء العملية).
/// أي خطأ غير متوقع في فتح الملف (مجلد للقراءة فقط…) ⇒ يُعدّ الحارس غير
/// متاح ويُسمح بالمتابعة (`true` في [unavailable]) ولا يُمنع التشغيل.
Future<({RandomAccessFile? handle, bool heldByOther, bool unavailable})>
    tryLockDbInstance(String dbPath) async {
  RandomAccessFile raf;
  try {
    raf = await File(dbInstanceLockPath(dbPath)).open(mode: FileMode.append);
  } catch (_) {
    return (handle: null, heldByOther: false, unavailable: true);
  }
  try {
    await raf.lock(FileLock.exclusive);
    return (handle: raf, heldByOther: false, unavailable: false);
  } on FileSystemException {
    await raf.close();
    return (handle: null, heldByOther: true, unavailable: false);
  }
}

/// يأخذ القفل لهذه العملية (يُحفظ المقبض). `true` = يُسمح بالمتابعة،
/// `false` = نسخة أخرى تعمل على القاعدة نفسها. يعيد المحاولة قليلاً لأن
/// نسخة سابقة قد تكون تُغلق للتوّ (إعادة تشغيل).
Future<bool> claimDbInstance(
  String dbPath, {
  int attempts = 5,
  Duration retryDelay = const Duration(milliseconds: 400),
}) async {
  for (var i = 0; i < attempts; i++) {
    final r = await tryLockDbInstance(dbPath);
    if (r.unavailable) return true;
    if (r.handle != null) {
      _held = r.handle;
      return true;
    }
    if (i < attempts - 1) await Future<void>.delayed(retryDelay);
  }
  return false;
}

/// للاختبارات: يحرّر ما أخذته [claimDbInstance].
Future<void> releaseDbInstanceForTests() async {
  final h = _held;
  _held = null;
  await h?.close();
}
