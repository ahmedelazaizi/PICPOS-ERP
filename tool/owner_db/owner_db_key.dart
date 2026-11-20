// مفتاح قاعدة المالك لأدوات tool/owner_db (قراءة فقط) — لا يُطبع المفتاح ولا يُكتب في أي سجل.
//
// صيغ QA_SQLCIPHER_KEY:
//   raw:<64 hex>        مفتاح rawV2 خام.
//   recovery:<الرمز>    رمز الاسترداد (XXXX-XXXX-...)؛ يُفكّ الغلاف recoveryEnvelope (argon2id + AES-GCM) من
//                       <db>.keyinfo.json بنفس RecoveryEnvelope.unwrap في lib/services/db_key_recovery.dart
//                       ويُطابَق بصمة المفتاح مع keyinfo.fingerprint قبل أي فتح.
//   pass:<نص>           عبارة مرور (نمط run_bookings_inventory). إن كان النص بشكل رمز استرداد (32 حرفاً Base32)
//                       ويوجد غلاف في keyinfo يُجرَّب فكّه كمرشّح ثانٍ إن لم تفتح العبارة الملف حرفياً.
// ignore_for_file: avoid_print, avoid_dynamic_calls
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:picpos_erp/services/db_key_recovery.dart';
import 'package:picpos_erp/services/db_key_types.dart';
import 'package:picpos_erp/services/db_keyinfo_file.dart';

/// مفتاح غائب/غير صالح/لا يفتح الملف، أو محرّك غير SQLCipher، أو مسار مرفوض. الرسالة بلا أي سر.
class OwnerDbException implements Exception {
  const OwnerDbException(this.message, {this.code = 2});
  final String message;
  final int code; // 2 مفتاح/محرّك، 3 ملف/مسار
  @override
  String toString() => 'OwnerDbException: $message';
}

/// مرشّح مفتاح: حرفية PRAGMA key + نوعه + البصمة (غير سرّية) إن كان خاماً.
class KeyCandidate {
  KeyCandidate(this.kind, this.literal, {this.fingerprint, this.rawHex});
  final String kind; // raw | recovery | pass
  final String literal;
  final String? fingerprint;

  /// المفتاح الخام (raw/recovery فقط) — يُستعمل لكتابة فتحات التخزين الآمن في المعمل؛ لا يُطبع أبداً.
  final String? rawHex;
}

String _rawLiteral(String hex) => "\"x'$hex'\"";
String _passLiteral(String s) => "'${s.replaceAll("'", "''")}'";

/// يبني قائمة المرشّحين من قيمة QA_SQLCIPHER_KEY. [dbForKeyinfo] مصدر keyinfo (الأصل أو نسخة العمل).
Future<List<KeyCandidate>> resolveKeyCandidates(String? env, File dbForKeyinfo) async {
  final v = env?.trim() ?? '';
  if (v.isEmpty) {
    throw const OwnerDbException('QA_SQLCIPHER_KEY غير مضبوط: لا فتح بلا مفتاح');
  }
  Future<KeyCandidate> fromRecovery(String code) async {
    final info = await KeyInfoFile.read(dbForKeyinfo);
    final env = info?.recoveryEnvelope;
    if (env == null) {
      throw const OwnerDbException('لا recoveryEnvelope في keyinfo.json بجوار القاعدة: لا يمكن فكّ المفتاح برمز الاسترداد');
    }
    final String hex;
    try {
      hex = await RecoveryEnvelope.unwrap(env, code);
    } on RecoveryCodeException catch (e) {
      throw OwnerDbException('فشل فكّ الغلاف: ${e.message}');
    }
    final key = DbKey.raw(hex);
    if (info!.fingerprint != null && info.fingerprint != key.fingerprint) {
      throw const OwnerDbException('بصمة المفتاح المفكوك لا تطابق keyinfo.fingerprint');
    }
    return KeyCandidate('recovery', _rawLiteral(hex), fingerprint: key.fingerprint, rawHex: hex);
  }

  if (v.startsWith('raw:')) {
    final hex = v.substring(4).toLowerCase();
    if (!isValidRawKeyHex(hex)) {
      throw const OwnerDbException('المفتاح الخام يجب أن يكون raw: متبوعاً بـ64 خانة hex');
    }
    return [KeyCandidate('raw', _rawLiteral(hex), fingerprint: DbKey.raw(hex).fingerprint, rawHex: hex)];
  }
  if (v.startsWith('recovery:') && v.length > 9) {
    final code = v.substring(9);
    try {
      RecoveryCode.normalize(code);
    } on FormatException {
      throw const OwnerDbException('رمز الاسترداد بصيغة غير صحيحة (32 حرفاً من A-Z و2-7)');
    }
    return [await fromRecovery(code)];
  }
  if (v.startsWith('pass:') && v.length > 5) {
    final s = v.substring(5);
    final out = [KeyCandidate('pass', _passLiteral(s))];
    try {
      RecoveryCode.normalize(s);
      final info = await KeyInfoFile.read(dbForKeyinfo);
      if (info?.recoveryEnvelope != null) {
        try {
          out.add(await fromRecovery(s));
        } on OwnerDbException {
          // يبقى المرشّح الحرفي فقط؛ الخطأ يظهر لاحقاً كـ«المفتاح لا يفتح».
        }
      }
    } on FormatException {
      // ليست بشكل رمز استرداد.
    }
    return out;
  }
  throw const OwnerDbException('صيغة المفتاح غير مدعومة: raw:<64 hex> أو recovery:<رمز> أو pass:<عبارة>');
}

/// حارس المسار: أدوات المعمل لا تعمل إلا تحت D:\qa\ وليس في مجلد original (المرجع) ولا في Documents/Downloads.
void requireLabPath(File db) {
  final p = db.absolute.path.replaceAll('/', r'\').toLowerCase();
  if (!p.startsWith(r'd:\qa\')) {
    throw OwnerDbException('رُفض المسار (خارج D:\\qa\\): ${db.path}', code: 3);
  }
  if (p.contains(r'\documents\') || p.contains(r'\downloads\')) {
    throw OwnerDbException('رُفض المسار (Documents/Downloads): ${db.path}', code: 3);
  }
  if (p.contains(r'\original\')) {
    throw OwnerDbException('رُفض: هذا هو المرجع الأصلي (original) — استعمل نسخة work: ${db.path}', code: 3);
  }
}

class _Opener extends QueryExecutorUser {
  int version = 0;
  @override
  int get schemaVersion => version;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

class OpenedOwnerDb {
  OpenedOwnerDb(this.exec, this.key, this.cipherVersion, this.userVersion);
  final QueryExecutor exec;
  final KeyCandidate key;
  final String cipherVersion;
  final int userVersion;
  Future<List<Map<String, Object?>>> select(String sql) async =>
      [for (final r in await exec.runSelect(sql, const [])) Map<String, Object?>.from(r)];
  Future<void> close() => exec.close();
}

/// يفتح [copy] (نسخة مؤقتة لا ملف work نفسه) بأول مرشّح يفتحه، للقراءة فقط (query_only=ON).
/// يرفض إن كان cipher_version فارغاً (محرّك غير SQLCipher: PRAGMA key كانت ستُتجاهل بصمت).
Future<OpenedOwnerDb> openOwnerDb(File copy, List<KeyCandidate> candidates) async {
  Object? last;
  for (final cand in candidates) {
    final user = _Opener();
    var cipher = '';
    final exec = NativeDatabase(copy, setup: (dynamic raw) {
      raw.execute('PRAGMA key = ${cand.literal};');
      final r = raw.select('PRAGMA cipher_version;');
      cipher = r.isEmpty ? '' : (r.first.values.first?.toString() ?? '');
      if (cipher.trim().isEmpty) {
        throw const OwnerDbException(
            'cipher_version فارغ: المحرّك المحمَّل ليس SQLCipher (شغّل عبر tool/qa/with_sqlcipher.ps1)');
      }
      try {
        raw.select('SELECT count(*) FROM sqlite_master;');
      } catch (_) {
        throw const OwnerDbException(
            'المفتاح لا يفتح الملف (مفتاح خاطئ، أو الملف غير مشفَّر، أو ليس قاعدة بيانات)');
      }
      raw.execute('PRAGMA query_only = ON;');
      user.version = (raw.select('PRAGMA user_version;').first.values.first as num).toInt();
    });
    try {
      await exec.ensureOpen(user);
      return OpenedOwnerDb(exec, cand, cipher, user.version);
    } catch (e) {
      last = e;
      try {
        await exec.close();
      } catch (_) {}
      if (e is OwnerDbException && e.message.startsWith('cipher_version')) rethrow;
    }
  }
  if (last is OwnerDbException) throw last;
  throw const OwnerDbException('المفتاح لا يفتح الملف');
}
