import 'dart:io';

import '../../services/db_key_manager.dart';
import '../../services/db_key_types.dart';

/// مفتاحُ فتح [dbFile] المشفَّر لأجل النسخ الاحتياطي حين لا يكون مضبوطًا من فتح الاتصال.
///
/// المفتاحُ الذي يستعمله فحصُ النسخ واللقطةُ كان يُضبط **أثرًا جانبيًّا** لـ`openConnection()`
/// فقط. فإن لم يُفتح ذلك الاتصال في هذه العملية (وضع PostgreSQL: الملفُّ المحلّي المشفَّر
/// موجودٌ والتطبيق لا يفتحه) بقي المفتاح `null` وفُتح الملفُّ المشفَّر **بلا مفتاح** فرُفض
/// بـ`SQLITE_NOTADB` (26) في اللقطة ثم في الفحص: «تعذّر الفحص … file is not a database».
///
/// القراءةُ هنا لا تكتب شيئًا ولا تولّد مفتاحًا ولا ترحّل: `findOpeningKey` تجرّب المرشَّحين
/// المخزَّنين على الملف نفسه. `null` = لا مفتاحَ يفتحه (القرارُ للمنادي).
Future<DbKey?> findKeyForEncryptedFile(File dbFile) async {
  try {
    final manager = DbKeyManager.production();
    return await manager.findOpeningKey(dbFile, dbName: DbKeyManager.dbNameOf(dbFile));
  } catch (_) {
    return null;
  }
}

/// ملفٌّ يبدأ برأس SQLite الصريح؟ (غير مشفَّر).
bool fileHeaderIsPlain(File f) {
  RandomAccessFile? raf;
  try {
    raf = f.openSync();
    return String.fromCharCodes(raf.readSync(16)).startsWith('SQLite format 3');
  } catch (_) {
    return true; // لا نستنتج تشفيرًا من ملفٍّ لا يُقرأ
  } finally {
    raf?.closeSync();
  }
}
