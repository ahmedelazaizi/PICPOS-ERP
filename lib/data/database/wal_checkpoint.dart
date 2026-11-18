// ═══════════════════════════════════════════════════════════════════════════
// تفريغ الـ WAL قبل أخذ نسخة احتياطية
// ═══════════════════════════════════════════════════════════════════════════
//
// الاتصال بيشتغل `PRAGMA journal_mode = WAL`، يعني المعاملات بتتكتب في ملف
// `<db>-wal` جنب الداتابيز، وما بتتنقلش لملف الداتابيز نفسه غير عند الـ
// checkpoint. و`wal_autocheckpoint = 500` صفحة بيخلّي ده يحصل تلقائياً، بس
// **مش فوراً** — في أي لحظة بيبقى فيه شغل موجود في الـ WAL بس.
//
// ونسخ الاحتياطي بينسخ ملف `.db` **لوحده**. فمن غير checkpoint، النسخة
// بتعكس آخر نقطة تفريغ مش الحالة دلوقتي. على جهاز تجريبي واحد كان الـ WAL
// ٢ ميجا والداتابيز ١.٨ ميجا — يعني ممكن يبقى أكبر من الداتابيز نفسها.
//
// وde بيبقى خطير تحديداً مع **أدوات تصفير البيانات**: النسخة الإجبارية اللي
// بتتاخد قبل الحذف هي طريق الرجوع الوحيد، ونسخة ناقصة معناها إن اللي هيرجع
// أقل من اللي اتحذف.
//
// ليه ملف منفصل، وليه بيتبعت لـ `createDatabaseBackup` كـ callback:
// دوال النسخ في `connection_io.dart` **مالهاش مقبض داتابيز** — هي بتشتغل
// على المسارات بس. وتمرير `AppDatabase` ليها كان معناه إن `connection_io`
// يستورد `database.dart`، وده بيقفل دورة استيراد لأن `database.dart`
// بيستورده هو عبر `connection.dart` — نفس المشكلة المكتوبة في
// `sync_interceptor.dart`. الدالة هنا بتاخد نوع drift عام، فمفيش دورة.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

/// بينفّذ `PRAGMA wal_checkpoint(TRUNCATE)` وبيرجع `true` لو الـ WAL اتنقل
/// بالكامل لملف الداتابيز.
///
/// الـ PRAGMA بيرجع صف `(busy, log, checkpointed)`. `busy = 0` معناها إن
/// الـ checkpoint خلص من غير ما يتعارض مع قارئ تاني — وهي الحالة الوحيدة
/// اللي نقدر نقول بعدها إن ملف الـ `.db` لوحده كامل.
///
/// بيرجع `false` بدل ما يرمي: على PostgreSQL الـ PRAGMA مش موجود أصلاً،
/// وعلى SQLite ممكن يفشل لو فيه اتصال تاني ماسك قفل قراءة.
///
/// [busyWait] (M1): `TRUNCATE` ينتظر عبر busy handler انتهاءَ كل القرّاء، ومهلةُ الإنتاج
/// 60s؛ وهذا الاتصالُ هو **الوحيد** الذي يخدم الكاشير والهواتف، فانتظارٌ كاملٌ يجمّد كلَّ
/// الكتابة. لذا نخفّض `busy_timeout` مؤقتًا لهذه المحاولة فقط ثم نعيد قيمته الأصلية
/// (لا يتأثّر غير هذا الاتصال؛ ولا يعمل على PostgreSQL فيرجع `false` كما كان).
Future<bool> walCheckpointTruncate(
  DatabaseConnectionUser db, {
  Duration busyWait = const Duration(seconds: 5),
}) async {
  int? previousBusy;
  try {
    final cur = await db.customSelect('PRAGMA busy_timeout').get();
    final v = cur.isEmpty ? null : cur.first.data.values.first;
    if (v is num) {
      previousBusy = v.toInt();
      await db.customStatement('PRAGMA busy_timeout = ${busyWait.inMilliseconds}');
    }
  } catch (_) {
    previousBusy = null; // ليس SQLite: لا مهلة لنخفضها
  }
  try {
    return await _checkpointTruncate(db);
  } finally {
    if (previousBusy != null) {
      try {
        await db.customStatement('PRAGMA busy_timeout = $previousBusy');
      } catch (e) {
        debugPrint('[WAL] could not restore busy_timeout=$previousBusy: $e');
      }
    }
  }
}

Future<bool> _checkpointTruncate(DatabaseConnectionUser db) async {
  try {
    final rows = await db.customSelect('PRAGMA wal_checkpoint(TRUNCATE)').get();
    if (rows.isEmpty) return false;

    final data = rows.first.data;
    // بالاسم لو متاح، وبالترتيب لو الـ driver مسمّاش الأعمدة.
    final busy = data['busy'] ?? (data.isEmpty ? null : data.values.first);
    final ok = busy == 0;
    if (!ok) {
      debugPrint('[WAL] checkpoint(TRUNCATE) busy — result: $data');
    }
    return ok;
  } catch (e) {
    debugPrint('[WAL] checkpoint(TRUNCATE) failed: $e');
    return false;
  }
}

/// لقطة متسقة للقاعدة الحية في ملف جديد [destPath] بـ`VACUUM INTO` (H5).
///
/// ليه مش `File.copy`: نسخ ملف الـ `.db` وحده بيتقاطع مع checkpoint تلقائي
/// (`wal_autocheckpoint = 500`) فيطلع ملف **ممزّق** (`database disk image is
/// malformed`)، ولو الـ checkpoint رجع busy بيطلع ملف **ناقص** بلا ما حد يعرف.
/// `VACUUM INTO` بتقرا القاعدة كلها في معاملة قراءة واحدة (بما فيها اللي لسه في
/// الـ WAL) وبتكتب ملف جديد كامل — فالكتابة الجارية على نفس القاعدة مش بتقطّعها.
/// على SQLCipher الملف الناتج لازم يتأكد إنه مشفَّر بنفس المفتاح (اختبار
/// test/integration/backup_snapshot_real_test.dart).
///
/// [destPath] لازم ميكونش موجود، وتتنادى برّه أي معاملة. بترجع `false` بدل ما
/// ترمي (المنادي بيرجع للنسخ القديم). على PostgreSQL مفيش `VACUUM INTO` فبترجع
/// `false` برضو.
typedef DbSnapshot = Future<bool> Function(String destPath);

Future<bool> vacuumIntoSnapshot(
    DatabaseConnectionUser db, String destPath) async {
  try {
    await db.customStatement('VACUUM INTO ?', [destPath]);
    return true;
  } catch (e) {
    debugPrint('[BACKUP] VACUUM INTO failed: $e');
    return false;
  }
}