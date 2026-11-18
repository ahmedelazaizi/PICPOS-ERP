import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../../services/db_key_types.dart';

/// فحصُ نسخةٍ احتياطيةٍ **قبل اعتمادها** وإنشاءُ لقطةٍ متّسقةٍ على اتصالٍ مستقلٍّ (H5).
///
/// لماذا اتصالٌ مستقلٌّ في isolate منفصل لا اتصالُ التطبيق؟
///  - `VACUUM INTO` و`integrity_check` الكاملان على اتصال التطبيق (واحدٌ يخدم الواجهةَ وخادمَ
///    الهاتف) يحجزانه طوالَ مدّتهما — قِيس: نسخةٌ من قاعدة 300MB بلا فحص تحجز الكتابةَ ≈4s.
///    القارئُ المستقلُّ في وضع WAL لا يحجز الكاتب: يرى لقطةً متّسقةً ثابتة (بما فيها ما لم
///    يُفرَّغ من الـWAL) بينما تستمرّ الفواتير.
///  - لا يمكن استعمالُ `NativeDatabase.createInBackground` هنا: drift يكتب
///    `PRAGMA user_version = <schemaVersion>` فوق ما في الملف إن اختلف، ولا سبيل لقراءته
///    في isolate الخلفية قبل أن يسأل drift. فنفتح `NativeDatabase` (متزامنًا) **داخل isolate
///    نعمل عليه نحن** ونقرأ `user_version` في `setup` فيتطابق ولا يُكتب شيء.
///
/// [key] = `null` لقاعدةٍ غير مشفَّرة (الاختبارات). في الإنتاج المحرّكُ SQLCipher دائمًا
/// والمفتاحُ مفتاحُ القاعدة الحيّة نفسُه.
class _Version extends QueryExecutorUser {
  int version = 0;
  @override
  int get schemaVersion => version;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

Future<NativeDatabase> _open(String path, DbKey? key) async {
  final user = _Version();
  final exec = NativeDatabase(File(path), setup: (raw) {
    if (key != null) {
      raw.execute('PRAGMA key = ${key.pragmaLiteral};');
      final c = raw.select('PRAGMA cipher_version;');
      if (c.isEmpty || (c.first.values.first?.toString().trim() ?? '').isEmpty) {
        throw StateError('المحرّك المحمَّل ليس SQLCipher (cipher_version فارغ)');
      }
    }
    raw.execute('PRAGMA busy_timeout = 60000;');
    // مفتاحٌ خاطئ/ملفٌّ ممزَّق ⇒ يرمي هنا («file is not a database»).
    user.version = (raw.select('PRAGMA user_version;').first.values.first as num).toInt();
  });
  try {
    await exec.ensureOpen(user);
    return exec;
  } catch (_) {
    try {
      await exec.close();
    } catch (_) {}
    rethrow;
  }
}

bool _headerIsPlain(String path) {
  final raf = File(path).openSync();
  try {
    return String.fromCharCodes(raf.readSync(16)).startsWith('SQLite format 3');
  } finally {
    raf.closeSync();
  }
}

void _removeSidecars(String path) {
  for (final s in const ['-wal', '-shm', '-journal']) {
    try {
      final f = File('$path$s');
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}

/// `null` = سليمة؛ وإلا سببُ الرفض. يُنفَّذ في isolate منفصل.
Future<String?> _verifyIsolate((String, DbKey?) a) async {
  final (path, key) = a;
  try {
    if (!File(path).existsSync() || File(path).lengthSync() == 0) return 'الملف غير موجود أو فارغ';
    if (key != null && _headerIsPlain(path)) {
      return 'النسخة نصٌّ صريح (غير مشفَّرة) بينما القاعدة الحيّة مشفَّرة';
    }
    final exec = await _open(path, key);
    try {
      final ic = await exec.runSelect('PRAGMA integrity_check;', const []);
      final icText = ic.map((r) => r.values.first.toString()).join(' | ');
      if (icText != 'ok') {
        return 'integrity_check: ${icText.length > 200 ? icText.substring(0, 200) : icText}';
      }
      if (key != null) {
        // HMAC كل صفحة: يكشف صفحةً ممزَّقة/مبدَّلة لا يراها integrity_check. لا صفوف = سليم.
        final cic = await exec.runSelect('PRAGMA cipher_integrity_check;', const []);
        if (cic.isNotEmpty) return 'cipher_integrity_check: ${cic.length} صفحة فاسدة';
      }
      return null;
    } finally {
      try {
        await exec.close();
      } catch (_) {}
      _removeSidecars(path);
    }
  } catch (e) {
    return 'تعذّر الفحص: ${e.toString().split('\n').first}';
  }
}

/// يفحص [path] فحصًا كاملًا (`integrity_check` + `cipher_integrity_check` عند التشفير)
/// ويتأكد أنه مشفَّرٌ فعلًا بـ[key]. `null` = سليمة.
Future<String?> verifyBackupFile(String path, {DbKey? key}) =>
    Isolate.run(() => _verifyIsolate((path, key)));

Future<String?> _snapshotIsolate((String, String, DbKey?) a) async {
  final (src, dest, key) = a;
  try {
    final exec = await _open(src, key);
    try {
      await exec.runCustom('VACUUM INTO ?', [dest]);
      return null;
    } finally {
      try {
        await exec.close();
      } catch (_) {}
    }
  } catch (e) {
    return e.toString().split('\n').first;
  }
}

/// لقطةٌ متّسقةٌ من [src] إلى [dest] (ملفٌّ جديد) بـ`VACUUM INTO` على اتصال قراءة مستقلّ
/// لا يحجز كتابة التطبيق. `null` = نجحت؛ وإلا سبب الفشل.
Future<String?> vacuumIntoOnReaderConnection(String src, String dest, {DbKey? key}) =>
    Isolate.run(() => _snapshotIsolate((src, dest, key)));
